-- PredVibe : tables. Tout vit dans le schéma privé "app" ; les clients ne voient que les fonctions de "public".
create schema app;

create function app.fail(p_code text, p_http int default 422, p_detail text default '') returns void
language plpgsql as $$
begin
  -- PostgREST traduit SQLSTATE PTxyz en statut HTTP xyz.
  raise exception using message = p_code, errcode = 'PT' || p_http, detail = p_detail;
end $$;

create table app.profiles (
  id uuid primary key references auth.users on delete cascade,
  pseudo text not null check (pseudo ~ '^[[:alnum:]_.-]{3,20}$'),
  pseudo_key text generated always as (lower(pseudo)) stored unique,
  locale text not null default 'fr' check (locale in ('fr', 'en')),
  country text not null default 'CM' check (country ~ '^[A-Z]{2}$'),
  visibility text not null default 'friends' check (visibility in ('private', 'friends', 'public')),
  share_activity boolean not null default false,
  balance bigint not null default 0,
  xp int not null default 0 check (xp >= 0),
  fav_competitions int[] not null default '{}',
  fav_fixtures uuid[] not null default '{}',
  status text not null default 'active' check (status in ('active', 'suspended')),
  daily_limit int not null default 2000 check (daily_limit between 100 and 2000),
  paused_until timestamptz,
  notif jsonb not null default '{"invite":true,"result":true,"weekly":true,"friend":true}',
  adult_confirmed_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index on app.profiles (country);

create table app.consents (
  user_id uuid not null references app.profiles on delete cascade,
  document text not null,
  version text not null,
  accepted_at timestamptz not null default now(),
  primary key (user_id, document, version)
);

-- Registres : on ajoute, on ne modifie jamais. profiles.balance et profiles.xp en sont la somme.
create table app.ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references app.profiles on delete cascade,
  kind text not null check (kind in ('welcome','weekly','stake','payout','refund','correction','level','grade','squad_win','manual')),
  delta bigint not null check (delta <> 0),
  source_id text,
  idempotency_key text not null unique,
  rule_version text not null default 'v1',
  created_at timestamptz not null default now()
);
create index on app.ledger (user_id, created_at desc);

create table app.xp_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references app.profiles on delete cascade,
  kind text not null check (kind in ('onboarding','pick','exact','trophy','squad')),
  delta int not null check (delta <> 0),
  source_id text,
  event_key text not null unique,
  created_at timestamptz not null default now()
);
create index on app.xp_ledger (user_id, kind, created_at);

-- ---------------------------------------------------------------- sources
-- TEST : utilisable en pilote seulement. APPROVED : droits vérifiés. BLOCKED : jamais interrogée.
create table app.providers (
  code text primary key,
  name text not null,
  status text not null default 'TEST' check (status in ('TEST','APPROVED','BLOCKED')),
  daily_quota int check (daily_quota > 0),
  used_on date not null default current_date,
  used int not null default 0,
  needs_key boolean not null,
  licence text not null,
  attribution text not null,
  url text not null,
  note text not null default '',
  last_ok timestamptz,
  last_error text,
  state jsonb not null default '{}'
);
insert into app.providers (code, name, status, daily_quota, needs_key, licence, attribution, url, note) values
  ('thesportsdb', 'TheSportsDB', 'TEST', null, false, 'Clé de développement gratuite ; abonnement demandé pour une app en store', 'TheSportsDB', 'https://www.thesportsdb.com',
   'Alimente le pilote. À remplacer par une source approuvée avant publication si l''abonnement est exclu.'),
  ('football-data', 'football-data.org', 'TEST', 5000, true, 'Plan gratuit, 12 compétitions, 10 appels par minute, scores différés', 'Football data provided by the Football-Data.org API', 'https://www.football-data.org',
   'Calendriers et scores différés. Jamais affichée comme du direct.'),
  ('openligadb', 'OpenLigaDB', 'APPROVED', 2000, false, 'ODbL 1.0 : attribution, partage à l''identique de la base', 'OpenLigaDB (ODbL 1.0)', 'https://www.openligadb.de',
   'Scores communautaires, surtout football allemand. Aucune garantie de fraîcheur.'),
  ('api-football', 'API-Football', 'TEST', 100, true, 'Plan gratuit : 100 appels par jour', 'API-Football', 'https://www.api-football.com', 'Direct groupé toutes les 5 minutes pendant les matchs.'),
  ('sportmonks', 'Sportmonks', 'TEST', 2000, true, 'Plan gratuit : 2 ligues (Écosse, Danemark)', 'Sportmonks', 'https://www.sportmonks.com', 'Direct des deux ligues gratuites.');

create table app.settings (key text primary key, value jsonb not null);
insert into app.settings values ('allow_test_sources', 'true'); -- passer à false à l'ouverture publique

