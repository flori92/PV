-- PredVibe V2 : défis (Last Man Standing, Perfect Score, MultiSport, événements, VibePredict, duels d'équipe),
-- salon de match (VibeLive), identité et admission des clubs, VibeNation et VibeAwards.
-- Aucun jeton n'est engagé ni transféré dans ces modes : seuls des points et de l'XP.

-- ---------------------------------------------------------------- défis
create table app.challenges (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('lms', 'perfect', 'multisport', 'event', 'predict', 'battle')),
  name text not null check (char_length(name) between 3 and 60),
  description text not null default '' check (char_length(description) <= 280),
  owner_id uuid references app.profiles on delete set null,
  official boolean not null default false,
  visibility text not null default 'private' check (visibility in ('private', 'public')),
  code text unique check (code ~ '^[A-Z0-9]{8}$'),
  sports text[] not null default '{}',
  competitions int[] not null default '{}',
  rules jsonb not null default '{}',
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  closed_at timestamptz,
  winner jsonb,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at and ends_at <= starts_at + interval '120 days')
);
create index challenges_open on app.challenges (ends_at) where closed_at is null;

create table app.challenge_entries (
  challenge_id uuid not null references app.challenges on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  team int check (team in (1, 2)),
  joined_at timestamptz not null default now(),
  eliminated_round int,
  points int not null default 0,
  exacts int not null default 0,
  correct int not null default 0,
  sports text[] not null default '{}',
  primary key (challenge_id, user_id)
);
create index on app.challenge_entries (user_id);

create table app.challenge_picks (
  challenge_id uuid not null,
  user_id uuid not null,
  fixture_id uuid not null references app.fixtures on delete cascade,
  round int not null default 1,
  side text check (side in ('home', 'away', 'draw')),
  team_id int,
  home int check (home between 0 and 300),
  away int check (away between 0 and 300),
  points int,
  outcome text check (outcome in ('win', 'loss', 'void')),
  updated_at timestamptz not null default now(),
  primary key (challenge_id, user_id, fixture_id),
  foreign key (challenge_id, user_id) references app.challenge_entries on delete cascade
);
create index on app.challenge_picks (fixture_id) where outcome is null;
-- Last Man Standing : un choix par journée, une équipe une seule fois.
create unique index challenge_picks_one_per_round on app.challenge_picks (challenge_id, user_id, round) where side is not null and home is null;

create table app.predict_questions (
  id bigint generated always as identity primary key,
  challenge_id uuid not null references app.challenges on delete cascade,
  question_fr text not null check (char_length(question_fr) between 5 and 140),
  question_en text not null check (char_length(question_en) between 5 and 140),
  options jsonb not null check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) between 2 and 24),
  closes_at timestamptz not null,
  answer int,
  points int not null default 10 check (points between 1 and 100),
  resolved_at timestamptz
);
create table app.predict_answers (
  question_id bigint not null references app.predict_questions on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  choice int not null,
  points int,
  answered_at timestamptz not null default now(),
  primary key (question_id, user_id)
);

-- ---------------------------------------------------------------- VibeLive : salon de match
create table app.match_messages (
  id bigint generated always as identity primary key,
  fixture_id uuid not null references app.fixtures on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  body text not null check (char_length(body) between 1 and 280),
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create index on app.match_messages (fixture_id, id desc);
create table app.match_reactions (
  fixture_id uuid not null references app.fixtures on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  emoji text not null check (emoji in ('fire', 'goal', 'wow', 'sad', 'clap')),
  primary key (fixture_id, user_id)
);

-- ---------------------------------------------------------------- clubs : identité et admission
alter table app.squads add column if not exists emblem text not null default 'shield'
  check (emblem in ('shield', 'lion', 'eagle', 'star', 'crown', 'flame', 'bolt', 'ball'));
alter table app.squads add column if not exists color text not null default '#7955FF' check (color ~ '^#[0-9A-Fa-f]{6}$');
alter table app.squads add column if not exists join_policy text not null default 'open' check (join_policy in ('open', 'approval'));
create table app.join_requests (
  squad_id uuid not null references app.squads on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (squad_id, user_id)
);

create or replace function app.squad_json(q app.squads, p_me uuid) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('id', q.id, 'kind', q.kind, 'name', q.name, 'description', q.description, 'visibility', q.visibility,
    'capacity', q.capacity, 'late_join', q.late_join, 'starts_at', q.starts_at, 'ends_at', q.ends_at, 'state', app.squad_state(q),
    'members', (select count(*) from app.members where squad_id = q.id and not banned),
    'role', (select role from app.members where squad_id = q.id and user_id = p_me and not banned),
    'winner', case when q.winner_id is not null then coalesce(app.label(p_me, q.winner_id), '') end,
    'zone_kind', q.zone_kind, 'zone_value', q.zone_value, 'zone_country', q.zone_country, 'zone_city', q.zone_city,
    'emblem', q.emblem, 'color', q.color, 'join_policy', q.join_policy,
    'requested', exists (select 1 from app.join_requests where squad_id = q.id and user_id = p_me),
    'requests', case when (select role from app.members where squad_id = q.id and user_id = p_me and not banned) in ('owner', 'admin')
      then (select count(*) from app.join_requests where squad_id = q.id) end) $$;

do $$ declare t text; begin
  foreach t in array array['challenges', 'challenge_entries', 'challenge_picks', 'predict_questions', 'predict_answers', 'match_messages', 'match_reactions', 'join_requests'] loop
    execute format('alter table app.%I enable row level security', t);
    execute format('revoke all on app.%I from public, anon, authenticated, service_role', t);
  end loop;
end $$;

alter table app.announcements drop constraint announcements_route_check;
alter table app.announcements add constraint announcements_route_check
  check (route is null or route in ('/matches', '/rank', '/squads', '/create-squad', '/profile', '/notifications', '/challenges'));
alter table app.xp_ledger drop constraint xp_ledger_kind_check;
alter table app.xp_ledger add constraint xp_ledger_kind_check check (kind in ('onboarding', 'pick', 'exact', 'trophy', 'squad', 'challenge'));

-- ---------------------------------------------------------------- règles communes
create or replace function app.challenge_round(c app.challenges, p_kickoff timestamptz) returns int language sql immutable set search_path = app, pg_temp as $$
  select greatest(1, floor(extract(epoch from p_kickoff - c.starts_at) / 604800)::int + 1)
$$;

create or replace function app.challenge_fixture_ok(c app.challenges, f app.fixtures) returns boolean language sql stable set search_path = app, pg_temp as $$
  select f.kickoff >= c.starts_at and f.kickoff < c.ends_at and not f.hidden
    and (cardinality(c.competitions) = 0 or f.competition_id = any (c.competitions))
    and (cardinality(c.sports) = 0 or (select sport from competitions where id = f.competition_id) = any (c.sports))
    and exists (select 1 from competitions where id = f.competition_id and enabled)
$$;

create or replace function app.challenge_json(c app.challenges, p_me uuid) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('id', c.id, 'kind', c.kind, 'name', c.name, 'description', c.description, 'official', c.official,
    'visibility', c.visibility, 'sports', c.sports, 'competitions', c.competitions, 'rules', c.rules,
    'starts_at', c.starts_at, 'ends_at', c.ends_at, 'closed', c.closed_at is not null, 'winner', c.winner,
    'owner', case when c.owner_id is null then null else app.label(p_me, c.owner_id) end,
    'players', (select count(*) from challenge_entries where challenge_id = c.id),
    'joined', exists (select 1 from challenge_entries where challenge_id = c.id and user_id = p_me),
    'code', case when c.owner_id = p_me then c.code end,
    'state', case when c.closed_at is not null then 'closed' when now() < c.starts_at then 'open' else 'running' end)
$$;

create or replace function app.new_challenge_code() returns text language sql volatile set search_path = app, pg_temp as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '') from generate_series(1, 8)
$$;

