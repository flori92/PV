-- VibeQuiz en échelle : 15 questions de plus en plus dures, minuteur tenu par le serveur, deux paliers, trois jokers.
-- Une partie par jour ; le meilleur score de la semaine fait le classement. Des points, jamais d'argent ni de jetons.
alter table app.quiz_questions add column level int not null default 1 check (level between 1 and 3);
update app.quiz_questions set level = 2 where id in (7, 8, 9, 18, 19, 20, 25);
insert into app.quiz_questions (id, level, sport, question_fr, question_en, choices_fr, choices_en, answer, explanation_fr, explanation_en) values
  (101, 1, 'football', 'Quel club joue ses matchs à domicile au Camp Nou ?', 'Which club plays its home matches at Camp Nou?', '["FC Barcelone", "Real Madrid", "Valence", "Séville"]', '["FC Barcelona", "Real Madrid", "Valencia", "Sevilla"]', 0, 'Le Camp Nou est le stade historique du FC Barcelone.', 'Camp Nou is the historic home of FC Barcelona.'),
  (102, 1, 'football', 'Quelle est la nationalité de Samuel Eto’o ?', 'What nationality is Samuel Eto’o?', '["Camerounaise", "Ivoirienne", "Sénégalaise", "Nigériane"]', '["Cameroonian", "Ivorian", "Senegalese", "Nigerian"]', 0, 'Samuel Eto’o a marqué l’histoire des Lions Indomptables du Cameroun.', 'Samuel Eto’o is a legend of Cameroon’s Indomitable Lions.'),
  (103, 1, 'olympics', 'Combien d’anneaux compte le drapeau olympique ?', 'How many rings are on the Olympic flag?', '["5", "4", "6", "7"]', '["5", "4", "6", "7"]', 0, 'Cinq anneaux entrelacés.', 'Five interlocking rings.'),
  (104, 1, 'tennis', 'Sur quelle surface se joue Roland-Garros ?', 'What surface is Roland-Garros played on?', '["Terre battue", "Gazon", "Moquette", "Dur"]', '["Clay", "Grass", "Carpet", "Hard court"]', 0, 'Roland-Garros est le tournoi du Grand Chelem sur terre battue.', 'Roland-Garros is the clay-court Grand Slam.'),
  (105, 1, 'cycling', 'Quelle est la couleur du maillot du leader du Tour de France ?', 'What colour is the Tour de France leader’s jersey?', '["Jaune", "Vert", "Rose", "Bleu"]', '["Yellow", "Green", "Pink", "Blue"]', 0, 'Le maillot jaune désigne le premier du classement général.', 'The yellow jersey is worn by the overall leader.'),
  (106, 1, 'football', 'Quel est le surnom de l’équipe du Cameroun ?', 'What is the nickname of Cameroon’s national team?', '["Les Lions Indomptables", "Les Éléphants", "Les Super Eagles", "Les Aigles de Carthage"]', '["The Indomitable Lions", "The Elephants", "The Super Eagles", "The Carthage Eagles"]', 0, 'Les Éléphants sont ivoiriens, les Super Eagles nigérians, les Aigles de Carthage tunisiens.', 'The Elephants are Ivorian, the Super Eagles Nigerian, the Carthage Eagles Tunisian.'),
  (107, 1, 'football', 'Qui peut toucher le ballon de la main dans sa surface de réparation ?', 'Who may handle the ball inside their own penalty area?', '["Le gardien", "Le capitaine", "Le libéro", "L’avant-centre"]', '["The goalkeeper", "The captain", "The sweeper", "The striker"]', 0, 'Seul le gardien le peut, et seulement dans sa surface.', 'Only the goalkeeper may, and only in that area.'),
  (108, 1, 'basketball', 'Combien de points vaut un panier marqué derrière la grande ligne ?', 'How many points is a basket from behind the arc worth?', '["3", "2", "1", "4"]', '["3", "2", "1", "4"]', 0, 'C’est le fameux tir à trois points.', 'That is the three-pointer.'),
  (109, 2, 'football', 'Quel pays a gagné la Coupe du monde 2018 ?', 'Which country won the 2018 World Cup?', '["France", "Croatie", "Belgique", "Angleterre"]', '["France", "Croatia", "Belgium", "England"]', 0, 'La France a battu la Croatie 4-2 en finale, à Moscou.', 'France beat Croatia 4-2 in the final in Moscow.'),
  (110, 2, 'football', 'Quel pays a gagné la Coupe du monde 2022 ?', 'Which country won the 2022 World Cup?', '["Argentine", "France", "Brésil", "Croatie"]', '["Argentina", "France", "Brazil", "Croatia"]', 0, 'L’Argentine a battu la France aux tirs au but, au Qatar.', 'Argentina beat France on penalties in Qatar.'),
  (111, 2, 'football', 'Quel pays a organisé la Coupe du monde 2010 ?', 'Which country hosted the 2010 World Cup?', '["Afrique du Sud", "Allemagne", "Brésil", "Corée du Sud"]', '["South Africa", "Germany", "Brazil", "South Korea"]', 0, 'C’était la première Coupe du monde sur le sol africain.', 'It was the first World Cup held in Africa.'),
  (112, 2, 'football', 'Quel pays a remporté la CAN disputée au Cameroun en 2022 ?', 'Which country won the Africa Cup of Nations played in Cameroon in 2022?', '["Sénégal", "Égypte", "Cameroun", "Burkina Faso"]', '["Senegal", "Egypt", "Cameroon", "Burkina Faso"]', 0, 'Le Sénégal a battu l’Égypte aux tirs au but.', 'Senegal beat Egypt on penalties.'),
  (113, 2, 'football', 'Quel pays a remporté la CAN disputée en Côte d’Ivoire en 2024 ?', 'Which country won the Africa Cup of Nations played in Ivory Coast in 2024?', '["Côte d’Ivoire", "Nigéria", "Afrique du Sud", "RD Congo"]', '["Ivory Coast", "Nigeria", "South Africa", "DR Congo"]', 0, 'Les Éléphants ont battu le Nigéria 2-1 en finale.', 'The Elephants beat Nigeria 2-1 in the final.'),
  (114, 2, 'football', 'Quelle équipe africaine a atteint les demi-finales de la Coupe du monde 2022 ?', 'Which African team reached the 2022 World Cup semi-finals?', '["Maroc", "Sénégal", "Ghana", "Tunisie"]', '["Morocco", "Senegal", "Ghana", "Tunisia"]', 0, 'Une première pour une équipe africaine.', 'A first for an African team.'),
  (115, 2, 'football', 'Combien d’équipes participaient à la Coupe du monde 2026 ?', 'How many teams played in the 2026 World Cup?', '["48", "32", "40", "64"]', '["48", "32", "40", "64"]', 0, 'Le tournoi est passé de 32 à 48 équipes.', 'The tournament grew from 32 to 48 teams.'),
  (116, 2, 'football', 'Quel pays a gagné l’Euro 2016 ?', 'Which country won Euro 2016?', '["Portugal", "France", "Allemagne", "Pays de Galles"]', '["Portugal", "France", "Germany", "Wales"]', 0, 'Le Portugal a battu la France 1-0 après prolongation.', 'Portugal beat France 1-0 after extra time.'),
  (117, 2, 'football', 'Quel club a créé la surprise en devenant champion d’Angleterre en 2016 ?', 'Which club stunned everyone by winning the English title in 2016?', '["Leicester City", "Southampton", "Everton", "West Ham"]', '["Leicester City", "Southampton", "Everton", "West Ham"]', 0, 'Leicester avait lutté pour le maintien la saison précédente.', 'Leicester had fought relegation the season before.'),
  (118, 2, 'football', 'Quel était le score de la finale de la Coupe du monde 1998 ?', 'What was the score of the 1998 World Cup final?', '["France 3-0 Brésil", "France 2-1 Brésil", "France 1-0 Brésil", "France 4-2 Brésil"]', '["France 3-0 Brazil", "France 2-1 Brazil", "France 1-0 Brazil", "France 4-2 Brazil"]', 0, 'Doublé de Zidane, puis but de Petit.', 'Two goals from Zidane, then one from Petit.'),
  (119, 2, 'football', 'Lors de quelle Coupe du monde Maradona a-t-il marqué de la « main de Dieu » ?', 'At which World Cup did Maradona score with the “Hand of God”?', '["1986", "1982", "1990", "1994"]', '["1986", "1982", "1990", "1994"]', 0, 'C’était en quart de finale contre l’Angleterre, au Mexique.', 'It was the quarter-final against England, in Mexico.'),
  (120, 2, 'basketball', 'Combien dure un quart-temps en NBA ?', 'How long is an NBA quarter?', '["12 minutes", "10 minutes", "15 minutes", "20 minutes"]', '["12 minutes", "10 minutes", "15 minutes", "20 minutes"]', 0, 'Quatre périodes de 12 minutes, contre 10 dans les règles FIBA.', 'Four 12-minute quarters, against 10 under FIBA rules.'),
  (121, 2, 'basketball', 'À quelle hauteur se trouve l’anneau de basket ?', 'How high is a basketball hoop?', '["3,05 m", "2,75 m", "3,25 m", "3,50 m"]', '["3.05 m", "2.75 m", "3.25 m", "3.50 m"]', 0, 'Soit dix pieds.', 'That is ten feet.'),
  (122, 2, 'basketball', 'De combien de secondes une équipe dispose-t-elle pour tirer en NBA ?', 'How many seconds does an NBA team have to shoot?', '["24", "30", "20", "35"]', '["24", "30", "20", "35"]', 0, 'L’horloge des tirs affiche 24 secondes.', 'The shot clock starts at 24 seconds.'),
  (123, 2, 'rugby', 'Combien de points vaut un essai en rugby à XV ?', 'How many points is a try worth in rugby union?', '["5", "3", "4", "7"]', '["5", "3", "4", "7"]', 0, 'Cinq points, sept avec la transformation.', 'Five points, seven with the conversion.'),
  (124, 2, 'handball', 'Quelle est la durée d’un match de handball chez les adultes ?', 'How long is an adult handball match?', '["2 × 30 minutes", "2 × 25 minutes", "2 × 35 minutes", "4 × 15 minutes"]', '["2 × 30 minutes", "2 × 25 minutes", "2 × 35 minutes", "4 × 15 minutes"]', 0, 'Deux mi-temps de 30 minutes.', 'Two 30-minute halves.'),
  (125, 2, 'volleyball', 'En combien de points se joue le cinquième set au volley en salle ?', 'How many points is the fifth set of indoor volleyball played to?', '["15", "20", "21", "25"]', '["15", "20", "21", "25"]', 0, 'Quinze points, avec deux points d’écart.', 'Fifteen points, with a two-point lead.'),
  (126, 2, 'tennis', 'Combien de tournois composent le Grand Chelem ?', 'How many tournaments make up the Grand Slam?', '["4", "3", "5", "6"]', '["4", "3", "5", "6"]', 0, 'Open d’Australie, Roland-Garros, Wimbledon et US Open.', 'Australian Open, Roland-Garros, Wimbledon and US Open.'),
  (127, 2, 'athletics', 'Quel est le record du monde du 100 m d’Usain Bolt, établi en 2009 ?', 'What is Usain Bolt’s 100 m world record, set in 2009?', '["9,58 s", "9,63 s", "9,69 s", "9,72 s"]', '["9.58 s", "9.63 s", "9.69 s", "9.72 s"]', 0, 'Couru à Berlin, aux championnats du monde.', 'Run in Berlin at the World Championships.'),
  (128, 2, 'motorsport', 'Combien de points rapporte une victoire en Grand Prix de Formule 1 ?', 'How many points is a Formula 1 Grand Prix win worth?', '["25", "10", "18", "20"]', '["25", "10", "18", "20"]', 0, '25 points au vainqueur, 18 au deuxième.', '25 points for the winner, 18 for second place.'),
  (129, 2, 'swimming', 'Quelle est la longueur d’un bassin olympique ?', 'How long is an Olympic swimming pool?', '["50 m", "25 m", "75 m", "100 m"]', '["50 m", "25 m", "75 m", "100 m"]', 0, 'Cinquante mètres.', 'Fifty metres.'),
  (130, 2, 'cricket', 'Combien de lancers valables compte un over au cricket ?', 'How many legal deliveries are in a cricket over?', '["6", "4", "5", "8"]', '["6", "4", "5", "8"]', 0, 'Six lancers, puis on change de lanceur.', 'Six deliveries, then the bowler changes.'),
  (131, 2, 'snooker', 'Quel est le break maximum classique au snooker ?', 'What is the classic maximum break in snooker?', '["147", "100", "155", "180"]', '["147", "100", "155", "180"]', 0, 'Quinze rouges, quinze noires, puis toutes les couleurs.', 'Fifteen reds, fifteen blacks, then all the colours.'),
  (132, 2, 'basketball', 'Lors de quels Jeux olympiques la « Dream Team » américaine de basket est-elle née ?', 'At which Olympic Games did the US basketball “Dream Team” first play?', '["Barcelone 1992", "Séoul 1988", "Atlanta 1996", "Los Angeles 1984"]', '["Barcelona 1992", "Seoul 1988", "Atlanta 1996", "Los Angeles 1984"]', 0, 'Jordan, Magic Johnson et Larry Bird y jouaient ensemble.', 'Jordan, Magic Johnson and Larry Bird played together.'),
  (133, 3, 'football', 'Quel pays a organisé la première Coupe du monde, en 1930 ?', 'Which country hosted the first World Cup, in 1930?', '["Uruguay", "Brésil", "Italie", "Argentine"]', '["Uruguay", "Brazil", "Italy", "Argentina"]', 0, 'L’Uruguay l’a aussi gagnée.', 'Uruguay also won it.'),
  (134, 3, 'football', 'Combien de buts Just Fontaine a-t-il marqués à la Coupe du monde 1958 ?', 'How many goals did Just Fontaine score at the 1958 World Cup?', '["13", "9", "10", "11"]', '["13", "9", "10", "11"]', 0, 'Treize buts en six matchs.', 'Thirteen goals in six matches.'),
  (135, 3, 'football', 'En quelle année le Cameroun a-t-il atteint les quarts de finale de la Coupe du monde ?', 'In which year did Cameroon reach the World Cup quarter-finals?', '["1990", "1982", "1994", "2002"]', '["1990", "1982", "1994", "2002"]', 0, 'Une première pour l’Afrique, en Italie.', 'A first for Africa, in Italy.'),
  (136, 3, 'football', 'À quel âge Roger Milla a-t-il marqué à la Coupe du monde 1994 ?', 'How old was Roger Milla when he scored at the 1994 World Cup?', '["42 ans", "38 ans", "40 ans", "44 ans"]', '["42", "38", "40", "44"]', 0, 'Son but contre la Russie en a fait le plus vieux buteur du tournoi.', 'His goal against Russia made him the tournament’s oldest scorer.'),
  (137, 3, 'football', 'Où le Cameroun a-t-il gagné la médaille d’or olympique de football ?', 'Where did Cameroon win Olympic football gold?', '["Sydney 2000", "Atlanta 1996", "Athènes 2004", "Pékin 2008"]', '["Sydney 2000", "Atlanta 1996", "Athens 2004", "Beijing 2008"]', 0, 'Contre l’Espagne, aux tirs au but.', 'Against Spain, on penalties.'),
  (138, 3, 'football', 'Quel pays a gagné la première CAN, en 1957 ?', 'Which country won the first Africa Cup of Nations, in 1957?', '["Égypte", "Soudan", "Éthiopie", "Ghana"]', '["Egypt", "Sudan", "Ethiopia", "Ghana"]', 0, 'Trois équipes seulement y participaient.', 'Only three teams took part.'),
  (139, 3, 'football', 'Quel pays a remporté la CAN 2012 ?', 'Which country won the 2012 Africa Cup of Nations?', '["Zambie", "Côte d’Ivoire", "Ghana", "Mali"]', '["Zambia", "Ivory Coast", "Ghana", "Mali"]', 0, 'La Zambie a battu la Côte d’Ivoire aux tirs au but, à Libreville.', 'Zambia beat Ivory Coast on penalties in Libreville.'),
  (140, 3, 'football', 'Quel club a gagné la première Coupe d’Europe des clubs champions, en 1956 ?', 'Which club won the first European Cup, in 1956?', '["Real Madrid", "Reims", "AC Milan", "Benfica"]', '["Real Madrid", "Reims", "AC Milan", "Benfica"]', 0, 'Contre Reims, 4-3, à Paris.', 'Against Reims, 4-3, in Paris.'),
  (141, 3, 'football', 'En quelle année George Weah a-t-il reçu le Ballon d’Or ?', 'In which year did George Weah win the Ballon d’Or?', '["1995", "1993", "1997", "1999"]', '["1995", "1993", "1997", "1999"]', 0, 'Il reste le premier Africain à l’avoir gagné.', 'He was the first African to win it.'),
  (142, 3, 'football', 'Quel club José Mourinho entraînait-il lors de sa victoire en Ligue des champions 2004 ?', 'Which club did José Mourinho coach when he won the 2004 Champions League?', '["FC Porto", "Chelsea", "Inter Milan", "Benfica"]', '["FC Porto", "Chelsea", "Inter Milan", "Benfica"]', 0, 'Porto a battu Monaco 3-0 en finale.', 'Porto beat Monaco 3-0 in the final.'),
  (143, 3, 'football', 'Quelle est la largeur d’un but de football, entre les poteaux ?', 'How wide is a football goal, between the posts?', '["7,32 m", "6,50 m", "7,00 m", "8,00 m"]', '["7.32 m", "6.50 m", "7.00 m", "8.00 m"]', 0, '7,32 m de large sur 2,44 m de haut.', '7.32 m wide and 2.44 m high.'),
  (144, 3, 'football', 'Quelle équipe l’Algérie a-t-elle battue 2-1 à la Coupe du monde 1982 ?', 'Which team did Algeria beat 2-1 at the 1982 World Cup?', '["RFA", "Autriche", "Chili", "Italie"]', '["West Germany", "Austria", "Chile", "Italy"]', 0, 'L’un des plus grands exploits africains au Mondial.', 'One of Africa’s greatest World Cup upsets.'),
  (145, 3, 'basketball', 'Combien de points Wilt Chamberlain a-t-il marqués dans un même match NBA en 1962 ?', 'How many points did Wilt Chamberlain score in one NBA game in 1962?', '["100", "81", "92", "73"]', '["100", "81", "92", "73"]', 0, 'Le record tient toujours. Kobe Bryant en a marqué 81 en 2006.', 'The record still stands. Kobe Bryant scored 81 in 2006.'),
  (146, 3, 'athletics', 'Combien de médailles d’or Jesse Owens a-t-il gagnées aux Jeux de Berlin 1936 ?', 'How many gold medals did Jesse Owens win at the 1936 Berlin Games?', '["4", "2", "3", "5"]', '["4", "2", "3", "5"]', 0, '100 m, 200 m, longueur et relais 4 × 100 m.', '100 m, 200 m, long jump and 4 × 100 m relay.'),
  (147, 3, 'athletics', 'À quelle distance Bob Beamon a-t-il sauté en longueur à Mexico en 1968 ?', 'How far did Bob Beamon jump in Mexico City in 1968?', '["8,90 m", "8,35 m", "8,65 m", "8,95 m"]', '["8.90 m", "8.35 m", "8.65 m", "8.95 m"]', 0, 'Un record du monde qui a tenu près de 23 ans.', 'A world record that stood for almost 23 years.'),
  (148, 3, 'athletics', 'Dans quelle épreuve Françoise Mbango a-t-elle gagné deux titres olympiques ?', 'In which event did Françoise Mbango win two Olympic titles?', '["Triple saut", "Saut en longueur", "400 m haies", "Heptathlon"]', '["Triple jump", "Long jump", "400 m hurdles", "Heptathlon"]', 0, 'La Camerounaise a gagné à Athènes en 2004 et à Pékin en 2008.', 'The Cameroonian won in Athens in 2004 and Beijing in 2008.'),
  (149, 3, 'athletics', 'Quel coureur éthiopien a gagné le marathon olympique de 1960 pieds nus ?', 'Which Ethiopian won the 1960 Olympic marathon barefoot?', '["Abebe Bikila", "Haile Gebrselassie", "Kenenisa Bekele", "Mamo Wolde"]', '["Abebe Bikila", "Haile Gebrselassie", "Kenenisa Bekele", "Mamo Wolde"]', 0, 'C’était à Rome.', 'It was in Rome.'),
  (150, 3, 'athletics', 'Quel est le record du monde du saut en hauteur de Javier Sotomayor ?', 'What is Javier Sotomayor’s high jump world record?', '["2,45 m", "2,39 m", "2,41 m", "2,43 m"]', '["2.45 m", "2.39 m", "2.41 m", "2.43 m"]', 0, 'Établi en 1993.', 'Set in 1993.'),
  (151, 3, 'swimming', 'Combien de médailles d’or Michael Phelps a-t-il gagnées à Pékin en 2008 ?', 'How many gold medals did Michael Phelps win in Beijing in 2008?', '["8", "6", "7", "9"]', '["8", "6", "7", "9"]', 0, 'Huit courses, huit titres.', 'Eight events, eight titles.'),
  (152, 3, 'boxing', 'Dans quelle ville Mohamed Ali a-t-il battu George Foreman en 1974 ?', 'In which city did Muhammad Ali beat George Foreman in 1974?', '["Kinshasa", "Manille", "Las Vegas", "New York"]', '["Kinshasa", "Manila", "Las Vegas", "New York"]', 0, 'Le célèbre « combat dans la jungle ».', 'The famous “Rumble in the Jungle”.'),
  (153, 3, 'gymnastics', 'Quelle gymnaste a obtenu le premier 10 des Jeux olympiques, en 1976 ?', 'Which gymnast scored the first perfect 10 at the Olympics, in 1976?', '["Nadia Comaneci", "Olga Korbut", "Simone Biles", "Mary Lou Retton"]', '["Nadia Comaneci", "Olga Korbut", "Simone Biles", "Mary Lou Retton"]', 0, 'La Roumaine avait 14 ans, à Montréal.', 'The Romanian was 14, in Montreal.'),
  (154, 3, 'rugby', 'Quel pays a gagné la première Coupe du monde de rugby, en 1987 ?', 'Which country won the first Rugby World Cup, in 1987?', '["Nouvelle-Zélande", "Australie", "France", "Afrique du Sud"]', '["New Zealand", "Australia", "France", "South Africa"]', 0, 'Les All Blacks ont battu la France 29-9.', 'The All Blacks beat France 29-9.'),
  (155, 3, 'tennis', 'Quel était le score du dernier set d’Isner – Mahut à Wimbledon en 2010 ?', 'What was the final-set score of Isner v Mahut at Wimbledon in 2010?', '["70-68", "50-48", "26-24", "59-57"]', '["70-68", "50-48", "26-24", "59-57"]', 0, 'Le match a duré plus de onze heures, sur trois jours.', 'The match lasted over eleven hours, across three days.');

