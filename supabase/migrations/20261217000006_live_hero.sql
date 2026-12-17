-- PredVibe : sources de données (statut, quotas, droits), scores en direct, carrousel d'accueil.

create function app.provider_usable(p_code text) returns boolean language sql stable as $$
  select exists (select 1 from app.providers where code = p_code and (status = 'APPROVED'
    or (status = 'TEST' and (select value = 'true' from app.settings where key = 'allow_test_sources')))) $$;

-- Réserve p_n appels. 80 % du quota : les appels « live » sont ralentis d'un sur deux ; 90 % : résultats seulement ; 100 % : arrêt.
create function app.take_quota(p_code text, p_use text, p_n int default 1) returns boolean language plpgsql as $$
declare p app.providers;
begin
  select * into p from app.providers where code = p_code for update;
  if not found or not app.provider_usable(p_code) then return false; end if;
  if p.used_on <> current_date then p.used := 0; end if;
  if p.daily_quota is not null and (p.used + p_n > p.daily_quota
      or (p_use <> 'result' and p.used >= p.daily_quota * 0.9)
      or (p_use = 'live' and p.used >= p.daily_quota * 0.8 and extract(minute from now())::int / 5 % 2 = 1)) then
    update app.providers set used = p.used, used_on = current_date where code = p_code;
    return false;
  end if;
  update app.providers set used = p.used + p_n, used_on = current_date where code = p_code;
  return true;
end $$;

-- ---------------------------------------------------------------- observations et rapprochement
create table app.fixture_links (
  provider text not null references app.providers,
  external_id text not null,
  fixture_id uuid not null references app.fixtures on delete cascade,
  primary key (provider, external_id),
  unique (provider, fixture_id)
);
create index on app.fixture_links (fixture_id);

create table app.scores (
  fixture_id uuid not null references app.fixtures on delete cascade,
  provider text not null references app.providers,
  status text not null check (status in ('scheduled','live','finished','postponed','interrupted','cancelled')),
  home int, away int, minute text,
  observed_at timestamptz not null default now(),
  primary key (fixture_id, provider)
);
create index on app.scores (provider);

-- Mots significatifs d'un nom de club, sans accents ni sigles.
create function app.name_words(p text) returns text[] language sql immutable as $$
  select coalesce(array_agg(distinct w), '{}') from regexp_split_to_table(
    translate(lower(p), 'àáâãäåçèéêëìíîïñòóôõöøùúûüýşğıćčšžłß', 'aaaaaaceeeeiiiinoooooouuuuysgiccszls'), '[^a-z0-9]+') w
  where length(w) >= 4 and w not in ('club','football','sport','sporting','verein','united','city','real') $$;

-- Rapproche une rencontre d'une source secondaire. Doute = pas de lien : mieux vaut une donnée absente qu'une erreur.
create function app.match_fixture(p_kickoff timestamptz, p_home text, p_away text) returns uuid language plpgsql stable as $$
declare ids uuid[];
begin
  select array_agg(f.id) into ids from app.fixtures f join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
    join app.competitions c on c.id = f.competition_id
    where c.sport = 'football' and f.kickoff between p_kickoff - interval '30 minutes' and p_kickoff + interval '30 minutes'
      and app.name_words(h.name) && app.name_words(p_home) and app.name_words(a.name) && app.name_words(p_away);
  return case when array_length(ids, 1) = 1 then ids[1] end;
end $$;

-- Une autre source annonce-t-elle un score final différent ?
create function app.contradicted(p_fixture uuid, p_provider text, h int, a int) returns boolean language sql stable as $$
  select exists (select 1 from app.scores where fixture_id = p_fixture and provider <> p_provider and status = 'finished' and (home, away) is distinct from (h, a)) $$;

create function app.hold(p_fixture uuid, h int, a int, p_reason text) returns void language plpgsql as $$
declare v jsonb := jsonb_build_object('fixture', p_fixture, 'home', h, 'away', a);
begin
  if not exists (select 1 from app.change_requests where kind = 'result' and payload = v) then
    insert into app.change_requests (kind, payload, reason) values ('result', v, p_reason);
  end if;
  update app.fixtures set review = p_reason where id = p_fixture;
end $$;

