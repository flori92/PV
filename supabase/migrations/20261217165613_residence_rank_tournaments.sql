-- PredVibe : résidence déclarée, classements géographiques et coupes de zone.
-- Additive et rejouable. Aucune donnée joueur n'est supprimée.

create table if not exists app.countries (
  code text primary key check (code ~ '^[A-Z]{2}$'),
  continent text not null check (continent in ('AF', 'AN', 'AS', 'EU', 'NA', 'OC', 'SA', 'UN')),
  name_fr text not null,
  name_en text not null,
  allowed boolean not null default true
);

insert into app.countries (code, continent, name_fr, name_en, allowed) values
('AD', 'EU', 'Andorre', 'Andorra', true),
('AE', 'AS', 'Émirats arabes unis', 'United Arab Emirates', true),
('AF', 'AS', 'Afghanistan', 'Afghanistan', true),
('AG', 'NA', 'Antigua-et-Barbuda', 'Antigua and Barbuda', true),
('AI', 'NA', 'Anguilla', 'Anguilla', true),
('AL', 'EU', 'Albanie', 'Albania', true),
('AM', 'AS', 'Arménie', 'Armenia', true),
('AO', 'AF', 'Angola', 'Angola', true),
('AQ', 'AN', 'Antarctique', 'Antarctica', true),
('AR', 'SA', 'Argentine', 'Argentina', true),
('AS', 'OC', 'Samoa américaines', 'American Samoa', true),
('AT', 'EU', 'Autriche', 'Austria', true),
('AU', 'OC', 'Australie', 'Australia', true),
('AW', 'NA', 'Aruba', 'Aruba', true),
('AX', 'EU', 'Îles Åland', 'Åland Islands', true),
('AZ', 'AS', 'Azerbaïdjan', 'Azerbaijan', true),
('BA', 'EU', 'Bosnie-Herzégovine', 'Bosnia and Herzegovina', true),
('BB', 'NA', 'Barbade', 'Barbados', true),
('BD', 'AS', 'Bangladesh', 'Bangladesh', true),
('BE', 'EU', 'Belgique', 'Belgium', true),
('BF', 'AF', 'Burkina Faso', 'Burkina Faso', true),
('BG', 'EU', 'Bulgarie', 'Bulgaria', true),
('BH', 'AS', 'Bahreïn', 'Bahrain', true),
('BI', 'AF', 'Burundi', 'Burundi', true),
('BJ', 'AF', 'Bénin', 'Benin', true),
('BL', 'NA', 'Saint-Barthélemy', 'Saint Barthélemy', true),
('BM', 'NA', 'Bermudes', 'Bermuda', true),
('BN', 'AS', 'Brunéi', 'Brunei', true),
('BO', 'SA', 'Bolivie', 'Bolivia', true),
('BQ', 'NA', 'Pays-Bas caribéens', 'Caribbean Netherlands', true),
('BR', 'SA', 'Brésil', 'Brazil', true),
('BS', 'NA', 'Bahamas', 'Bahamas', true),
('BT', 'AS', 'Bhoutan', 'Bhutan', true),
('BV', 'AN', 'Île Bouvet', 'Bouvet Island', true),
('BW', 'AF', 'Botswana', 'Botswana', true),
('BY', 'EU', 'Biélorussie', 'Belarus', true),
('BZ', 'NA', 'Belize', 'Belize', true),
('CA', 'NA', 'Canada', 'Canada', true),
('CC', 'AS', 'Îles Cocos', 'Cocos Islands', true),
('CD', 'AF', 'RD Congo', 'DR Congo', true),
('CF', 'AF', 'République centrafricaine', 'Central African Republic', true),
('CG', 'AF', 'Congo', 'Congo', true),
('CH', 'EU', 'Suisse', 'Switzerland', true),
('CI', 'AF', 'Côte d’Ivoire', 'Ivory Coast', true),
('CK', 'OC', 'Îles Cook', 'Cook Islands', true),
('CL', 'SA', 'Chili', 'Chile', true),
('CM', 'AF', 'Cameroun', 'Cameroon', true),
('CN', 'AS', 'Chine', 'China', true),
('CO', 'SA', 'Colombie', 'Colombia', true),
('CR', 'NA', 'Costa Rica', 'Costa Rica', true),
('CU', 'NA', 'Cuba', 'Cuba', true),
('CV', 'AF', 'Cap-Vert', 'Cabo Verde', true),
('CW', 'NA', 'Curaçao', 'Curaçao', true),
('CX', 'AS', 'Île Christmas', 'Christmas Island', true),
('CY', 'AS', 'Chypre', 'Cyprus', true),
('CZ', 'EU', 'Tchéquie', 'Czechia', true),
('DE', 'EU', 'Allemagne', 'Germany', true),
('DJ', 'AF', 'Djibouti', 'Djibouti', true),
('DK', 'EU', 'Danemark', 'Denmark', true),
('DM', 'NA', 'Dominique', 'Dominica', true),
('DO', 'NA', 'République dominicaine', 'Dominican Republic', true),
('DZ', 'AF', 'Algérie', 'Algeria', true),
('EC', 'SA', 'Équateur', 'Ecuador', true),
('EE', 'EU', 'Estonie', 'Estonia', true),
('EG', 'AF', 'Égypte', 'Egypt', true),
('EH', 'AF', 'Sahara occidental', 'Western Sahara', true),
('ER', 'AF', 'Érythrée', 'Eritrea', true),
('ES', 'EU', 'Espagne', 'Spain', true),
('ET', 'AF', 'Éthiopie', 'Ethiopia', true),
('FI', 'EU', 'Finlande', 'Finland', true),
('FJ', 'OC', 'Fidji', 'Fiji', true),
('FK', 'SA', 'Îles Malouines', 'Falkland Islands', true),
('FM', 'OC', 'Micronésie', 'Micronesia', true),
('FO', 'EU', 'Îles Féroé', 'Faroe Islands', true),
('FR', 'EU', 'France', 'France', true),
('GA', 'AF', 'Gabon', 'Gabon', true),
('GB', 'EU', 'Royaume-Uni', 'United Kingdom', true),
('GD', 'NA', 'Grenade', 'Grenada', true),
('GE', 'AS', 'Géorgie', 'Georgia', true),
('GF', 'SA', 'Guyane française', 'French Guiana', true),
('GG', 'EU', 'Guernesey', 'Guernsey', true),
('GH', 'AF', 'Ghana', 'Ghana', true),
('GI', 'EU', 'Gibraltar', 'Gibraltar', true),
('GL', 'NA', 'Groenland', 'Greenland', true),
('GM', 'AF', 'Gambie', 'Gambia', true),
('GN', 'AF', 'Guinée', 'Guinea', true),
('GP', 'NA', 'Guadeloupe', 'Guadeloupe', true),
('GQ', 'AF', 'Guinée équatoriale', 'Equatorial Guinea', true),
('GR', 'EU', 'Grèce', 'Greece', true),
('GS', 'AN', 'Géorgie du Sud', 'South Georgia', true),
('GT', 'NA', 'Guatemala', 'Guatemala', true),
('GU', 'OC', 'Guam', 'Guam', true),
('GW', 'AF', 'Guinée-Bissau', 'Guinea-Bissau', true),
('GY', 'SA', 'Guyana', 'Guyana', true),
('HK', 'AS', 'Hong Kong', 'Hong Kong', true),
('HM', 'AN', 'Îles Heard-et-MacDonald', 'Heard Island and McDonald Islands', true),
('HN', 'NA', 'Honduras', 'Honduras', true),
('HR', 'EU', 'Croatie', 'Croatia', true),
('HT', 'NA', 'Haïti', 'Haiti', true),
('HU', 'EU', 'Hongrie', 'Hungary', true),
('ID', 'AS', 'Indonésie', 'Indonesia', true),
('IE', 'EU', 'Irlande', 'Ireland', true),
('IL', 'AS', 'Israël', 'Israel', true),
('IM', 'EU', 'Île de Man', 'Isle of Man', true),
('IN', 'AS', 'Inde', 'India', true),
('IO', 'AS', 'Territoire britannique de l’océan Indien', 'British Indian Ocean Territory', true),
('IQ', 'AS', 'Irak', 'Iraq', true),
('IR', 'AS', 'Iran', 'Iran', true),
('IS', 'EU', 'Islande', 'Iceland', true),
('IT', 'EU', 'Italie', 'Italy', true),
('JE', 'EU', 'Jersey', 'Jersey', true),
('JM', 'NA', 'Jamaïque', 'Jamaica', true),
('JO', 'AS', 'Jordanie', 'Jordan', true),
('JP', 'AS', 'Japon', 'Japan', true),
('KE', 'AF', 'Kenya', 'Kenya', true),
('KG', 'AS', 'Kirghizistan', 'Kyrgyzstan', true),
('KH', 'AS', 'Cambodge', 'Cambodia', true),
('KI', 'OC', 'Kiribati', 'Kiribati', true),
('KM', 'AF', 'Comores', 'Comoros', true),
('KN', 'NA', 'Saint-Christophe-et-Niévès', 'Saint Kitts and Nevis', true),
('KP', 'AS', 'Corée du Nord', 'North Korea', true),
('KR', 'AS', 'Corée du Sud', 'South Korea', true),
('KW', 'AS', 'Koweït', 'Kuwait', true),
('KY', 'NA', 'Îles Caïmans', 'Cayman Islands', true),
('KZ', 'AS', 'Kazakhstan', 'Kazakhstan', true),
('LA', 'AS', 'Laos', 'Laos', true),
('LB', 'AS', 'Liban', 'Lebanon', true),
('LC', 'NA', 'Sainte-Lucie', 'Saint Lucia', true),
('LI', 'EU', 'Liechtenstein', 'Liechtenstein', true),
('LK', 'AS', 'Sri Lanka', 'Sri Lanka', true),
('LR', 'AF', 'Liberia', 'Liberia', true),
('LS', 'AF', 'Lesotho', 'Lesotho', true),
('LT', 'EU', 'Lituanie', 'Lithuania', true),
('LU', 'EU', 'Luxembourg', 'Luxembourg', true),
('LV', 'EU', 'Lettonie', 'Latvia', true),
('LY', 'AF', 'Libye', 'Libya', true),
('MA', 'AF', 'Maroc', 'Morocco', true),
('MC', 'EU', 'Monaco', 'Monaco', true),
('MD', 'EU', 'Moldavie', 'Moldova', true),
('ME', 'EU', 'Monténégro', 'Montenegro', true),
('MF', 'NA', 'Saint-Martin', 'Saint Martin', true),
('MG', 'AF', 'Madagascar', 'Madagascar', true),
('MH', 'OC', 'Îles Marshall', 'Marshall Islands', true),
('MK', 'EU', 'Macédoine du Nord', 'North Macedonia', true),
('ML', 'AF', 'Mali', 'Mali', true),
('MM', 'AS', 'Myanmar', 'Myanmar', true),
('MN', 'AS', 'Mongolie', 'Mongolia', true),
('MO', 'AS', 'Macao', 'Macao', true),
('MP', 'OC', 'Îles Mariannes du Nord', 'Northern Mariana Islands', true),
('MQ', 'NA', 'Martinique', 'Martinique', true),
('MR', 'AF', 'Mauritanie', 'Mauritania', true),
('MS', 'NA', 'Montserrat', 'Montserrat', true),
('MT', 'EU', 'Malte', 'Malta', true),
('MU', 'AF', 'Maurice', 'Mauritius', true),
('MV', 'AS', 'Maldives', 'Maldives', true),
('MW', 'AF', 'Malawi', 'Malawi', true),
('MX', 'NA', 'Mexique', 'Mexico', true),
('MY', 'AS', 'Malaisie', 'Malaysia', true),
('MZ', 'AF', 'Mozambique', 'Mozambique', true),
('NA', 'AF', 'Namibie', 'Namibia', true),
('NC', 'OC', 'Nouvelle-Calédonie', 'New Caledonia', true),
('NE', 'AF', 'Niger', 'Niger', true),
('NF', 'OC', 'Île Norfolk', 'Norfolk Island', true),
('NG', 'AF', 'Nigeria', 'Nigeria', true),
('NI', 'NA', 'Nicaragua', 'Nicaragua', true),
('NL', 'EU', 'Pays-Bas', 'Netherlands', true),
('NO', 'EU', 'Norvège', 'Norway', true),
('NP', 'AS', 'Népal', 'Nepal', true),
('NR', 'OC', 'Nauru', 'Nauru', true),
('NU', 'OC', 'Niue', 'Niue', true),
('NZ', 'OC', 'Nouvelle-Zélande', 'New Zealand', true),
('OM', 'AS', 'Oman', 'Oman', true),
('PA', 'NA', 'Panama', 'Panama', true),
('PE', 'SA', 'Pérou', 'Peru', true),
('PF', 'OC', 'Polynésie française', 'French Polynesia', true),
('PG', 'OC', 'Papouasie-Nouvelle-Guinée', 'Papua New Guinea', true),
('PH', 'AS', 'Philippines', 'Philippines', true),
('PK', 'AS', 'Pakistan', 'Pakistan', true),
('PL', 'EU', 'Pologne', 'Poland', true),
('PM', 'NA', 'Saint-Pierre-et-Miquelon', 'Saint Pierre and Miquelon', true),
('PN', 'OC', 'Pitcairn', 'Pitcairn', true),
('PR', 'NA', 'Porto Rico', 'Puerto Rico', true),
('PS', 'AS', 'Palestine', 'Palestine', true),
('PT', 'EU', 'Portugal', 'Portugal', true),
('PW', 'OC', 'Palaos', 'Palau', true),
('PY', 'SA', 'Paraguay', 'Paraguay', true),
('QA', 'AS', 'Qatar', 'Qatar', true),
('RE', 'AF', 'La Réunion', 'Réunion', true),
('RO', 'EU', 'Roumanie', 'Romania', true),
('RS', 'EU', 'Serbie', 'Serbia', true),
('RU', 'EU', 'Russie', 'Russia', true),
('RW', 'AF', 'Rwanda', 'Rwanda', true),
('SA', 'AS', 'Arabie saoudite', 'Saudi Arabia', true),
('SB', 'OC', 'Îles Salomon', 'Solomon Islands', true),
('SC', 'AF', 'Seychelles', 'Seychelles', true),
('SD', 'AF', 'Soudan', 'Sudan', true),
('SE', 'EU', 'Suède', 'Sweden', true),
('SG', 'AS', 'Singapour', 'Singapore', true),
('SH', 'AF', 'Sainte-Hélène', 'Saint Helena', true),
('SI', 'EU', 'Slovénie', 'Slovenia', true),
('SJ', 'EU', 'Svalbard et Jan Mayen', 'Svalbard and Jan Mayen', true),
('SK', 'EU', 'Slovaquie', 'Slovakia', true),
('SL', 'AF', 'Sierra Leone', 'Sierra Leone', true),
('SM', 'EU', 'Saint-Marin', 'San Marino', true),
('SN', 'AF', 'Sénégal', 'Senegal', true),
('SO', 'AF', 'Somalie', 'Somalia', true),
('SR', 'SA', 'Suriname', 'Suriname', true),
('SS', 'AF', 'Soudan du Sud', 'South Sudan', true),
('ST', 'AF', 'Sao Tomé-et-Principe', 'Sao Tome and Principe', true),
('SV', 'NA', 'Salvador', 'El Salvador', true),
('SX', 'NA', 'Saint-Martin (partie néerlandaise)', 'Sint Maarten', true),
('SY', 'AS', 'Syrie', 'Syria', true),
('SZ', 'AF', 'Eswatini', 'Eswatini', true),
('TC', 'NA', 'Îles Turques-et-Caïques', 'Turks and Caicos Islands', true),
('TD', 'AF', 'Tchad', 'Chad', true),
('TF', 'AN', 'Terres australes françaises', 'French Southern Territories', true),
('TG', 'AF', 'Togo', 'Togo', true),
('TH', 'AS', 'Thaïlande', 'Thailand', true),
('TJ', 'AS', 'Tadjikistan', 'Tajikistan', true),
('TK', 'OC', 'Tokelau', 'Tokelau', true),
('TL', 'AS', 'Timor oriental', 'Timor-Leste', true),
('TM', 'AS', 'Turkménistan', 'Turkmenistan', true),
('TN', 'AF', 'Tunisie', 'Tunisia', true),
('TO', 'OC', 'Tonga', 'Tonga', true),
('TR', 'AS', 'Turquie', 'Türkiye', true),
('TT', 'NA', 'Trinité-et-Tobago', 'Trinidad and Tobago', true),
('TV', 'OC', 'Tuvalu', 'Tuvalu', true),
('TW', 'AS', 'Taïwan', 'Taiwan', true),
('TZ', 'AF', 'Tanzanie', 'Tanzania', true),
('UA', 'EU', 'Ukraine', 'Ukraine', true),
('UG', 'AF', 'Ouganda', 'Uganda', true),
('UM', 'OC', 'Îles mineures éloignées des États-Unis', 'U.S. Outlying Islands', true),
('US', 'NA', 'États-Unis', 'United States', true),
('UY', 'SA', 'Uruguay', 'Uruguay', true),
('UZ', 'AS', 'Ouzbékistan', 'Uzbekistan', true),
('VA', 'EU', 'Vatican', 'Vatican City', true),
('VC', 'NA', 'Saint-Vincent-et-les-Grenadines', 'Saint Vincent and the Grenadines', true),
('VE', 'SA', 'Venezuela', 'Venezuela', true),
('VG', 'NA', 'Îles Vierges britanniques', 'British Virgin Islands', true),
('VI', 'NA', 'Îles Vierges des États-Unis', 'U.S. Virgin Islands', true),
('VN', 'AS', 'Viêt Nam', 'Vietnam', true),
('VU', 'OC', 'Vanuatu', 'Vanuatu', true),
('WF', 'OC', 'Wallis-et-Futuna', 'Wallis and Futuna', true),
('WS', 'OC', 'Samoa', 'Samoa', true),
('YE', 'AS', 'Yémen', 'Yemen', true),
('YT', 'AF', 'Mayotte', 'Mayotte', true),
('ZA', 'AF', 'Afrique du Sud', 'South Africa', true),
('ZM', 'AF', 'Zambie', 'Zambia', true),
('ZW', 'AF', 'Zimbabwe', 'Zimbabwe', true)
on conflict (code) do update set continent = excluded.continent, name_fr = excluded.name_fr, name_en = excluded.name_en, allowed = true;

