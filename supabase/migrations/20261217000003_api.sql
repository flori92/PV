-- PredVibe : API joueur. Fonctions exposées par PostgREST (/rest/v1/rpc/<nom>), toutes contrôlées côté serveur.

create function app.throttled(p_user uuid, p_action text, p_max int, p_window interval) returns void language plpgsql as $$
begin
  if (select count(*) from app.throttle where user_id = p_user and action = p_action and at > now() - p_window) >= p_max then
    perform app.fail('RATE_LIMIT', 429);
  end if;
  insert into app.throttle (user_id, action) values (p_user, p_action);
end $$;

create function app.uid() returns uuid language plpgsql stable as $$
begin
  if auth.uid() is null then perform app.fail('UNAUTHENTICATED', 401); end if;
  return auth.uid();
end $$;

create function app.actor() returns uuid language plpgsql stable as $$
declare v uuid := app.uid(); s text;
begin
  select status into s from app.profiles where id = v;
  if s is null then perform app.fail('NO_PROFILE', 403); end if;
  if s = 'suspended' then perform app.fail('SUSPENDED', 403); end if;
  return v;
end $$;

create function app.blocked(a uuid, b uuid) returns boolean language sql stable as $$
  select exists (select 1 from app.blocks where (blocker, blocked) in ((a, b), (b, a))) $$;
create function app.friends(p uuid) returns setof uuid language sql stable as $$
  select case when a = p then b else a end from app.friendships where accepted and p in (a, b) $$;
create function app.can_view(p_me uuid, p_other uuid) returns boolean language sql stable as $$
  select p_me = p_other or (not app.blocked(p_me, p_other) and exists (select 1 from app.profiles where id = p_other
    and (visibility = 'public' or (visibility = 'friends' and p_other in (select app.friends(p_me)))))) $$;
-- Un profil privé reste classé, mais sans pseudo.
create function app.label(p_me uuid, p_other uuid) returns text language sql stable as $$
  select case when visibility <> 'private' or id = p_me or id in (select app.friends(p_me)) then pseudo end
  from app.profiles where id = p_other $$;
create function app.grade(p_xp int) returns text language sql immutable as $$
  select name from app.grades() where min_xp <= p_xp order by idx desc limit 1 $$;

create function app.user_json(p_me uuid, p_other uuid) returns jsonb language sql stable as $$
  select jsonb_build_object('id', id, 'pseudo', app.label(p_me, id), 'level', 1 + xp / 250, 'grade', app.grade(xp))
  from app.profiles where id = p_other $$;

-- ---------------------------------------------------------------- compte
create function public.register(p_pseudo text, p_birthdate date, p_locale text, p_country text, p_rules_version text, p_competitions int[] default '{}')
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if exists (select 1 from profiles where id = v) then return public.me(); end if; -- rappel répété : aucun second crédit
  -- La date de naissance sert au contrôle et n'est pas conservée.
  if p_birthdate is null or p_birthdate > (now() - interval '18 years')::date or p_birthdate < '1900-01-01' then perform app.fail('UNDERAGE', 403); end if;
  if trim(p_pseudo) !~ '^[[:alnum:]_.-]{3,20}$' then perform app.fail('INVALID_PSEUDO'); end if;
  begin
    insert into profiles (id, pseudo, locale, country, fav_competitions)
      values (v, trim(p_pseudo), p_locale, upper(p_country), coalesce(p_competitions, '{}'));
  exception when unique_violation then perform app.fail('PSEUDO_TAKEN', 409); end;
  insert into consents (user_id, document, version) values (v, 'rules', p_rules_version), (v, 'privacy', p_rules_version), (v, 'adult', p_rules_version);
  perform app.credit(v, 10000, 'welcome', null, 'welcome:' || v);
  perform app.give_xp(v, 50, 'onboarding', null, 'onboarding:' || v);
  return public.me();
end $$;

