-- Les résultats en retard sont recherchés par affiche quand le match n'a pas d'identifiant TheSportsDB.
create or replace function app.live_plan() returns jsonb language sql stable set search_path = app, pg_temp as $$
  with w as (
    select f.*, c.sport, c.openliga, c.season sn
    from app.fixtures f join app.competitions c on c.id = f.competition_id
    where f.status in ('scheduled','live') and f.kickoff between now() - interval '5 hours' and now() + interval '2 minutes'
  ), pending as (
    select f.provider_id, c.sport, f.source, f.kickoff, h.name home, a.name away
    from app.fixtures f
    join app.competitions c on c.id = f.competition_id
    join app.teams h on h.id = f.home_id
    join app.teams a on a.id = f.away_id
    where c.enabled and f.status in ('scheduled','live')
      and f.kickoff < now() - interval '2 hours' and f.kickoff > now() - interval '10 days'
    order by f.kickoff desc
    limit 12
  )
  select jsonb_build_object(
    'openligadb', (select coalesce(jsonb_agg(distinct jsonb_build_object('league', openliga, 'season', left(sn, 4), 'group', round)), '[]') from w where openliga is not null and app.provider_usable('openligadb')),
    'live', exists (select 1 from w where sport = 'football'),
    'results', (select coalesce(jsonb_agg(distinct (kickoff at time zone 'utc')::date), '[]') from w where sport = 'football' and kickoff < now() - interval '105 minutes'),
    'sports', (select coalesce(jsonb_agg(jsonb_build_object('code', p.code, 'host', p.host, 'sport', p.sport,
        'days', (select coalesce(jsonb_agg(distinct (w.kickoff at time zone 'utc')::date), '[]') from w where w.sport = p.sport))), '[]')
      from app.providers p where p.host is not null and p.sport <> 'football' and app.provider_usable(p.code)
        and exists (select 1 from app.competitions c where c.sport = p.sport and c.enabled and current_date between c.starts_on - 2 and c.ends_on + 2)),
    'boards', (select coalesce(jsonb_agg(distinct sport), '[]') from w),
    'lookups', (select coalesce(jsonb_agg(jsonb_build_object('id', provider_id, 'sport', sport)), '[]') from pending where source = 'thesportsdb'),
    'searches', (select coalesce(jsonb_agg(jsonb_build_object('home', home, 'away', away, 'day', (kickoff at time zone 'utc')::date, 'sport', sport)), '[]')
      from pending where source <> 'thesportsdb'),
    'football', exists (select 1 from app.fixtures f join app.competitions c on c.id = f.competition_id
      where c.sport = 'football' and c.enabled and f.status in ('scheduled','live') and f.kickoff between now() - interval '8 hours' and now() + interval '2 minutes'),
    'recent', exists (select 1 from app.competitions c where c.enabled and c.name in ('NBA','NHL','NFL') and current_date between c.starts_on - 1 and c.ends_on + 2),
    'catchup', exists (select 1 from app.competitions c where c.enabled and c.name in ('NBA','NHL','NFL') and current_date between c.starts_on - 1 and c.ends_on + 2),
    'state', (select jsonb_object_agg(code, state) from app.providers)) $$;