-- Codes déjà stockés mais absents de la liste ISO : conservés pour la FK, refusés aux nouvelles saisies.
insert into app.countries (code, continent, name_fr, name_en, allowed)
select distinct p.country, 'UN', p.country, p.country, false
from app.profiles p
where p.country ~ '^[A-Z]{2}$' and not exists (select 1 from app.countries c where c.code = p.country)
on conflict (code) do nothing;

alter table app.profiles add column if not exists city text;
alter table app.profiles add column if not exists residence_changed_at timestamptz;
alter table app.profiles add column if not exists city_key text generated always as (case when city is null then null else lower(city) end) stored;

do $$ begin
  alter table app.profiles add constraint profiles_city_len check (city is null or char_length(city) between 1 and 80);
exception when duplicate_object then null;
end $$;

do $$ begin
  alter table app.profiles add constraint profiles_country_fkey foreign key (country) references app.countries (code);
exception when duplicate_object then null;
end $$;

create index if not exists profiles_city_rank on app.profiles (country, city_key) where city_key is not null;

create table if not exists app.residence_changes (
  id bigint generated always as identity primary key,
  user_id uuid not null references app.profiles on delete cascade,
  country_before text,
  country_after text not null,
  city_before text,
  city_after text,
  changed_at timestamptz not null default now()
);
create index if not exists residence_changes_user on app.residence_changes (user_id, changed_at desc);