-- Événements d'une source secondaire : [{id, kickoff, home, away, status, home_score, away_score, minute}].
create function app.observe(p_provider text, p_events jsonb) returns int language plpgsql as $$
declare e jsonb; f app.fixtures; v_id uuid; st text; h int; a int; n int := 0;
begin
  if not app.provider_usable(p_provider) then return 0; end if;
  for e in select * from jsonb_array_elements(p_events) loop
    select fixture_id into v_id from app.fixture_links where provider = p_provider and external_id = e ->> 'id';
    if v_id is null then
      v_id := app.match_fixture((e ->> 'kickoff')::timestamptz, e ->> 'home', e ->> 'away');
      continue when v_id is null;
      insert into app.fixture_links values (p_provider, e ->> 'id', v_id) on conflict do nothing;
      continue when not found;
    end if;
    st := e ->> 'status'; h := (e ->> 'home_score')::int; a := (e ->> 'away_score')::int;
    if st = 'finished' and (h is null or a is null) then st := 'live'; end if;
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

-- Ce que le worker doit interroger maintenant. Rien hors match : aucun quota consommé inutilement.
create function app.live_plan() returns jsonb language plpgsql stable as $$
declare v jsonb;
begin
  with w as (select f.*, c.openliga, c.season sn from app.fixtures f join app.competitions c on c.id = f.competition_id
    where c.sport = 'football' and f.status in ('scheduled','live') and f.kickoff between now() - interval '4 hours' and now() + interval '2 minutes')
  select jsonb_build_object(
    'openligadb', (select coalesce(jsonb_agg(distinct jsonb_build_object('league', openliga, 'season', left(sn, 4), 'group', round)), '[]') from w where openliga is not null and app.provider_usable('openligadb')),
    'live', exists (select 1 from w),
    -- un résultat est attendu : match commencé depuis plus de 105 minutes
    'results', (select coalesce(jsonb_agg(distinct (kickoff at time zone 'utc')::date), '[]') from w where kickoff < now() - interval '105 minutes'))
  into v;
  return v || jsonb_build_object('state', (select jsonb_object_agg(code, state) from app.providers));
end $$;

-- ---------------------------------------------------------------- ingestion principale, par source
create function app.ingest(p jsonb) returns int language plpgsql as $$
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

create function app.next_sync(p_limit int) returns table (competition int, source text, source_id text, season text, round int, sport text, day date)
language sql as $$
  with due as (
    select r.competition_id cid, r.season ssn, r.round rnd, r.tried_at, r.synced_at, c.source src, c.source_id sid, c.sport spt, c.priority,
      case when c.by_day then c.starts_on + r.round - 1 end dy,
      -- écart à la journée attendue, pour charger d'abord le calendrier utile
      abs(r.round - c.rounds * (current_date - c.starts_on)::numeric / (c.ends_on - c.starts_on)) gap,
      coalesce(bool_or(f.kickoff < now() and f.kickoff > now() - interval '4 hours' and f.status in ('scheduled','live')), false) live,
      coalesce(bool_or(f.kickoff between now() and now() + interval '10 days' and f.status in ('scheduled','postponed')), false) near,
      coalesce(bool_or(f.kickoff between now() - interval '10 days' and now() and f.status not in ('finished','cancelled')), false) late,
      max(f.kickoff) last_ko, count(f.id) n
    from app.rounds r join app.competitions c on c.id = r.competition_id and c.enabled and c.season = r.season
    left join app.fixtures f on f.competition_id = r.competition_id and f.season = r.season and f.round = r.round
    where app.provider_usable(c.source)
    group by r.competition_id, r.season, r.round, c.id
  )
  select cid, src, sid, ssn, rnd, spt, dy from due
  -- par date : inutile de lire plus de deux semaines à l'avance
  where (dy is null or dy < current_date + 14) and (tried_at is null or tried_at < now() - case
      when synced_at is null or live then interval '2 minutes'
      when late then interval '1 hour'
      when near then interval '6 hours'
      when n = 0 then interval '2 days'
      when last_ko > now() - interval '4 days' then interval '1 day'
      else interval '10 days' end)
  order by live desc, (tried_at is null) desc, late desc, near desc, round(gap), priority, rnd limit p_limit
