-- Fusion des sources : TheSportsDB et football-data.org portent le calendrier et l'historique, API-Sports (même clé
-- qu'API-Football, 100 appels gratuits par jour et par sport) ajoute les matchs manquants, le direct et un second avis.

alter table app.providers add column sport text;   -- nul : football ou plusieurs sports
alter table app.providers add column host text;
update app.providers set host = 'v3.football.api-sports.io', sport = 'football' where code = 'api-football';

alter table app.sports add column lines int not null default 3 check (lines in (1, 3)); -- nombre de lignes de total proposées
insert into app.sports (code, name_fr, name_en, position, model, has_draw, sd_margin, sd_total, lines) values
  ('volleyball', 'Volley-ball', 'Volleyball', 5, 'normal', false, 2.1, 0.75, 1);
update app.sports set position = position + 1 where position >= 5 and code <> 'volleyball';

insert into app.providers (code, name, status, daily_quota, needs_key, licence, attribution, url, note, sport, host)
select 'api-' || s, 'API-Sports ' || n, 'TEST', 100, true, 'Plan gratuit : 100 appels par jour et par sport, dates d''hier à demain', 'API-Sports', 'https://api-sports.io',
  'Complète TheSportsDB : matchs manquants, direct, confirmation des résultats.', s, 'v1.' || h || '.api-sports.io'
from (values ('basketball','Basketball','basketball'), ('handball','Handball','handball'), ('hockey','Hockey','hockey'), ('rugby','Rugby','rugby'),
  ('nfl','Football américain','american-football'), ('volleyball','Volley-ball','volleyball'), ('baseball','Baseball','baseball')) v(s, n, h);

-- Championnat d'une source complémentaire = championnat PredVibe.
create table app.league_links (
  provider text not null references app.providers,
  external_id text not null,
  competition_id int not null references app.competitions on delete cascade,
  primary key (provider, external_id)
);
create index on app.league_links (competition_id);
alter table app.league_links enable row level security;

insert into app.competitions (sport, source, source_id, name, country, season, rounds, priority, starts_on, ends_on, by_day, enabled) values
  ('football',   'football-data', 'ELC',  'Championship',       'Angleterre', '2026-2027', 46, 75, '2026-08-14', '2027-05-01', false, true),
  ('basketball', 'thesportsdb',   '4408', 'Liga ACB',           'Espagne',    '2026-2027', 34, 30, '2026-09-26', '2027-05-30', false, true),
  ('basketball', 'thesportsdb',   '4423', 'Betclic Élite',      'France',     '2026-2027', 30, 40, '2026-09-25', '2027-05-16', false, true),
  ('basketball', 'thesportsdb',   '4433', 'Lega Basket',        'Italie',     '2026-2027', 30, 50, '2026-10-03', '2027-05-09', false, true),
  ('basketball', 'thesportsdb',   '4441', 'BBL',                'Allemagne',  '2026-2027', 34, 60, '2026-09-25', '2027-05-09', false, true),
  ('basketball', 'thesportsdb',   '4475', 'Basketbol Süper Ligi','Turquie',   '2026-2027', 30, 70, '2026-09-26', '2027-05-09', false, true),
  ('rugby',      'thesportsdb',   '4414', 'Premiership Rugby',  'Angleterre', '2026-2027', 18, 20, '2026-09-25', '2027-06-05', false, true),
  ('handball',   'thesportsdb',   '4534', 'Liga ASOBAL',        'Espagne',    '2026-2027', 30, 30, '2026-09-05', '2027-06-05', false, true),
  ('hockey',     'thesportsdb',   '4419', 'SHL',                'Suède',      '2026-2027', 52, 20, '2026-09-19', '2027-03-13', false, true),
  ('hockey',     'thesportsdb',   '4934', 'National League',    'Suisse',     '2026-2027', 52, 30, '2026-09-08', '2027-03-06', false, true),
  ('hockey',     'thesportsdb',   '4925', 'DEL',                'Allemagne',  '2026-2027', 52, 40, '2026-09-10', '2027-03-14', false, true),
  ('hockey',     'thesportsdb',   '4927', 'Ligue Magnus',       'France',     '2026-2027', 44, 50, '2026-09-11', '2027-02-28', false, true),
  ('volleyball', 'thesportsdb',   '4544', 'SuperLega',          'Italie',     '2026-2027', 22, 10, '2026-10-17', '2027-03-14', false, true),
  ('volleyball', 'thesportsdb',   '5619', 'PlusLiga',           'Pologne',    '2026-2027', 26, 20, '2026-10-01', '2027-03-28', false, true),
  ('volleyball', 'thesportsdb',   '4582', 'Ligue A',            'France',     '2026-2027', 26, 30, '2026-10-02', '2027-04-03', false, true)
