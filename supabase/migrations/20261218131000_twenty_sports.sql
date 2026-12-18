-- Catalogue élargi à 20 sports sélectionnables (filtre joueur + back-office).
-- Un championnat TheSportsDB activé par sport pour apparaître dans list_sports.

insert into app.sports (code, name_fr, name_en, position, model, has_draw, sd_margin, sd_total, lines) values
  ('cricket',      'Cricket',              'Cricket',              9,  'normal', false, 25,   40,   3),
  ('afl',          'Football australien',  'Australian football',  10, 'normal', false, 28,   35,   3),
  ('netball',      'Netball',              'Netball',              11, 'normal', false, 10,   14,   3),
  ('field_hockey', 'Hockey sur gazon',     'Field hockey',         12, 'normal', true,  2.2,  2.5,  3),
  ('fighting',     'Sports de combat',     'Fighting',             13, 'normal', false, 3.5,  4,    1),
  ('esports',      'Esport',               'Esports',              14, 'normal', false, 8,    12,   3),
  ('snooker',      'Snooker',              'Snooker',              15, 'normal', false, 4,    6,    1),
  ('darts',        'Fléchettes',           'Darts',                16, 'normal', false, 3,    4,    1),
  ('lacrosse',     'Crosse',               'Lacrosse',             17, 'normal', true,  5,    7,    3),
  ('tennis',       'Tennis',               'Tennis',               18, 'normal', false, 1.2,  1.5,  1),
  ('table_tennis', 'Tennis de table',      'Table tennis',         19, 'normal', false, 3,    4,    1),
  ('badminton',    'Badminton',            'Badminton',            20, 'normal', false, 3,    4,    1)
on conflict (code) do update set
  name_fr = excluded.name_fr, name_en = excluded.name_en, position = excluded.position,
  model = excluded.model, has_draw = excluded.has_draw, sd_margin = excluded.sd_margin,
  sd_total = excluded.sd_total, lines = excluded.lines;

-- Baseball était au catalogue sans championnat actif (MLB seed désactivé).
update app.competitions set enabled = true where source = 'thesportsdb' and source_id = '4424' and sport = 'baseball';

-- by_day : rounds = ends_on - starts_on + 1 (contrainte competitions_check).
insert into app.competitions (sport, source, source_id, name, country, season, rounds, priority, starts_on, ends_on, by_day, enabled) values
  ('cricket',      'thesportsdb', '4461', 'Big Bash League',               'Australie', '2026-2027', 56,  10, '2026-12-15', '2027-02-10', false, true),
  ('afl',          'thesportsdb', '4456', 'Australian AFL',                'Australie', '2026',      23,  10, '2026-03-19', '2026-09-26', false, true),
  ('netball',      'thesportsdb', '4540', 'Super Netball',                 'Australie', '2026',      14,  10, '2026-04-11', '2026-07-19', false, true),
  ('field_hockey', 'thesportsdb', '5813', 'EuroHockey Championship',       'Europe',    '2027',      16,  10, '2027-08-01', '2027-08-16', true,  true),
  ('fighting',     'thesportsdb', '5341', 'TKO MMA',                       'Canada',    '2026',     365,  10, '2026-01-01', '2026-12-31', true,  true),
  ('esports',      'thesportsdb', '4528', 'League of Legends Pro League',  'Chine',     '2026',     365,  10, '2026-01-01', '2026-12-31', true,  true),
  ('snooker',      'thesportsdb', '4555', 'World Snooker',                 'Monde',     '2026',     365,  10, '2026-01-01', '2026-12-31', true,  true),
  ('darts',        'thesportsdb', '4554', 'PDC Darts',                     'Monde',     '2026',     365,  10, '2026-01-01', '2026-12-31', true,  true),
  ('lacrosse',     'thesportsdb', '5952', 'European Lacrosse Championship','Europe',    '2027',      20,  10, '2027-07-01', '2027-07-20', true,  true),
  ('tennis',       'thesportsdb', '5872', 'United Cup',                    'Australie', '2026',      14,  10, '2026-12-28', '2027-01-10', true,  true),
  ('table_tennis', 'thesportsdb', '5003', 'Olympics Table Tennis',         'Monde',     '2028',      29,  20, '2028-07-14', '2028-08-11', true,  true),
  ('badminton',    'thesportsdb', '4996', 'Olympics Badminton',            'Monde',     '2028',      29,  20, '2028-07-14', '2028-08-11', true,  true)
on conflict (source, source_id) do update set
  sport = excluded.sport, name = excluded.name, country = excluded.country, season = excluded.season,
  rounds = excluded.rounds, priority = excluded.priority, starts_on = excluded.starts_on, ends_on = excluded.ends_on,
  by_day = excluded.by_day, enabled = true;

insert into app.rounds (competition_id, season, round)
select c.id, c.season, case when c.by_day then 0 else g end
from app.competitions c
join lateral generate_series(case when c.by_day then 0 else 1 end, case when c.by_day then 0 else c.rounds end) g on true
where c.sport in ('cricket','afl','netball','field_hockey','fighting','esports','snooker','darts','lacrosse','tennis','table_tennis','badminton')
on conflict do nothing;

alter table app.hero_overrides drop constraint if exists hero_overrides_asset_check;
alter table app.hero_overrides add constraint hero_overrides_asset_check
  check (asset in (
    'brand','football','basketball','rugby','handball','volleyball','hockey','nfl','baseball',
    'cricket','afl','netball','field_hockey','fighting','esports','snooker','darts','lacrosse','tennis','table_tennis','badminton'
  ));