create table app.quiz_games (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references app.profiles on delete cascade,
  day date not null,
  -- Questions tirées au départ, réponses comprises : jamais renvoyées telles quelles au joueur.
  questions jsonb not null,
  spares jsonb not null,
  step int not null default 0 check (step between 0 and 15),
  status text not null default 'waiting' check (status in ('waiting', 'asking', 'won', 'lost', 'left')),
  deadline timestamptz,
  hidden int[] not null default '{}',
  jokers text[] not null default '{}',
  twice boolean not null default false,
  last jsonb,
  points int not null default 0,
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  unique (user_id, day)
);
create index quiz_games_week on app.quiz_games (day, points desc) where finished_at is not null;
alter table app.quiz_games enable row level security;
revoke all on app.quiz_games from public, anon, authenticated, service_role;
alter table app.xp_ledger drop constraint xp_ledger_kind_check;
alter table app.xp_ledger add constraint xp_ledger_kind_check check (kind in ('onboarding', 'pick', 'exact', 'trophy', 'squad', 'challenge', 'quiz'));

create function app.quiz_ladder() returns int[] language sql immutable set search_path = app, pg_temp as $$
  select array[100, 200, 300, 500, 1000, 2000, 4000, 8000, 16000, 32000, 64000, 125000, 250000, 500000, 1000000] $$;