-- ---------------------------------------------------------------- lecture
create or replace function predvibe_rpc.list_challenges(p_kind text default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  return (select coalesce(jsonb_agg(app.challenge_json(c, v) order by c.official desc, (c.closed_at is null) desc, c.ends_at), '[]')
    from (select * from challenges c
      where (p_kind is null or c.kind = p_kind)
        and (c.visibility = 'public' or c.owner_id = v or exists (select 1 from challenge_entries e where e.challenge_id = c.id and e.user_id = v))
        and (c.closed_at is null or c.closed_at > now() - interval '30 days')
      order by c.official desc, c.ends_at limit 100) c);
end $$;

create or replace function predvibe_rpc.get_challenge(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); c challenges; me challenge_entries; round int; board jsonb; picks jsonb; fx jsonb; qs jsonb; teams jsonb;
begin
  select * into c from challenges where id = p_id;
  if not found or (c.visibility = 'private' and c.owner_id is distinct from v
      and not exists (select 1 from challenge_entries where challenge_id = c.id and user_id = v)) then perform app.fail('NOT_FOUND', 404); end if;
  select * into me from challenge_entries where challenge_id = c.id and user_id = v;
  round := app.challenge_round(c, greatest(now(), c.starts_at));
  select coalesce(jsonb_agg(jsonb_build_object('rank', r.rank, 'user', app.user_json(v, r.user_id), 'points', r.points, 'exacts', r.exacts,
      'correct', r.correct, 'sports', cardinality(r.sports), 'team', r.team, 'eliminated_round', r.eliminated_round, 'me', r.user_id = v) order by r.rank, r.user_id), '[]')
    into board
    from (select e.*, rank() over (order by (e.eliminated_round is null) desc, coalesce(e.eliminated_round, 0) desc, e.points desc, e.exacts desc) rank
      from challenge_entries e where e.challenge_id = c.id and not app.blocked(v, e.user_id)) r
    where r.rank <= 50 or r.user_id = v;
  select coalesce(jsonb_agg(jsonb_build_object('fixture', app.fixture_json(f, v) || jsonb_build_object('home_id', f.home_id, 'away_id', f.away_id), 'round', p.round, 'side', p.side, 'home', p.home, 'away', p.away,
      'points', p.points, 'outcome', p.outcome) order by f.kickoff desc), '[]')
    into picks from challenge_picks p join fixtures f on f.id = p.fixture_id where p.challenge_id = c.id and p.user_id = v;
  if c.kind in ('lms', 'perfect', 'multisport', 'event') then
    select coalesce(jsonb_agg(app.fixture_json(f, v) || jsonb_build_object('home_id', f.home_id, 'away_id', f.away_id) order by f.kickoff), '[]') into fx from (
      select f.* from fixtures f where f.status = 'scheduled' and f.kickoff > now() and f.kickoff < least(c.ends_at, now() + interval '8 days')
        and app.challenge_fixture_ok(c, f) order by f.kickoff limit 80) f;
  end if;
  if c.kind = 'predict' then
    select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'question', case when (select locale from profiles where id = v) = 'en' then q.question_en else q.question_fr end,
        'options', q.options, 'closes_at', q.closes_at, 'open', q.answer is null and q.closes_at > now(), 'answer', q.answer, 'points', q.points,
        'mine', (select choice from predict_answers where question_id = q.id and user_id = v),
        'earned', (select points from predict_answers where question_id = q.id and user_id = v)) order by q.closes_at, q.id), '[]')
      into qs from predict_questions q where q.challenge_id = c.id;
  end if;
  if c.kind = 'battle' then
    teams := predvibe_rpc.battle_scores(c);
  end if;
  return app.challenge_json(c, v) || jsonb_build_object('round', round, 'board', board, 'my_picks', picks, 'fixtures', coalesce(fx, '[]'),
    'questions', coalesce(qs, '[]'), 'teams', teams, 'me', case when me.user_id is null then null else jsonb_build_object(
      'team', me.team, 'points', me.points, 'exacts', me.exacts, 'eliminated_round', me.eliminated_round,
      'used_teams', (select coalesce(jsonb_agg(team_id), '[]') from challenge_picks where challenge_id = c.id and user_id = v and team_id is not null)) end);
end $$;