-- model : poisson (football) ou normal ; sd_* : dispersion de l'écart et du total de points.
create table app.sports (
  code text primary key,
  name_fr text not null,
  name_en text not null,
  position int not null,
  model text not null check (model in ('poisson','normal')),
  has_draw boolean not null, -- faux : prolongation comprise, pas de marché « nul »
  sd_margin numeric,
  sd_total numeric,
  check (model = 'poisson' or (sd_margin > 0 and sd_total > 0))
);
insert into app.sports values
  ('football',   'Football',            'Football',          1, 'poisson', true,  null, null),
  ('basketball', 'Basketball',          'Basketball',        2, 'normal',  false, 12.5, 18),
  ('rugby',      'Rugby',               'Rugby',             3, 'normal',  true,  13,   13),
  ('handball',   'Handball',            'Handball',          4, 'normal',  true,  5.5,  7),
  ('hockey',     'Hockey sur glace',    'Ice hockey',        5, 'normal',  false, 2.6,  2.3),
  ('nfl',        'Football américain',  'American football', 6, 'normal',  false, 13,   13.5),
  ('baseball',   'Baseball',            'Baseball',          7, 'normal',  false, 4.4,  4.5);

create table app.competitions (
  id int generated always as identity primary key,
  sport text not null default 'football' references app.sports,
  source text not null default 'thesportsdb' references app.providers,
  source_id text not null,
  openliga text, -- raccourci OpenLigaDB pour le direct (bl1…)
  name text not null,
  country text not null,
  season text not null,
  rounds int not null check (rounds between 1 and 400),
  starts_on date not null,
  ends_on date not null,
  by_day boolean not null default false, -- sans journées numérotées (NBA, NHL) : la « journée » n est le n-ième jour de la saison
  priority int not null default 100,
  enabled boolean not null default true,
  unique (source, source_id),
  check (ends_on > starts_on and (not by_day or rounds = ends_on - starts_on + 1))
);

create table app.rounds (
  competition_id int not null references app.competitions on delete cascade,
  season text not null,
  round int not null,
  synced_at timestamptz,
  tried_at timestamptz,
  error text,
  primary key (competition_id, season, round)
);

create table app.teams (
  id int generated always as identity primary key,
  source text not null default 'thesportsdb' references app.providers,
  source_id text not null,
  name text not null,   -- nom de la source, réécrit à chaque synchronisation
  label text,           -- nom choisi par l'administration, prioritaire
  unique (source, source_id)
);
create index on app.competitions (sport);

create table app.fixtures (
  id uuid primary key default gen_random_uuid(),
  competition_id int not null references app.competitions on delete cascade,
  season text not null,
  round int not null,
  source text not null default 'thesportsdb' references app.providers,
  provider_id text not null,
  home_id int not null references app.teams,
  away_id int not null references app.teams,
  venue text,
  kickoff timestamptz not null,
  status text not null default 'scheduled'
    check (status in ('scheduled','live','finished','postponed','interrupted','cancelled')),
  home_score int check (home_score between 0 and 300),
  away_score int check (away_score between 0 and 300),
  result_version int not null default 0,
  settled_version int not null default 0,
  suspended boolean not null default false,
  hidden boolean not null default false,
  review text,
  odds_id bigint,
  updated_at timestamptz not null default now(),
  unique (source, provider_id),
  check (status <> 'finished' or (home_score is not null and away_score is not null))
);
create index on app.fixtures (kickoff);
create index on app.fixtures (competition_id, season, status);
create index on app.fixtures (home_id);
create index on app.fixtures (away_id);
create index fixtures_to_settle on app.fixtures (id) where settled_version < result_version;

create table app.odds (
  id bigint generated always as identity primary key,
  fixture_id uuid not null references app.fixtures on delete cascade,
  model text not null,
  lambda_home numeric(6,3) not null,
  lambda_away numeric(6,3) not null,
  factors jsonb not null,
  created_at timestamptz not null default now()
);
create index on app.odds (fixture_id);
alter table app.fixtures add foreign key (odds_id) references app.odds;

create table app.tickets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references app.profiles on delete cascade,
  stake int not null check (stake between 100 and 1000),
  factor numeric(8,4) not null check (factor between 1 and 20),
  status text not null default 'pending' check (status in ('pending','won','lost','void')),
  payout bigint not null default 0,
  version int not null default 0,
  idempotency_key uuid not null,
  payload_hash text not null,
  created_at timestamptz not null default now(),
  settled_at timestamptz,
  unique (user_id, idempotency_key)
);
create index on app.tickets (user_id, created_at desc);
create index on app.tickets (status);

