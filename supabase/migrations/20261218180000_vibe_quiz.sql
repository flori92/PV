create table app.quiz_questions (
  id int primary key,
  sport text not null,
  question_fr text not null,
  question_en text not null,
  choices_fr jsonb not null check (jsonb_typeof(choices_fr) = 'array' and jsonb_array_length(choices_fr) = 4),
  choices_en jsonb not null check (jsonb_typeof(choices_en) = 'array' and jsonb_array_length(choices_en) = 4),
  answer int not null check (answer between 0 and 3),
  explanation_fr text not null,
  explanation_en text not null
);
alter table app.quiz_questions enable row level security;
revoke all on app.quiz_questions from public, anon, authenticated, service_role;

insert into app.quiz_questions
  (id, sport, question_fr, question_en, choices_fr, choices_en, answer, explanation_fr, explanation_en)
values
  (1, 'football', 'Combien de joueurs une équipe aligne-t-elle au début d’un match de football ?', 'How many players does a football team start with on the pitch?',
   '["9","10","11","12"]', '["9","10","11","12"]', 2, 'Une équipe compte onze joueurs sur le terrain, gardien compris.', 'A team has eleven players on the pitch, including the goalkeeper.'),
  (2, 'basketball', 'Combien de joueurs d’une même équipe jouent simultanément sur un terrain de basket ?', 'How many players from one team are on court at a time in basketball?',
   '["4","5","6","7"]', '["4","5","6","7"]', 1, 'Le basket se joue à cinq contre cinq sur le terrain.', 'Basketball is played five against five on court.'),
  (3, 'volleyball', 'Combien de joueurs d’une équipe sont sur le terrain en volley en salle ?', 'How many players from one team are on court in indoor volleyball?',
   '["5","6","7","8"]', '["5","6","7","8"]', 1, 'Une équipe de volley en salle aligne six joueurs.', 'An indoor volleyball team has six players on court.'),
  (4, 'rugby', 'Combien de joueurs composent une équipe de rugby à XV ?', 'How many players are in a rugby union team?',
   '["13","15","7","11"]', '["13","15","7","11"]', 1, 'Le rugby à XV oppose deux équipes de quinze joueurs.', 'Rugby union is played by two teams of fifteen.'),
  (5, 'handball', 'Combien de joueurs d’une équipe sont sur le terrain en handball, gardien compris ?', 'How many players from one handball team are on court, including the goalkeeper?',
   '["6","7","8","9"]', '["6","7","8","9"]', 1, 'Une équipe de handball aligne sept joueurs, gardien compris.', 'A handball team has seven players on court, including the goalkeeper.'),
  (6, 'hockey', 'Combien de joueurs d’une équipe de hockey sur glace sont sur la glace, gardien compris ?', 'How many players from one ice hockey team are on the ice, including the goalie?',
   '["5","6","7","8"]', '["5","6","7","8"]', 1, 'En situation normale, six joueurs sont sur la glace, gardien compris.', 'In a standard situation, six players are on the ice, including the goalie.'),
  (7, 'baseball', 'Combien de bases un coureur doit-il toucher pour compléter un tour au baseball ?', 'How many bases must a runner touch to complete a run in baseball?',
   '["3","4","5","6"]', '["3","4","5","6"]', 1, 'Le parcours passe par les trois bases puis le marbre, soit quatre étapes.', 'The runner goes around three bases and returns to home plate: four steps.'),
  (8, 'badminton', 'À combien de points se joue normalement un set de badminton ?', 'How many points are needed to win a standard badminton game?',
   '["15","21","25","30"]', '["15","21","25","30"]', 1, 'Un set se joue à 21 points, avec deux points d’écart, dans la limite de 30.', 'A game is played to 21, with a two-point lead, up to a 30-point cap.'),
  (9, 'table_tennis', 'À combien de points se joue normalement une manche de tennis de table ?', 'How many points are needed to win a standard table tennis game?',
   '["9","11","15","21"]', '["9","11","15","21"]', 1, 'Une manche se joue à 11 points, avec deux points d’écart.', 'A game is played to 11 points, with a two-point lead.'),
  (10, 'football', 'À quelle distance du but se trouve le point de penalty au football ?', 'How far is the penalty mark from the goal line in football?',
   '["9 m","10 m","11 m","12 m"]', '["9 m","10 m","11 m","12 m"]', 2, 'Le point de penalty se trouve à onze mètres de la ligne de but.', 'The penalty mark is eleven metres from the goal line.'),
  (11, 'football', 'Quelle est la durée réglementaire d’un match de football, hors arrêts de jeu et prolongation ?', 'How long is regulation time in a football match, excluding stoppage time and extra time?',
   '["60 minutes","80 minutes","90 minutes","120 minutes"]', '["60 minutes","80 minutes","90 minutes","120 minutes"]', 2, 'Le temps réglementaire est de deux périodes de 45 minutes.', 'Regulation time consists of two 45-minute halves.'),
  (12, 'nfl', 'Combien de points vaut un touchdown au football américain, avant la tentative de conversion ?', 'How many points is a touchdown worth in American football, before the conversion attempt?',
   '["3","6","7","9"]', '["3","6","7","9"]', 1, 'Un touchdown vaut six points ; la conversion est jouée ensuite.', 'A touchdown is worth six points; the conversion is attempted afterward.'),
  (13, 'basketball', 'Combien de points vaut un lancer franc réussi au basket ?', 'How many points is a successful free throw worth in basketball?',
   '["1","2","3","4"]', '["1","2","3","4"]', 0, 'Un lancer franc réussi rapporte un point.', 'A successful free throw is worth one point.'),
  (14, 'rugby', 'Combien de points rapporte une transformation réussie en rugby à XV ?', 'How many points is a successful conversion worth in rugby union?',
   '["1","2","3","5"]', '["1","2","3","5"]', 1, 'Une transformation réussie rapporte deux points.', 'A successful conversion is worth two points.'),
  (15, 'football', 'À quel intervalle ont généralement lieu les Jeux olympiques d’été ?', 'How often are the Summer Olympic Games generally held?',
   '["2 ans","3 ans","4 ans","5 ans"]', '["2 years","3 years","4 years","5 years"]', 2, 'Les Jeux olympiques d’été ont lieu tous les quatre ans.', 'The Summer Olympic Games are held every four years.'),
  (16, 'athletics', 'Quelle est la distance officielle d’un marathon ?', 'What is the official distance of a marathon?',
   '["40 km","41,195 km","42,195 km","45 km"]', '["40 km","41.195 km","42.195 km","45 km"]', 2, 'La distance officielle est de 42,195 kilomètres.', 'The official distance is 42.195 kilometres.'),
  (17, 'volleyball', 'Combien de touches au maximum une équipe peut-elle effectuer avant de renvoyer le ballon, hors contre ?', 'How many touches may a team make before returning the ball, not counting a block?',
   '["2","3","4","5"]', '["2","3","4","5"]', 1, 'Une équipe a droit à trois touches, en plus d’un éventuel contre.', 'A team may make three touches, in addition to a possible block.'),
  (18, 'cricket', 'Combien de stumps composent un guichet de cricket ?', 'How many stumps make up a cricket wicket?',
   '["2","3","4","5"]', '["2","3","4","5"]', 1, 'Un guichet est constitué de trois stumps surmontés de deux bails.', 'A wicket consists of three stumps topped by two bails.'),
  (19, 'snooker', 'Combien de billes rouges y a-t-il au début d’une partie de snooker standard ?', 'How many red balls are there at the start of a standard snooker frame?',
   '["12","15","18","21"]', '["12","15","18","21"]', 1, 'Une partie standard commence avec quinze billes rouges.', 'A standard frame starts with fifteen red balls.'),
  (20, 'tennis', 'Au tennis, que signifie le score « love » ?', 'In tennis, what does the score “love” mean?',
   '["0","1","15","40"]', '["0","1","15","40"]', 0, '« Love » désigne un score nul dans le décompte des points.', '“Love” means zero in the point score.'),
  (21, 'hockey', 'Combien de périodes compte normalement un match de hockey sur glace ?', 'How many periods are in a standard ice hockey game?',
   '["2","3","4","5"]', '["2","3","4","5"]', 1, 'Un match standard comprend trois périodes.', 'A standard game has three periods.'),
  (22, 'football', 'Que signifie un carton jaune pour un joueur de football ?', 'What does a yellow card mean for a football player?',
   '["Un avertissement","Deux points","Un but","Une expulsion immédiate"]', '["A caution","Two points","A goal","An immediate dismissal"]', 0, 'Un carton jaune est un avertissement disciplinaire.', 'A yellow card is a disciplinary caution.'),
  (23, 'football', 'Que signifie un carton rouge pour un joueur de football ?', 'What does a red card mean for a football player?',
   '["Un avertissement","Un remplacement obligatoire","Un penalty","Une expulsion"]', '["A caution","A mandatory substitution","A penalty kick","A dismissal"]', 3, 'Le joueur est expulsé et ne peut pas être remplacé en match officiel.', 'The player is sent off and cannot be replaced in an official match.'),
  (24, 'badminton', 'Quel objet les joueurs frappent-ils au badminton ?', 'What do players hit in badminton?',
   '["Une balle en mousse","Un volant","Un palet","Un ballon ovale"]', '["A foam ball","A shuttlecock","A puck","An oval ball"]', 1, 'Le badminton se joue avec un volant.', 'Badminton is played with a shuttlecock.'),
  (25, 'baseball', 'Combien de manches compte normalement un match de baseball professionnel ?', 'How many innings are in a standard professional baseball game?',
   '["7","8","9","10"]', '["7","8","9","10"]', 2, 'Un match standard compte neuf manches, sauf prolongation en cas d’égalité.', 'A standard game has nine innings, with extra innings if the score is tied.');