-- Duels d'équipe : points VibeRank des membres pendant la période. En club contre club, les cinq meilleurs de chaque club comptent.
create or replace function predvibe_rpc.battle_scores(c app.challenges) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare out jsonb := '[]'; t int; members uuid[]; total int; exact_only boolean := coalesce((c.rules ->> 'exact_only')::boolean, false); sq uuid; label text;
begin
  for t in 1..2 loop
    sq := nullif(c.rules ->> ('squad_' || t), '')::uuid;
    if sq is not null then
      members := array(select user_id from members where squad_id = sq and not banned);
      label := (select name from squads where id = sq);
    else
      members := array(select user_id from challenge_entries where challenge_id = c.id and team = t);
      label := null;
    end if;
    select coalesce(sum(s), 0) into total from (
      select case when exact_only then st.exacts else st.points end s from app.standings(c.starts_at, c.ends_at, members) st
      order by 1 desc limit case when sq is null then 50 else 5 end) x;
    out := out || jsonb_build_array(jsonb_build_object('team', t, 'name', label, 'squad', sq, 'players', cardinality(members), 'score', total));
  end loop;
  return out;
end $$;

-- ---------------------------------------------------------------- écriture
create or replace function predvibe_rpc.create_challenge(p_kind text, p_name text, p_description text, p_visibility text,
  p_sports text[], p_competitions int[], p_weeks int, p_rules jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); c challenges; v_rules jsonb := '{}'; v_start timestamptz := date_trunc('day', now()) + interval '1 day';
begin
  perform app.throttled(v, 'challenge', 5, interval '1 day');
  if p_kind not in ('lms', 'perfect', 'multisport', 'battle') or char_length(trim(coalesce(p_name, ''))) not between 3 and 60
     or coalesce(p_visibility, '') not in ('private', 'public') or coalesce(p_weeks, 0) not between 1 and 12
     or char_length(coalesce(p_description, '')) > 280 then perform app.fail('INVALID_INPUT'); end if;
  if p_kind = 'multisport' and cardinality(coalesce(p_sports, '{}')) not in (0, 2, 3, 4, 5, 6, 7, 8) then perform app.fail('INVALID_INPUT'); end if;
  if exists (select 1 from unnest(coalesce(p_sports, '{}')) s where s not in (select code from sports)) then perform app.fail('INVALID_INPUT'); end if;
  if p_kind = 'battle' then
    if coalesce(p_rules ->> 'mode', '') = 'clubs' then
      if not exists (select 1 from members where squad_id = (p_rules ->> 'squad_1')::uuid and user_id = v and role in ('owner', 'admin'))
         or not exists (select 1 from squads where id = (p_rules ->> 'squad_2')::uuid and kind = 'squad' and closed_at is null)
         or (p_rules ->> 'squad_1') = (p_rules ->> 'squad_2') then perform app.fail('FORBIDDEN', 403); end if;
      v_rules := jsonb_build_object('mode', 'clubs', 'squad_1', p_rules ->> 'squad_1', 'squad_2', p_rules ->> 'squad_2');
    else
      if coalesce((p_rules ->> 'team_size')::int, 0) not in (1, 2, 5) then perform app.fail('INVALID_INPUT'); end if;
      v_rules := jsonb_build_object('mode', 'teams', 'team_size', (p_rules ->> 'team_size')::int);
    end if;
    v_rules := v_rules || jsonb_build_object('exact_only', coalesce((p_rules ->> 'exact_only')::boolean, false));
  end if;
  if p_kind = 'lms' then v_rules := jsonb_build_object('draw_eliminates', true); end if;
  insert into challenges (kind, name, description, owner_id, visibility, code, sports, competitions, rules, starts_at, ends_at)
    values (p_kind, trim(p_name), trim(coalesce(p_description, '')), v, p_visibility, app.new_challenge_code(),
      coalesce(p_sports, '{}'), coalesce(p_competitions, '{}'), v_rules, v_start, v_start + p_weeks * interval '7 days')
    returning * into c;
  if not (p_kind = 'battle' and v_rules ->> 'mode' = 'clubs') then
    insert into challenge_entries (challenge_id, user_id, team) values (c.id, v, case when p_kind = 'battle' then 1 end);
  end if;
  return app.challenge_json(c, v);
exception when invalid_text_representation then perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function predvibe_rpc.join_challenge(p_id uuid, p_code text default null, p_team int default null) returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); c challenges; size int;
begin
  if p_id is not null then select * into c from challenges where id = p_id for update;
  else select * into c from challenges where code = upper(trim(coalesce(p_code, ''))) for update; end if;
  if not found or (c.visibility = 'private' and p_code is null and c.owner_id is distinct from v) then perform app.fail('NOT_FOUND', 404); end if;
  if c.closed_at is not null then perform app.fail('SQUAD_CLOSED', 409); end if;
  if exists (select 1 from challenge_entries where challenge_id = c.id and user_id = v) then return app.challenge_json(c, v); end if;
  -- Last Man Standing : on rejoint avant le début, sinon le tournoi serait faussé.
  if c.kind = 'lms' and now() >= c.starts_at then perform app.fail('SQUAD_CLOSED', 409); end if;
  if c.kind = 'battle' then
    if c.rules ->> 'mode' = 'clubs' then perform app.fail('FORBIDDEN', 403); end if;
    size := (c.rules ->> 'team_size')::int;
    if p_team not in (1, 2) then perform app.fail('INVALID_INPUT'); end if;
    if (select count(*) from challenge_entries where challenge_id = c.id and team = p_team) >= size then perform app.fail('SQUAD_FULL', 409); end if;
  end if;
  if (select count(*) from challenge_entries where challenge_id = c.id) >= 500 then perform app.fail('SQUAD_FULL', 409); end if;
  insert into challenge_entries (challenge_id, user_id, team) values (c.id, v, case when c.kind = 'battle' then p_team end);
  return app.challenge_json(c, v);
end $$;