create function app.quiz_seconds(p_step int) returns int language sql immutable set search_path = app, pg_temp as $$ select case when p_step < 5 then 20 when p_step < 10 then 30 else 45 end $$;

-- Choix mélangés : la bonne réponse n'est jamais à une place fixe.
create function app.quiz_pack(p_id text, p_sport text, p_fr text, p_en text, c_fr jsonb, c_en jsonb, p_answer int, x_fr text, x_en text) returns jsonb
language sql volatile set search_path = app, pg_temp as $$
  with o as (select i, row_number() over (order by random()) - 1 pos from generate_series(0, 3) i)
  select jsonb_build_object('id', p_id, 'sport', p_sport, 'fr', p_fr, 'en', p_en, 'cfr', jsonb_agg(c_fr -> i order by pos), 'cen', jsonb_agg(c_en -> i order by pos),
    'answer', (select pos from o where i = p_answer), 'xfr', x_fr, 'xen', x_en) from o $$;

-- Questions tirées de vrais résultats : toujours nouvelles, jamais inventées.
create function app.quiz_results(p_count int, p_from interval, p_to interval) returns jsonb language plpgsql volatile set search_path = app, pg_temp as $$
declare r record; o jsonb := '[]'; w jsonb; d text;
begin
  for r in select f.id, coalesce(h.label, h.name) home, coalesce(a.label, a.name) away, f.home_score hs, f.away_score sa, f.kickoff, c.name comp
      from fixtures f join competitions c on c.id = f.competition_id join teams h on h.id = f.home_id join teams a on a.id = f.away_id
      where f.status = 'finished' and f.home_score is not null and f.away_score is not null and not f.hidden and c.enabled and c.sport = 'football'
        and c.name in ('Premier League', 'La Liga', 'Serie A', 'Bundesliga', 'Ligue 1', 'Champions League') and f.kickoff between now() - p_from and now() - p_to
      order by random() limit p_count loop
    select jsonb_agg(s) into w from (select s from (
      select distinct x || '-' || y s from (values (r.hs + 1, r.sa), (r.hs, r.sa + 1), (r.sa, r.hs), (r.hs + 1, r.sa + 1), (greatest(r.hs - 1, 0), r.sa), (r.hs + 2, r.sa)) v(x, y)) u
      where s <> r.hs || '-' || r.sa order by random() limit 3) z;
    w := jsonb_build_array(r.hs || '-' || r.sa) || w;
    d := to_char(r.kickoff at time zone 'UTC', 'DD/MM/YYYY');
    o := o || jsonb_build_array(app.quiz_pack('r:' || r.id, 'football',
      'Quel a été le score de ' || r.home || ' – ' || r.away || ', le ' || d || ' (' || r.comp || ') ?', 'What was the score of ' || r.home || ' v ' || r.away || ' on ' || d || ' (' || r.comp || ')?',
      w, w, 0, r.home || ' ' || r.hs || '-' || r.sa || ' ' || r.away || '.', r.home || ' ' || r.hs || '-' || r.sa || ' ' || r.away || '.'));
  end loop;
  return o;