create table app.quiz_attempts (
  user_id uuid not null references app.profiles(id) on delete cascade,
  week_start date not null,
  answers int[] not null check (cardinality(answers) = 5),
  score int not null check (score between 0 and 5),
  submitted_at timestamptz not null default now(),
  primary key (user_id, week_start)
);
create index on app.quiz_attempts (week_start, score desc, submitted_at);
alter table app.quiz_attempts enable row level security;
revoke all on app.quiz_attempts from public, anon, authenticated, service_role;

create function predvibe_rpc.quiz_question_ids(p_week date) returns int[]
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v_ids int[]; v_count int; v_offset int; v_result int[] := '{}'; i int;
begin
  select array_agg(id order by id) into v_ids from quiz_questions;
  v_count := cardinality(v_ids);
  if v_count < 5 then perform app.fail('QUIZ_UNAVAILABLE', 503); end if;
  v_offset := mod(((p_week - date '2024-01-01') / 7), v_count);
  for i in 0..4 loop
    v_result := array_append(v_result, v_ids[mod(v_offset + i, v_count) + 1]);
  end loop;
  return v_result;
end $$;

create function predvibe_rpc.vibe_quiz() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_week date := date_trunc('week', now() at time zone 'UTC')::date;
  v_ids int[];
  v_locale text;
  v_attempt quiz_attempts;
  v_questions jsonb;
  v_board jsonb;