on conflict do nothing;
update app.competitions set enabled = true where source = 'thesportsdb' and source_id = '4668'; -- Saudi Pro League
insert into app.rounds (competition_id, season, round) select c.id, c.season, generate_series(1, c.rounds) from app.competitions c on conflict do nothing;

insert into app.league_links
select v.p, v.e, c.id from (values
  ('api-basketball','12','4387'), ('api-basketball','120','4546'), ('api-basketball','117','4408'), ('api-basketball','2','4423'), ('api-basketball','52','4433'),
  ('api-basketball','40','4441'), ('api-basketball','104','4475'), ('api-rugby','16','4430'), ('api-rugby','13','4414'),
  ('api-handball','39','4533'), ('api-handball','34','4536'), ('api-handball','103','4534'), ('api-hockey','57','4380'), ('api-hockey','47','4419'),
  ('api-hockey','51','4934'), ('api-hockey','19','4925'), ('api-hockey','18','4927'), ('api-nfl','1','4391'),
  ('api-volleyball','97','4544'), ('api-volleyball','113','5619'), ('api-volleyball','63','4582')) v(p, e, s)
join app.competitions c on c.source = 'thesportsdb' and c.source_id = v.s;

alter table app.hero_overrides drop constraint hero_overrides_asset_check;
alter table app.hero_overrides add constraint hero_overrides_asset_check
  check (asset in ('brand','football','basketball','rugby','handball','volleyball','hockey','nfl','baseball'));

-- ---------------------------------------------------------------- rapprochement
create or replace function app.name_words(p text) returns text[] language sql immutable set search_path = app, pg_temp as $$
  select coalesce(array_agg(distinct w), '{}') from regexp_split_to_table(
    translate(lower(p), 'àáâãäåçèéêëìíîïñòóôõöøùúûüýşğıćčšžłßąęńśź', 'aaaaaaceeeeiiiinoooooouuuuysgiccszlsaensz'), '[^a-z0-9]+') w
  where length(w) >= 4 and w not in ('club','football','sport','sporting','verein','united','city','real','basket','basketball','volley','volleyball','handball','rugby','hockey','team') $$;

drop function app.match_fixture(timestamptz, text, text);
create function app.match_fixture(p_kickoff timestamptz, p_home text, p_away text, p_sport text default 'football', p_comp int default null)
returns uuid language plpgsql stable set search_path = app, pg_temp as $$
declare ids uuid[]; tol interval := case when p_comp is null then interval '30 minutes' else interval '3 hours' end;
begin
  select array_agg(f.id) into ids from app.fixtures f join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
    join app.competitions c on c.id = f.competition_id
    where c.sport = p_sport and (p_comp is null or c.id = p_comp) and f.kickoff between p_kickoff - tol and p_kickoff + tol
      and app.name_words(h.name) && app.name_words(p_home) and app.name_words(a.name) && app.name_words(p_away)
      and app.is_side_team(h.name) = app.is_side_team(p_home) and app.is_side_team(a.name) = app.is_side_team(p_away);
  return case when array_length(ids, 1) = 1 then ids[1] end;
end $$;