create function public.me() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); p profiles;
begin
  select * into p from profiles where id = v;
  if not found then return null; end if;
  return jsonb_build_object('id', p.id, 'pseudo', p.pseudo, 'locale', p.locale, 'country', p.country, 'visibility', p.visibility,
    'share_activity', p.share_activity, 'balance', p.balance, 'xp', p.xp, 'level', 1 + p.xp / 250, 'grade', app.grade(p.xp),
    'next_grade', (select jsonb_build_object('name', name, 'xp', min_xp) from app.grades() where min_xp > p.xp order by idx limit 1),
    'status', p.status, 'daily_limit', p.daily_limit, 'paused_until', p.paused_until, 'notif', p.notif,
    'fav_competitions', p.fav_competitions, 'created_at', p.created_at,
    'staked_today', app.staked_today(v),
    'unread', (select count(*) from notifications where user_id = v and read_at is null),
    'picks_played', (select count(*) from picks where user_id = v and points is not null),
    'picks_hit', (select count(*) from picks where user_id = v and hit),
    'trophies', (select coalesce(jsonb_agg(code order by earned_at), '[]') from trophies where user_id = v),
    'server_time', now());
end $$;

create function app.staked_today(p_user uuid) returns bigint language sql stable as $$
  select coalesce(sum(stake), 0) from app.tickets where user_id = p_user and status <> 'void'
    and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc' $$;

create function public.update_settings(p jsonb) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); v_pause timestamptz; cur profiles;
begin
  select * into cur from profiles where id = v for update;
  if p ? 'pause_days' then
    if (p ->> 'pause_days')::int not between 1 and 365 then perform app.fail('INVALID_INPUT'); end if;
    v_pause := now() + (p ->> 'pause_days')::int * interval '1 day';
  end if;
  update profiles set
    locale = coalesce(p ->> 'locale', locale), country = coalesce(upper(p ->> 'country'), country),
    visibility = coalesce(p ->> 'visibility', visibility), share_activity = coalesce((p ->> 'share_activity')::boolean, share_activity),
    daily_limit = coalesce((p ->> 'daily_limit')::int, daily_limit),
    notif = notif || coalesce(p -> 'notif', '{}'),
    fav_competitions = case when p ? 'fav_competitions' then array(select jsonb_array_elements_text(p -> 'fav_competitions')::int) else fav_competitions end,
    -- Une pause peut être allongée, jamais raccourcie.
    paused_until = greatest(paused_until, v_pause)
  where id = v;
  return public.me();
exception when check_violation or invalid_text_representation then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

create function public.export_me() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return jsonb_build_object('exported_at', now(), 'profile', public.me(),
    'consents', (select jsonb_agg(to_jsonb(c) - 'user_id') from consents c where user_id = v),
    'ledger', (select jsonb_agg(to_jsonb(l) - 'user_id' order by id) from ledger l where user_id = v),
    'xp', (select jsonb_agg(to_jsonb(x) - 'user_id' order by id) from xp_ledger x where user_id = v),
    'tickets', (select jsonb_agg(app.ticket_json(t) order by created_at) from tickets t where user_id = v),
    'picks', (select jsonb_agg(to_jsonb(k) - 'user_id') from picks k where user_id = v),
    'messages', (select jsonb_agg(to_jsonb(m) - 'user_id') from messages m where user_id = v),
    'squads', (select jsonb_agg(jsonb_build_object('squad', s.name, 'joined_at', m.joined_at)) from members m join squads s on s.id = m.squad_id where m.user_id = v));
end $$;

create function public.delete_me(p_confirm text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); q record;
begin
  if not exists (select 1 from profiles where id = v and pseudo = p_confirm) then perform app.fail('INVALID_CONFIRMATION'); end if;
  for q in select id from squads where owner_id = v loop perform app.hand_over(q.id, v); end loop;
  delete from auth.users where id = v;
end $$;

create function app.hand_over(p_squad uuid, p_from uuid) returns void language plpgsql as $$
declare n uuid;
begin
  select user_id into n from app.members where squad_id = p_squad and user_id <> p_from and not banned
    order by (role = 'admin') desc, joined_at limit 1;
  if n is null then delete from app.squads where id = p_squad;
  else
    update app.squads set owner_id = n where id = p_squad;
    update app.members set role = 'owner' where squad_id = p_squad and user_id = n;
  end if;