$$;
create function public.worker_ingest(p jsonb) returns int language sql security definer set search_path = app, pg_temp as $$ select app.ingest(p) $$;
create function public.worker_next(p_limit int) returns jsonb language sql security definer set search_path = app, pg_temp as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]') from app.next_sync(p_limit) x $$;
create function public.worker_live_plan() returns jsonb language sql security definer set search_path = app, pg_temp as $$ select app.live_plan() $$;
create function public.worker_quota(p_provider text, p_use text) returns boolean language sql security definer set search_path = app, pg_temp as $$ select app.take_quota(p_provider, p_use) $$;
create function public.worker_observe(p_provider text, p_events jsonb, p_state jsonb default null) returns int language plpgsql security definer set search_path = app, pg_temp as $$
begin
  update providers set last_ok = now(), last_error = null, state = state || coalesce(p_state, '{}') where code = p_provider;
  return app.observe(p_provider, p_events);
end $$;
create function public.worker_provider_error(p_provider text, p_error text) returns void language sql security definer set search_path = app, pg_temp as $$
  update app.providers set last_error = left(p_error, 300) where code = p_provider $$;

-- Fiche match : origine, fraîcheur et minute. « En direct » n'est annoncé que sur une donnée de moins de 3 minutes.
create function app.fixture_json(f app.fixtures, p_me uuid) returns jsonb language sql stable as $$
  select jsonb_build_object('id', f.id, 'competition_id', f.competition_id, 'competition', c.name, 'country', c.country, 'sport', c.sport,
    'round', case when not c.by_day then f.round end, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'kickoff', f.kickoff, 'venue', f.venue,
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

create function public.data_sources() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.uid();
  return (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'attribution', attribution, 'licence', licence, 'url', url) order by name), '[]')
    from providers p where app.provider_usable(code) and last_ok is not null);
end $$;

-- ---------------------------------------------------------------- carrousel d'accueil
create table app.hero_overrides (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('pin','hide','custom')),
  fixture_id uuid references app.fixtures on delete cascade,
  title_fr text check (char_length(title_fr) <= 60), title_en text check (char_length(title_en) <= 60),
  subtitle_fr text check (char_length(subtitle_fr) <= 90), subtitle_en text check (char_length(subtitle_en) <= 90),
  asset text not null default 'brand' check (asset in ('brand','football','basketball','rugby','handball','hockey','nfl','baseball')),
  route text check (route in ('/matches','/rank','/squads','/create-squad','/profile')),
  reason text not null,
  valid_until timestamptz not null,
  actor uuid references auth.users on delete set null,
  created_at timestamptz not null default now(),
  check ((kind = 'custom') = (fixture_id is null)),
  check (kind <> 'custom' or (title_fr is not null and title_en is not null and route is not null))
);
create index on app.hero_overrides (fixture_id);
create index on app.hero_overrides (valid_until);
create index on app.hero_overrides (actor);

