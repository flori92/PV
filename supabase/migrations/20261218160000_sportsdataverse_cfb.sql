-- Football universitaire FBS : calendrier, résultats et historique SportsDataverse.
insert into app.providers (code, name, status, daily_quota, needs_key, licence, attribution, url, note, sport)
values (
  'sportsdataverse',
  'SportsDataverse Data',
  'TEST',
  1000,
  false,
  'CC BY 4.0 (releases SportsDataverse)',
  'SportsDataverse Data (CC BY 4.0)',
  'https://github.com/sportsdataverse/sportsdataverse-data',
  'Calendrier NCAA FBS et résultats. Le dépôt publie ces données sous CC BY 4.0; vérifier les conditions des sources amont avant une publication commerciale.',
  'nfl'
)
on conflict (code) do nothing;

insert into app.competitions (sport, source, source_id, name, country, season, rounds, priority, starts_on, ends_on, by_day, enabled)
values ('nfl', 'sportsdataverse', 'cfb_schedules', 'NCAA Football (FBS)', 'États-Unis', '2026', 130, 20, '2026-08-27', '2027-01-03', true, true)
on conflict (source, source_id) do nothing;

insert into app.rounds (competition_id, season, round)
select id, season, generate_series(1, rounds)
from app.competitions
where source = 'sportsdataverse' and source_id = 'cfb_schedules' and season = '2026'
on conflict do nothing;

create or replace function app.compute_odds(p_fixture uuid) returns void language plpgsql set search_path = app, pg_temp as $$
declare
  f app.fixtures; s app.sports; lg record; h record; a record; mu numeric; lh numeric; la numeric; v jsonb; cur jsonb; new_id bigint;
  mid numeric; step numeric; spread numeric; k constant numeric := 4;
begin
  select * into f from app.fixtures where id = p_fixture;
  select sp.* into s from app.sports sp join app.competitions c on c.sport = sp.code where c.id = f.competition_id;

  -- Référence de ligue : saisons en cours et précédentes, décroissance exponentielle sur un an.
  select sum(weight * home_score) / nullif(sum(weight), 0) gh,
         sum(weight * away_score) / nullif(sum(weight), 0) ga
    into lg
    from (
      select g.home_score, g.away_score,
        exp(-extract(epoch from (f.kickoff - g.kickoff)) / 31536000.0) weight
      from app.fixtures g
      where g.competition_id = f.competition_id and g.status = 'finished'
        and g.kickoff < f.kickoff and g.kickoff >= f.kickoff - interval '540 days'
    ) recent;

  select count(*) games, sum(weight) n, sum(gf * weight) gf, sum(ga * weight) ga into h
    from (
      select case when g.home_id = f.home_id then g.home_score else g.away_score end gf,
             case when g.home_id = f.home_id then g.away_score else g.home_score end ga,
             exp(-extract(epoch from (f.kickoff - g.kickoff)) / 31536000.0) weight,
             row_number() over (order by g.kickoff desc, g.id desc) rn
      from app.fixtures g
      where g.competition_id = f.competition_id and g.status = 'finished'
        and g.kickoff < f.kickoff and g.kickoff >= f.kickoff - interval '540 days'
        and f.home_id in (g.home_id, g.away_id)
    ) recent where rn <= 20;
  select count(*) games, sum(weight) n, sum(gf * weight) gf, sum(ga * weight) ga into a
    from (
      select case when g.home_id = f.away_id then g.home_score else g.away_score end gf,
             case when g.home_id = f.away_id then g.away_score else g.home_score end ga,
             exp(-extract(epoch from (f.kickoff - g.kickoff)) / 31536000.0) weight,
             row_number() over (order by g.kickoff desc, g.id desc) rn
      from app.fixtures g
      where g.competition_id = f.competition_id and g.status = 'finished'
        and g.kickoff < f.kickoff and g.kickoff >= f.kickoff - interval '540 days'
        and f.away_id in (g.home_id, g.away_id)
    ) recent where rn <= 20;

  if h.games < 5 or a.games < 5 or lg.gh is null or lg.ga is null or lg.gh = 0 or lg.ga = 0 then
    update app.fixtures set odds_id = null where id = p_fixture;
    return;
  end if;

  mu := (lg.gh + lg.ga) / 2;
  lh := lg.gh * ((h.gf + k*mu) / ((h.n + k)*mu)) * ((a.ga + k*mu) / ((a.n + k)*mu));
  la := lg.ga * ((a.gf + k*mu) / ((a.n + k)*mu)) * ((h.ga + k*mu) / ((h.n + k)*mu));

  if s.model = 'poisson' then
    lh := least(5, greatest(0.2, lh)); la := least(5, greatest(0.2, la));
    with m as (
      select i, j, exp(-lh) * lh^i / factorial(i) * exp(-la) * la^j / factorial(j) p
      from generate_series(0, 10) i, generate_series(0, 10) j
    ), probs as (
      select x.key, sum(m.p) / (select sum(p) from m) p
      from m cross join lateral (values
        (case when i > j then '1N2:1' when i = j then '1N2:N' else '1N2:2' end),
        (case when i >= j then 'DC:1N' end), (case when i <= j then 'DC:N2' end), (case when i <> j then 'DC:12' end),
        (case when i + j > 1 then 'OU1.5:O' else 'OU1.5:U' end),
        (case when i + j > 2 then 'OU2.5:O' else 'OU2.5:U' end),
        (case when i + j > 3 then 'OU3.5:O' else 'OU3.5:U' end),
        (case when i > 0 and j > 0 then 'BTTS:Y' else 'BTTS:N' end),
        (case when i <= 4 and j <= 4 then 'CS:' || i || '-' || j end)
      ) x(key) where x.key is not null group by x.key
    ) select jsonb_object_agg(key, app.multiplier(p)) into v from probs where app.multiplier(p) is not null;
  else
    mid := floor(lh + la) + 0.5;
    step := greatest(1, round(s.sd_total / 3));
    spread := floor(abs(lh - la)) + 0.5;
    if lh < la then spread := -spread; end if;
    with probs as (
      select * from (values
        (case when s.has_draw then '1N2:1' else 'ML:1' end, 1 - app.cdf(case when s.has_draw then 0.5 else 0 end, lh - la, s.sd_margin)),
        (case when s.has_draw then '1N2:2' else 'ML:2' end, app.cdf(case when s.has_draw then -0.5 else 0 end, lh - la, s.sd_margin)),
        (case when s.has_draw then '1N2:N' end, app.cdf(0.5, lh - la, s.sd_margin) - app.cdf(-0.5, lh - la, s.sd_margin)),
        ('HC' || -spread || ':1', 1 - app.cdf(spread, lh - la, s.sd_margin)),
        ('HC' || -spread || ':2', app.cdf(spread, lh - la, s.sd_margin))
      ) z(key, p) where key is not null
      union all
      select 'OU' || l || ':' || o, case o when 'O' then 1 - app.cdf(l, lh + la, s.sd_total) else app.cdf(l, lh + la, s.sd_total) end
      from unnest(array[mid - step, mid, mid + step]) l, unnest(array['O','U']) o where l > 0 and (s.lines = 3 or l = mid)
    ) select jsonb_object_agg(key, app.multiplier(p)) into v from probs where app.multiplier(p) is not null;
  end if;

  select factors into cur from app.odds where id = f.odds_id;
  if cur is distinct from v then
    insert into app.odds (fixture_id, model, lambda_home, lambda_away, factors)
      values (p_fixture, s.model || '-v1', lh, la, v) returning id into new_id;
    update app.fixtures set odds_id = new_id where id = p_fixture;
  end if;