end $$;

-- ---------------------------------------------------------------- matchs
create function public.list_competitions() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.uid();
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'country', country, 'sport', sport) order by priority), '[]')
          from competitions where enabled);
end $$;

create function public.list_sports() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.uid();
  return (select coalesce(jsonb_agg(jsonb_build_object('code', code, 'fr', name_fr, 'en', name_en) order by position), '[]')
          from sports s where exists (select 1 from competitions c where c.sport = s.code and c.enabled));
end $$;

create function public.list_fixtures(p_from timestamptz, p_to timestamptz, p_competition int default null, p_favorites boolean default false, p_sport text default null)
returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if p_to - p_from > interval '31 days' then perform app.fail('INVALID_INPUT'); end if;
  return (select coalesce(jsonb_agg(app.fixture_json(f, v) order by f.kickoff, f.competition_id, f.id), '[]') from (
    select f.* from fixtures f join competitions c on c.id = f.competition_id and c.enabled join profiles me on me.id = v
    where f.kickoff >= p_from and f.kickoff < p_to and not f.hidden
      and (p_competition is null or f.competition_id = p_competition) and (p_sport is null or c.sport = p_sport)
      and (not p_favorites or f.id = any (me.fav_fixtures) or f.competition_id = any (me.fav_competitions))
    order by f.kickoff limit 300) f);
end $$;

create function app.form(p_team int, f app.fixtures) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(x.j order by x.kickoff desc), '[]') from (
    select g.kickoff, jsonb_build_object('home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'home_score', g.home_score, 'away_score', g.away_score,
      'kickoff', g.kickoff, 'result', case when g.home_score = g.away_score then 'N'
        when (g.home_score > g.away_score) = (g.home_id = p_team) then 'V' else 'D' end) j
    from app.fixtures g join app.teams h on h.id = g.home_id join app.teams a on a.id = g.away_id
    where p_team in (g.home_id, g.away_id) and g.status = 'finished' and g.kickoff < f.kickoff order by g.kickoff desc limit 5) x $$;

create function public.get_fixture(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); f fixtures;
begin
  select * into f from fixtures where id = p_id and not hidden;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  return app.fixture_json(f, v) || jsonb_build_object(
    'factors', (select factors from odds where id = f.odds_id),
    'model', (select model from odds where id = f.odds_id),
    'has_draw', (select has_draw from sports s join competitions c on c.sport = s.code where c.id = f.competition_id),
    'home_form', app.form(f.home_id, f), 'away_form', app.form(f.away_id, f),
    'h2h', (select coalesce(jsonb_agg(jsonb_build_object('home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'home_score', g.home_score,
        'away_score', g.away_score, 'kickoff', g.kickoff) order by g.kickoff desc), '[]')
      from fixtures g join teams h on h.id = g.home_id join teams a on a.id = g.away_id
      where g.status = 'finished' and g.id <> f.id and (g.home_id, g.away_id) in ((f.home_id, f.away_id), (f.away_id, f.home_id))),
    'table', app.league_table(f.competition_id, f.season));
end $$;

create function app.league_table(p_comp int, p_season text) returns jsonb language sql stable as $$
  with r as (
    select home_id t, home_score gf, away_score ga from app.fixtures where competition_id = p_comp and season = p_season and status = 'finished'
    union all
    select away_id, away_score, home_score from app.fixtures where competition_id = p_comp and season = p_season and status = 'finished'
  ), s as (
    select t, count(*) played, sum(case when gf > ga then 3 when gf = ga then 1 else 0 end) pts, sum(gf - ga) diff, sum(gf) gf from r group by t
  )
  select coalesce(jsonb_agg(jsonb_build_object('team', coalesce(n.label, n.name), 'played', played, 'points', pts, 'diff', diff) order by pts desc, diff desc, gf desc, coalesce(n.label, n.name)), '[]')
  from s join app.teams n on n.id = s.t $$;