alter table app.squads add column if not exists zone_kind text;
alter table app.squads add column if not exists zone_value text;
alter table app.squads add column if not exists zone_country text;
alter table app.squads add column if not exists zone_city text;

do $$ begin
  alter table app.squads add constraint squads_zone_kind check (zone_kind is null or zone_kind in ('city', 'country', 'continent'));
exception when duplicate_object then null;
end $$;

create or replace function app.clean_city(p text) returns text language sql immutable as $$
  select nullif(regexp_replace(trim(coalesce(p, '')), '[[:space:]]+', ' ', 'g'), '')
$$;

create or replace function app.allowed_country(p text) returns boolean language sql stable as $$
  select exists (select 1 from app.countries where code = upper(trim(p)) and allowed)
$$;

create or replace function app.continent_of(p_country text) returns text language sql stable as $$
  select continent from app.countries where code = p_country
$$;

create or replace function app.residence_locked(p app.profiles) returns boolean language sql stable as $$
  select p.residence_changed_at is not null and p.residence_changed_at > now() - interval '30 days'
$$;

create or replace function app.log_residence(p_user uuid, p_before_country text, p_after_country text, p_before_city text, p_after_city text) returns void language sql as $$
  insert into app.residence_changes (user_id, country_before, country_after, city_before, city_after)
  values (p_user, p_before_country, p_after_country, p_before_city, p_after_city)
