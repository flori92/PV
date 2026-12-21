-- Médias automatiques : un robot trouve seul stades, joueurs et vidéos officielles.
-- La fonction `media` est appelée par cron ; elle ne reçoit que des lignes bornées et ne lit aucune donnée de joueur.
create table app.team_media (
  team_id int primary key references app.teams on delete cascade,
  wikidata text check (wikidata ~ '^Q[0-9]+$'),
  channel text check (channel ~ '^UC[A-Za-z0-9_-]{22}$'),
  checked_at timestamptz,
  claimed_at timestamptz,
  outcome text check (char_length(outcome) <= 120)
);
create table app.video_channels (
  id text primary key check (id ~ '^UC[A-Za-z0-9_-]{22}$'),
  name text not null check (char_length(name) between 1 and 120),
  sport text not null,
  team_id int references app.teams on delete cascade,
  active boolean not null default true,
  checked_at timestamptz
);
create index video_channels_team on app.video_channels (team_id);
create table app.videos (
  id text primary key check (id ~ '^[A-Za-z0-9_-]{11}$'),
  channel text not null references app.video_channels on delete cascade,
  title text not null check (char_length(title) between 1 and 200),
  published_at timestamptz not null,
  short boolean not null default false
);
create index videos_recent on app.videos (channel, published_at desc);

alter table app.card_photos add column auto boolean not null default false;
alter table app.card_photos add column checked_at timestamptz not null default now();
update app.card_photos set auto = true where created_by is null and kind = 'stadium';

do $$ declare t text; begin
  foreach t in array array['team_media', 'video_channels', 'videos'] loop
    execute format('alter table app.%I enable row level security', t);
    execute format('revoke all on app.%I from public, anon, authenticated, service_role', t);
  end loop;
end $$;

-- Fond de carte : duel, photo envoyée à la main, stade ; un joueur seulement à défaut.
create or replace function app.card_photo(f app.fixtures) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('url', p.url, 'kind', p.kind, 'caption', p.caption, 'credit', p.credit)
  from card_photos p
  where (p.team_id = f.home_id and (p.versus_id is null or p.versus_id = f.away_id))
     or (p.team_id = f.away_id and p.versus_id = f.home_id)
  order by p.versus_id is null, p.created_by is null, p.kind = 'player', md5(f.id::text || p.id) limit 1
$$;

-- Un joueur par club et par match : le choix change d'un match à l'autre, sans hasard pour un même match.
create function app.team_star(p_team int, p_seed text) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('url', url, 'caption', caption, 'credit', credit) from card_photos
  where team_id = p_team and versus_id is null and kind = 'player'
  order by created_by is null, md5(p_seed || id) limit 1
$$;

create function predvibe_rpc.match_media(p_id uuid) returns jsonb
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
    'videos', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'channel', channel, 'at', published_at) order by rank), '[]') from (
      select w.id, w.title, w.published_at, c.name channel, row_number() over (
          order by not (strpos(lower(w.title), h) > 0 and strpos(lower(w.title), a) > 0), w.short, w.published_at desc) rank
      from videos w join video_channels c on c.id = w.channel and c.active
      where w.published_at > now() - interval '30 days' and (c.team_id in (f.home_id, f.away_id)
        or (c.team_id is null and strpos(lower(w.title), h) > 0 and strpos(lower(w.title), a) > 0))
      order by rank limit 6) w));
end $$;

-- Rail de l'accueil : une vidéo par chaîne, les ligues et les équipes suivies d'abord.
create function predvibe_rpc.list_videos(p_sport text default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'channel', name, 'sport', sport, 'at', published_at) order by mine desc, published_at desc), '[]') from (
    select x.*, c.name, c.sport, exists (select 1 from team_follows t where t.user_id = v and t.team_id = c.team_id) mine
    from video_channels c cross join lateral (
      select id, title, published_at from videos where channel = c.id and not short and published_at > now() - interval '7 days'
      order by published_at desc limit 1) x
    where c.active and (p_sport is null or c.sport = p_sport)
    order by mine desc, c.team_id is not null, x.published_at desc limit 12) r);
end $$;

-- ---------------------------------------------------------------- robot (service_role seulement)
-- Équipes des 14 prochains jours d'abord, puis les autres ; chaque équipe est revue tous les 30 jours.
create function public.worker_media_plan(p_teams int default 1, p_channels int default 6) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare j jsonb; c jsonb;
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
    select v.id from video_channels v where v.active and (v.checked_at is null or v.checked_at < now() - interval '45 minutes')
      and (v.team_id is null or exists (select 1 from fixtures f where v.team_id in (f.home_id, f.away_id) and f.kickoff between now() - interval '3 days' and now() + interval '5 days'))
    order by v.checked_at nulls first, v.team_id is not null limit least(p_channels, 15) for update skip locked
  ) update video_channels v set checked_at = now() from next where v.id = next.id;
  select coalesce(jsonb_agg(id), '[]') into c from video_channels where checked_at = now();
  return jsonb_build_object('teams', j, 'channels', c);
end $$;

-- Remplace les photos automatiques du club ; les photos envoyées à la main ne sont jamais touchées.
create function public.worker_media_team(p jsonb) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare v_team int := (p ->> 'id')::int; gone jsonb; ch text := p ->> 'channel';
begin
  if jsonb_array_length(coalesce(p -> 'photos', '[]')) > 6 then perform app.fail('INVALID_INPUT'); end if;
  if jsonb_array_length(coalesce(p -> 'photos', '[]')) > 0 then
    with old as (delete from card_photos c where c.team_id = v_team and c.auto and c.created_by is null and c.versus_id is null
        and c.kind in (select x ->> 'kind' from jsonb_array_elements(p -> 'photos') x)
        and c.url not in (select x ->> 'url' from jsonb_array_elements(p -> 'photos') x) returning c.url)
      select coalesce(jsonb_agg(url), '[]') into gone from old where url like '%/banners/auto/%';
    insert into card_photos (team_id, kind, url, caption, credit, page, auto)
      select v_team, x ->> 'kind', x ->> 'url', left(coalesce(x ->> 'caption', ''), 80), left(x ->> 'credit', 200), left(x ->> 'page', 500), true
      from jsonb_array_elements(p -> 'photos') x where x ->> 'kind' in ('stadium', 'player')
      on conflict (team_id, coalesce(versus_id, 0), url) do update set checked_at = now(), caption = excluded.caption, credit = excluded.credit;
  end if;
  if ch is not null then
    insert into video_channels (id, name, sport, team_id) values (ch, left(p ->> 'channel_name', 120), p ->> 'sport', v_team) on conflict (id) do nothing;
  end if;
  update team_media set wikidata = coalesce(p ->> 'wikidata', wikidata), channel = coalesce(ch, channel), outcome = left(p ->> 'outcome', 120),
    -- Panne passagère : nouvel essai dans 6 heures, pas dans 30 jours.
    checked_at = case when p ->> 'retry' = 'true' then checked_at else now() end where team_id = v_team;
  -- Un fichier partagé par deux clubs (même stade) reste en place.
  return coalesce((select jsonb_agg(u) from jsonb_array_elements_text(coalesce(gone, '[]')) u where not exists (select 1 from card_photos c where c.url = u)), '[]');
