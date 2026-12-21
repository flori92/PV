-- Relais après la pause API-Sports : TheSportsDB pour le direct et les fiches,
-- SportsDataverse pour NBA/NHL, nflverse pour la NFL, OpenLigaDB pour la DEL.
-- Un résultat n'est jamais inventé ; deux scores contradictoires suspendent le règlement.

update app.providers
set sport = null,
    daily_quota = 2000,
    note = 'NCAA FBS, plus calendriers et résultats NBA/NHL. CC BY 4.0 ; conditions des sources amont à vérifier avant usage commercial.'
where code = 'sportsdataverse';

insert into app.providers (code, name, status, daily_quota, needs_key, licence, attribution, url, note, sport)
values (
  'nflverse', 'nflverse', 'TEST', 500, false,
  'CC BY 4.0',
  'nflverse (Lee Sharpe), CC BY 4.0',
  'https://github.com/nflverse/nflverse-data',
  'Calendrier et scores finaux NFL. Pas un flux seconde par seconde.',
  'nfl'
)
on conflict (code) do update set note = excluded.note, attribution = excluded.attribution, licence = excluded.licence;

update app.providers
set note = 'Calendriers, fiches de match et livescore v1 (flux complet même avec la clé gratuite). eventsday reste limité à 3 matchs.'
where code = 'thesportsdb';

update app.competitions set openliga = 'del' where source = 'thesportsdb' and source_id = '4925';

insert into app.league_links (provider, external_id, competition_id)
select 'thesportsdb', c.source_id, c.id
from app.competitions c
where c.source = 'thesportsdb' and c.enabled
on conflict do nothing;

insert into app.league_links (provider, external_id, competition_id)
select v.provider, v.external_id, c.id
from (values
  ('sportsdataverse', 'nba', '4387'),
  ('sportsdataverse', 'nhl', '4380'),
  ('nflverse', 'nfl', '4391'),
  ('openligadb', 'del', '4925')
) v(provider, external_id, source_id)
join app.competitions c on c.source_id = v.source_id
on conflict do nothing;