$$;

-- ---------------------------------------------------------------- compte
drop function if exists public.register(text, date, text, text, text, integer[]);
drop function if exists public.register(text, date, text, text, text, integer[], text);

create function public.register(p_pseudo text, p_birthdate date, p_locale text, p_country text, p_rules_version text, p_competitions int[] default '{}', p_city text default null)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); v_country text := upper(trim(p_country)); v_city text := app.clean_city(p_city);
begin
  if exists (select 1 from profiles where id = v) then return public.me(); end if;
  if p_birthdate is null or p_birthdate > (now() - interval '18 years')::date or p_birthdate < '1900-01-01' then perform app.fail('UNDERAGE', 403); end if;
  if trim(p_pseudo) !~ '^[[:alnum:]_.-]{3,20}$' then perform app.fail('INVALID_PSEUDO'); end if;
  if p_locale is not null and p_locale not in ('fr', 'en') then perform app.fail('INVALID_INPUT'); end if;
  if not app.allowed_country(v_country) then perform app.fail('INVALID_COUNTRY'); end if;
  if v_city is not null and char_length(v_city) > 80 then perform app.fail('INVALID_INPUT'); end if;
  begin
    insert into profiles (id, pseudo, locale, country, city, fav_competitions)
      values (v, trim(p_pseudo), coalesce(p_locale, 'fr'), v_country, v_city, coalesce(p_competitions, '{}'));
  exception when unique_violation then perform app.fail('PSEUDO_TAKEN', 409); end;
  perform app.log_residence(v, null, v_country, null, v_city);
  insert into consents (user_id, document, version) values (v, 'rules', p_rules_version), (v, 'privacy', p_rules_version), (v, 'adult', p_rules_version);
  perform app.credit(v, 10000, 'welcome', null, 'welcome:' || v);
  perform app.give_xp(v, 50, 'onboarding', null, 'onboarding:' || v);
  return public.me();