end $$;

create or replace function app.ingest(p jsonb) returns int language plpgsql set search_path = app, pg_temp as $$
declare
  e jsonb; v_home int; v_away int; f app.fixtures; v_status text; hs int; aws int; v_ko timestamptz;
  n int := 0; v_comp int := (p ->> 'competition')::int; v_final boolean; src text; cp app.competitions;
  v_round int; v_season text;
begin
  select * into cp from app.competitions where id = v_comp; src := cp.source;
  if not app.provider_usable(src) then return 0; end if;
  for e in select * from jsonb_array_elements(p -> 'events') loop
    insert into app.teams (source, source_id, name, logo) values (src, e #>> '{home,id}', e #>> '{home,name}', app.safe_logo(e #>> '{home,logo}'))
      on conflict (source, source_id) do update set name = excluded.name, logo = coalesce(excluded.logo, app.teams.logo) returning id into v_home;
    insert into app.teams (source, source_id, name, logo) values (src, e #>> '{away,id}', e #>> '{away,name}', app.safe_logo(e #>> '{away,logo}'))
      on conflict (source, source_id) do update set name = excluded.name, logo = coalesce(excluded.logo, app.teams.logo) returning id into v_away;
    v_status := e ->> 'status'; v_ko := (e ->> 'kickoff')::timestamptz;
    v_season := coalesce(nullif(e ->> 'season', ''), p ->> 'season');
    -- L'historique peut préciser sa saison et sa journée, sans perturber les lectures courantes par date.
    v_round := case when e ? 'round' then (e ->> 'round')::int
      when cp.by_day then (v_ko at time zone 'utc')::date - cp.starts_on + 1
      else (p ->> 'round')::int end;
    continue when cp.by_day and not (e ? 'round') and v_round not between 1 and cp.rounds;
    hs := (e ->> 'home_score')::int; aws := (e ->> 'away_score')::int;
    if v_status = 'finished' and (hs is null or aws is null) then v_status := 'live'; end if;
    if v_status not in ('finished', 'live') then hs := null; aws := null; end if;

    select * into f from app.fixtures where source = src and provider_id = e ->> 'id' for update;
    if not found then
      update app.fixtures set source = src, provider_id = e ->> 'id' where id = (select x.id from app.fixtures x where x.competition_id = v_comp and x.source <> src
        and x.home_id = v_home and x.away_id = v_away and abs(extract(epoch from x.kickoff - v_ko)) < 43200 limit 1) returning * into f;
    end if;
    if f.id is null then
      v_final := v_status in ('finished','cancelled','postponed');
      insert into app.fixtures (competition_id, season, round, source, provider_id, home_id, away_id, venue, kickoff, status,
        home_score, away_score, result_version, settled_version)
      values (v_comp, v_season, v_round, src, e ->> 'id', v_home, v_away, e ->> 'venue', v_ko, v_status,
        hs, aws, v_final::int, v_final::int);
      n := n + 1; continue;
    end if;

    if v_status in ('live','finished') and f.kickoff > now() - interval '3 days' then
      insert into app.scores values (f.id, src, v_status, hs, aws, e ->> 'minute', now())
        on conflict (fixture_id, provider) do update set status = excluded.status, home = excluded.home, away = excluded.away, minute = excluded.minute, observed_at = now();
    end if;
    if f.status in ('finished','cancelled') then
      if v_status = 'finished' and (f.status = 'cancelled' or (f.home_score, f.away_score) is distinct from (hs, aws)) then
        perform app.hold(f.id, hs, aws, 'Score modifié par la source');
      end if;
      continue;
    end if;
    if v_status = 'finished' and app.contradicted(f.id, src, hs, aws) then
      perform app.hold(f.id, hs, aws, 'Sources contradictoires');
      continue;
    end if;
    continue when f.status = 'live' and v_status = 'scheduled' and v_ko < now();
    if v_status = 'scheduled' and f.status <> 'postponed' and abs(extract(epoch from v_ko - f.kickoff)) > 86400 then
      v_status := 'postponed';
    end if;
    update app.fixtures set season = v_season, kickoff = v_ko, round = v_round, venue = coalesce(e ->> 'venue', venue), status = v_status,
      home_score = case when v_status = 'live' then coalesce(hs, home_score) else hs end,
      away_score = case when v_status = 'live' then coalesce(aws, away_score) else aws end, updated_at = now(),
      result_version = result_version + (v_status in ('finished','cancelled')
        or (v_status = 'postponed' and f.status <> 'postponed'))::int
    where id = f.id;
    if v_status = 'postponed' then perform app.settle_fixture(f.id); end if;
    n := n + 1;
  end loop;

  insert into app.rounds (competition_id, season, round, synced_at, tried_at)
    values (v_comp, p ->> 'season', (p ->> 'round')::int, now(), now())
    on conflict (competition_id, season, round) do update set synced_at = now(), tried_at = now(), error = null;
  update app.providers set last_ok = now(), last_error = null where code = src;
  perform app.compute_odds(id) from app.fixtures
    where competition_id = v_comp and status = 'scheduled' and kickoff between now() and now() + interval '10 days';
  return n;
end $$;

create function public.worker_ingest_history(p_competition int, p_season text, p_events jsonb) returns int
language plpgsql security definer set search_path = app, pg_temp as $$
declare marker text := 'cfb_history_' || p_season; imported int;
begin
  if coalesce(p_season, '') !~ '^\d{4}$' or p_events is null or jsonb_typeof(p_events) is distinct from 'array' or jsonb_array_length(p_events) = 0
      or not exists (select 1 from app.competitions where id = p_competition and source = 'sportsdataverse' and source_id = 'cfb_schedules') then
    perform app.fail('INVALID_HISTORY_IMPORT');
  end if;
  if not app.provider_usable('sportsdataverse') then return 0; end if;
  perform pg_advisory_xact_lock(hashtext('sportsdataverse:' || p_competition || ':' || marker));
  if exists (select 1 from app.providers where code = 'sportsdataverse' and state ? marker) then return 0; end if;
  imported := app.ingest(jsonb_build_object('competition', p_competition, 'season', p_season, 'round', 1, 'events', p_events));
  update app.providers set state = state || jsonb_build_object(marker, now()) where code = 'sportsdataverse';
  return imported;
end $$;

revoke all on function public.worker_ingest_history(int, text, jsonb) from public, anon, authenticated;
grant execute on function public.worker_ingest_history(int, text, jsonb) to service_role;