create or replace function predvibe_rpc.challenge_pick(p_challenge uuid, p_fixture uuid, p_side text default null, p_home int default null, p_away int default null) returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); c challenges; f fixtures; e challenge_entries; r int; v_team int; has_draw boolean;
begin
  select * into c from challenges where id = p_challenge;
  if not found or c.kind not in ('lms', 'perfect', 'multisport', 'event') then perform app.fail('NOT_FOUND', 404); end if;
  select * into e from challenge_entries where challenge_id = c.id and user_id = v for update;
  if not found then perform app.fail('FORBIDDEN', 403); end if;
  if e.eliminated_round is not null then perform app.fail('ELIMINATED', 409); end if;
  select * into f from fixtures where id = p_fixture;
  if not found or not app.challenge_fixture_ok(c, f) then perform app.fail('NOT_FOUND', 404); end if;
  if f.status <> 'scheduled' or f.kickoff <= clock_timestamp() or f.suspended then perform app.fail('MARKET_CLOSED', 409); end if;
  select s.has_draw into has_draw from competitions co join sports s on s.code = co.sport where co.id = f.competition_id;
  r := app.challenge_round(c, f.kickoff);
  if c.kind in ('perfect', 'event') then
    if p_home is null or p_away is null or p_home not between 0 and 300 or p_away not between 0 and 300 then perform app.fail('INVALID_INPUT'); end if;
    insert into challenge_picks (challenge_id, user_id, fixture_id, round, home, away) values (c.id, v, f.id, r, p_home, p_away)
      on conflict (challenge_id, user_id, fixture_id) do update set home = excluded.home, away = excluded.away, updated_at = now();
  elsif c.kind = 'multisport' then
    if p_side not in ('home', 'away', 'draw') or (p_side = 'draw' and not has_draw) then perform app.fail('INVALID_INPUT'); end if;
    insert into challenge_picks (challenge_id, user_id, fixture_id, round, side) values (c.id, v, f.id, r, p_side)
      on conflict (challenge_id, user_id, fixture_id) do update set side = excluded.side, updated_at = now();
  else
    if p_side not in ('home', 'away') then perform app.fail('INVALID_INPUT'); end if;
    if r <> app.challenge_round(c, greatest(now(), c.starts_at)) then perform app.fail('ROUND_LOCKED', 409); end if;
    v_team := case p_side when 'home' then f.home_id else f.away_id end;
    if exists (select 1 from challenge_picks where challenge_id = c.id and user_id = v and team_id = v_team and round <> r) then perform app.fail('TEAM_USED', 409); end if;
    -- Un seul choix par journée : le nouveau remplace l'ancien tant que son match n'a pas commencé.
    if exists (select 1 from challenge_picks p join fixtures o on o.id = p.fixture_id where p.challenge_id = c.id and p.user_id = v and p.round = r
        and p.fixture_id <> f.id and (o.kickoff <= clock_timestamp() or o.status <> 'scheduled')) then perform app.fail('ROUND_LOCKED', 409); end if;
    delete from challenge_picks where challenge_id = c.id and user_id = v and round = r and fixture_id <> f.id;
    insert into challenge_picks (challenge_id, user_id, fixture_id, round, side, team_id) values (c.id, v, f.id, r, p_side, v_team)
      on conflict (challenge_id, user_id, fixture_id) do update set side = excluded.side, team_id = excluded.team_id, updated_at = now();
  end if;
  return jsonb_build_object('ok', true, 'round', r);
end $$;

create or replace function predvibe_rpc.predict_answer(p_question bigint, p_choice int) returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); q predict_questions;
begin
  select * into q from predict_questions where id = p_question;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if not exists (select 1 from challenge_entries where challenge_id = q.challenge_id and user_id = v) then perform app.fail('FORBIDDEN', 403); end if;
  if q.answer is not null or q.closes_at <= now() then perform app.fail('MARKET_CLOSED', 409); end if;
  if p_choice is null or p_choice < 0 or p_choice >= jsonb_array_length(q.options) then perform app.fail('INVALID_INPUT'); end if;
  insert into predict_answers (question_id, user_id, choice) values (q.id, v, p_choice)
    on conflict (question_id, user_id) do update set choice = excluded.choice, answered_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------- règlement (appelé par app.tick)