end $$;

create or replace function public.me() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); p profiles;
begin
  select * into p from profiles where id = v;
  if not found then return null; end if;
  return jsonb_build_object('id', p.id, 'pseudo', p.pseudo, 'locale', p.locale, 'country', p.country, 'city', p.city,
    'continent', app.continent_of(p.country), 'residence_changed_at', p.residence_changed_at, 'residence_locked', app.residence_locked(p),
    'visibility', p.visibility, 'share_activity', p.share_activity, 'balance', p.balance, 'xp', p.xp, 'level', 1 + p.xp / 250, 'grade', app.grade(p.xp),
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

create or replace function public.update_settings(p jsonb) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); v_pause timestamptz; cur profiles;
        v_country text; v_city text; v_country_change boolean; v_city_change boolean; v_first_city boolean;
begin
  select * into cur from profiles where id = v for update;
  if p ? 'pause_days' then
    if (p ->> 'pause_days')::int not between 1 and 365 then perform app.fail('INVALID_INPUT'); end if;
    v_pause := now() + (p ->> 'pause_days')::int * interval '1 day';
  end if;
  v_country := case when p ? 'country' then upper(trim(p ->> 'country')) else cur.country end;
  if p ? 'country' and not app.allowed_country(v_country) then perform app.fail('INVALID_COUNTRY'); end if;
  v_city := case when p ? 'city' then app.clean_city(p ->> 'city') else cur.city end;
  if v_city is not null and char_length(v_city) > 80 then perform app.fail('INVALID_INPUT'); end if;
  v_country_change := v_country is distinct from cur.country;
  v_city_change := v_city is distinct from cur.city;
  v_first_city := cur.city is null and v_city is not null;
  -- Premier ajout d'une ville encore vide : immédiat, même pendant le délai.
  if v_country_change or (v_city_change and not v_first_city) then
    if app.residence_locked(cur) then perform app.fail('RESIDENCE_COOLDOWN'); end if;
  end if;
  update profiles set
    locale = coalesce(p ->> 'locale', locale), country = v_country, city = v_city,
    visibility = coalesce(p ->> 'visibility', visibility), share_activity = coalesce((p ->> 'share_activity')::boolean, share_activity),
    daily_limit = coalesce((p ->> 'daily_limit')::int, daily_limit),
    notif = notif || coalesce(p -> 'notif', '{}'),
    fav_competitions = case when p ? 'fav_competitions' then array(select jsonb_array_elements_text(p -> 'fav_competitions')::int) else fav_competitions end,
    paused_until = greatest(paused_until, v_pause),
    residence_changed_at = case when v_country_change or (v_city_change and not v_first_city) then now() else residence_changed_at end
  where id = v;
  if v_country_change or v_city_change then
    perform app.log_residence(v, cur.country, v_country, cur.city, v_city);
  end if;
  return public.me();