create table app.selections (
  ticket_id uuid not null references app.tickets on delete cascade,
  fixture_id uuid not null references app.fixtures,
  key text not null,
  factor numeric(5,2) not null,
  odds_id bigint not null references app.odds,
  status text not null default 'pending' check (status in ('pending','won','lost','void')),
  primary key (ticket_id, fixture_id)
);
create index on app.selections (fixture_id, status);

create table app.seasons (
  id int generated always as identity primary key,
  starts_at timestamptz not null unique,
  ends_at timestamptz not null,
  closed_at timestamptz
);

create table app.ranked_fixtures (
  fixture_id uuid primary key references app.fixtures on delete cascade,
  season_id int not null references app.seasons on delete cascade,
  matchday int not null check (matchday between 1 and 8)
);
create index on app.ranked_fixtures (season_id, matchday);

create table app.picks (
  user_id uuid not null references app.profiles on delete cascade,
  fixture_id uuid not null references app.ranked_fixtures on delete cascade,
  home int not null check (home between 0 and 20),
  away int not null check (away between 0 and 20),
  version int not null default 1,
  points int,
  hit boolean,
  exact boolean,
  updated_at timestamptz not null default now(),
  primary key (user_id, fixture_id)
);
create index on app.picks (fixture_id);

create table app.season_ranks (
  season_id int not null references app.seasons on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  rank int not null,
  points int not null,
  exacts int not null,
  tier text,
  primary key (season_id, user_id)
);
create index on app.season_ranks (user_id);

create table app.trophies (
  user_id uuid not null references app.profiles on delete cascade,
  code text not null check (code in ('analyst','sniper','captain','champion','fairplay','explorer')),
  earned_at timestamptz not null default now(),
  primary key (user_id, code)
);