create or replace function app.settle_challenges() returns void language plpgsql set search_path = app, pg_temp as $$
declare p record; c challenges; ent record; r int; v_win jsonb;
begin
  -- Pronostics de défi sur des matchs terminés, annulés ou reportés.
  for p in select cp.*, f.status, f.home_score hs, f.away_score aws, f.home_id, f.away_id, ch.kind
      from challenge_picks cp join fixtures f on f.id = cp.fixture_id join challenges ch on ch.id = cp.challenge_id
      where cp.outcome is null and f.status in ('finished', 'cancelled', 'postponed') and f.review is null limit 2000 loop
    if p.status <> 'finished' then
      update challenge_picks set outcome = 'void', points = 0 where (challenge_id, user_id, fixture_id) = (p.challenge_id, p.user_id, p.fixture_id);
      continue;
    end if;
    if p.kind in ('perfect', 'event') then
      update challenge_picks set
        points = case when p.kind = 'perfect' then (p.home = p.hs and p.away = p.aws)::int
          else case when sign(p.home - p.away) = sign(p.hs - p.aws) then 3 + case when p.home = p.hs and p.away = p.aws then 2 else 0 end else 0 end end,
        outcome = case when sign(p.home - p.away) = sign(p.hs - p.aws) then 'win' else 'loss' end
        where (challenge_id, user_id, fixture_id) = (p.challenge_id, p.user_id, p.fixture_id);
    else
      update challenge_picks set outcome = case when (p.side = 'home' and p.hs > p.aws) or (p.side = 'away' and p.aws > p.hs) or (p.side = 'draw' and p.hs = p.aws) then 'win' else 'loss' end,
        points = case when (p.side = 'home' and p.hs > p.aws) or (p.side = 'away' and p.aws > p.hs) or (p.side = 'draw' and p.hs = p.aws) then 3 else 0 end
        where (challenge_id, user_id, fixture_id) = (p.challenge_id, p.user_id, p.fixture_id);
    end if;
  end loop;

  -- Last Man Standing : un choix perdu élimine ; une journée terminée sans choix aussi.
  for c in select * from challenges where kind = 'lms' and closed_at is null and starts_at < now() loop
    update challenge_entries e set eliminated_round = x.round from (
      select cp.user_id, min(cp.round) round from challenge_picks cp where cp.challenge_id = c.id and cp.outcome = 'loss' group by cp.user_id) x
      where e.challenge_id = c.id and e.user_id = x.user_id and e.eliminated_round is null;
    r := app.challenge_round(c, now()) - 1;  -- dernière journée entièrement passée
    if r >= 1 then
      update challenge_entries e set eliminated_round = gs.n
        from generate_series(1, least(r, app.challenge_round(c, c.ends_at - interval '1 second'))) gs(n)
        where e.challenge_id = c.id and e.eliminated_round is null
          and not exists (select 1 from challenge_picks cp where cp.challenge_id = c.id and cp.user_id = e.user_id and cp.round = gs.n)
          and gs.n = (select min(g2.n) from generate_series(1, r) g2(n)
            where not exists (select 1 from challenge_picks cp where cp.challenge_id = c.id and cp.user_id = e.user_id and cp.round = g2.n));
    end if;
  end loop;

  -- Agrégats par participant.
  with agg as (
    select cp.challenge_id, cp.user_id, ch.kind, coalesce(sum(cp.points), 0)::int points,
      count(*) filter (where cp.home is not null and cp.points in (1, 5))::int exacts,
      count(*) filter (where cp.outcome = 'win')::int correct,
      coalesce(array_agg(distinct co.sport) filter (where cp.outcome = 'win'), '{}') sports
    from challenge_picks cp join challenges ch on ch.id = cp.challenge_id
      join fixtures f on f.id = cp.fixture_id join competitions co on co.id = f.competition_id
    where ch.closed_at is null and ch.kind in ('lms', 'perfect', 'multisport', 'event')
    group by cp.challenge_id, cp.user_id, ch.kind)
  update challenge_entries e set points = a.points + case when a.kind = 'multisport' then 5 * cardinality(a.sports) else 0 end,
      exacts = a.exacts, correct = a.correct, sports = a.sports
    from agg a where e.challenge_id = a.challenge_id and e.user_id = a.user_id;

  -- VibePredict : questions résolues.
  update predict_answers a set points = case when a.choice = q.answer then q.points else 0 end
    from predict_questions q where q.id = a.question_id and q.answer is not null and a.points is null;
  update challenge_entries e set points = x.points
    from (select q.challenge_id, a.user_id, sum(coalesce(a.points, 0))::int points from predict_answers a join predict_questions q on q.id = a.question_id group by 1, 2) x
    where e.challenge_id = x.challenge_id and e.user_id = x.user_id and e.points is distinct from x.points;

  -- Clôture : période terminée, ou Last Man Standing réduit à un survivant.
  for c in select * from challenges ch where ch.closed_at is null and (ch.ends_at < now() - interval '6 hours'
      or (ch.kind = 'lms' and ch.starts_at < now() and (select count(*) from challenge_entries where challenge_id = ch.id and eliminated_round is null) <= 1
          and (select count(*) from challenge_entries where challenge_id = ch.id) >= 2)) loop
    if c.kind = 'predict' and exists (select 1 from predict_questions where challenge_id = c.id and answer is null) then continue; end if;
    if c.kind = 'battle' then
      select jsonb_build_object('teams', predvibe_rpc.battle_scores(c)) into v_win;
      v_win := v_win || jsonb_build_object('team', case
        when ((v_win -> 'teams' -> 0 ->> 'score')::int) > ((v_win -> 'teams' -> 1 ->> 'score')::int) then 1
        when ((v_win -> 'teams' -> 0 ->> 'score')::int) < ((v_win -> 'teams' -> 1 ->> 'score')::int) then 2 end);
    else
      select jsonb_build_object('users', coalesce(jsonb_agg(x.user_id), '[]'), 'points', max(x.points)) into v_win from (
        select e.user_id, e.points from challenge_entries e where e.challenge_id = c.id
          and (c.kind <> 'lms' or coalesce(e.eliminated_round, 100000) = (select max(coalesce(eliminated_round, 100000)) from challenge_entries where challenge_id = c.id))
          and e.points = (select max(points) from challenge_entries e2 where e2.challenge_id = c.id
            and (c.kind <> 'lms' or coalesce(e2.eliminated_round, 100000) = (select max(coalesce(eliminated_round, 100000)) from challenge_entries where challenge_id = c.id)))
          and (c.kind = 'lms' or e.points > 0)) x;
    end if;
    update challenges set closed_at = now(), winner = v_win where id = c.id;
    for ent in select user_id, team from challenge_entries where challenge_id = c.id loop
      perform app.notify(ent.user_id, 'challenge', jsonb_build_object('id', c.id, 'name', c.name, 'kind', c.kind,
        'won', coalesce((v_win -> 'users') ? ent.user_id::text, false) or (ent.team is not null and (v_win ->> 'team')::int = ent.team)));
      if coalesce((v_win -> 'users') ? ent.user_id::text, false) or (ent.team is not null and (v_win ->> 'team')::int = ent.team) then
        perform app.give_xp(ent.user_id, 100, 'challenge', c.id::text, 'challenge:' || c.id || ':' || ent.user_id);
      end if;
    end loop;
  end loop;
end $$;

create or replace function app.tick() returns void language plpgsql set search_path = app, pg_temp as $$
declare r record; v_step text;
begin
  if not pg_try_advisory_xact_lock(7777) then return; end if;
  update app.fixtures set status = 'cancelled', home_score = null, away_score = null, result_version = result_version + 1
    where status = 'interrupted' and kickoff < now() - interval '48 hours';
  update app.fixtures set review = 'Aucun résultat 48 h après le coup d''envoi'
    where status in ('scheduled','live') and kickoff < now() - interval '48 hours' and review is null
      and (exists (select 1 from app.selections where fixture_id = fixtures.id and status = 'pending')
        or exists (select 1 from app.ranked_fixtures where fixture_id = fixtures.id));
  for r in select id from app.fixtures where settled_version < result_version order by kickoff limit 200 loop
    begin
      perform app.settle_fixture(r.id);
    exception when others then
      update app.fixtures set review = 'Règlement en échec : ' || sqlerrm where id = r.id;
    end;
  end loop;
  foreach v_step in array array['favorite_match_reminders','weekly','plan_season','close_seasons','close_squads','settle_challenges','prune'] loop
    begin
      execute format('select app.%I()', v_step);
      delete from app.jobs where key like 'error:' || v_step || ':%';
    exception when others then
      insert into app.jobs values ('error:' || v_step || ':' || left(sqlerrm, 200)) on conflict (key) do update set done_at = now();
    end;
  end loop;