exception when check_violation or invalid_text_representation then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function public.export_me() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return jsonb_build_object('exported_at', now(), 'profile', public.me(),
    'consents', (select jsonb_agg(to_jsonb(c) - 'user_id') from consents c where user_id = v),
    'ledger', (select jsonb_agg(to_jsonb(l) - 'user_id' order by id) from ledger l where user_id = v),
    'xp', (select jsonb_agg(to_jsonb(x) - 'user_id' order by id) from xp_ledger x where user_id = v),
    'tickets', (select jsonb_agg(app.ticket_json(t) order by created_at) from tickets t where user_id = v),
    'picks', (select jsonb_agg(to_jsonb(k) - 'user_id') from picks k where user_id = v),
    'messages', (select jsonb_agg(to_jsonb(m) - 'user_id') from messages m where user_id = v),
    'squads', (select jsonb_agg(jsonb_build_object('squad', s.name, 'joined_at', m.joined_at)) from members m join squads s on s.id = m.squad_id where m.user_id = v),
    'residence', (select jsonb_agg(jsonb_build_object('country_before', country_before, 'country_after', country_after, 'city_before', city_before, 'city_after', city_after, 'changed_at', changed_at) order by id)
      from residence_changes where user_id = v));
end $$;

-- p_scope : global | friends | country | city | continent ; p_period : season | week
-- Portée inconnue : INVALID_INPUT. L'ancien repli silencieux vers le monde n'est plus utilisé ; le client n'envoie que ces portées.
create or replace function public.leaderboard(p_scope text default 'global', p_period text default 'season') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); s seasons; v_from timestamptz; v_to timestamptz; v_users uuid[]; me profiles;
begin
  if p_scope is null or p_scope not in ('global', 'friends', 'country', 'city', 'continent') then perform app.fail('INVALID_INPUT'); end if;
  select * into me from profiles where id = v;
  select * into s from seasons where now() >= starts_at and now() < ends_at;
  if not found then return jsonb_build_object('rows', '[]'::jsonb); end if;
  if p_period = 'week' then v_from := app.week_start(); v_to := v_from + interval '7 days';
  else v_from := s.starts_at; v_to := s.ends_at; end if;
  if p_scope = 'friends' then v_users := array(select app.friends(v)) || v;
  elsif p_scope = 'country' then v_users := array(select id from profiles where country = me.country);
  elsif p_scope = 'continent' then v_users := array(select p.id from profiles p where app.continent_of(p.country) = app.continent_of(me.country));
  elsif p_scope = 'city' then
    if me.city_key is null then
      return jsonb_build_object('computed_at', now(), 'players', 0, 'rows', '[]'::jsonb, 'need_city', true, 'scope', 'city');
    end if;
    -- Même ville normalisée, dans le même pays : deux « Paris » de pays différents ne se mélangent pas.
    v_users := array(select id from profiles where country = me.country and city_key = me.city_key);
  end if;
  return (with b as materialized (select * from app.standings(v_from, v_to, v_users)),
    x as (select b.*, jsonb_build_object('user', app.user_json(v, user_id), 'rank', rank, 'points', points, 'exacts', exacts,
        'hits', hits, 'played', played, 'me', user_id = v, 'eligible', played >= 10 and matchdays >= 3,
        'city', case when p_scope = 'city' then (select city from profiles where id = user_id) end) j
      from b where rank <= 100 or user_id = v)
    select jsonb_build_object('computed_at', now(), 'players', (select count(*) from b), 'scope', p_scope, 'need_city', false,
      'rows', coalesce(jsonb_agg(j order by rank, user_id), '[]')) from x);