-- Pondération v1 : 35 % compétition, 25 % proximité, 20 % favoris, 10 % visuel, 10 % fraîcheur.
-- Ni le solde ni les pertes du joueur n'interviennent.
create function app.hero(p_me uuid) returns jsonb language sql stable as $$
  with me as (select * from app.profiles where id = p_me), live_overrides as (select * from app.hero_overrides where valid_until > now()),
  cand as (
    select f.*, c.sport, o.id pin,
      35 * (1 - least(c.priority, 120) / 120.0)
      + 25 * case when f.status = 'live' then 1 else greatest(0, 1 - extract(epoch from f.kickoff - now()) / 259200) end
      + 20 * case when f.id = any (me.fav_fixtures) then 1 when c.id = any (me.fav_competitions) then 0.8 else 0 end
      + 10 * case when c.sport = 'football' then 1 else 0.6 end
      + 10 * case when r.synced_at > now() - interval '7 hours' then 1 else 0.3 end score
    from app.fixtures f join app.competitions c on c.id = f.competition_id and c.enabled join me on true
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

create function public.home_hero() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin return app.hero(app.uid()); end $$;

-- ---------------------------------------------------------------- administration
create function public.admin_sources() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','operator','validator');
  return jsonb_build_object('allow_test', (select value from settings where key = 'allow_test_sources'),
    'sources', (select jsonb_agg(to_jsonb(p) - 'state' || jsonb_build_object('used', case when used_on = current_date then used else 0 end,
      'competitions', (select count(*) from competitions where source = p.code and enabled), 'links', (select count(*) from fixture_links where provider = p.code)) order by name) from providers p));
end $$;

create function public.admin_set_source(p_code text, p_status text, p_daily_quota int, p_reason text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin'); old providers;
begin
  if p_status not in ('TEST','APPROVED','BLOCKED') or char_length(coalesce(trim(p_reason), '')) < 3 or p_daily_quota < 1 then perform app.fail('INVALID_INPUT'); end if;
  select * into old from providers where code = p_code for update;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  update providers set status = p_status, daily_quota = p_daily_quota where code = p_code;
  perform app.log(v, 'source.update', p_code, jsonb_build_object('before', old.status, 'after', p_status, 'quota', p_daily_quota, 'reason', p_reason));
end $$;

create function public.admin_allow_test_sources(p_on boolean) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  update settings set value = to_jsonb(p_on) where key = 'allow_test_sources';
  perform app.log(v, 'source.test_mode', null, jsonb_build_object('on', p_on));
end $$;

create function public.admin_hero() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','operator');
begin
  return app.hero(v) || jsonb_build_object('overrides', (select coalesce(jsonb_agg(to_jsonb(o) || jsonb_build_object('match',
      (select coalesce(h.label, h.name) || ' - ' || coalesce(a.label, a.name) from fixtures f join teams h on h.id = f.home_id join teams a on a.id = f.away_id where f.id = o.fixture_id)) order by o.id desc), '[]')
    from hero_overrides o where valid_until > now()));
end $$;

create function public.admin_hero_override(p_kind text, p_fixture uuid, p_hours int, p_reason text, p_custom jsonb default '{}') returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  if coalesce(p_hours, 0) not between 1 and 720 or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  delete from hero_overrides where fixture_id = p_fixture;
  insert into hero_overrides (kind, fixture_id, title_fr, title_en, subtitle_fr, subtitle_en, asset, route, reason, valid_until, actor)
    values (p_kind, p_fixture, nullif(trim(p_custom ->> 'title_fr'), ''), nullif(trim(p_custom ->> 'title_en'), ''), p_custom ->> 'subtitle_fr', p_custom ->> 'subtitle_en',
      coalesce(p_custom ->> 'asset', 'brand'), p_custom ->> 'route', trim(p_reason), now() + p_hours * interval '1 hour', v);
  perform app.log(v, 'hero.' || p_kind, p_fixture::text, jsonb_build_object('hours', p_hours, 'reason', p_reason) || p_custom);
exception when check_violation or foreign_key_violation then perform app.fail('INVALID_INPUT');
end $$;

create function public.admin_hero_remove(p_id bigint) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  delete from hero_overrides where id = p_id;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'hero.remove', p_id::text, '{}');
end $$;

-- Championnats : la source et le direct deviennent des champs du formulaire.
-- p_id nul : création. Source thesportsdb (identifiant numérique) ou football-data (code PL, FL1…).
create function public.admin_save_competition(p_id int, p_sport text, p_source text, p_source_id text, p_name text, p_country text, p_season text,
  p_rounds int, p_priority int, p_enabled boolean, p_starts_on date, p_ends_on date, p_by_day boolean default false, p_openliga text default null)
returns int language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r int := p_id; old competitions;
begin
  if p_starts_on is null or p_ends_on is null or p_ends_on <= p_starts_on then perform app.fail('INVALID_INPUT'); end if;
  if p_by_day then p_rounds := p_ends_on - p_starts_on + 1; end if;
  if not exists (select 1 from sports where code = p_sport) or coalesce(p_season, '') !~ '^\d{4}(-\d{4})?$'
     or not coalesce((p_source = 'thesportsdb' and p_source_id ~ '^\d{1,9}$') or (p_source = 'football-data' and p_source_id ~ '^[A-Z0-9]{2,4}$' and p_sport = 'football' and not p_by_day), false)
     or coalesce(p_openliga, 'x') !~ '^[A-Za-z0-9_-]{1,20}$'
     or coalesce(p_rounds, 0) not between 1 and 400 or coalesce(p_priority, -1) not between 0 and 999
     or char_length(coalesce(trim(p_name), '')) not between 2 and 60 or char_length(coalesce(trim(p_country), '')) not between 2 and 40 then
    perform app.fail('INVALID_INPUT'); end if;
  begin
    if p_id is null then
      insert into competitions (sport, source, source_id, name, country, season, rounds, priority, enabled, starts_on, ends_on, by_day, openliga)
        values (p_sport, p_source, p_source_id, trim(p_name), trim(p_country), p_season, p_rounds, p_priority, p_enabled, p_starts_on, p_ends_on, p_by_day, p_openliga) returning id into r;
    else
      select * into old from competitions where id = p_id for update;
      if not found then perform app.fail('NOT_FOUND', 404); end if;
      if (old.sport, old.source, old.source_id, old.by_day) is distinct from (p_sport, p_source, p_source_id, p_by_day) then
        -- Les matchs d'une source ne se mélangent pas à ceux d'une autre : on repart à vide, sauf si des joueurs sont engagés.
        if exists (select 1 from selections s join fixtures f on f.id = s.fixture_id where f.competition_id = p_id)
           or exists (select 1 from picks k join fixtures f on f.id = k.fixture_id where f.competition_id = p_id) then perform app.fail('COMPETITION_IN_USE', 409); end if;
        update fixtures set odds_id = null where competition_id = p_id;
        delete from fixtures where competition_id = p_id;
        delete from rounds where competition_id = p_id;
      end if;
      update competitions set sport = p_sport, source = p_source, source_id = p_source_id, name = trim(p_name), country = trim(p_country), season = p_season, openliga = p_openliga,
        rounds = p_rounds, priority = p_priority, enabled = p_enabled, starts_on = p_starts_on, ends_on = p_ends_on, by_day = p_by_day where id = p_id;
    end if;
  exception when unique_violation then perform app.fail('COMPETITION_EXISTS', 409); end;
  insert into rounds (competition_id, season, round) select r, p_season, generate_series(1, p_rounds) on conflict do nothing;
  delete from rounds where competition_id = r and season = p_season and round > p_rounds;
  perform app.log(v, case when p_id is null then 'competition.create' else 'competition.update' end, r::text,
    jsonb_build_object('before', to_jsonb(old), 'name', p_name, 'source', p_source, 'season', p_season, 'rounds', p_rounds, 'enabled', p_enabled));
  return r;
end $$;

-- Anciennes observations : inutiles après 30 jours.
create function app.prune() returns void language sql as $$
  delete from app.scores s using app.fixtures f where f.id = s.fixture_id and f.kickoff < now() - interval '30 days';
  delete from app.odds o using app.fixtures f where f.id = o.fixture_id and f.odds_id is distinct from o.id and o.created_at < now() - interval '30 days'
    and not exists (select 1 from app.selections x where x.odds_id = o.id) $$;

-- ---------------------------------------------------------------- droits
do $$ declare t record; f record; begin
  for t in select tablename from pg_tables where schemaname = 'app' loop execute format('alter table app.%I enable row level security', t.tablename); end loop;
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proconfig @> array['search_path=app, pg_temp'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker\_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;
revoke all on all functions in schema app from public;

-- ---------------------------------------------------------------- ordonnanceur
-- Secret généré en base et gardé dans Vault : il ne circule ni dans le dépôt ni dans une console.
create function public.worker_authorize(p_secret text) returns boolean language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  return char_length(p_secret) >= 32 and exists (select 1 from vault.decrypted_secrets where name = 'sync_secret' and decrypted_secret = p_secret);
end $$;
revoke all on function public.worker_authorize(text) from public, anon, authenticated, service_role;
grant execute on function public.worker_authorize(text) to service_role;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') and exists (select 1 from pg_extension where extname = 'pg_net') then
    perform vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'sync_secret');
    perform cron.schedule('predvibe-' || m, case m when 'live' then '* * * * *' else '*/2 * * * *' end, format($job$
      select net.http_post(
        url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/sync',
        headers := jsonb_build_object('content-type', 'application/json', 'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'sync_secret')),
        body := '{"mode":"%s"}'::jsonb, timeout_milliseconds := 120000)
      where exists (select 1 from vault.decrypted_secrets where name = 'project_url') $job$, m))
    from unnest(array['live','sync']) m;
  end if;
end $$;