create or replace function app.observe(p_provider text, p_events jsonb) returns int language plpgsql set search_path = app, pg_temp as $$
declare e jsonb; f app.fixtures; c app.competitions; v_id uuid; v_sport text; v_home int; v_away int; v_ko timestamptz; st text; h int; a int; n int := 0; v_done boolean;
begin
  if not app.provider_usable(p_provider) then return 0; end if;
  for e in select * from jsonb_array_elements(p_events) loop
    v_sport := coalesce(nullif(e ->> 'sport', ''), (select sport from app.providers where code = p_provider), 'football');
    v_ko := (e ->> 'kickoff')::timestamptz;
    st := e ->> 'status'; h := (e ->> 'home_score')::int; a := (e ->> 'away_score')::int;
    if st = 'finished' and (h is null or a is null) then st := 'live'; end if;
    select fixture_id into v_id from app.fixture_links where provider = p_provider and external_id = e ->> 'id';
    if v_id is null then
      c := null;
      select x.* into c from app.league_links l join app.competitions x on x.id = l.competition_id and x.enabled
        where l.provider = p_provider and l.external_id = e ->> 'league';
      -- Hors football, seuls les championnats reliés comptent : un appel renvoie tous les matchs du monde.
      continue when c.id is null and v_sport <> 'football';
      v_id := app.match_fixture(v_ko, e ->> 'home', e ->> 'away', v_sport, c.id);
      if v_id is null then
        -- Match absent de la source principale : on l'ajoute si les deux équipes sont reconnues sans ambiguïté.
        continue when c.id is null or app.is_side_team(e ->> 'home') or app.is_side_team(e ->> 'away');
        v_home := app.find_team(c.id, e ->> 'home'); v_away := app.find_team(c.id, e ->> 'away');
        continue when v_home is null or v_away is null or v_home = v_away
          or exists (select 1 from app.fixtures where competition_id = c.id and home_id = v_home and away_id = v_away and kickoff between v_ko - interval '1 day' and v_ko + interval '1 day');
        v_done := st in ('finished','cancelled','postponed');
        insert into app.fixtures (competition_id, season, round, source, provider_id, home_id, away_id, venue, kickoff, status, home_score, away_score, result_version, settled_version)
          select c.id, c.season, case when c.by_day then (v_ko at time zone 'utc')::date - c.starts_on + 1
              else coalesce((select x.round from app.fixtures x where x.competition_id = c.id and x.season = c.season order by abs(extract(epoch from x.kickoff - v_ko)) limit 1), 1) end,
            p_provider, e ->> 'id', v_home, v_away, e ->> 'venue', v_ko, st, case when st in ('live','finished') then h end, case when st in ('live','finished') then a end, v_done::int, v_done::int
          where not c.by_day or (v_ko at time zone 'utc')::date between c.starts_on and c.ends_on
          returning id into v_id;
        continue when v_id is null;
        if st = 'scheduled' then perform app.compute_odds(v_id); end if;
      end if;
      insert into app.fixture_links values (p_provider, e ->> 'id', v_id) on conflict do nothing;
      continue when not found;
    end if;
    update app.teams t set logo = app.safe_logo(case when t.id = fx.home_id then e ->> 'home_logo' else e ->> 'away_logo' end)
      from app.fixtures fx where fx.id = v_id and t.id in (fx.home_id, fx.away_id) and t.logo is null and e ? 'home_logo';
    insert into app.scores values (v_id, p_provider, st, h, a, e ->> 'minute', now())
      on conflict (fixture_id, provider) do update set status = excluded.status, home = excluded.home, away = excluded.away, minute = excluded.minute, observed_at = now();
    n := n + 1;

    select * into f from app.fixtures where id = v_id for update;
    if f.status = 'finished' then
      if st = 'finished' and (f.home_score, f.away_score) is distinct from (h, a) then perform app.hold(v_id, h, a, 'Sources contradictoires'); end if;
    elsif f.status in ('scheduled','live') and f.kickoff < now() + interval '10 minutes' then
      if st = 'finished' then
        if app.contradicted(v_id, p_provider, h, a) then perform app.hold(v_id, h, a, 'Sources contradictoires');
        else update app.fixtures set status = 'finished', home_score = h, away_score = a, result_version = result_version + 1, updated_at = now() where id = v_id;
        end if;
      elsif st = 'live' and f.kickoff <= now() then
        update app.fixtures set status = 'live', home_score = h, away_score = a, updated_at = now() where id = v_id;
      end if;
    end if;
  end loop;
  return n;
end $$;

create or replace function app.live_plan() returns jsonb language sql stable set search_path = app, pg_temp as $$
  with w as (
    select f.*, c.sport, c.openliga, c.season sn
    from app.fixtures f join app.competitions c on c.id = f.competition_id
    where f.status in ('scheduled','live') and f.kickoff between now() - interval '5 hours' and now() + interval '2 minutes'
  ), pending as (
    select f.provider_id, c.sport
    from app.fixtures f join app.competitions c on c.id = f.competition_id
    where c.enabled and f.source = 'thesportsdb' and f.status in ('scheduled','live')
      and f.kickoff < now() - interval '2 hours' and f.kickoff > now() - interval '21 days'
    order by f.kickoff
    limit 8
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
    'lookups', (select coalesce(jsonb_agg(jsonb_build_object('id', provider_id, 'sport', sport)), '[]') from pending),
    'football', exists (select 1 from app.fixtures f join app.competitions c on c.id = f.competition_id
      where c.sport = 'football' and c.enabled and f.status in ('scheduled','live') and f.kickoff between now() - interval '8 hours' and now() + interval '2 minutes'),
    'recent', exists (select 1 from app.competitions c where c.enabled and c.name in ('NBA','NHL','NFL') and current_date between c.starts_on - 1 and c.ends_on + 2),
    'catchup', exists (select 1 from app.competitions c where c.enabled and c.name in ('NBA','NHL','NFL') and current_date between c.starts_on - 1 and c.ends_on + 2),
    'state', (select jsonb_object_agg(code, state) from app.providers)) $$;