create function public.toggle_favorite(p_fixture uuid) returns boolean language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); on_ boolean;
begin
  select not (p_fixture = any (fav_fixtures)) into on_ from profiles where id = v for update;
  update profiles set fav_fixtures = case when on_ then (array_prepend(p_fixture, fav_fixtures))[1:200] else array_remove(fav_fixtures, p_fixture) end where id = v;
  return on_;
end $$;

-- ---------------------------------------------------------------- tickets
create function app.ticket_json(t app.tickets) returns jsonb language sql stable as $$
  select jsonb_build_object('id', t.id, 'stake', t.stake, 'factor', t.factor, 'status', t.status, 'payout', t.payout,
    'potential', floor(t.stake * t.factor), 'corrected', t.version > 1, 'version', t.version, 'created_at', t.created_at, 'settled_at', t.settled_at,
    'selections', (select jsonb_agg(jsonb_build_object('fixture', f.id, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'kickoff', f.kickoff,
        'home_score', f.home_score, 'away_score', f.away_score, 'fixture_status', f.status,
        'key', s.key, 'factor', s.factor, 'status', s.status) order by f.kickoff, f.id)
      from app.selections s join app.fixtures f on f.id = s.fixture_id join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
      where s.ticket_id = t.id)) $$;

create function public.place_ticket(p_stake int, p_selections jsonb, p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); me profiles; t tickets; s jsonb; f fixtures; v_hash text; v_factor numeric := 1; x numeric; n int;
        v_synced timestamptz; v_seen uuid[] := '{}';
begin
  -- Le verrou sur le portefeuille sérialise les tickets d'un même joueur.
  select * into me from profiles where id = v for update;
  v_hash := md5(p_stake || '|' || p_selections::text);
  select * into t from tickets where user_id = v and idempotency_key = p_idempotency_key;
  if found then
    if t.payload_hash <> v_hash then perform app.fail('IDEMPOTENCY_CONFLICT', 409); end if;
    return app.ticket_json(t);
  end if;

  if me.paused_until > now() then perform app.fail('PAUSED', 403); end if;
  if p_stake is null or p_stake not between 100 and 1000 then perform app.fail('INVALID_STAKE'); end if;
  if jsonb_typeof(p_selections) is distinct from 'array' then perform app.fail('INVALID_INPUT'); end if;
  n := jsonb_array_length(p_selections);
  if n not between 1 and 5 then perform app.fail('INVALID_SELECTIONS'); end if;
  if app.staked_today(v) + p_stake > me.daily_limit then perform app.fail('LIMIT_REACHED', 422, 'daily'); end if;
  if (select count(*) from tickets where user_id = v and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc') >= 10 then
    perform app.fail('LIMIT_REACHED', 422, 'count'); end if;
  if me.balance < p_stake then perform app.fail('INSUFFICIENT_COINS'); end if;

  for s in select * from jsonb_array_elements(p_selections) loop
    select * into f from fixtures where id = (s ->> 'fixture')::uuid for share;
    if not found or f.hidden or f.suspended or f.status <> 'scheduled' or f.kickoff <= clock_timestamp() or f.odds_id is null then
      perform app.fail('MARKET_CLOSED', 409, s ->> 'fixture'); end if;
    if f.id = any (v_seen) then perform app.fail('INVALID_SELECTIONS'); end if;
    v_seen := v_seen || f.id;
    select synced_at into v_synced from rounds where (competition_id, season, round) = (f.competition_id, f.season, f.round);
    if v_synced is null or v_synced < now() - interval '13 hours' then perform app.fail('DATA_STALE', 503); end if;
    if f.odds_id <> (s ->> 'odds_id')::bigint then perform app.fail('COEFFICIENT_CHANGED', 409, f.id::text); end if;
    select (factors ->> (s ->> 'key'))::numeric into x from odds where id = f.odds_id;
    if x is null then perform app.fail('MARKET_CLOSED', 409, f.id::text); end if;
    if (select count(*) from selections z join tickets k on k.id = z.ticket_id where k.user_id = v and z.fixture_id = f.id) >= 3 then
      perform app.fail('LIMIT_REACHED', 422, 'match'); end if;
    v_factor := v_factor * x;
  end loop;
  if v_factor > 20 then perform app.fail('LIMIT_REACHED', 422, 'factor'); end if;

  insert into tickets (user_id, stake, factor, idempotency_key, payload_hash)
    values (v, p_stake, round(v_factor, 4), p_idempotency_key, v_hash) returning * into t;
  insert into selections (ticket_id, fixture_id, key, factor, odds_id)
    select t.id, f2.id, e ->> 'key', (o.factors ->> (e ->> 'key'))::numeric, o.id
    from jsonb_array_elements(p_selections) e join fixtures f2 on f2.id = (e ->> 'fixture')::uuid join odds o on o.id = f2.odds_id;
  perform app.credit(v, -p_stake, 'stake', t.id::text, 'stake:' || t.id);
  return app.ticket_json(t);
exception when invalid_text_representation then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

create function public.my_tickets(p_open boolean default null, p_before timestamptz default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return (select coalesce(jsonb_agg(app.ticket_json(t) order by t.created_at desc), '[]') from (
    select * from tickets where user_id = v and (p_before is null or created_at < p_before)
      and (p_open is null or (status = 'pending') = p_open) order by created_at desc limit 30) t);
end $$;

create function public.my_ledger(p_before bigint default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'delta', delta, 'source', source_id, 'created_at', created_at) order by id desc), '[]')
    from (select * from ledger where user_id = v and (p_before is null or id < p_before) order by id desc limit 50) l);
