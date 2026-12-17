-- Logos fournis par les sources, derrière un interrupteur : à couper avant publication tant que les droits ne sont pas vérifiés.
alter table app.teams add column logo text;
insert into app.settings values ('show_logos', 'true');

-- Uniquement des images servies en https par nos sources : jamais une adresse arbitraire.
create function app.safe_logo(p text) returns text language sql immutable set search_path = app, pg_temp as $$
  select case when p ~ '^https://(r2\.thesportsdb\.com|www\.thesportsdb\.com|crests\.football-data\.org|media\.api-sports\.io|media-[0-9]+\.api-sports\.io)/[A-Za-z0-9/_.-]+$' and p !~* '\.svg' then p end $$;
create function app.logo(p text) returns text language sql stable set search_path = app, pg_temp as $$
  select case when (select value = 'true' from app.settings where key = 'show_logos') then p end $$;

create or replace function app.fixture_json(f app.fixtures, p_me uuid) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('id', f.id, 'competition_id', f.competition_id, 'competition', c.name, 'country', c.country, 'sport', c.sport,
    'round', case when not c.by_day then f.round end, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'home_logo', app.logo(h.logo), 'away_logo', app.logo(a.logo), 'kickoff', f.kickoff, 'venue', f.venue,
    'status', f.status, 'home_score', f.home_score, 'away_score', f.away_score,
    'live', case when f.status = 'live' then coalesce((select jsonb_build_object('minute', s.minute, 'source', pr.name, 'at', s.observed_at,
        'fresh', s.observed_at > now() - interval '3 minutes' and s.home is not null and s.provider <> 'football-data')
      from app.scores s join app.providers pr on pr.code = s.provider where s.fixture_id = f.id and s.status = 'live' order by s.observed_at desc limit 1),
      jsonb_build_object('fresh', false, 'at', f.updated_at)) end,
    'open', f.status = 'scheduled' and f.kickoff > now() and not f.suspended and f.odds_id is not null
      and r.synced_at > now() - interval '13 hours',
    'suspended', f.suspended, 'source', (select name from app.providers where code = f.source), 'synced_at', r.synced_at, 'odds_id', f.odds_id,
    'odds', (select jsonb_object_agg(key, value) from jsonb_each(o.factors) where key like '1N2:%' or key like 'ML:%'),
    'matchday', rf.matchday, 'favorite', f.id = any (me.fav_fixtures),
    'pick', (select jsonb_build_object('home', p.home, 'away', p.away, 'points', p.points, 'version', p.version)
             from app.picks p where p.user_id = p_me and p.fixture_id = f.id))
  from app.competitions c join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
  left join app.rounds r on (r.competition_id, r.season, r.round) = (f.competition_id, f.season, f.round)
  left join app.odds o on o.id = f.odds_id
  left join app.ranked_fixtures rf on rf.fixture_id = f.id
  left join app.profiles me on me.id = p_me
  where c.id = f.competition_id $$;

create or replace function app.league_table(p_comp int, p_season text) returns jsonb language sql stable set search_path = app, pg_temp as $$
  with r as (
    select home_id t, home_score gf, away_score ga from app.fixtures where competition_id = p_comp and season = p_season and status = 'finished'
    union all
    select away_id, away_score, home_score from app.fixtures where competition_id = p_comp and season = p_season and status = 'finished'
  ), s as (
    select t, count(*) played, sum(case when gf > ga then 3 when gf = ga then 1 else 0 end) pts, sum(gf - ga) diff, sum(gf) gf from r group by t
  )
  select coalesce(jsonb_agg(jsonb_build_object('team', coalesce(n.label, n.name), 'logo', app.logo(n.logo), 'played', played, 'points', pts, 'diff', diff) order by pts desc, diff desc, gf desc, coalesce(n.label, n.name)), '[]')
  from s join app.teams n on n.id = s.t $$;

create or replace function app.ingest(p jsonb) returns int language plpgsql set search_path = app, pg_temp as $$
declare e jsonb; v_home int; v_away int; f app.fixtures; v_status text; hs int; aws int; v_ko timestamptz; n int := 0;
        v_comp int := (p ->> 'competition')::int; v_final boolean; src text; cp app.competitions; v_round int;