end $$;

create function public.worker_media_videos(p jsonb) returns int
language plpgsql security definer set search_path = app, pg_temp as $$
declare n int;
begin
  if jsonb_array_length(p) > 400 then perform app.fail('INVALID_INPUT'); end if;
  insert into videos (id, channel, title, published_at, short)
    select distinct on (x ->> 'id') x ->> 'id', x ->> 'channel', left(x ->> 'title', 200), (x ->> 'at')::timestamptz, coalesce((x ->> 'short')::boolean, false)
    from jsonb_array_elements(p) x join video_channels c on c.id = x ->> 'channel' and c.active where (x ->> 'at')::timestamptz between now() - interval '45 days' and now() + interval '1 hour'
    on conflict (id) do update set title = excluded.title;
  get diagnostics n = row_count;
  delete from videos where published_at < now() - interval '45 days';
  return n;
end $$;

create function predvibe_rpc.admin_robot() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support', 'operator', 'validator');
  return jsonb_build_object('teams', (select count(*) from team_media), 'checked', (select count(*) from team_media where checked_at is not null),
    'stadiums', (select count(distinct team_id) from card_photos where kind = 'stadium'), 'players', (select count(*) from card_photos where kind = 'player'),
    'videos', (select count(*) from videos), 'last', (select max(claimed_at) from team_media),
    'channels', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'sport', c.sport, 'active', c.active, 'team', c.team_id is not null, 'videos', (select count(*) from videos where channel = c.id)) order by c.team_id is not null, c.name), '[]') from video_channels c));
end $$;
create function predvibe_rpc.admin_set_channel(p_id text, p_active boolean) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  update video_channels set active = p_active where id = p_id;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'video_channel.set', p_id, jsonb_build_object('active', p_active));
end $$;

create or replace function predvibe_rpc.pick_trends() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
    'fixture', trend.fixture, 'photo', (select app.card_photo(x) from app.fixtures x where x.id = trend.fixture),
    'sport', trend.sport,
    'competition', trend.competition,
    'home', trend.home,
    'away', trend.away,
    'kickoff', trend.kickoff,
    'sample_size', trend.sample_size,
    'home_pct', trend.home_pct,
    'draw_pct', trend.draw_pct,
    'away_pct', trend.away_pct
  ) order by trend.kickoff), '[]'::jsonb)
    into v_rows
    from (
      select f.id as fixture, c.sport, c.name as competition, h.name as home, a.name as away,
        f.kickoff, count(*)::int as sample_size,
        round(100.0 * count(*) filter (where p.home > p.away) / count(*))::int as home_pct,
        round(100.0 * count(*) filter (where p.home = p.away) / count(*))::int as draw_pct,
        round(100.0 * count(*) filter (where p.home < p.away) / count(*))::int as away_pct
      from fixtures f
      join ranked_fixtures rf on rf.fixture_id = f.id
      join seasons s on s.id = rf.season_id and now() >= s.starts_at and now() < s.ends_at
      join competitions c on c.id = f.competition_id
      join teams h on h.id = f.home_id
      join teams a on a.id = f.away_id
      join picks p on p.fixture_id = f.id
      join profiles participant on participant.id = p.user_id and participant.share_activity
      where f.status = 'scheduled' and not f.hidden and not f.suspended and f.kickoff > now()
      group by f.id, c.sport, c.name, h.name, a.name, f.kickoff
      having count(*) >= 10
      order by f.kickoff, f.id
      limit 20
    ) trend;
  return v_rows;
end $$;

-- ---------------------------------------------------------------- publicité (éteinte)
insert into app.settings values ('ads_enabled', 'false') on conflict do nothing;
create table app.ads (
  id bigint generated always as identity primary key,
  advertiser text not null check (char_length(advertiser) between 2 and 60),
  title_fr text not null check (char_length(title_fr) between 2 and 60), title_en text not null check (char_length(title_en) between 2 and 60),
  body_fr text not null default '' check (char_length(body_fr) <= 120), body_en text not null default '' check (char_length(body_en) <= 120),
  image_url text check (image_url ~ '^https://[a-z0-9]+[.]supabase[.]co/storage/v1/object/public/banners/[A-Za-z0-9/_.-]+$'),
  link text not null check (link ~ '^https://[^[:space:]]+$' and char_length(link) <= 500),
  placement text not null check (placement in ('home', 'match', 'trends')),
  weight int not null default 1 check (weight between 1 and 10),
  max_views int check (max_views > 0),
  starts_at timestamptz not null, ends_at timestamptz not null check (ends_at > starts_at),
  active boolean not null default true,
  created_by uuid references app.profiles on delete set null,
  created_at timestamptz not null default now()
);
-- Compteurs par jour seulement : aucun lien avec un joueur.
create table app.ad_days (
  ad_id bigint not null references app.ads on delete cascade, day date not null default current_date,
  views int not null default 0, clicks int not null default 0, primary key (ad_id, day)
);
alter table app.ads enable row level security; alter table app.ad_days enable row level security;
revoke all on app.ads, app.ad_days from public, anon, authenticated, service_role;