begin
  v_ids := predvibe_rpc.quiz_question_ids(v_week);
  select locale into v_locale from profiles where id = v;
  select * into v_attempt from quiz_attempts where user_id = v and week_start = v_week;
  select jsonb_agg(jsonb_build_object(
      'id', q.id,
      'sport', q.sport,
      'question', case when v_locale = 'en' then q.question_en else q.question_fr end,
      'choices', case when v_locale = 'en' then q.choices_en else q.choices_fr end
    ) || case when v_attempt.user_id is null then '{}'::jsonb else jsonb_build_object(
      'selected_index', v_attempt.answers[pos.ordinality::int],
      'correct_index', q.answer,
      'correct', v_attempt.answers[pos.ordinality::int] = q.answer,
      'explanation', case when v_locale = 'en' then q.explanation_en else q.explanation_fr end
    ) end order by pos.ordinality)
    into v_questions
    from unnest(v_ids) with ordinality pos(id, ordinality)
    join quiz_questions q on q.id = pos.id;
  select coalesce(jsonb_agg(jsonb_build_object(
      'rank', board.rank,
      'user', jsonb_build_object('pseudo', board.pseudo),
      'score', board.score,
      'me', board.user_id = v
    ) order by board.rank), '[]'::jsonb)
    into v_board
    from (
      select rank() over (order by a.score desc, a.submitted_at asc) as rank,
        a.user_id, a.score, app.label(v, a.user_id) as pseudo,
        row_number() over (order by a.score desc, a.submitted_at asc, a.user_id) as position
      from quiz_attempts a
      where a.week_start = v_week and not app.blocked(v, a.user_id)
    ) board
    where board.position <= 10;
  return jsonb_build_object(
    'week_start', v_week,
    'ends_at', v_week + 7,
    'submitted', v_attempt.user_id is not null,
    'score', v_attempt.score,
    'questions', coalesce(v_questions, '[]'::jsonb),
    'leaderboard', v_board
  );