end $$;
revoke all on function app.tick() from public, anon, authenticated;

-- ---------------------------------------------------------------- back-office : événements officiels et VibePredict
create or replace function predvibe_rpc.admin_create_challenge(p_kind text, p_name text, p_description text, p_sports text[], p_competitions int[],
  p_starts timestamptz, p_ends timestamptz, p_reason text) returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); c challenges;
begin
  if p_kind not in ('event', 'predict', 'lms', 'perfect', 'multisport') or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  insert into challenges (kind, name, description, official, visibility, sports, competitions, starts_at, ends_at)
    values (p_kind, trim(p_name), trim(coalesce(p_description, '')), true, 'public', coalesce(p_sports, '{}'), coalesce(p_competitions, '{}'), p_starts, p_ends)
    returning * into c;
  perform app.log(v, 'challenge.create', c.id::text, jsonb_build_object('kind', p_kind, 'name', p_name, 'reason', p_reason));
  return app.challenge_json(c, v);
exception when check_violation then perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function predvibe_rpc.admin_challenges() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support', 'operator');
begin
  return (select coalesce(jsonb_agg(app.challenge_json(c, v) || jsonb_build_object('questions',
      (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'question', q.question_fr, 'options', q.options, 'closes_at', q.closes_at, 'answer', q.answer, 'points', q.points,
         'answers', (select count(*) from predict_answers where question_id = q.id)) order by q.closes_at), '[]') from predict_questions q where q.challenge_id = c.id))
    order by c.closed_at is null desc, c.ends_at desc), '[]')
    from (select * from challenges where official order by ends_at desc limit 100) c);
end $$;

create or replace function predvibe_rpc.admin_add_question(p_challenge uuid, p_fr text, p_en text, p_options jsonb, p_closes timestamptz, p_points int) returns bigint
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint;
begin
  if not exists (select 1 from challenges where id = p_challenge and kind = 'predict' and closed_at is null) then perform app.fail('NOT_FOUND', 404); end if;
  insert into predict_questions (challenge_id, question_fr, question_en, options, closes_at, points)
    values (p_challenge, trim(p_fr), trim(p_en), p_options, p_closes, coalesce(p_points, 10)) returning id into r;
  perform app.log(v, 'predict.question', r::text, jsonb_build_object('challenge', p_challenge, 'question', p_fr));
  return r;
exception when check_violation then perform app.fail('INVALID_INPUT'); return null;
end $$;

-- Réponse officielle d'une question VibePredict, une fois la question close ; tracée dans l'audit.
create or replace function predvibe_rpc.admin_resolve_question(p_question bigint, p_answer int, p_reason text) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); q predict_questions;
begin
  select * into q from predict_questions where id = p_question for update;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if q.answer is not null then perform app.fail('ALREADY_RESOLVED', 409); end if;
  if q.closes_at > now() then perform app.fail('MARKET_CLOSED', 409); end if;
  if p_answer is null or p_answer < 0 or p_answer >= jsonb_array_length(q.options) or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  update predict_questions set answer = p_answer, resolved_at = now() where id = q.id;
  perform app.log(v, 'predict.resolve', q.id::text, jsonb_build_object('answer', p_answer, 'option', q.options -> p_answer, 'reason', p_reason));
end $$;

-- ---------------------------------------------------------------- VibeLive : salon de match
create or replace function predvibe_rpc.match_room(p_fixture uuid) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if not exists (select 1 from fixtures where id = p_fixture and not hidden) then perform app.fail('NOT_FOUND', 404); end if;
  return jsonb_build_object(
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'user', app.user_json(v, m.user_id), 'body', m.body, 'at', m.created_at, 'mine', m.user_id = v) order by m.id), '[]')
      from (select * from match_messages where fixture_id = p_fixture and not hidden and not app.blocked(v, user_id) order by id desc limit 60) m),
    'reactions', (select coalesce(jsonb_object_agg(emoji, n), '{}') from (select emoji, count(*) n from match_reactions where fixture_id = p_fixture group by emoji) r),
    'mine', (select emoji from match_reactions where fixture_id = p_fixture and user_id = v));
end $$;

create or replace function predvibe_rpc.post_match_message(p_fixture uuid, p_body text) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); f fixtures;
begin
  select * into f from fixtures where id = p_fixture and not hidden;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  -- Le salon ouvre 24 h avant le coup d'envoi et ferme 24 h après.
  if now() < f.kickoff - interval '24 hours' or now() > f.kickoff + interval '24 hours' then perform app.fail('ROOM_CLOSED', 409); end if;
  if char_length(trim(coalesce(p_body, ''))) not between 1 and 280 then perform app.fail('INVALID_INPUT'); end if;
  insert into match_messages (fixture_id, user_id, body) values (p_fixture, v, trim(p_body));
end $$;

create or replace function predvibe_rpc.delete_match_message(p_id bigint) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  update match_messages set hidden = true where id = p_id and user_id = v;
  if not found then perform app.fail('FORBIDDEN', 403); end if;
end $$;

create or replace function predvibe_rpc.react_match(p_fixture uuid, p_emoji text) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if not exists (select 1 from fixtures where id = p_fixture and not hidden) then perform app.fail('NOT_FOUND', 404); end if;
  if p_emoji is null then delete from match_reactions where fixture_id = p_fixture and user_id = v; return; end if;
  if p_emoji not in ('fire', 'goal', 'wow', 'sad', 'clap') then perform app.fail('INVALID_INPUT'); end if;
  insert into match_reactions values (p_fixture, v, p_emoji) on conflict (fixture_id, user_id) do update set emoji = excluded.emoji;
end $$;