-- Rien pour un joueur en pause : on ne le relance pas.
create function predvibe_rpc.pick_ad(p_placement text) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if (select value = 'true' from settings where key = 'ads_enabled') is not true
    or exists (select 1 from profiles where id = v and paused_until > now()) then return null; end if;
  return (select jsonb_build_object('id', a.id, 'advertiser', a.advertiser, 'title_fr', a.title_fr, 'title_en', a.title_en, 'body_fr', a.body_fr, 'body_en', a.body_en, 'image', a.image_url, 'link', a.link)
    from ads a where a.active and a.placement = p_placement and now() between a.starts_at and a.ends_at
      and (a.max_views is null or a.max_views > (select coalesce(sum(views), 0) from ad_days d where d.ad_id = a.id))
    order by -ln(1 - random()) / a.weight limit 1);
end $$;
create function predvibe_rpc.ad_event(p_id bigint, p_click boolean) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
begin
  perform app.actor();
  insert into ad_days (ad_id, views, clicks) select id, (not p_click)::int, p_click::int from ads where id = p_id and active and now() between starts_at and ends_at
  on conflict (ad_id, day) do update set views = ad_days.views + excluded.views, clicks = ad_days.clicks + excluded.clicks;
end $$;
create function predvibe_rpc.admin_ads() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support', 'operator');
  return jsonb_build_object('enabled', (select value = 'true' from settings where key = 'ads_enabled'), 'ads',
    (select coalesce(jsonb_agg(to_jsonb(a) - 'created_by' || (select jsonb_build_object('views', coalesce(sum(views), 0), 'clicks', coalesce(sum(clicks), 0)) from ad_days d where d.ad_id = a.id) order by a.ends_at desc), '[]') from ads a));
end $$;
create function predvibe_rpc.admin_save_ad(p jsonb) returns bigint
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint;
begin
  -- Règle du produit : ni pari, ni casino, ni argent réel. La déclaration reste dans l'audit.
  if p ->> 'no_gambling' is distinct from 'true' then perform app.fail('INVALID_INPUT'); end if;
  insert into ads (advertiser, title_fr, title_en, body_fr, body_en, image_url, link, placement, weight, max_views, starts_at, ends_at, created_by)
    values (trim(p ->> 'advertiser'), trim(p ->> 'title_fr'), trim(p ->> 'title_en'), trim(coalesce(p ->> 'body_fr', '')), trim(coalesce(p ->> 'body_en', '')), nullif(p ->> 'image', ''),
      trim(p ->> 'link'), p ->> 'placement', coalesce((p ->> 'weight')::int, 1), (p ->> 'max_views')::int, (p ->> 'starts_at')::timestamptz, (p ->> 'ends_at')::timestamptz, v) returning id into r;
  perform app.log(v, 'ad.save', r::text, p);
  return r;
exception when check_violation or not_null_violation or invalid_text_representation or invalid_datetime_format then perform app.fail('INVALID_INPUT'); return null;
end $$;
create function predvibe_rpc.admin_stop_ad(p_id bigint) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  update ads set active = false where id = p_id;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'ad.stop', p_id::text, '{}');
end $$;
create function predvibe_rpc.admin_switch_ads(p_on boolean) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  update settings set value = to_jsonb(p_on) where key = 'ads_enabled' and p_on is not null;
  perform app.log(v, 'ads.switch', 'ads_enabled', jsonb_build_object('on', p_on));
end $$;

-- Compteur à part : une annonce vue ne prend rien sur les actions sociales du joueur.
create or replace function predvibe_rpc.budget(p_action text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare cap int; v uuid := app.uid(); stamp timestamptz := clock_timestamp();
begin
  perform predvibe_rpc.require_session();
  cap := case p_action
    when 'messages' then 20 when 'invitations' then 12 when 'social' then 40
    when 'scores' then 60 when 'profil' then 15 when 'export' then 3
    when 'tickets' then 240 when 'registration' then 5 when 'quiz' then 20 when 'challenges' then 120 when 'annonces' then 30 else 0 end;
  if cap = 0 then perform app.fail('FORBIDDEN',403); end if;
  insert into app.rpc_limits as b (user_id, action, since, hits)
    values (v, p_action, stamp, 1)
    on conflict (user_id,action) do update set
      since = case when b.since <= stamp - interval '1 minute' then stamp else b.since end,
      hits = case when b.since <= stamp - interval '1 minute' then 1 else b.hits + 1 end
    where b.hits < cap or b.since <= stamp - interval '1 minute';
  if not found then perform app.fail('RATE_LIMIT',429); end if;
end $$;

-- ---------------------------------------------------------------- enveloppes publiques et droits
create function public.match_media(p_id uuid) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.match_media(p_id); end;
create function public.list_videos(p_sport text default null) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.list_videos(p_sport); end;
create function public.pick_ad(p_placement text) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.pick_ad(p_placement); end;
create function public.ad_event(p_id bigint, p_click boolean) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.budget('annonces'); select predvibe_rpc.ad_event(p_id, p_click); end;
create function public.admin_robot() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_robot(); end;
create function public.admin_set_channel(p_id text, p_active boolean) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_set_channel(p_id, p_active); end;
create function public.admin_ads() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_ads(); end;
create function public.admin_save_ad(p jsonb) returns bigint language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_save_ad(p); end;
create function public.admin_stop_ad(p_id bigint) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_stop_ad(p_id); end;
create function public.admin_switch_ads(p_on boolean) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_switch_ads(p_on); end;

revoke all on function app.card_photo(app.fixtures), app.team_star(int, text) from public, anon, authenticated;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'predvibe_rpc')
      and p.proname in ('match_media', 'list_videos', 'pick_ad', 'ad_event', 'admin_robot', 'admin_set_channel', 'admin_ads', 'admin_save_ad', 'admin_stop_ad', 'admin_switch_ads', 'worker_media_plan', 'worker_media_team', 'worker_media_videos') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;