end $$;

create function predvibe_rpc.submit_vibe_quiz(p_answers int[]) returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_week date := date_trunc('week', now() at time zone 'UTC')::date;
  v_ids int[];
  v_score int;
begin
  if p_answers is null or array_lower(p_answers, 1) <> 1 or cardinality(p_answers) <> 5
    or array_position(p_answers, null) is not null
    or exists (select 1 from unnest(p_answers) answer where answer < 0 or answer > 3) then
    perform app.fail('INVALID_INPUT');
  end if;
  v_ids := predvibe_rpc.quiz_question_ids(v_week);
  select count(*) filter (where q.answer = p_answers[pos.ordinality::int])::int
    into v_score
    from unnest(v_ids) with ordinality pos(id, ordinality)
    join quiz_questions q on q.id = pos.id;
  insert into quiz_attempts (user_id, week_start, answers, score)
    values (v, v_week, p_answers, v_score)
    on conflict (user_id, week_start) do nothing;
  if not found then perform app.fail('QUIZ_ALREADY_SUBMITTED', 409); end if;
  return jsonb_build_object('score', v_score, 'submitted', true, 'week_start', v_week);
end $$;

create or replace function predvibe_rpc.budget(p_action text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare cap int; v uuid := app.uid(); stamp timestamptz := clock_timestamp();
begin
  perform predvibe_rpc.require_session();
  cap := case p_action
    when 'messages' then 20 when 'invitations' then 12 when 'social' then 40
    when 'scores' then 60 when 'profil' then 15 when 'export' then 3
    when 'tickets' then 240 when 'registration' then 5 when 'quiz' then 20 else 0 end;
  if cap = 0 then perform app.fail('FORBIDDEN',403); end if;
  insert into app.rpc_limits as b (user_id, action, since, hits)
    values (v, p_action, stamp, 1)
    on conflict (user_id,action) do update set
      since = case when b.since <= stamp - interval '1 minute' then stamp else b.since end,
      hits = case when b.since <= stamp - interval '1 minute' then 1 else b.hits + 1 end
    where b.hits < cap or b.since <= stamp - interval '1 minute';
  if not found then perform app.fail('RATE_LIMIT',429); end if;
end $$;
revoke all on function predvibe_rpc.quiz_question_ids(date), predvibe_rpc.vibe_quiz(), predvibe_rpc.submit_vibe_quiz(int[]) from public, anon, authenticated, service_role;
grant execute on function predvibe_rpc.vibe_quiz(), predvibe_rpc.submit_vibe_quiz(int[]) to authenticated;

create function public.vibe_quiz() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.vibe_quiz();
end;

create function public.submit_vibe_quiz(p_answers int[]) returns jsonb
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('quiz');
  select predvibe_rpc.submit_vibe_quiz(p_answers);
end;

revoke all on function public.vibe_quiz(), public.submit_vibe_quiz(int[]) from public, anon, service_role;
grant execute on function public.vibe_quiz(), public.submit_vibe_quiz(int[]) to authenticated;