end $$;

-- ---------------------------------------------------------------- coupes de zone
create or replace function app.squad_json(q app.squads, p_me uuid) returns jsonb language sql stable as $$
  select jsonb_build_object('id', q.id, 'kind', q.kind, 'name', q.name, 'description', q.description, 'visibility', q.visibility,
    'capacity', q.capacity, 'late_join', q.late_join, 'starts_at', q.starts_at, 'ends_at', q.ends_at, 'state', app.squad_state(q),
    'members', (select count(*) from app.members where squad_id = q.id and not banned),
    'role', (select role from app.members where squad_id = q.id and user_id = p_me and not banned),
    'winner', case when q.winner_id is not null then coalesce(app.label(p_me, q.winner_id), '') end,
    'zone_kind', q.zone_kind, 'zone_value', q.zone_value, 'zone_country', q.zone_country, 'zone_city', q.zone_city) $$;

create or replace function app.zone_ok(q app.squads, p_user uuid) returns boolean language sql stable as $$
  select q.zone_kind is null or exists (
    select 1 from app.profiles p where p.id = p_user and case q.zone_kind
      when 'country' then p.country = q.zone_value
      when 'continent' then app.continent_of(p.country) = q.zone_value
      when 'city' then p.country = q.zone_country and p.city_key = q.zone_value
      else false end)
$$;

create or replace function app.join_squad(p_squad uuid, p_user uuid) returns jsonb language plpgsql as $$
declare q app.squads;
begin
  select * into q from app.squads where id = p_squad for update;
  if exists (select 1 from app.members where squad_id = p_squad and user_id = p_user and banned) then perform app.fail('FORBIDDEN', 403); end if;
  if app.squad_role(p_squad, p_user) is not null then return app.squad_json(q, p_user); end if;
  if q.owner_id is not null and app.blocked(p_user, q.owner_id) then perform app.fail('FORBIDDEN', 403); end if;
  if app.squad_state(q) not in ('open','active') or (app.squad_state(q) = 'active' and not q.late_join) then perform app.fail('SQUAD_CLOSED', 409); end if;
  if not app.zone_ok(q, p_user) then perform app.fail('ZONE_MISMATCH', 403); end if;
  if (select count(*) from app.members where squad_id = p_squad and not banned) >= q.capacity then perform app.fail('SQUAD_FULL', 409); end if;
  insert into app.members (squad_id, user_id) values (p_squad, p_user);
  if q.kind <> 'duel' and q.owner_id is not null and (select count(*) from app.members where squad_id = p_squad and not banned) = 3 then
    perform app.award(q.owner_id, 'captain', 50);
  end if;
  return app.squad_json(q, p_user);
end $$;

drop function if exists public.create_squad(text, text, text, text, integer, integer, boolean, boolean);
drop function if exists public.create_squad(text, text, text, text, integer, integer, boolean, boolean, text);

create function public.create_squad(p_kind text, p_name text, p_description text, p_visibility text, p_capacity int, p_weeks int,
  p_start_now boolean default false, p_late_join boolean default true, p_zone text default null)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); q squads; v_start timestamptz := app.week_start() + interval '7 days'; v_code text; me profiles;
        v_kind text; v_value text; v_country text; v_city text;
begin
  perform app.throttled(v, 'squad', 5, interval '1 day');
  if p_kind not in ('squad','cup') or p_weeks not between 1 and 12 or p_visibility not in ('private','public')
     or char_length(trim(p_name)) not between 3 and 40 or char_length(coalesce(p_description, '')) > 280
     or (p_kind = 'cup' and p_capacity not in (8,16,32,64)) or p_capacity not between 2 and 100 then perform app.fail('INVALID_INPUT'); end if;
  if p_zone is not null and p_zone <> '' and p_kind <> 'cup' then perform app.fail('INVALID_INPUT'); end if;
  if p_zone is not null and p_zone <> '' and p_zone not in ('city', 'country', 'continent') then perform app.fail('INVALID_INPUT'); end if;
  select * into me from profiles where id = v;
  if p_kind = 'cup' and p_zone in ('city', 'country', 'continent') then
    if p_zone = 'city' and me.city_key is null then perform app.fail('CITY_REQUIRED'); end if;
    v_kind := p_zone;
    v_country := me.country;
    v_city := me.city;
    v_value := case p_zone when 'city' then me.city_key when 'country' then me.country else app.continent_of(me.country) end;
  end if;
  if p_kind = 'cup' then p_weeks := round(log(2, p_capacity))::int; p_late_join := false;
  elsif p_start_now then v_start := now(); p_late_join := true; end if;
  insert into squads (owner_id, kind, name, description, visibility, capacity, late_join, starts_at, ends_at, zone_kind, zone_value, zone_country, zone_city)
    values (v, p_kind, trim(p_name), trim(coalesce(p_description, '')), p_visibility, p_capacity, p_late_join, v_start,
      app.week_start(v_start) + p_weeks * interval '7 days', v_kind, v_value, v_country, v_city) returning * into q;
  insert into members (squad_id, user_id, role) values (q.id, v, 'owner');
  v_code := app.new_code(q.id, v);
  return app.squad_json(q, v) || jsonb_build_object('code', v_code);