end $$;

-- Cinq questions d'un niveau et une de réserve, en évitant celles des 14 derniers jours.
create function app.quiz_draw(p_user uuid, p_level int, p_real jsonb) returns jsonb language sql volatile set search_path = app, pg_temp as $$
  with seen as (select q ->> 'id' id from quiz_games g, jsonb_array_elements(g.questions) q where g.user_id = p_user and g.day > current_date - 14),
  bank as (select app.quiz_pack(q.id::text, q.sport, q.question_fr, q.question_en, q.choices_fr, q.choices_en, q.answer, q.explanation_fr, q.explanation_en) j
    from quiz_questions q where q.level = p_level order by q.id::text in (select id from seen), random() limit 6 - jsonb_array_length(p_real)),
  pool as (select j from bank union all select jsonb_array_elements(p_real))
  select jsonb_agg(j order by random()) from pool $$;

create function app.quiz_close(g app.quiz_games, p_status text) returns void language plpgsql volatile set search_path = app, pg_temp as $$
declare l int[] := app.quiz_ladder(); p int; x int;
begin
  -- Perdu : retour au dernier palier (question 5 ou 10). Parti ou gagné : tout est gardé.
  p := case when p_status = 'lost' then case when g.step >= 10 then l[10] when g.step >= 5 then l[5] else 0 end when g.step = 0 then 0 else l[g.step] end;
  update quiz_games set status = p_status, points = p, deadline = null, finished_at = now() where id = g.id;
  x := case when g.step >= 15 then 100 when g.step >= 10 then 40 when g.step >= 5 then 15 else 0 end;
  perform app.give_xp(g.user_id, x, 'quiz', g.id::text, 'quiz:' || g.id);