-- ---------------------------------------------------------------- amorçage
insert into app.team_media (team_id, wikidata)
select t.id, v.q from (values
  (1, 'Racing Métro 92', 'Q118498'),
  (2, 'Section Paloise', 'Q15055309'),
  (3, 'Stade Français Paris', 'Q1361000'),
  (5, 'Stade Rochelais', 'Q756594'),
  (6, 'USA Perpignan', 'Q1471265'),
  (7, 'Lyon OU', 'Q4075'),
  (8, 'Stade Toulousain', 'Q431412'),
  (9, 'Union Bordeaux Bègles', 'Q1865460'),
  (10, 'Montpellier Hérault Rugby', 'Q596985'),
  (11, 'Aviron Bayonnais', 'Q630112'),
  (12, 'Castres Olympique', 'Q964957'),
  (13, 'ASM Clermont Auvergne', 'Q297901'),
  (14, 'RC Toulonnais', 'Q1857064'),
  (15, 'TSV Hannover-Burgdorf', 'Q472805'),
  (17, 'HC Erlangen', 'Q1562907'),
  (18, 'HBW Balingen-Weilstetten', 'Q665302'),
  (20, 'VfL Gummersbach', 'Q679685'),
  (22, 'MT Melsungen', 'Q656923'),
  (23, 'SG BBM Bietigheim', 'Q2205988'),
  (24, 'Bergischer HC', 'Q320331'),
  (25, 'Handball Sport Verein Hamburg', 'Q615848'),
  (26, 'SC Magdeburg', 'Q10865306'),
  (27, 'THW Kiel', 'Q165127'),
  (28, 'HSG Wetzlar', 'Q679526'),
  (30, 'Füchse Berlin', 'Q1480459'),
  (32, 'Rhein-Neckar Löwen', 'Q707826'),
  (33, 'New England Patriots', 'Q193390'),
  (34, 'Minnesota Vikings', 'Q221150'),
  (35, 'Cleveland Browns', 'Q223527'),
  (36, 'Atlanta Falcons', 'Q272059'),
  (37, 'Detroit Lions', 'Q271880'),
  (38, 'Tennessee Titans', 'Q320484'),
  (39, 'Miami Dolphins', 'Q223243'),
  (40, 'Chicago Bears', 'Q205033'),
  (41, 'New York Jets', 'Q219602'),
  (42, 'Denver Broncos', 'Q223507'),
  (43, 'Philadelphia Eagles', 'Q219714'),
  (44, 'Indianapolis Colts', 'Q193753'),
  (45, 'Washington Commanders', 'Q212654'),
  (46, 'Houston Texans', 'Q223514'),
  (47, 'Carolina Panthers', 'Q330120'),
  (48, 'New Orleans Saints', 'Q172435'),
  (49, 'Baltimore Ravens', 'Q276539'),
  (50, 'Tampa Bay Buccaneers', 'Q320476'),
  (51, 'Las Vegas Raiders', 'Q324523'),
  (52, 'Los Angeles Chargers', 'Q272220'),
  (53, 'Cincinnati Bengals', 'Q223511'),
  (54, 'Kansas City Chiefs', 'Q223522'),
  (55, 'San Francisco 49ers', 'Q337758'),
  (56, 'Los Angeles Rams', 'Q337377'),
  (57, 'Seattle Seahawks', 'Q221878'),
  (58, 'New York Giants', 'Q190618'),
  (59, 'Green Bay Packers', 'Q213837'),
  (60, 'Buffalo Bills', 'Q221626'),
  (61, 'Jacksonville Jaguars', 'Q272223'),
  (62, 'Pittsburgh Steelers', 'Q191477'),
  (83, 'Cleveland Cavaliers', 'Q162990'),
  (84, 'San Antonio Spurs', 'Q159729'),
  (85, 'Portland Trail Blazers', 'Q167253'),
  (86, 'Denver Nuggets', 'Q162954'),
  (87, 'Detroit Red Wings', 'Q194116'),
  (88, 'Los Angeles Kings', 'Q203008'),
  (89, 'New Jersey Devils', 'Q192081'),
  (90, 'New York Rangers', 'Q188984'),
  (91, 'Pittsburgh Penguins', 'Q193643'),
  (92, 'Tampa Bay Lightning', 'Q201864'),
  (93, 'Dunkerque Handball Grand Littoral', 'Q1266000'),
  (99, 'HBC Nantes', 'Q939580'),
  (103, 'Paris Saint-Germain Handball', 'Q926354'),
  (106, 'Montpellier Handball', 'Q901613'),
  (107, 'Anadolu Efes SK', 'Q483738'),
  (107, 'Anadolu Efes SK', 'Q483738'),
  (108, 'Valencia Basket', 'Q60464673'),
  (108, 'Valencia Basket', 'Q60464673'),
  (109, 'Fenerbahçe Basketbol', 'Q239447'),
  (109, 'Fenerbahçe Basketbol', 'Q239447'),
  (110, 'KK Crvena zvezda', 'Q1132627'),
  (111, 'Hapoel Tel Aviv BC', 'Q2735525'),
  (112, 'Olimpia Milano', 'Q36362'),
  (112, 'Olimpia Milano', 'Q36362'),
  (114, 'Paris Basketball', 'Q56291131'),
  (114, 'Paris Basketball', 'Q56291131'),
  (115, 'Real Madrid Baloncesto', 'Q54922'),
  (115, 'Real Madrid Baloncesto', 'Q54922'),
  (118, 'Panathinaikos BC', 'Q739287'),
  (119, 'BC Žalgiris', 'Q393357'),
  (120, 'Dubai Basketball', 'Q125293758'),
  (121, 'Olympiacos BC', 'Q847701'),
  (124, 'Maccabi Tel Aviv BC', 'Q819694'),
  (125, 'Virtus Pallacanestro Bologna', 'Q36264'),
  (125, 'Virtus Pallacanestro Bologna', 'Q36264'),
  (126, 'KK Partizan', 'Q912247'),
  (210, 'Club Brugge', 'Q190916'),
  (218, 'Galatasaray', 'Q495299'),
  (238, 'Fenerbahçe', 'Q6601875'),
  (277, 'Alanyaspor', 'Q1636019'),
  (278, 'Samsunspor', 'Q430107'),
  (279, 'Erzurumspor', 'Q1366316'),
  (280, 'Kasımpaşa', 'Q138230'),
  (284, 'Trabzonspor', 'Q192641'),
  (285, 'Göztepe', 'Q1423118'),
  (286, 'Konyaspor', 'Q513840'),
  (288, 'İstanbul Başakşehir', 'Q857938'),
  (289, 'Kocaelispor', 'Q513237'),
  (290, 'Gençlerbirliği', 'Q20473364'),
  (292, 'Beşiktaş', 'Q172567'),
  (293, 'Oud-Heverlee Leuven', 'Q916199'),
  (294, 'Westerlo', 'Q849544'),
  (296, 'Charleroi', 'Q19585'),
  (297, 'Standard Liège', 'Q190561'),
  (298, 'Union Saint-Gilloise', 'Q196160'),
  (299, 'Kortrijk', 'Q618620'),
  (300, 'Cercle Brugge', 'Q364698'),
  (302, 'Beveren', 'Q509170'),
  (303, 'Mechelen', 'Q113000'),
  (304, 'Zulte Waregem', 'Q376635'),
  (305, 'Anderlecht', 'Q187528'),
  (307, 'Gent', 'Q18232'),
  (309, 'Genk', 'Q216032'),
  (375, 'Arizona Cardinals', 'Q224164'),
  (384, 'Dallas Cowboys', 'Q204862'),
  (475, 'Orlando Magic', 'Q161337'),
  (476, 'Philadelphia 76ers', 'Q138089'),
  (477, 'Detroit Pistons', 'Q169661'),
  (478, 'Brooklyn Nets', 'Q572134'),
  (479, 'Charlotte Hornets', 'Q163480'),
  (480, 'Toronto Raptors', 'Q132880'),
  (481, 'Boston Celtics', 'Q131371'),
  (482, 'Washington Wizards', 'Q169165'),
  (484, 'Los Angeles Clippers', 'Q976396'),
  (486, 'Phoenix Suns', 'Q164177'),
  (487, 'Philadelphia Flyers', 'Q192083'),
  (488, 'Florida Panthers', 'Q204623'),
  (489, 'Montreal Canadiens', 'Q188143'),
  (490, 'Edmonton Oilers', 'Q205973'),
  (491, 'Colorado Avalanche', 'Q206297'),
  (492, 'Utah Mammoth', 'Q125520712'),
  (495, 'Anaheim Ducks', 'Q192751'),
  (496, 'Vancouver Canucks', 'Q192890'),
  (498, 'New York Islanders', 'Q194369'),
  (1105, 'Sacramento Kings', 'Q166105'),
  (1106, 'New Orleans Pelicans', 'Q172339'),
  (1107, 'Indiana Pacers', 'Q170329'),
  (1110, 'Dallas Mavericks', 'Q132893'),
  (1112, 'Atlanta Hawks', 'Q159893'),
  (1113, 'Toronto Maple Leafs', 'Q203384'),
  (1115, 'St. Louis Blues', 'Q207735'),
  (1117, 'Ottawa Senators', 'Q203013'),
  (1118, 'Buffalo Sabres', 'Q131206'),
  (1120, 'Calgary Flames', 'Q194126'),
  (1121, 'Washington Capitals', 'Q204627'),
  (1123, 'Boston Bruins', 'Q194121'),
  (2974, 'Golden State Warriors', 'Q157376'),
  (2976, 'New York Knicks', 'Q131364'),
  (2978, 'Oklahoma City Thunder', 'Q180950'),
  (2979, 'Miami Heat', 'Q169138'),
  (2984, 'Chicago Bulls', 'Q128109'),
  (2986, 'Los Angeles Lakers', 'Q121783'),
  (3340, 'Vegas Golden Knights', 'Q24725640'),
  (3391, 'Carolina Hurricanes', 'Q201857'),
  (3397, 'Columbus Blue Jackets', 'Q207507'),
  (3399, 'Minnesota Wild', 'Q206357'),
  (3446, 'Nashville Predators', 'Q207980'),
  (3556, 'Chicago Blackhawks', 'Q209636'),
  (4121, 'Memphis Grizzlies', 'Q165529'),
  (4122, 'Milwaukee Bucks', 'Q169637'),
  (4441, 'Dallas Stars', 'Q208652'),
  (4446, 'San Jose Sharks', 'Q206381'),
  (5115, 'Minnesota Timberwolves', 'Q170558'),
  (5126, 'Winnipeg Jets', 'Q472741'),
  (5241, 'Brentford', 'Q19571'),
  (5242, 'Newcastle United', 'Q18716'),
  (5243, 'Leeds United', 'Q1128631'),
  (5244, 'Fulham', 'Q18708'),
  (5245, 'Manchester City', 'Q50602'),
  (5245, 'Manchester City', 'Q50602'),
  (5246, 'Hull City', 'Q19477'),
  (5247, 'Bournemouth', 'Q19568'),
  (5248, 'Coventry City', 'Q19580'),
  (5249, 'Liverpool', 'Q1130849'),
  (5249, 'Liverpool', 'Q1130849'),
  (5250, 'Tottenham Hotspur', 'Q18741'),
  (5251, 'Brighton & Hove Albion', 'Q19453'),
  (5252, 'Ipswich Town', 'Q9653'),
  (5253, 'Nottingham Forest', 'Q19490'),
  (5254, 'Everton', 'Q5794'),
  (5255, 'Sunderland', 'Q18739'),
  (5256, 'Crystal Palace', 'Q19467'),
  (5257, 'Arsenal', 'Q9617'),
  (5257, 'Arsenal', 'Q9617'),
  (5258, 'Manchester United', 'Q18656'),
  (5258, 'Manchester United', 'Q18656'),
  (5259, 'Chelsea', 'Q9616'),
  (5260, 'Aston Villa', 'Q18711'),
  (5260, 'Aston Villa', 'Q18711'),
  (5261, 'Elche', 'Q10512'),
  (5262, 'Sevilla', 'Q10329'),
  (5263, 'Levante UD', 'Q8823'),
  (5264, 'Deportivo Alavés', 'Q223620'),
  (5265, 'Villarreal', 'Q12297'),
  (5265, 'Villarreal', 'Q12297'),
  (5266, 'Rayo Vallecano de Madrid', 'Q3421298'),
  (5267, 'Málaga', 'Q8857'),
  (5268, 'Barcelona', 'Q28452980'),
  (5268, 'Barcelona', 'Q28452980'),
  (5269, 'Real Betis Balompié', 'Q8723'),
  (5269, 'Real Betis Balompié', 'Q8723'),
  (5270, 'Real Racing Club de Santander', 'Q12236'),
  (5271, 'Club Atlético de Madrid', 'Q4816984'),
  (5271, 'Club Atlético de Madrid', 'Q4816984'),
  (5272, 'Valencia', 'Q10333'),
  (5273, 'RC Deportivo La Coruña', 'Q8760'),
  (5274, 'Athletic Club', 'Q8687'),
  (5275, 'Real Sociedad de Fútbol', 'Q10315'),
  (5276, 'Getafe', 'Q8806'),
  (5277, 'Real Madrid', 'Q8682'),
  (5277, 'Real Madrid', 'Q8682'),
  (5278, 'CA Osasuna', 'Q10286'),
  (5279, 'RCD Espanyol de Barcelona', 'Q8780'),
  (5280, 'RC Celta de Vigo', 'Q8749'),
  (5281, 'Frosinone Calcio', 'Q845043'),
  (5282, 'SS Lazio', 'Q2609'),
  (5283, 'US Lecce', 'Q13391'),
  (5284, 'Internazionale Milano', 'Q631'),
  (5284, 'Internazionale Milano', 'Q631'),
  (5285, 'US Sassuolo Calcio', 'Q8603'),
  (5286, 'Parma Calcio 1913', 'Q2693'),
  (5287, 'AC Milan', 'Q1543'),
  (5288, 'Como 1907', 'Q1120838'),
  (5288, 'Como 1907', 'Q1120838'),
  (5289, 'AS Roma', 'Q2739'),
  (5289, 'AS Roma', 'Q2739'),
  (5290, 'Juventus', 'Q1422'),
  (5291, 'ACF Fiorentina', 'Q2052'),
  (5292, 'Bologna FC 1909', 'Q1893'),
  (5293, 'Torino', 'Q2768'),
  (5294, 'Cagliari Calcio', 'Q1900'),
  (5295, 'Venezia', 'Q501245'),
  (5296, 'AC Monza', 'Q289482'),
  (5297, 'Genoa CFC', 'Q2074'),
  (5298, 'Udinese Calcio', 'Q2798'),
  (5299, 'Atalanta BC', 'Q1886'),
  (5300, 'SSC Napoli', 'Q2641'),
  (5300, 'SSC Napoli', 'Q2641'),
  (5301, 'Bayern München', 'Q15789'),
  (5301, 'Bayern München', 'Q15789'),
  (5302, 'SV Werder Bremen', 'Q2560150'),
  (5303, 'SV 07 Elversberg', 'Q692691'),
  (5304, 'Hamburger SV', 'Q97905930'),
  (5305, 'Bayer 04 Leverkusen', 'Q104761'),
  (5306, 'Eintracht Frankfurt', 'Q38245'),
  (5307, '1. FSV Mainz 05', 'Q105254'),
  (5308, '1. FC Köln', 'Q104770'),
  (5309, 'Augsburg', 'Q15755'),
  (5310, 'SC Paderborn 07', 'Q160532'),
  (5311, 'RB Leipzig', 'Q702455'),
  (5311, 'RB Leipzig', 'Q702455'),
  (5312, 'Borussia Dortmund', 'Q41420'),
  (5312, 'Borussia Dortmund', 'Q41420'),
  (5313, 'SC Freiburg', 'Q106394'),
  (5314, 'VfB Stuttgart', 'Q4512'),
  (5314, 'VfB Stuttgart', 'Q4512'),
  (5315, '1. FC Union Berlin', 'Q141971'),
  (5316, 'TSG 1899 Hoffenheim', 'Q15849946'),
  (5317, 'Schalke 04', 'Q32494'),
  (5318, 'Borussia Mönchengladbach', 'Q101959'),
  (5319, 'AJ Auxerre', 'Q182876'),
  (5320, 'Toulouse', 'Q19518'),
  (5321, 'Paris Saint-Germain', 'Q483020'),
  (5321, 'Paris Saint-Germain', 'Q483020'),
  (5322, 'Paris FC', 'Q1051013'),
  (5323, 'OGC Nice', 'Q185163'),
  (5324, 'Racing Club de Lens', 'Q191843'),
  (5324, 'Racing Club de Lens', 'Q191843'),
  (5325, 'Angers SCO', 'Q845137'),
  (5326, 'RC Strasbourg Alsace', 'Q126334'),
  (5327, 'Stade Brestois 29', 'Q218372'),
  (5328, 'ES Troyes AC', 'Q501693'),
  (5332, 'Lille OSC', 'Q19516'),
  (5332, 'Lille OSC', 'Q19516'),
  (5334, 'AS Monaco', 'Q180305'),
  (5335, 'Olympique Lyonnais', 'Q704'),
  (5336, 'Olympique de Marseille', 'Q132885'),
  (5338, 'Sabah FK', 'Q43082535'),
  (5339, 'Viking FK', 'Q211177'),
  (5340, 'Feyenoord Rotterdam', 'Q134241'),
  (5340, 'Feyenoord Rotterdam', 'Q134241'),
  (5346, 'SK Slavia Praha', 'Q194393'),
  (5348, 'Club Brugge KV', 'Q190916'),
  (5350, 'Sporting Clube de Portugal', 'Q75729'),
  (5350, 'Sporting Clube de Portugal', 'Q75729'),
  (5354, 'Galatasaray SK', 'Q495299'),
  (5357, 'ŠK Slovan Bratislava', 'Q192253'),
  (5358, 'FK Shakhtar Donetsk', 'Q172969'),
  (5363, 'PSV', 'Q1874991'),
  (5363, 'PSV', 'Q1874991'),
  (5366, 'Porto', 'Q128446'),
  (5366, 'Porto', 'Q128446'),
  (5368, 'FK Bodø/Glimt', 'Q478167'),
  (5369, 'LASK Linz', 'Q392310'),
  (5370, 'Fenerbahçe SK', 'Q6601875'),
  (5373, 'CD Santa Clara', 'Q740637'),
  (5374, 'Estrela da Amadora', 'Q838134'),
  (5375, 'CS Marítimo', 'Q216503'),
  (5376, 'Sporting Clube de Braga', 'Q75684'),
  (5377, 'Gil Vicente', 'Q926438'),
  (5378, 'Arouca', 'Q1386869'),
  (5380, 'CD Nacional', 'Q216459'),
  (5382, 'Famalicão', 'Q1387105'),
  (5383, 'Sport Lisboa e Benfica', 'Q131499'),
  (5385, 'GD Estoril Praia', 'Q634829'),
  (5387, 'Moreirense', 'Q1346314'),
  (5389, 'Vitória SC', 'Q223450'),
  (5391, 'Utrecht', 'Q24680'),
  (5392, 'Fortuna Sittard', 'Q854167'),
  (5393, 'SC Heerenveen', 'Q200321'),
  (5394, 'Go Ahead Eagles', 'Q749589'),
  (5395, 'PEC Zwolle', 'Q269151'),
  (5396, 'SBV Excelsior', 'Q370712'),
  (5399, 'Groningen', 'Q24711'),
  (5402, 'ADO Den Haag', 'Q24904'),
  (5404, 'NEC', 'Q318348'),
  (5405, 'Ajax', 'Q81888'),
  (5406, 'SC Cambuur-Leeuwarden', 'Q875120'),
  (5407, 'Twente ''65', 'Q19603'),
  (5408, 'Sparta Rotterdam', 'Q209895'),
  (7932, 'Modena Volley', 'Q2048041'),
  (7934, 'Trentino Volley', 'Q1632686'),
  (7938, 'Powervolley Milano', 'Q16591797'),
  (7939, 'Volley Milano', 'Q3562912'),
  (7941, 'Bath Rugby', 'Q810786'),
  (7942, 'Bristol Bears', 'Q917973'),
  (7944, 'Newcastle Red Bulls', 'Q910657'),
  (7945, 'Harlequins', 'Q1149835'),
  (7946, 'Leicester Tigers', 'Q1071691'),
  (7947, 'Saracens', 'Q9641'),
  (7948, 'Northampton Saints', 'Q1201283'),
  (7949, 'Sale Sharks', 'Q928517'),
  (7950, 'Exeter Chiefs', 'Q675305'),
  (7951, 'Projekt Warsaw', 'Q9137662'),
  (7956, 'Skra Bełchatów', 'Q1475263'),
  (7957, 'Trefl Gdańsk', 'Q3538317'),
  (7958, 'ZAKSA Kędzierzyn-Koźle', 'Q144808'),
  (7960, 'Bogdanka LUK Lublin', 'Q96184857'),
  (7961, 'Ślepsk Suwałki', 'Q9395397'),
  (7962, 'Asseco Resovia', 'Q2359492'),
  (7964, 'GKS Katowice', 'Q20165693'),
  (7965, 'Örebro HK', 'Q297691'),
  (7966, 'Frölunda HC', 'Q1142013'),
  (7967, 'Rögle BK', 'Q1466477'),
  (7968, 'Färjestad BK', 'Q1122553'),
  (7969, 'Timrå IK', 'Q1326078'),
  (7970, 'Skellefteå AIK', 'Q1422750'),
  (7971, 'Växjö Lakers', 'Q1629780'),
  (7972, 'Brynäs IF', 'Q995337'),
  (7973, 'Linköpings HC', 'Q1422769'),
  (7974, 'Luleå HF', 'Q1422772'),
  (7975, 'IF Björklöven', 'Q1653574'),
  (7976, 'Malmö Redhawks', 'Q377374'),
  (7978, 'HV71', 'Q1142002'),
  (7979, 'BM Atlético Valladolid', 'Q17625471'),
  (7983, 'CB Ademar León', 'Q355708'),
  (7984, 'BM Granollers', 'Q796816'),
  (7985, 'FC Barcelona Handbol', 'Q378906'),
  (7993, 'CB Cangas', 'Q3319691'),
  (8008, 'Força Lleida CE', 'Q5473322'),
  (8011, 'Básquet Coruña', 'Q3392591'),
  (8013, 'Joventut Badalona', 'Q54908'),
  (8015, 'BC Andorra', 'Q43973'),
  (8016, 'Basket Zaragoza', 'Q5009865'),
  (8017, 'CB Breogan', 'Q273733'),
  (8018, 'Bilbao Basket', 'Q54894'),
  (8021, 'Bàsquet Girona', 'Q47524454'),
  (8022, 'CB San Pablo Burgos', 'Q20936645'),
  (8023, 'CB 1939 Canarias', 'Q54897'),
  (8024, 'Basquet Manresa', 'Q54912'),
  (8025, 'EHC Kloten', 'Q36930'),
  (8030, 'Genève-Servette HC', 'Q688882'),
  (8035, 'HC Fribourg-Gottéron', 'Q33699'),
  (8039, 'Chorale Roanne Basket', 'Q1076356'),
  (8040, 'Élan Béarnais', 'Q274566'),
  (8041, 'Élan Chalon', 'Q274570'),
  (8042, 'Le Mans Sarthe Basket', 'Q40063'),
  (8045, 'SLUC Nancy Basket', 'Q762219'),
  (8047, 'Nanterre', 'Q1630671'),
  (8050, 'Gravelines-Dunkerque', 'Q795707'),
  (8055, 'Augsburger Panther', 'Q704577'),
  (8057, 'Eisbären Berlin', 'Q688162'),
  (8058, 'ERC Ingolstadt', 'Q695825'),
  (8059, 'Kölner Haie', 'Q697902'),
  (8060, 'Adler Mannheim', 'Q358191'),
  (8061, 'EHC Red Bull München', 'Q658379'),
  (8063, 'Nürnberg Ice Tigers', 'Q704524'),
  (8066, 'Iserlohn Roosters', 'Q498084'),
  (8069, 'West Bromwich Albion', 'Q18744'),
  (8070, 'Sheffield United', 'Q19607'),
  (8071, 'Bristol City', 'Q19456'),
  (8072, 'Cardiff City', 'Q18662'),
  (8073, 'Millwall', 'Q19487'),
  (8074, 'Charlton Athletic', 'Q19462'),
  (8075, 'Birmingham City', 'Q19444'),
  (8076, 'West Ham United', 'Q18747'),
  (8077, 'Swansea City', 'Q18659'),
  (8078, 'Preston North End', 'Q19612'),
  (8079, 'Watford', 'Q2714'),
  (8080, 'Bolton Wanderers', 'Q19451'),
  (8081, 'Middlesbrough', 'Q18661'),
  (8082, 'Portsmouth', 'Q19604'),
  (8083, 'Norwich City', 'Q18721'),
  (8084, 'Wolverhampton Wanderers', 'Q19500'),
  (8085, 'Burnley', 'Q19458'),
  (8086, 'Stoke City', 'Q18736'),
  (8087, 'Derby County', 'Q19470'),
  (8088, 'Lincoln City', 'Q18519'),
  (8089, 'Wrexham', 'Q18529'),
  (8090, 'Queens Park Rangers', 'Q18723'),
  (8091, 'Southampton', 'Q18732'),
  (8092, 'Blackburn Rovers', 'Q19446'),
  (8093, 'Reyer Venezia Mestre', 'Q36572'),
  (8096, 'Pallacanestro Trieste', 'Q50884'),
  (8098, 'Scafati Basket', 'Q42454'),
  (8100, 'Pallacanestro Varese', 'Q36551'),
  (8101, 'Napoli Basket', 'Q65127835'),
  (8102, 'Scaligera Basket Verona', 'Q48969'),
  (8103, 'BC Roma SPQR', 'Q140465826'),
  (8105, 'Pallacanestro Reggiana', 'Q36419'),
  (8106, 'Maxima Roma', 'Q140465833'),
  (8107, 'Universo Treviso Basket', 'Q17562457'),
  (8121, 'Hamburg Towers', 'Q17324838'),
  (8123, 'Bamberg Baskets', 'Q700366'),
  (8124, 'Phoenix Hagen', 'Q463349'),
  (8125, 'Niners Chemnitz', 'Q797164'),
  (8127, 's.Oliver Würzburg', 'Q480478'),
  (8128, 'Mitteldeutscher BC', 'Q521663'),
  (8129, 'Gladiators Trier', 'Q22340607'),
  (8130, 'Rostock Seawolves', 'Q18009233'),
  (8131, 'Science City Jena', 'Q265244'),
  (8134, 'Skyliners Frankfurt', 'Q836109'),
  (8135, 'ALBA Berlin', 'Q643795'),
  (8136, 'Rasta Vechta', 'Q2205512'),
  (8140, 'Merkezefendi Belediyesi Denizli Basket', 'Q65220495'),
  (8145, 'Karşıyaka Basket', 'Q1734764'),
  (8147, 'Bahçeşehir Koleji SK', 'Q55569136'),
  (8149, 'Galatasaray SK', 'Q1420393'),
  (8153, 'Türk Telekom BK', 'Q1781239'),
  (8155, 'Al-Faisaly', 'Q2829334'),
  (8158, 'Al-Riyadh', 'Q2655899'),
  (8160, 'Al-Fayha', 'Q20081435'),
  (8162, 'Al-Fateh', 'Q2701659'),
  (8163, 'Al-Ittihad', 'Q309480'),
  (8164, 'Al-Ahli', 'Q44441'),
  (8166, 'Al-Hilal', 'Q73965'),
  (8168, 'Al-Hazem', 'Q2499905'),
  (8169, 'Al-Nassr', 'Q482764'),
  (8170, 'Al-Shabab', 'Q2636005'),
  (8172, 'Al-Taawoun', 'Q2613971'),
  (8370, 'ZSC Lions', 'Q136398'),
  (9654, 'Utah Jazz', 'Q170649'),
  (9655, 'Houston Rockets', 'Q161345'),
  (21146, 'Seattle Kraken', 'Q59422166'),
  (32245, 'Sydney Thunder', 'Q7660178'),
  (32247, 'Brisbane Heat', 'Q10967436'),
  (32248, 'Sydney Sixers', 'Q7660147'),
  (32249, 'Hobart Hurricanes', 'Q5874717'),
  (32251, 'Melbourne Renegades', 'Q22079974'),
  (32252, 'Perth Scorchers', 'Q7170891'),
  (32253, 'Melbourne Stars', 'Q6811888')
) v(id, name, q) join app.teams t on t.id = v.id and t.name = v.name on conflict do nothing;

