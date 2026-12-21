-- Certaines chaînes interdisent la lecture hors de YouTube (erreur 150 du lecteur, invisible côté serveur).
-- Relevé fait dans un vrai lecteur le 21/12/2026. Pour elles, l'app ouvre YouTube directement.
alter table app.video_channels add column embed boolean not null default true;
update app.video_channels set embed = false where name in ('FIFA', 'FORMULA 1', 'IHF', 'LaLiga', 'Ligue 1', 'MLB', 'NBA', 'NFL', 'PGA Tour', 'Tennis TV', 'Tour de France', 'UEFA', 'World Athletics', 'Al-Shabab');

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
          order by not (strpos(lower(w.title), h) > 0 and strpos(lower(w.title), a) > 0), w.short, w.published_at desc) rank
      from videos w join video_channels c on c.id = w.channel and c.active
      where w.published_at > now() - interval '30 days' and (c.team_id in (f.home_id, f.away_id)
        or (c.team_id is null and strpos(lower(w.title), h) > 0 and strpos(lower(w.title), a) > 0))
      order by rank limit 6) w));
end $$;

create or replace function predvibe_rpc.list_videos(p_sport text default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'channel', name, 'sport', sport, 'embed', embed, 'at', published_at) order by mine desc, embed desc, published_at desc), '[]') from (
    select x.*, c.name, c.sport, c.embed, exists (select 1 from team_follows t where t.user_id = v and t.team_id = c.team_id) mine
    from video_channels c cross join lateral (
      select id, title, published_at from videos where channel = c.id and not short and published_at > now() - interval '7 days'
      order by published_at desc limit 1) x
    where c.active and (p_sport is null or c.sport = p_sport)
    order by mine desc, c.team_id is not null, c.embed desc, x.published_at desc limit 12) r);
end $$;