end $$;

-- ---------------------------------------------------------------- VibeRank
create function public.put_pick(p_fixture uuid, p_home int, p_away int, p_version int default null)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); f fixtures; k picks;
begin
  if p_home is null or p_away is null or p_home not between 0 and 20 or p_away not between 0 and 20 then perform app.fail('INVALID_INPUT'); end if;
  select f1.* into f from fixtures f1 join ranked_fixtures r on r.fixture_id = f1.id where f1.id = p_fixture for share of f1;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if f.status <> 'scheduled' or f.kickoff <= clock_timestamp() then perform app.fail('MARKET_CLOSED', 409); end if;
  insert into picks (user_id, fixture_id, home, away) values (v, p_fixture, p_home, p_away) on conflict do nothing returning * into k;
  if not found then
    update picks set home = p_home, away = p_away, version = version + 1, updated_at = now()
      where user_id = v and fixture_id = p_fixture and version = p_version returning * into k;
    if not found then perform app.fail('VERSION_CONFLICT', 409); end if;
  end if;
  return jsonb_build_object('home', k.home, 'away', k.away, 'points', k.points, 'version', k.version);
end $$;

create function public.season() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); s seasons;
begin
  select * into s from seasons where now() >= starts_at and now() < ends_at;
  if not found then return null; end if;
  return jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at,
    'matchday', least(8, 1 + floor(extract(epoch from now() - s.starts_at) / 604800)),
    'me', (select to_jsonb(x) - 'user_id' from app.standings(s.starts_at, s.ends_at) x where x.user_id = v),
    'fixtures', (select coalesce(jsonb_agg(app.fixture_json(f, v) order by f.kickoff, f.id), '[]')
      from ranked_fixtures r join fixtures f on f.id = r.fixture_id where r.season_id = s.id),
    'past', (select coalesce(jsonb_agg(jsonb_build_object('season', season_id, 'rank', rank, 'points', points, 'tier', tier) order by season_id desc), '[]')
      from season_ranks where user_id = v));
end $$;