begin
  select * into cp from app.competitions where id = v_comp; src := cp.source;
  if not app.provider_usable(src) then return 0; end if;
  for e in select * from jsonb_array_elements(p -> 'events') loop
    insert into app.teams (source, source_id, name, logo) values (src, e #>> '{home,id}', e #>> '{home,name}', app.safe_logo(e #>> '{home,logo}'))
      on conflict (source, source_id) do update set name = excluded.name, logo = coalesce(excluded.logo, app.teams.logo) returning id into v_home;
    insert into app.teams (source, source_id, name, logo) values (src, e #>> '{away,id}', e #>> '{away,name}', app.safe_logo(e #>> '{away,logo}'))
      on conflict (source, source_id) do update set name = excluded.name, logo = coalesce(excluded.logo, app.teams.logo) returning id into v_away;
    v_status := e ->> 'status'; v_ko := (e ->> 'kickoff')::timestamptz;
    -- Lecture par date : le numéro vient de la date du match (la lecture groupée couvre plusieurs jours).
    v_round := case when cp.by_day then (v_ko at time zone 'utc')::date - cp.starts_on + 1 else (p ->> 'round')::int end;
    continue when cp.by_day and v_round not between 1 and cp.rounds;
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
      values (v_comp, p ->> 'season', v_round, src, e ->> 'id', v_home, v_away, e ->> 'venue', v_ko, v_status,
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
    update app.fixtures set kickoff = v_ko, round = v_round, venue = coalesce(e ->> 'venue', venue), status = v_status,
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

-- Journée 0 : lecture groupée des premiers matchs de la saison (50 d'un coup) pour les championnats lus par date.
create or replace function app.next_sync(p_limit int) returns table (competition int, source text, source_id text, season text, round int, sport text, day date)
language sql set search_path = app, pg_temp as $$
  with due as (
    select r.competition_id cid, r.season ssn, r.round rnd, r.tried_at, r.synced_at, r.error, c.source src, c.source_id sid, c.sport spt, c.priority,
      case when c.by_day and r.round > 0 then c.starts_on + r.round - 1 end dy,
      -- écart à la journée attendue, pour charger d'abord le calendrier utile
      case when r.round = 0 then 0 else 1 end * abs(r.round - c.rounds * (current_date - c.starts_on)::numeric / (c.ends_on - c.starts_on)) gap,
      coalesce(bool_or(f.kickoff < now() and f.kickoff > now() - interval '4 hours' and f.status in ('scheduled','live')), false) live,
      coalesce(bool_or(f.kickoff between now() and now() + interval '10 days' and f.status in ('scheduled','postponed')), false) near,
      coalesce(bool_or(f.kickoff between now() - interval '10 days' and now() and f.status not in ('finished','cancelled')), false) late,
      max(f.kickoff) last_ko, count(f.id) n
    from app.rounds r join app.competitions c on c.id = r.competition_id and c.enabled and c.season = r.season
    left join app.fixtures f on f.competition_id = r.competition_id and f.season = r.season and f.round = r.round
    where app.provider_usable(c.source) and c.starts_on <= current_date + 30 -- saison future : inutile d'interroger
    group by r.competition_id, r.season, r.round, c.id
  )
  select cid, src, sid, ssn, rnd, spt, dy from due
  -- par date : inutile de lire plus de deux semaines à l'avance
  where (dy is null or dy < current_date + 14) and (tried_at is null or tried_at < now() - case
      when live then interval '2 minutes'
      when synced_at is null then interval '20 minutes' -- échec précédent
      when late then interval '1 hour'
      when near then interval '6 hours'
      when n = 0 then interval '2 days'
      when last_ko > now() - interval '4 days' then interval '1 day'
      else interval '10 days' end)
  order by live desc, (tried_at is null) desc, late desc, near desc, round(gap), priority, rnd limit p_limit
$$;

insert into app.rounds (competition_id, season, round) select id, season, 0 from app.competitions where by_day and enabled on conflict do nothing;

create or replace function public.admin_sources() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','operator','validator');
  return jsonb_build_object('allow_test', (select value from settings where key = 'allow_test_sources'), 'show_logos', (select value from settings where key = 'show_logos'),
    'sources', (select jsonb_agg(to_jsonb(p) - 'state' || jsonb_build_object('used', case when used_on = current_date then used else 0 end,
      'competitions', (select count(*) from competitions where source = p.code and enabled), 'links', (select count(*) from fixture_links where provider = p.code)) order by name) from providers p));
end $$;

create or replace function public.admin_allow_test_sources(p_on boolean) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  update settings set value = to_jsonb(p_on) where key = 'allow_test_sources';
  if not p_on then update settings set value = 'false' where key = 'show_logos'; end if; -- mode public : droits des marques non vérifiés
  perform app.log(v, 'source.test_mode', null, jsonb_build_object('on', p_on));
end $$;

create function public.admin_show_logos(p_on boolean) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  update settings set value = to_jsonb(p_on) where key = 'show_logos';
  perform app.log(v, 'source.logos', null, jsonb_build_object('on', p_on));
end $$;
revoke all on function public.admin_show_logos(boolean) from public, anon, authenticated, service_role;
grant execute on function public.admin_show_logos(boolean) to authenticated;
revoke all on all functions in schema app from public;

-- Relire une journée récente par championnat pour récupérer les logos sans attendre.
update app.rounds r set tried_at = null where synced_at is not null and round = (select max(x.round) from app.rounds x where x.competition_id = r.competition_id
  and x.season = r.season and x.synced_at is not null and exists (select 1 from app.fixtures f where f.competition_id = x.competition_id and f.season = x.season and f.round = x.round and f.kickoff < now() + interval '4 days'));