create or replace function predvibe_rpc.admin_hide_match_message(p_id bigint, p_reason text) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('moderator');
begin
  update match_messages set hidden = true where id = p_id;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'match_message.hide', p_id::text, jsonb_build_object('reason', p_reason));
end $$;

-- ---------------------------------------------------------------- clubs
create or replace function predvibe_rpc.update_squad_identity(p_squad uuid, p_emblem text, p_color text, p_join_policy text) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if coalesce(app.squad_role(p_squad, v), '') not in ('owner', 'admin') then perform app.fail('FORBIDDEN', 403); end if;
  update squads set emblem = coalesce(p_emblem, emblem), color = coalesce(upper(p_color), color), join_policy = coalesce(p_join_policy, join_policy) where id = p_squad;
exception when check_violation then perform app.fail('INVALID_INPUT');
end $$;

create or replace function predvibe_rpc.join_public(p_squad uuid) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); q squads;
begin
  select * into q from squads where id = p_squad and visibility = 'public';
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  -- Club sur admission : la demande attend la décision d'un responsable.
  if q.join_policy = 'approval' and app.squad_role(p_squad, v) is null then
    if exists (select 1 from members where squad_id = p_squad and user_id = v and banned) then perform app.fail('FORBIDDEN', 403); end if;
    insert into join_requests (squad_id, user_id) values (p_squad, v) on conflict do nothing;
    perform app.notify(m.user_id, 'join_request', jsonb_build_object('squad', q.name, 'id', q.id)) from members m where m.squad_id = p_squad and m.role in ('owner', 'admin');
    return app.squad_json(q, v) || jsonb_build_object('requested', true);
  end if;
  return app.join_squad(p_squad, v);
end $$;

create or replace function predvibe_rpc.squad_requests(p_squad uuid) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if coalesce(app.squad_role(p_squad, v), '') not in ('owner', 'admin') then perform app.fail('FORBIDDEN', 403); end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, r.user_id), 'id', r.user_id, 'at', r.created_at) order by r.created_at), '[]')
    from join_requests r where r.squad_id = p_squad);
end $$;

create or replace function predvibe_rpc.decide_join(p_squad uuid, p_user uuid, p_accept boolean) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); q squads;
begin
  if coalesce(app.squad_role(p_squad, v), '') not in ('owner', 'admin') then perform app.fail('FORBIDDEN', 403); end if;
  delete from join_requests where squad_id = p_squad and user_id = p_user;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  select * into q from squads where id = p_squad;
  if p_accept then perform app.join_squad(p_squad, p_user); end if;
  perform app.notify(p_user, 'join_decision', jsonb_build_object('squad', q.name, 'id', q.id, 'accepted', p_accept));
end $$;

-- Palmarès d'un club : duels de clubs gagnés ou perdus, ligues remportées par ses membres sous ses couleurs.
create or replace function predvibe_rpc.squad_honours(p_squad uuid) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if not exists (select 1 from squads where id = p_squad) then perform app.fail('NOT_FOUND', 404); end if;
  return jsonb_build_object(
    'battles', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'ended', c.closed_at,
        'won', (c.winner ->> 'team')::int = case when c.rules ->> 'squad_1' = p_squad::text then 1 else 2 end,
        'draw', c.winner ->> 'team' is null) order by c.closed_at desc), '[]')
      from challenges c where c.kind = 'battle' and c.closed_at is not null and (c.rules ->> 'squad_1' = p_squad::text or c.rules ->> 'squad_2' = p_squad::text)),
    'titles', (select count(*) from challenges c where c.kind = 'battle' and c.closed_at is not null
      and (c.winner ->> 'team')::int = case when c.rules ->> 'squad_1' = p_squad::text then 1 when c.rules ->> 'squad_2' = p_squad::text then 2 end));
end $$;

-- ---------------------------------------------------------------- VibeNation et VibeAwards
-- Pays classés sur la moyenne de leurs dix meilleurs joueurs de la saison ; trois joueurs au moins.
create or replace function predvibe_rpc.nation_leaderboard() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); s seasons;
begin
  select * into s from seasons where now() >= starts_at and now() < ends_at;
  if not found then return '[]'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('rank', rank, 'country', country, 'players', players, 'score', score,
      'mine', country = (select country from profiles where id = v)) order by rank), '[]')
    from (select country, players, score, rank() over (order by score desc) rank from (
      select p.country, count(*) players, round(avg(t.points) filter (where t.r <= 10), 1) score
        from (select st.*, p2.country, row_number() over (partition by p2.country order by st.points desc) r
          from app.standings(s.starts_at, s.ends_at, null) st join profiles p2 on p2.id = st.user_id) t
        join profiles p on p.id = t.user_id group by p.country having count(*) >= 3) x) y);
end $$;

create or replace function predvibe_rpc.vibe_awards(p_year int default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); y int := coalesce(p_year, extract(year from now())::int); a timestamptz; b timestamptz;
begin
  a := make_timestamptz(y, 1, 1, 0, 0, 0, 'UTC'); b := a + interval '1 year';
  return jsonb_build_object('year', y, 'awards', jsonb_build_array(
    jsonb_build_object('code', 'points', 'winners', (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, user_id), 'value', points) order by points desc), '[]')
      from (select user_id, points from app.standings(a, b, null) where played >= 30 order by points desc limit 3) x)),
    jsonb_build_object('code', 'exacts', 'winners', (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, user_id), 'value', exacts) order by exacts desc), '[]')
      from (select user_id, exacts from app.standings(a, b, null) where played >= 30 order by exacts desc, points desc limit 3) x)),
    jsonb_build_object('code', 'accuracy', 'winners', (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, user_id), 'value', pct) order by pct desc), '[]')
      from (select user_id, round(100.0 * hits / played) pct from app.standings(a, b, null) where played >= 30 order by hits::numeric / played desc, played desc limit 3) x)),
    jsonb_build_object('code', 'quiz', 'winners', (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, user_id), 'value', total) order by total desc), '[]')
      from (select user_id, sum(score)::int total from quiz_attempts where week_start >= a::date and week_start < b::date group by user_id order by 2 desc, user_id limit 3) x)),
    jsonb_build_object('code', 'challenges', 'winners', (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, user_id), 'value', wins) order by wins desc), '[]')
      from (select (jsonb_array_elements_text(winner -> 'users'))::uuid user_id, count(*) wins from challenges where closed_at >= a and closed_at < b and winner ? 'users'
        group by 1 order by 2 desc limit 3) x))
  ));