create table app.squads (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references app.profiles on delete set null,
  kind text not null check (kind in ('squad','duel','cup')),
  name text not null check (char_length(name) between 3 and 40),
  description text not null default '' check (char_length(description) <= 280),
  visibility text not null default 'private' check (visibility in ('private','public')),
  capacity int not null check (capacity between 2 and 100),
  late_join boolean not null default true,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  closed_at timestamptz,
  cancelled boolean not null default false,
  winner_id uuid references app.profiles on delete set null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index on app.squads (owner_id);
create index on app.squads (winner_id);
create index squads_open on app.squads (ends_at) where closed_at is null;

create table app.members (
  squad_id uuid not null references app.squads on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member')),
  joined_at timestamptz not null default now(),
  banned boolean not null default false,
  primary key (squad_id, user_id)
);
create index on app.members (user_id);

create table app.squad_fixtures (
  squad_id uuid not null references app.squads on delete cascade,
  fixture_id uuid not null references app.ranked_fixtures on delete cascade,
  primary key (squad_id, fixture_id)
);
create index on app.squad_fixtures (fixture_id);

create table app.cup_ties (
  squad_id uuid not null references app.squads on delete cascade,
  round int not null,
  slot int not null,
  a uuid references app.profiles on delete set null,
  b uuid references app.profiles on delete set null,
  winner uuid references app.profiles on delete set null,
  done boolean not null default false,
  primary key (squad_id, round, slot)
);
create index on app.cup_ties (a);
create index on app.cup_ties (b);
create index on app.cup_ties (winner);

create table app.invites (
  code_hash text primary key,
  squad_id uuid not null references app.squads on delete cascade,
  created_by uuid references app.profiles on delete cascade,
  expires_at timestamptz not null default now() + interval '7 days',
  revoked boolean not null default false
);
create index on app.invites (squad_id);
create index on app.invites (created_by);

create table app.messages (
  id bigint generated always as identity primary key,
  squad_id uuid not null references app.squads on delete cascade,
  user_id uuid not null references app.profiles on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create index on app.messages (squad_id, id desc);
create index on app.messages (user_id);

create table app.friendships (
  a uuid not null references app.profiles on delete cascade, -- demandeur
  b uuid not null references app.profiles on delete cascade,
  accepted boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (a, b),
  check (a <> b)
);
create index on app.friendships (b);
create unique index friendships_pair on app.friendships (least(a, b), greatest(a, b));

create table app.blocks (
  blocker uuid not null references app.profiles on delete cascade,
  blocked uuid not null references app.profiles on delete cascade,
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
create index on app.blocks (blocked);

create table app.reactions (
  user_id uuid not null references app.profiles on delete cascade,
  item text not null,
  primary key (user_id, item)
);
create index on app.reactions (item);

create table app.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references app.profiles on delete cascade,
  kind text not null,
  payload jsonb not null default '{}',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index on app.notifications (user_id, id desc);

create table app.reports (
  id bigint generated always as identity primary key,
  reporter_id uuid references app.profiles on delete set null,
  target_type text not null check (target_type in ('user','message','squad')),
  target_id text not null,
  reason text not null check (char_length(reason) between 3 and 500),
  evidence text,
  status text not null default 'open' check (status in ('open','dismissed','actioned')),
  created_at timestamptz not null default now()
);
create index on app.reports (reporter_id);
create index on app.reports (status);

create table app.staff (
  user_id uuid primary key references auth.users on delete cascade,
  role text not null check (role in ('support','moderator','operator','validator','superadmin'))
);

create table app.change_requests (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('result','cancel','ledger')),
  payload jsonb not null,
  reason text not null,
  requested_by uuid references auth.users on delete set null, -- null : demande automatique
  decided_by uuid references auth.users on delete set null,
  status text not null default 'open' check (status in ('open','approved','rejected')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  check (decided_by is null or decided_by is distinct from requested_by)
);
create index on app.change_requests (status);
create index on app.change_requests (requested_by);
create index on app.change_requests (decided_by);

create table app.audit (
  id bigint generated always as identity primary key,
  actor uuid,
  action text not null,
  target text,
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);

create table app.throttle (
  user_id uuid not null references app.profiles on delete cascade,
  action text not null,
  at timestamptz not null default now()
);
create index on app.throttle (user_id, action, at);

create table app.jobs (key text primary key, done_at timestamptz not null default now());

-- Défense en profondeur : RLS activée sans politique, donc aucun accès direct possible.
do $$ declare t record; begin
  for t in select tablename from pg_tables where schemaname = 'app' loop
    execute format('alter table app.%I enable row level security', t.tablename);
  end loop;
end $$;
revoke all on schema app from public;

-- Dix grands championnats, Ligue des champions et sports d'équipe. La suite se gère dans le back-office.
insert into app.competitions (sport, source_id, name, country, season, rounds, priority, starts_on, ends_on, by_day, enabled) values
  ('football', '4328', 'Premier League', 'Angleterre', '2026-2027', 38, 10, '2026-08-20', '2027-05-30', false, true),
  ('football', '4335', 'La Liga', 'Espagne', '2026-2027', 38, 20, '2026-08-15', '2027-05-30', false, true),
  ('football', '4332', 'Serie A', 'Italie', '2026-2027', 38, 30, '2026-08-22', '2027-05-30', false, true),
  ('football', '4331', 'Bundesliga', 'Allemagne', '2026-2027', 34, 40, '2026-08-28', '2027-05-22', false, true),
  ('football', '4334', 'Ligue 1', 'France', '2026-2027', 34, 50, '2026-08-21', '2027-05-29', false, true),
  ('football', '4480', 'Champions League', 'Europe', '2026-2027', 8, 55, '2026-09-08', '2027-01-27', false, true),
  ('football', '4344', 'Primeira Liga', 'Portugal', '2026-2027', 34, 60, '2026-08-08', '2027-05-16', false, true),
  ('football', '4337', 'Eredivisie', 'Pays-Bas', '2026-2027', 34, 70, '2026-08-07', '2027-05-23', false, true),
  ('football', '4339', 'Süper Lig', 'Turquie', '2026-2027', 34, 80, '2026-08-14', '2027-05-23', false, true),
  ('football', '4338', 'Pro League', 'Belgique', '2026-2027', 34, 90, '2026-08-01', '2027-05-23', false, true),
  ('football', '4351', 'Brasileirão', 'Brésil', '2027', 38, 100, '2027-01-28', '2027-12-05', false, true),
  ('football', '4668', 'Saudi Pro League', 'Arabie saoudite', '2026-2027', 34, 110, '2026-08-13', '2027-05-27', false, false),
  ('basketball', '4387', 'NBA', 'États-Unis', '2026-2027', 174, 10, '2026-10-20', '2027-04-11', true, true),
  ('basketball', '4546', 'EuroLeague', 'Europe', '2026-2027', 38, 20, '2026-09-29', '2027-04-16', false, true),
  ('rugby', '4430', 'Top 14', 'France', '2026-2027', 26, 10, '2026-09-05', '2027-06-05', false, true),
  ('handball', '4533', 'Handball-Bundesliga', 'Allemagne', '2026-2027', 34, 10, '2026-08-27', '2027-06-06', false, true),
  ('handball', '4536', 'Starligue', 'France', '2026-2027', 30, 20, '2026-09-04', '2027-06-04', false, true),
  ('hockey', '4380', 'NHL', 'Amérique du Nord', '2026-2027', 192, 10, '2026-10-06', '2027-04-15', true, true),
  ('nfl', '4391', 'NFL', 'États-Unis', '2026', 18, 10, '2026-09-10', '2027-01-10', false, true),
  ('baseball', '4424', 'MLB', 'États-Unis', '2027', 188, 10, '2027-03-25', '2027-09-28', true, false);
update app.competitions set openliga = 'bl1' where source_id = '4331';
insert into app.rounds (competition_id, season, round)
  select id, season, generate_series(1, rounds) from app.competitions;