-- Équipe déjà connue de ce championnat dont le nom partage le plus de mots. Ex æquo ou aucun mot : inconnue.
create function app.find_team(p_comp int, p_name text) returns int language sql stable set search_path = app, pg_temp as $$
  with t as (select distinct tm.id, tm.name from app.fixtures f join app.competitions c on c.id = f.competition_id and c.season = f.season
      join app.teams tm on tm.id in (f.home_id, f.away_id) where f.competition_id = p_comp),
  s as (select id, case when lower(name) = lower(p_name) then 99 else (select count(*) from unnest(app.name_words(name)) w where w = any (app.name_words(p_name))) end n from t),
  b as (select id, n, count(*) over (partition by n) same, rank() over (order by n desc) r from s where n > 0)
  select id from b where r = 1 and same = 1 $$;

create or replace function app.observe(p_provider text, p_events jsonb) returns int language plpgsql set search_path = app, pg_temp as $$
declare e jsonb; f app.fixtures; c app.competitions; v_id uuid; v_sport text; v_home int; v_away int; v_ko timestamptz; st text; h int; a int; n int := 0; v_done boolean;
begin
  if not app.provider_usable(p_provider) then return 0; end if;
  select coalesce(sport, 'football') into v_sport from app.providers where code = p_provider;
  for e in select * from jsonb_array_elements(p_events) loop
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
  with w as (select f.*, c.sport, c.openliga, c.season sn from app.fixtures f join app.competitions c on c.id = f.competition_id
    where f.status in ('scheduled','live') and f.kickoff between now() - interval '5 hours' and now() + interval '2 minutes')
  select jsonb_build_object(
    'openligadb', (select coalesce(jsonb_agg(distinct jsonb_build_object('league', openliga, 'season', left(sn, 4), 'group', round)), '[]') from w where openliga is not null and app.provider_usable('openligadb')),
    'live', exists (select 1 from w where sport = 'football'),
    'results', (select coalesce(jsonb_agg(distinct (kickoff at time zone 'utc')::date), '[]') from w where sport = 'football' and kickoff < now() - interval '105 minutes'),
    -- par sport : jours (UTC) des matchs en cours ou en attente de résultat
    'sports', (select coalesce(jsonb_agg(jsonb_build_object('code', p.code, 'host', p.host, 'sport', p.sport,
        'days', (select coalesce(jsonb_agg(distinct (w.kickoff at time zone 'utc')::date), '[]') from w where w.sport = p.sport))), '[]')
      from app.providers p where p.host is not null and p.sport <> 'football' and app.provider_usable(p.code)
        and exists (select 1 from app.competitions c where c.sport = p.sport and c.enabled and current_date between c.starts_on - 2 and c.ends_on + 2)),
    'state', (select jsonb_object_agg(code, state) from app.providers)) $$;

-- ---------------------------------------------------------------- moteur : lignes par sport, adoption des matchs complémentaires
create or replace function app.compute_odds(p_fixture uuid) returns void language plpgsql set search_path = app, pg_temp as $$
declare
  f app.fixtures; s app.sports; lg record; h record; a record; mu numeric; lh numeric; la numeric; v jsonb; cur jsonb; new_id bigint;
  mid numeric; step numeric; spread numeric; k constant numeric := 4;
begin
  select * into f from app.fixtures where id = p_fixture;
  select sp.* into s from app.sports sp join app.competitions c on c.sport = sp.code where c.id = f.competition_id;
  select avg(home_score) gh, avg(away_score) ga into lg from app.fixtures
    where competition_id = f.competition_id and season = f.season and status = 'finished';
  select count(*) n, sum(case when home_id = f.home_id then home_score else away_score end) gf,
         sum(case when home_id = f.home_id then away_score else home_score end) ga into h
    from app.fixtures where competition_id = f.competition_id and season = f.season and status = 'finished'
      and f.home_id in (home_id, away_id);
  select count(*) n, sum(case when home_id = f.away_id then home_score else away_score end) gf,
         sum(case when home_id = f.away_id then away_score else home_score end) ga into a
    from app.fixtures where competition_id = f.competition_id and season = f.season and status = 'finished'
      and f.away_id in (home_id, away_id);
  -- Données insuffisantes : pas de marché plutôt qu'un chiffre inventé.
  if h.n < 5 or a.n < 5 or lg.gh = 0 or lg.ga = 0 then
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
    -- Lignes en demi-points : jamais d'égalité avec la ligne.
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
declare e jsonb; v_home int; v_away int; f app.fixtures; v_status text; hs int; aws int; v_ko timestamptz; n int := 0;
        v_comp int := (p ->> 'competition')::int; v_final boolean; src text;