-- p_scope : global | friends | country ; p_period : season | week
create function public.leaderboard(p_scope text default 'global', p_period text default 'season') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); s seasons; v_from timestamptz; v_to timestamptz; v_users uuid[];
begin
  select * into s from seasons where now() >= starts_at and now() < ends_at;
  if not found then return jsonb_build_object('rows', '[]'::jsonb); end if;
  if p_period = 'week' then v_from := app.week_start(); v_to := v_from + interval '7 days';
  else v_from := s.starts_at; v_to := s.ends_at; end if;
  if p_scope = 'friends' then v_users := array(select app.friends(v)) || v;
  elsif p_scope = 'country' then v_users := array(select id from profiles where country = (select country from profiles where id = v));
  end if;
  return (with b as materialized (select * from app.standings(v_from, v_to, v_users)),
    x as (select b.*, jsonb_build_object('user', app.user_json(v, user_id), 'rank', rank, 'points', points, 'exacts', exacts,
        'hits', hits, 'played', played, 'me', user_id = v, 'eligible', played >= 10 and matchdays >= 3) j
      from b where rank <= 100 or user_id = v)
    select jsonb_build_object('computed_at', now(), 'players', (select count(*) from b),
      'rows', coalesce(jsonb_agg(j order by rank, user_id), '[]')) from x);
end $$;

-- Classement secondaire, sans prix ni grade.
create function public.coin_leaderboard() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  -- Le solde d'un ami n'apparaît que s'il partage son activité.
  return (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, id), 'balance', balance, 'me', id = v) order by balance desc, id), '[]')
    from profiles where id = v or (share_activity and id in (select app.friends(v))));
end $$;

create function public.my_stats(p_days int default 30) returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); v_from timestamptz := now() - least(greatest(p_days, 1), 366) * interval '1 day';
begin
  return jsonb_build_object('days', p_days,
    'picks', (select jsonb_build_object('played', count(*), 'hits', count(*) filter (where p.hit), 'exacts', count(*) filter (where p.exact),
        'points', coalesce(sum(p.points), 0)) from picks p join fixtures f on f.id = p.fixture_id
      where p.user_id = v and p.points is not null and f.kickoff >= v_from),
    'tickets', (select jsonb_build_object('settled', count(*), 'won', count(*) filter (where status = 'won'), 'staked', coalesce(sum(stake), 0),
        'returned', coalesce(sum(payout), 0)) from tickets where user_id = v and status in ('won','lost') and created_at >= v_from),
    'markets', (select coalesce(jsonb_agg(m), '[]') from (
      select case when s.key like 'OU%' then 'OU' when s.key like 'HC%' then 'HC' else split_part(s.key, ':', 1) end market, count(*) played,
        count(*) filter (where s.status = 'won') won
      from selections s join tickets t on t.id = s.ticket_id where t.user_id = v and s.status in ('won','lost') and t.created_at >= v_from
      group by 1 order by 2 desc) m),
    'sports', (select coalesce(jsonb_agg(m), '[]') from (
      select sp.name_fr fr, sp.name_en en, count(*) played, count(*) filter (where s.status = 'won') won
      from selections s join tickets t on t.id = s.ticket_id join fixtures f on f.id = s.fixture_id join competitions c on c.id = f.competition_id
      join sports sp on sp.code = c.sport where t.user_id = v and s.status in ('won','lost') and t.created_at >= v_from
      group by sp.code order by 3 desc) m),
    'balance', (select coalesce(jsonb_agg(jsonb_build_object('day', d, 'balance', b) order by d), '[]') from (
      select distinct on (day) day d, b from (
        select (created_at at time zone 'utc')::date as day, sum(delta) over (order by id) b, id from ledger where user_id = v) l
      order by day, id desc) z where d >= v_from::date),
    'matchdays', (select coalesce(jsonb_agg(m order by m.week), '[]') from (
      select (app.week_start(f.kickoff) at time zone 'utc')::date week, sum(p.points) points, count(*) played
      from picks p join fixtures f on f.id = p.fixture_id where p.user_id = v and p.points is not null and f.kickoff >= v_from group by 1) m));
end $$;

-- ---------------------------------------------------------------- notifications
create function public.my_notifications() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); r jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(n) - 'user_id' order by id desc), '[]') into r from (
    select * from notifications where user_id = v order by id desc limit 60) n;
  update notifications set read_at = now() where user_id = v and read_at is null;
  return r;
end $$;