end $$;

create function app.quiz_state(p_user uuid) returns jsonb language plpgsql stable set search_path = app, pg_temp as $$
declare g quiz_games; q jsonb; en boolean; wk date := date_trunc('week', now() at time zone 'UTC')::date;
begin
  select locale = 'en' into en from profiles where id = p_user;
  select * into g from quiz_games where user_id = p_user and day = (now() at time zone 'UTC')::date;
  q := case when g.status = 'asking' then g.questions -> g.step end;
  return jsonb_build_object('ladder', to_jsonb(app.quiz_ladder()), 'next_at', ((now() at time zone 'UTC')::date + 1)::timestamp at time zone 'UTC',
    'game', case when g.id is not null then jsonb_build_object('status', g.status, 'step', g.step, 'points', g.points, 'jokers', to_jsonb(g.jokers), 'seconds', app.quiz_seconds(least(g.step, 14)),
      -- La question suit ses jokers. La réponse n'y figure pas.
      'question', case when q is not null then jsonb_build_object('sport', q ->> 'sport', 'text', case when en then q ->> 'en' else q ->> 'fr' end, 'choices', case when en then q -> 'cen' else q -> 'cfr' end,
        'hidden', to_jsonb(g.hidden), 'twice', g.twice, 'ms_left', greatest(0, (extract(epoch from g.deadline - clock_timestamp()) * 1000)::int)) end,
      'last', case when g.last is not null then g.last - 'xfr' - 'xen' || jsonb_build_object('explanation', case when en then g.last ->> 'xen' else g.last ->> 'xfr' end) end) end,
    'leaderboard', (select coalesce(jsonb_agg(jsonb_build_object('rank', rank, 'user', jsonb_build_object('pseudo', app.label(p_user, user_id)), 'points', points, 'me', user_id = p_user) order by rank, at), '[]') from (
      select user_id, points, at, rank() over (order by points desc, at) rank from (
        select distinct on (user_id) user_id, points, finished_at at from quiz_games where day between wk and wk + 6 and finished_at is not null and points > 0
        order by user_id, points desc, finished_at) b where not app.blocked(p_user, user_id)) r where rank <= 10));