begin
  select source into src from app.competitions where id = v_comp;
  if not app.provider_usable(src) then return 0; end if;
  for e in select * from jsonb_array_elements(p -> 'events') loop
    insert into app.teams (source, source_id, name) values (src, e #>> '{home,id}', e #>> '{home,name}')
      on conflict (source, source_id) do update set name = excluded.name returning id into v_home;
    insert into app.teams (source, source_id, name) values (src, e #>> '{away,id}', e #>> '{away,name}')
      on conflict (source, source_id) do update set name = excluded.name returning id into v_away;
    v_status := e ->> 'status'; v_ko := (e ->> 'kickoff')::timestamptz;
    hs := (e ->> 'home_score')::int; aws := (e ->> 'away_score')::int;
    if v_status = 'finished' and (hs is null or aws is null) then v_status := 'live'; end if;
    if v_status not in ('finished', 'live') then hs := null; aws := null; end if;

    select * into f from app.fixtures where source = src and provider_id = e ->> 'id' for update;
    if not found then
      -- Déjà créé par une source complémentaire : on l'adopte au lieu de le doubler.
      update app.fixtures set source = src, provider_id = e ->> 'id' where id = (select x.id from app.fixtures x where x.competition_id = v_comp and x.source <> src
        and x.home_id = v_home and x.away_id = v_away and abs(extract(epoch from x.kickoff - v_ko)) < 43200 limit 1) returning * into f;
    end if;
    if f.id is null then
      v_final := v_status in ('finished','cancelled','postponed');
      insert into app.fixtures (competition_id, season, round, source, provider_id, home_id, away_id, venue, kickoff, status,
        home_score, away_score, result_version, settled_version)
      values (v_comp, p ->> 'season', (p ->> 'round')::int, src, e ->> 'id', v_home, v_away, e ->> 'venue', v_ko, v_status,
        hs, aws, v_final::int, v_final::int);
      n := n + 1; continue;
    end if;

    if v_status in ('live','finished') and f.kickoff > now() - interval '3 days' then
      insert into app.scores values (f.id, src, v_status, hs, aws, e ->> 'minute', now())
        on conflict (fixture_id, provider) do update set status = excluded.status, home = excluded.home, away = excluded.away, minute = excluded.minute, observed_at = now();
    end if;

    if f.status in ('finished','cancelled') then
      -- Résultat déjà publié : tout changement passe par une validation humaine.
      if v_status = 'finished' and (f.status = 'cancelled' or (f.home_score, f.away_score) is distinct from (hs, aws)) then
        perform app.hold(f.id, hs, aws, 'Score modifié par la source');
      end if;
      continue;
    end if;
    if v_status = 'finished' and app.contradicted(f.id, src, hs, aws) then
      perform app.hold(f.id, hs, aws, 'Sources contradictoires'); -- règlement suspendu jusqu'à décision
      continue;
    end if;
    -- Une source lente ne fait pas revenir en arrière un match déjà suivi en direct.
    continue when f.status = 'live' and v_status = 'scheduled' and v_ko < now();

    -- Déplacé de plus de 24 h : même traitement qu'un report. Le passage suivant rouvre le match à sa nouvelle date.
    if v_status = 'scheduled' and f.status <> 'postponed' and abs(extract(epoch from v_ko - f.kickoff)) > 86400 then
      v_status := 'postponed';
    end if;
    update app.fixtures set kickoff = v_ko, round = (p ->> 'round')::int, venue = coalesce(e ->> 'venue', venue), status = v_status,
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

revoke all on all functions in schema app from public;