end $$;

-- ---------------------------------------------------------------- quotas et exposition
create or replace function predvibe_rpc.budget(p_action text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare cap int; v uuid := app.uid(); stamp timestamptz := clock_timestamp();
begin
  perform predvibe_rpc.require_session();
  cap := case p_action
    when 'messages' then 20 when 'invitations' then 12 when 'social' then 40
    when 'scores' then 60 when 'profil' then 15 when 'export' then 3
    when 'tickets' then 240 when 'registration' then 5 when 'quiz' then 20 when 'challenges' then 120 else 0 end;
  if cap = 0 then perform app.fail('FORBIDDEN',403); end if;
  insert into app.rpc_limits as b (user_id, action, since, hits)
    values (v, p_action, stamp, 1)
    on conflict (user_id,action) do update set
      since = case when b.since <= stamp - interval '1 minute' then stamp else b.since end,
      hits = case when b.since <= stamp - interval '1 minute' then 1 else b.hits + 1 end
    where b.hits < cap or b.since <= stamp - interval '1 minute';
  if not found then perform app.fail('RATE_LIMIT',429); end if;
end $$;

-- Fonctions publiques : lectures sans quota (rechargées chaque minute), écritures avec quota.
create function public.list_challenges(p_kind text default null) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.list_challenges(p_kind); end;
create function public.get_challenge(p_id uuid) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.get_challenge(p_id); end;
create function public.create_challenge(p_kind text, p_name text, p_description text, p_visibility text, p_sports text[], p_competitions int[], p_weeks int, p_rules jsonb default '{}') returns jsonb
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('invitations'); select predvibe_rpc.create_challenge(p_kind, p_name, p_description, p_visibility, p_sports, p_competitions, p_weeks, p_rules); end;
create function public.join_challenge(p_id uuid default null, p_code text default null, p_team int default null) returns jsonb language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('invitations'); select predvibe_rpc.join_challenge(p_id, p_code, p_team); end;
create function public.challenge_pick(p_challenge uuid, p_fixture uuid, p_side text default null, p_home int default null, p_away int default null) returns jsonb
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('challenges'); select predvibe_rpc.challenge_pick(p_challenge, p_fixture, p_side, p_home, p_away); end;
create function public.predict_answer(p_question bigint, p_choice int) returns jsonb language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('challenges'); select predvibe_rpc.predict_answer(p_question, p_choice); end;
create function public.match_room(p_fixture uuid) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.match_room(p_fixture); end;
create function public.post_match_message(p_fixture uuid, p_body text) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('messages'); select predvibe_rpc.post_match_message(p_fixture, p_body); end;
create function public.delete_match_message(p_id bigint) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('messages'); select predvibe_rpc.delete_match_message(p_id); end;
create function public.react_match(p_fixture uuid, p_emoji text) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('social'); select predvibe_rpc.react_match(p_fixture, p_emoji); end;
create function public.update_squad_identity(p_squad uuid, p_emblem text, p_color text, p_join_policy text) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('social'); select predvibe_rpc.update_squad_identity(p_squad, p_emblem, p_color, p_join_policy); end;
create function public.squad_requests(p_squad uuid) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.squad_requests(p_squad); end;
create function public.decide_join(p_squad uuid, p_user uuid, p_accept boolean) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('invitations'); select predvibe_rpc.decide_join(p_squad, p_user, p_accept); end;
create function public.squad_honours(p_squad uuid) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.squad_honours(p_squad); end;
create function public.nation_leaderboard() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.nation_leaderboard(); end;
create function public.vibe_awards(p_year int default null) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.vibe_awards(p_year); end;
create function public.admin_create_challenge(p_kind text, p_name text, p_description text, p_sports text[], p_competitions int[], p_starts timestamptz, p_ends timestamptz, p_reason text) returns jsonb
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_create_challenge(p_kind, p_name, p_description, p_sports, p_competitions, p_starts, p_ends, p_reason); end;
create function public.admin_challenges() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_challenges(); end;
create function public.admin_add_question(p_challenge uuid, p_fr text, p_en text, p_options jsonb, p_closes timestamptz, p_points int) returns bigint
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_add_question(p_challenge, p_fr, p_en, p_options, p_closes, p_points); end;
create function public.admin_resolve_question(p_question bigint, p_answer int, p_reason text) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_resolve_question(p_question, p_answer, p_reason); end;
create function public.admin_hide_match_message(p_id bigint, p_reason text) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_hide_match_message(p_id, p_reason); end;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where (n.nspname = 'predvibe_rpc' and p.proname in ('list_challenges', 'get_challenge', 'battle_scores', 'create_challenge', 'join_challenge', 'challenge_pick',
          'predict_answer', 'admin_create_challenge', 'admin_challenges', 'admin_add_question', 'admin_resolve_question', 'match_room', 'post_match_message',
          'delete_match_message', 'react_match', 'admin_hide_match_message', 'update_squad_identity', 'join_public', 'squad_requests', 'decide_join',
          'squad_honours', 'nation_leaderboard', 'vibe_awards', 'budget'))
        or (n.nspname = 'public' and p.proname in ('list_challenges', 'get_challenge', 'create_challenge', 'join_challenge', 'challenge_pick', 'predict_answer',
          'match_room', 'post_match_message', 'delete_match_message', 'react_match', 'update_squad_identity', 'squad_requests', 'decide_join', 'squad_honours',
          'nation_leaderboard', 'vibe_awards', 'admin_create_challenge', 'admin_challenges', 'admin_add_question', 'admin_resolve_question', 'admin_hide_match_message')) loop
    execute format('revoke all on function %s from public, anon, service_role', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
revoke all on function app.settle_challenges(), app.challenge_round(app.challenges, timestamptz), app.challenge_fixture_ok(app.challenges, app.fixtures),
  app.challenge_json(app.challenges, uuid), app.new_challenge_code() from public, anon, authenticated;