end $$;

create function predvibe_rpc.quiz_play(p_action text, p_choice int default null) returns jsonb language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); g quiz_games; q jsonb; a int; t date := (now() at time zone 'UTC')::date; d jsonb[]; ok boolean; wrong int[];
begin
  select * into g from quiz_games where user_id = v and day = t for update;
  -- Le temps continue app fermée : trois secondes de tolérance pour le réseau, puis la question est perdue.
  if g.status = 'asking' and clock_timestamp() > g.deadline + interval '3 seconds' then p_action := 'answer'; p_choice := null; end if;
  q := g.questions -> g.step; a := (q ->> 'answer')::int;

  if p_action = 'state' then null;
  elsif p_action = 'start' then
    if g.id is not null then perform app.fail('QUIZ_ALREADY_SUBMITTED', 409); end if;
    d := array[app.quiz_draw(v, 1, '[]'), app.quiz_draw(v, 2, app.quiz_results(1, '12 days', '3 hours')), app.quiz_draw(v, 3, app.quiz_results(2, '60 days', '12 days'))];
    if exists (select 1 from unnest(d) x where jsonb_array_length(x) < 6) then perform app.fail('QUIZ_UNAVAILABLE', 503); end if;
    insert into quiz_games (user_id, day, questions, spares) values (v, t, (d[1] - 5) || (d[2] - 5) || (d[3] - 5), jsonb_build_array(d[1] -> 5, d[2] -> 5, d[3] -> 5))
      on conflict do nothing;
  elsif g.id is null or g.finished_at is not null then perform app.fail('QUIZ_CLOSED', 409);
  elsif p_action = 'next' and g.status = 'waiting' then
    update quiz_games set status = 'asking', deadline = clock_timestamp() + app.quiz_seconds(step) * interval '1 second', hidden = '{}', twice = false, last = null where id = g.id;
  elsif p_action = 'leave' then perform app.quiz_close(g, 'left');
  elsif g.status <> 'asking' then perform app.fail('INVALID_INPUT');
  elsif p_action = 'answer' then
    if p_choice not between 0 and 3 or p_choice = any(g.hidden) then perform app.fail('INVALID_INPUT'); end if;
    ok := coalesce(p_choice = a, false);
    if not ok and p_choice is not null and g.twice then
      update quiz_games set hidden = hidden || p_choice, twice = false where id = g.id;
    else
      update quiz_games set last = jsonb_build_object('choices', case when (select locale from profiles where id = v) = 'en' then q -> 'cen' else q -> 'cfr' end,
        'picked', p_choice, 'answer', a, 'correct', ok, 'xfr', q ->> 'xfr', 'xen', q ->> 'xen'), step = step + ok::int, status = 'waiting', deadline = null where id = g.id returning * into g;
      if not ok then perform app.quiz_close(g, 'lost'); elsif g.step = 15 then perform app.quiz_close(g, 'won'); end if;
    end if;
  elsif p_action in ('fifty', 'swap', 'twice') then
    if p_action = any(g.jokers) then perform app.fail('INVALID_INPUT'); end if;
    if p_action = 'fifty' then
      wrong := array(select i from generate_series(0, 3) i where i <> a and i <> all(g.hidden) order by random() limit 2 - cardinality(g.hidden));
      update quiz_games set hidden = hidden || wrong, jokers = jokers || p_action where id = g.id;
    elsif p_action = 'twice' then update quiz_games set twice = true, jokers = jokers || p_action where id = g.id;
    else
      update quiz_games set questions = jsonb_set(questions, array[step::text], spares -> (step / 5)), hidden = '{}', twice = false, jokers = jokers || p_action,
        deadline = clock_timestamp() + app.quiz_seconds(step) * interval '1 second' where id = g.id;
    end if;
  else perform app.fail('INVALID_INPUT');
  end if;
  return app.quiz_state(v);
