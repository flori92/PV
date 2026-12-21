-- Vidéos du jour : chaque titre est classé (résumé, buts, émission) et relié à son match par le robot.
alter table app.videos add column kind text not null default 'autre' check (kind in ('resume', 'buts', 'emission', 'autre'));
alter table app.videos add column fixture_id uuid references app.fixtures on delete set null;
create index videos_kind on app.videos (kind, published_at desc) where not short;
create index videos_fixture on app.videos (fixture_id) where fixture_id is not null;

create or replace function public.worker_media_plan(p_teams int default 1, p_channels int default 10) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare j jsonb; c jsonb; g jsonb := '[]';
begin
  insert into team_media (team_id) select id from teams on conflict do nothing;
  with next as (
    select m.team_id from team_media m
    left join lateral (select min(f.kickoff) k from fixtures f where m.team_id in (f.home_id, f.away_id) and f.kickoff between now() and now() + interval '14 days') n on true
    where (m.checked_at is null or m.checked_at < now() - interval '30 days') and (m.claimed_at is null or m.claimed_at < now() - interval '6 hours')
    order by n.k is null, m.checked_at is not null, n.k, m.team_id limit least(p_teams, 5) for update of m skip locked
  ), taken as (update team_media m set claimed_at = now() from next where m.team_id = next.team_id returning m.*)
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'label', t.label, 'wikidata', x.wikidata,
      'sport', s.sport, 'venue', s.venue, 'stadium', exists (select 1 from card_photos p where p.team_id = t.id and p.kind = 'stadium'))), '[]') into j
  from taken x join teams t on t.id = x.team_id
  join lateral (select c.sport, (select g.venue from fixtures g where g.home_id = t.id and g.venue is not null order by g.kickoff desc limit 1) venue
    from fixtures f join competitions c on c.id = f.competition_id where t.id in (f.home_id, f.away_id) order by f.kickoff desc limit 1) s on true;
  -- Une chaîne de club n'est lue que si le club joue bientôt ou vient de jouer.
  with next as (
    select v.id from video_channels v where v.active and (v.checked_at is null or v.checked_at < now() - case when v.team_id is null then interval '20 minutes' else interval '45 minutes' end)
      and (v.team_id is null or exists (select 1 from fixtures f where v.team_id in (f.home_id, f.away_id) and f.kickoff between now() - interval '3 days' and now() + interval '5 days'))
    order by v.checked_at nulls first, v.team_id is not null limit least(p_channels, 15) for update skip locked
  ) update video_channels v set checked_at = now() from next where v.id = next.id;
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'sport', sport)), '[]') into c from video_channels where checked_at = now();
  if c <> '[]' then
    select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'sport', k.sport, 'home', h.name, 'away', a.name, 'at', f.kickoff)), '[]') into g
    from fixtures f join competitions k on k.id = f.competition_id join teams h on h.id = f.home_id join teams a on a.id = f.away_id
    where not f.hidden and f.kickoff between now() - interval '6 days' and now();
  end if;
  return jsonb_build_object('teams', j, 'channels', c, 'matches', g);
end $$;

create or replace function public.worker_media_videos(p jsonb) returns int
language plpgsql security definer set search_path = app, pg_temp as $$
declare n int;
begin
  if jsonb_array_length(p) > 400 then perform app.fail('INVALID_INPUT'); end if;
  insert into videos (id, channel, title, published_at, short, kind, fixture_id)
    select distinct on (x ->> 'id') x ->> 'id', x ->> 'channel', left(x ->> 'title', 200), (x ->> 'at')::timestamptz, coalesce((x ->> 'short')::boolean, false),
      coalesce(x ->> 'kind', 'autre'), (select f.id from fixtures f where f.id = (x ->> 'fixture')::uuid)
    from jsonb_array_elements(p) x join video_channels c on c.id = x ->> 'channel' and c.active where (x ->> 'at')::timestamptz between now() - interval '45 days' and now() + interval '1 hour'
    on conflict (id) do update set title = excluded.title, kind = excluded.kind, fixture_id = coalesce(excluded.fixture_id, videos.fixture_id);
  get diagnostics n = row_count;
  delete from videos where published_at < now() - interval '45 days';
  return n;
end $$;

create or replace function predvibe_rpc.match_media(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); f fixtures; h text; a text;
begin
  select * into f from fixtures where id = p_id and not hidden;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  select lower(name) into h from teams where id = f.home_id;
  select lower(name) into a from teams where id = f.away_id;
  return jsonb_build_object(
    'photos', (select coalesce(jsonb_agg(jsonb_build_object('url', url, 'kind', kind, 'caption', caption, 'credit', credit) order by rank), '[]') from (
      select p.*, row_number() over (order by p.versus_id is null, p.created_by is null, p.team_id <> f.home_id, md5(f.id::text || p.id)) rank
      from card_photos p where (p.versus_id is null and p.team_id = f.home_id and p.kind <> 'player')
        or (p.team_id, p.versus_id) in ((f.home_id, f.away_id), (f.away_id, f.home_id))
      order by rank limit 4) p),
    'home_star', app.team_star(f.home_id, f.id::text), 'away_star', app.team_star(f.away_id, f.id::text),
    'videos', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'channel', channel, 'embed', embed, 'at', published_at) order by rank), '[]') from (
      select w.id, w.title, w.published_at, c.name channel, c.embed, row_number() over (
          order by w.fixture_id is distinct from f.id, not (strpos(lower(w.title), h) > 0 and strpos(lower(w.title), a) > 0), w.short, w.published_at desc) rank
      from videos w join video_channels c on c.id = w.channel and c.active
      where w.published_at > now() - interval '30 days' and (w.fixture_id = f.id or c.team_id in (f.home_id, f.away_id)
        or (c.team_id is null and strpos(lower(w.title), h) > 0 and strpos(lower(w.title), a) > 0))
      order by rank limit 6) w));