-- Chaînes officielles des ligues (Wikidata, propriété P2397). Celles des clubs arrivent toutes seules.
insert into app.video_channels (id, name, sport) values
  ('UC6UL29enLNe4mqwTfAyeNuw', 'Bundesliga', 'football'),
  ('UCCmo_NIuQR5eU4AvBa6sEQQ', 'EFL', 'football'),
  ('UCxyoiD-bwrmapdivXCFvmaw', 'Eredivisie', 'football'),
  ('UCpcTrCXblq78GZrTUTLWeBw', 'FIFA', 'football'),
  ('UCTv-XvfzLX3i4IGWAm4sbmA', 'LaLiga', 'football'),
  ('UC58LMAlfwtGRNR6Xpd4DlSA', 'Ligue 1', 'football'),
  ('UCG5qGWdu8nIRZqJ_GgDwQ-w', 'Premier League', 'football'),
  ('UCqXAWrjSgLb0EPa_icPt-pw', 'Saudi Pro League', 'football'),
  ('UCyGa1YEx9ST66rYrJTGIKOw', 'UEFA', 'football'),
  ('UCWJ2lWNubArHWmf3FIHbfcQ', 'NBA', 'basketball'),
  ('UCtInrnU3QbWqFGsdKT1GZtg', 'FIBA', 'basketball'),
  ('UCqFMzb-4AUf6WAIbl132QKA', 'NHL', 'hockey'),
  ('UCvXPupYUxWt5KeFgK1z0e3A', 'DEL', 'hockey'),
  ('UCDVYQ4Zhbm3S2dlz7P1GBDg', 'NFL', 'nfl'),
  ('UCWrD2VhZdO-_W8QDBxiXmeg', 'Top 14', 'rugby'),
  ('UCE28rwYoaV7jvU6GVzdu_GQ', 'World Rugby', 'rugby'),
  ('UCx3lzRTmoNWCzyRaIooMz4g', 'Handball-Bundesliga', 'handball'),
  ('UCr1lbOmn3etpKrzBRJA0FPA', 'EHF', 'handball'),
  ('UCNMg6XDhRZI2QzL4pWOvP_w', 'Volleyball World', 'volleyball'),
  ('UCt2JXOLNxqry7B_4rRZME3Q', 'ICC', 'cricket');

-- Le « media center » posé le même jour (20261221153518) reste vide : sa liste de chaînes est reprise ici.
insert into app.video_channels (id, name, sport) select channel, label, sport from app.media_channels on conflict (id) do nothing;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') and exists (select 1 from pg_extension where extname = 'pg_net') then
    perform cron.schedule('predvibe-media', '*/2 * * * *', $job$
      select net.http_post(
        url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/media',
        headers := jsonb_build_object('content-type', 'application/json', 'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'sync_secret')),
        body := '{}'::jsonb, timeout_milliseconds := 110000)
      where exists (select 1 from vault.decrypted_secrets where name = 'project_url') $job$);
  end if;
end $$;