end $$;

create or replace function public.admin_players(p_search text default '', p_filter text default 'all', p_page int default 0) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','moderator','operator');
begin
  if trim(p_search) <> '' then perform app.log(v, 'user.search', null, jsonb_build_object('search', left(p_search, 40))); end if;
  return (with f as (select p.*, s.role from profiles p left join staff s on s.user_id = p.id
      where starts_with(p.pseudo_key, lower(trim(p_search)))
        and case p_filter when 'suspended' then p.status = 'suspended' when 'staff' then s.role is not null
          when 'paused' then p.paused_until > now() when 'negative' then p.balance < 0 else true end)
    select jsonb_build_object('total', (select count(*) from f), 'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'pseudo', pseudo,
        'status', status, 'balance', balance, 'xp', xp, 'country', country, 'city', city, 'created_at', created_at, 'staff', role,
        'tickets', (select count(*) from tickets where user_id = x.id), 'reports', (select count(*) from reports where target_type = 'user' and target_id = x.id::text))
        order by created_at desc, id), '[]') from (select * from f order by created_at desc, id limit 50 offset greatest(p_page, 0) * 50) x)));
end $$;

create or replace function public.admin_player(p_user uuid) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','moderator','operator'); p profiles;
begin
  select * into p from profiles where id = p_user;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'user.view', p_user::text, '{}');
  return jsonb_build_object('id', p.id, 'pseudo', p.pseudo, 'status', p.status, 'balance', p.balance, 'xp', p.xp, 'level', 1 + p.xp / 250,
    'grade', app.grade(p.xp), 'country', p.country, 'city', p.city, 'continent', app.continent_of(p.country), 'locale', p.locale, 'visibility', p.visibility, 'daily_limit', p.daily_limit,
    'paused_until', p.paused_until, 'created_at', p.created_at, 'staff', (select role from staff where user_id = p.id),
    'ledger_sum', (select coalesce(sum(delta), 0) from ledger where user_id = p.id),
    'picks', (select jsonb_build_object('played', count(*), 'hits', count(*) filter (where hit), 'points', coalesce(sum(points), 0)) from picks where user_id = p.id and points is not null),
    'trophies', (select coalesce(jsonb_agg(code), '[]') from trophies where user_id = p.id),
    'tickets', (select coalesce(jsonb_agg(app.ticket_json(k) order by k.created_at desc), '[]') from (select * from tickets where user_id = p.id order by created_at desc limit 20) k),
    'ledger', (select coalesce(jsonb_agg(to_jsonb(l) - 'user_id' order by id desc), '[]') from (select * from ledger where user_id = p.id order by id desc limit 30) l),
    'squads', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name, 'role', m.role, 'banned', m.banned)), '[]') from members m join squads q on q.id = m.squad_id where m.user_id = p.id),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('reason', reason, 'status', status, 'created_at', created_at) order by id desc), '[]') from reports where target_type = 'user' and target_id = p.id::text));
end $$;

create or replace function public.admin_squads(p_search text default '', p_filter text default 'live') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','moderator','operator');
begin
  return (select coalesce(jsonb_agg(app.squad_json(q, v) || jsonb_build_object('owner', (select pseudo from profiles where id = q.owner_id),
      'reports', (select count(*) from reports where target_type = 'squad' and target_id = q.id::text)) order by q.created_at desc), '[]')
    from (select * from squads where strpos(lower(name), lower(trim(p_search))) > 0 and case when p_filter = 'live' then closed_at is null else closed_at is not null end
          order by created_at desc limit 100) q);
end $$;

-- Coupe publique de zone : même moteur de points que create_squad. La zone est celle de l'administrateur au moment de la création.
create or replace function public.admin_create_cup(p_name text, p_capacity int, p_zone text, p_reason text) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r jsonb;
begin
  if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  if p_zone is not null and p_zone <> '' and p_zone not in ('city', 'country', 'continent') then perform app.fail('INVALID_INPUT'); end if;
  r := public.create_squad('cup', p_name, '', 'public', p_capacity, 1, false, false, nullif(p_zone, ''));
  perform app.log(v, 'cup.create', r ->> 'id', jsonb_build_object('zone', p_zone, 'reason', p_reason, 'capacity', p_capacity));
  return r;
end $$;

do $$ declare t record; f record; begin
  for t in select tablename from pg_tables where schemaname = 'app' loop
    execute format('alter table app.%I enable row level security', t.tablename);
  end loop;
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proconfig @> array['search_path=app, pg_temp'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker\_%' then 'service_role' else 'authenticated' end); -- worker_
  end loop;
end $$;
revoke all on all functions in schema app from public;