end $$;

-- Le jour le plus récent d'abord ; dans la journée : équipes suivies, vidéos reliées à un match, lisibles dans l'app.
create function app.videos_of(p_me uuid, p_kind text, p_sport text) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'channel', name, 'embed', embed, 'at', published_at, 'fixture', fixture_id) order by rank), '[]') from (
    select x.*, row_number() over (order by published_at::date desc, mine desc, fixture_id is null, embed desc, published_at desc) rank from (
      select v.id, v.title, v.published_at, v.fixture_id, c.name, c.embed,
        exists (select 1 from team_follows t where t.user_id = p_me and (t.team_id = c.team_id or t.team_id in (f.home_id, f.away_id))) mine,
        -- Une seule chaîne ne doit pas remplir la rubrique, ni un même match revenir trois fois.
        row_number() over (partition by v.channel, v.published_at::date order by v.fixture_id is null, v.published_at desc) by_channel,
        row_number() over (partition by coalesce(v.fixture_id::text, v.id) order by c.embed desc, c.team_id is not null, v.published_at desc) by_match
      from videos v join video_channels c on c.id = v.channel and c.active left join fixtures f on f.id = v.fixture_id left join competitions k on k.id = f.competition_id
      where v.kind = p_kind and not v.short and v.published_at > now() - interval '7 days'
        and (p_sport is null or c.sport = p_sport or (c.sport = 'multi' and k.sport = p_sport))) x
    where by_channel <= 4 and by_match = 1 order by rank limit 15) r
$$;
create function predvibe_rpc.video_feed(p_sport text default null) returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  return jsonb_build_object('resume', app.videos_of(v, 'resume', p_sport), 'buts', app.videos_of(v, 'buts', p_sport), 'emission', app.videos_of(v, 'emission', p_sport));
end $$;
create function public.video_feed(p_sport text default null) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.video_feed(p_sport); end;
revoke all on function app.videos_of(uuid, text, text) from public, anon, authenticated;
revoke all on function public.video_feed(text), predvibe_rpc.video_feed(text) from public, anon, service_role;
grant execute on function public.video_feed(text), predvibe_rpc.video_feed(text) to authenticated;

-- Diffuseurs et championnats ajoutés le 21/12, titres et lecture vérifiés un par un. « multi » : plusieurs sports.
insert into app.video_channels (id, name, sport, embed) values
  ('UCfj4kQ6_mYO5r4hzX5KloVw', 'beIN SPORTS France', 'football', false),
  ('UC8ggH3zU61XO0nMskSQwZdA', 'CANAL+ Sport', 'multi', true),
  ('UCyIV8rkza5Uk_sJIhqilBvQ', 'L''Équipe', 'multi', true),
  ('UCZ7wY7MRDSygp63HIEfdQZA', 'Sky Sports Football', 'football', false),
  ('UC4i_9WvfPRTuRWEaWyfKuFw', 'TNT Sports Football', 'football', false),
  ('UClhp9g6TPiqCTOlcw0ROfNg', 'TNT Sports', 'multi', false),
  ('UCET00YnetHT7tOpu12v8jxg', 'CBS Sports Golazo', 'football', true),
  ('UC6c1z7bA__85CIWZ_jpCK-Q', 'ESPN FC', 'football', true),
  ('UCBJeMCIeLQos7wacox4hmLQ', 'Serie A', 'football', true),
  ('UCSZbXT5TLLW_i-5W8FZpFsg', 'MLS', 'football', false),
  ('UCnj0TjaM0wyxkAWW_nz8_1g', 'AFC', 'football', false),
  ('UCqn7r-so0mBLaJTtTms9dAQ', 'Concacaf', 'football', true),
  ('UCKuhExlRMWgfcaD__HtN1yw', 'Lega Basket', 'basketball', true),
  ('UCGr3nR_XH9r6E5b09ZJAT9w', 'EuroLeague', 'basketball', true),
  ('UCL5bAcVfbxSAs-UM5f5ncWg', 'Six Nations', 'rugby', true),
  ('UCaBIVVpHjq6j3tSyxwTE-8Q', 'WTA', 'tennis', true),
  ('UCF3K1Jf8hjFW8qliei8fQ3A', 'Roland-Garros', 'tennis', true),
  ('UCurvRE5fGcdUgCYWgh-BDsg', 'DAZN Boxing', 'boxing', true),
  ('UCTl3QQTvqHFjurroKxexy2Q', 'Olympic Games', 'multi', false),
  ('UCZH6G3Z5XINU6r92QN1l5Lw', 'SuperSport', 'multi', true),
  ('UCiWLfSweyRNmLpgEHekhoAg', 'ESPN', 'multi', true),
  ('UCTU_wC79Dgi9rh4e9-baTqA', 'Sky Sports', 'multi', false)
on conflict (id) do update set name = excluded.name, sport = excluded.sport, embed = excluded.embed, active = true, team_id = null;
update app.video_channels set checked_at = null;
