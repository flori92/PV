-- Championnats rangés par sport, football en tête ; à proximité égale, le carrousel suit le même ordre.
create or replace function public.list_competitions() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.uid();
  return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'country', c.country, 'sport', c.sport) order by s.position, c.priority, c.name), '[]')
          from competitions c join sports s on s.code = c.sport where c.enabled);
end $$;

create or replace function app.hero(p_me uuid) returns jsonb language sql stable set search_path = app, pg_temp as $$
  with me as (select * from app.profiles where id = p_me), live_overrides as (select * from app.hero_overrides where valid_until > now()),
  cand as (
    select f.*, c.sport, o.id pin,
      35 * (1 - least(c.priority + 8 * (sp.position - 1), 120) / 120.0)
      + 25 * case when f.status = 'live' then 1 else greatest(0, 1 - extract(epoch from f.kickoff - now()) / 259200) end
      + 20 * case when f.id = any (me.fav_fixtures) then 1 when c.id = any (me.fav_competitions) then 0.8 else 0 end
      + 10 * case when c.sport = 'football' then 1 else 0.6 end
      + 10 * case when r.synced_at > now() - interval '7 hours' then 1 else 0.3 end score
    from app.fixtures f join app.competitions c on c.id = f.competition_id and c.enabled join app.sports sp on sp.code = c.sport join me on true
    join app.rounds r on (r.competition_id, r.season, r.round) = (f.competition_id, f.season, f.round)
    left join lateral (select id from live_overrides where fixture_id = f.id and kind = 'pin' order by id desc limit 1) o on true
    where f.kickoff between now() - interval '4 hours' and now() + interval '3 days' and not f.hidden and not f.suspended and f.review is null
      and ((f.status = 'scheduled' and f.kickoff > now()) or f.status = 'live') and r.synced_at > now() - interval '13 hours'
      and not exists (select 1 from live_overrides h where h.fixture_id = f.id and h.kind = 'hide')
  ), ranked as (select cand.*, row_number() over (partition by competition_id order by pin nulls last, score desc, kickoff) k from cand),
  cards as (
    select x.score + case when x.pin is not null then 1000 else 0 end prio, jsonb_build_object('id', 'fixture:' || x.id,
        'kind', case when x.status = 'live' then 'live' else 'match' end, 'fixture', app.fixture_json(f0, p_me), 'asset', x.sport,
        'route', '/match/' || x.id, 'pinned', x.pin is not null) j
      from ranked x join app.fixtures f0 on f0.id = x.id where x.pin is not null or x.k <= 2
    union all
    select 900 - row_number() over (order by id desc), jsonb_build_object('id', 'custom:' || id, 'kind', 'custom', 'title_fr', title_fr, 'title_en', title_en,
        'subtitle_fr', subtitle_fr, 'subtitle_en', subtitle_en, 'asset', asset, 'route', route, 'pinned', true) from live_overrides where kind = 'custom'
    union all
    select 62, jsonb_build_object('id', 'rank', 'kind', 'rank', 'asset', 'brand', 'route', '/rank',
        'open', count(*), 'done', count(p.user_id)) from app.ranked_fixtures rf join app.fixtures f on f.id = rf.fixture_id
      left join app.picks p on p.fixture_id = f.id and p.user_id = p_me
      where f.status = 'scheduled' and f.kickoff between now() and now() + interval '7 days' having count(*) > 0
    union all
    select 40, jsonb_build_object('id', 'squad:' || q.id, 'kind', 'squad', 'asset', 'brand', 'route', '/squad/' || q.id, 'title_fr', q.name, 'title_en', q.name,
        'members', (select count(*) from app.members where squad_id = q.id and not banned))
      from (select s.* from app.squads s join app.members m on m.squad_id = s.id and m.user_id = p_me and not m.banned where s.closed_at is null order by s.created_at desc limit 1) q
    union all
    select 0, jsonb_build_object('id', 'brand', 'kind', 'brand', 'asset', 'brand', 'route', '/create-squad')
  )
  select jsonb_build_object('updated_at', now(), 'cards', jsonb_agg(j order by prio desc)) from (select * from cards order by prio desc limit 5) z $$;