end $$;

create or replace function predvibe_rpc.budget(p_action text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare cap int; v uuid := app.uid(); stamp timestamptz := clock_timestamp();
begin
  perform predvibe_rpc.require_session();
  cap := case p_action
    when 'messages' then 20 when 'invitations' then 12 when 'social' then 40
    when 'scores' then 60 when 'profil' then 15 when 'export' then 3
    when 'tickets' then 240 when 'registration' then 5 when 'quiz' then 90 when 'challenges' then 120 when 'annonces' then 30 else 0 end;
  if cap = 0 then perform app.fail('FORBIDDEN',403); end if;
  insert into app.rpc_limits as b (user_id, action, since, hits)
    values (v, p_action, stamp, 1)
    on conflict (user_id,action) do update set
      since = case when b.since <= stamp - interval '1 minute' then stamp else b.since end,
      hits = case when b.since <= stamp - interval '1 minute' then 1 else b.hits + 1 end
    where b.hits < cap or b.since <= stamp - interval '1 minute';
  if not found then perform app.fail('RATE_LIMIT',429); end if;
end $$;

-- Le trophée annuel compte désormais les points de l'échelle.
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
      from (select user_id, sum(points)::int total from quiz_games where points > 0 and day >= a::date and day < b::date group by user_id order by 2 desc, user_id limit 3) x)),
    jsonb_build_object('code', 'challenges', 'winners', (select coalesce(jsonb_agg(jsonb_build_object('user', app.user_json(v, user_id), 'value', wins) order by wins desc), '[]')
      from (select (jsonb_array_elements_text(winner -> 'users'))::uuid user_id, count(*) wins from challenges where closed_at >= a and closed_at < b and winner ? 'users'
        group by 1 order by 2 desc limit 3) x))
  ));
end $$;

create function public.quiz_play(p_action text, p_choice int default null) returns jsonb language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.budget('quiz'); select predvibe_rpc.quiz_play(p_action, p_choice); end;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where (n.nspname in ('public', 'predvibe_rpc') and p.proname = 'quiz_play') or (n.nspname = 'app' and p.proname like 'quiz\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    if f.nspname <> 'app' then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
