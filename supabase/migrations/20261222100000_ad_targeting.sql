-- Annonces ciblées. Toujours possibles : le contexte (match, sport, ligue ouverte) et le pays ou la ville déclarés.
-- Les habitudes du joueur (sports joués, équipes suivies, ligues) seulement avec son accord, révocable à tout moment.
alter table app.ads drop constraint ads_placement_check;
alter table app.ads add constraint ads_placement_check check (placement in ('sidebar', 'home', 'match', 'trends', 'squad'));
alter table app.ads add column countries text[] not null default '{}';
alter table app.ads add column cities text[] not null default '{}';
alter table app.ads add column sports text[] not null default '{}';
alter table app.ads add column teams int[] not null default '{}';
alter table app.ads add column squads uuid[] not null default '{}';

create table app.ad_consents (
  user_id uuid primary key references app.profiles on delete cascade,
  personal boolean not null,
  decided_at timestamptz not null default now()
);
alter table app.ad_consents enable row level security;
revoke all on app.ad_consents from public, anon, authenticated, service_role;

-- Cible saisie au back-office : codes pays, villes, sports, noms exacts d'équipes et de ligues. Un nom inconnu bloque l'enregistrement.
create function app.ad_target(p jsonb) returns jsonb language plpgsql stable set search_path = app, pg_temp as $$
declare c text[]; t int[]; s uuid[]; n text; x jsonb := coalesce(p -> 'target', '{}');
begin
  c := array(select upper(trim(v)) from jsonb_array_elements_text(coalesce(x -> 'countries', '[]')) v where trim(v) <> '');
  if exists (select 1 from unnest(c) k where not exists (select 1 from countries where code = k)) then perform app.fail('INVALID_INPUT'); end if;
  for n in select trim(v) from jsonb_array_elements_text(coalesce(x -> 'teams', '[]')) v where trim(v) <> '' loop
    t := t || coalesce((select id from teams where lower(coalesce(label, name)) = lower(n) or lower(name) = lower(n) order by id limit 1), -1);
  end loop;
  for n in select trim(v) from jsonb_array_elements_text(coalesce(x -> 'squads', '[]')) v where trim(v) <> '' loop
    s := s || (select id from squads where lower(name) = lower(n) and not cancelled order by created_at desc limit 1);
  end loop;
  if -1 = any(t) or array_position(s, null) is not null then perform app.fail('INVALID_INPUT'); end if;
  return jsonb_build_object('countries', to_jsonb(c),
    'cities', (select coalesce(jsonb_agg(distinct app.city_key(v)), '[]') from jsonb_array_elements_text(coalesce(x -> 'cities', '[]')) v where app.city_key(v) is not null),
    'sports', (select coalesce(jsonb_agg(distinct v), '[]') from jsonb_array_elements_text(coalesce(x -> 'sports', '[]')) v where exists (select 1 from sports where code = v)),
    'teams', to_jsonb(coalesce(t, '{}')), 'squads', to_jsonb(coalesce(s, '{}')));
end $$;

drop function public.pick_ad(text);
drop function predvibe_rpc.pick_ad(text);
-- p_context : ce que l'écran montre ({"sport", "teams", "squad"}). Le plus précis l'emporte, puis le poids.
create function predvibe_rpc.pick_ad(p_placement text, p_context jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); me profiles; mine boolean; c_sport text := p_context ->> 'sport'; c_squad uuid; c_teams int[];
        my_sports text[]; my_teams int[]; my_squads uuid[];
begin
  select * into me from profiles where id = v;
  if (select value = 'true' from settings where key = 'ads_enabled') is not true or me.paused_until > now() then return null; end if;
  begin
    c_squad := nullif(p_context ->> 'squad', '')::uuid;
    c_teams := array(select (jsonb_array_elements_text(coalesce(p_context -> 'teams', '[]')))::int);
  exception when invalid_text_representation then perform app.fail('INVALID_INPUT');
  end;
  mine := coalesce((select personal from ad_consents where user_id = v), false);
  if mine then
    -- Habitudes : sports joués ces 90 jours, compétitions favorites, équipes suivies, ligues.
    my_sports := array(select distinct k.sport from (
        select f.competition_id from picks p join fixtures f on f.id = p.fixture_id where p.user_id = v and f.kickoff > now() - interval '90 days'
        union select f.competition_id from selections s join tickets t on t.id = s.ticket_id join fixtures f on f.id = s.fixture_id where t.user_id = v and t.created_at > now() - interval '90 days'
        union select unnest(me.fav_competitions)) x join competitions k on k.id = x.competition_id);
    my_teams := array(select team_id from team_follows where user_id = v);
    my_squads := array(select squad_id from members where user_id = v and not banned);
  end if;
  return (select jsonb_build_object('id', a.id, 'advertiser', a.advertiser, 'title_fr', a.title_fr, 'title_en', a.title_en, 'body_fr', a.body_fr, 'body_en', a.body_en,
      'image', a.image_url, 'link', a.link, 'personal', mine,
      -- Pourquoi cette annonce : affiché au joueur, critère par critère.
      'why', to_jsonb(array_remove(array[
        case when cardinality(a.countries) > 0 then 'country' end, case when cardinality(a.cities) > 0 then 'city' end,
        case when cardinality(a.sports) > 0 then case when c_sport = any(a.sports) then 'sport' else 'habit_sport' end end,
        case when cardinality(a.teams) > 0 then case when c_teams && a.teams then 'team' else 'habit_team' end end,
        case when cardinality(a.squads) > 0 then case when c_squad = any(a.squads) then 'squad' else 'habit_squad' end end], null)))
    from ads a
    where a.active and a.placement = p_placement and now() between a.starts_at and a.ends_at
      and (a.max_views is null or a.max_views > (select coalesce(sum(views), 0) from ad_days d where d.ad_id = a.id))
      and (cardinality(a.countries) = 0 or me.country = any(a.countries))
      and (cardinality(a.cities) = 0 or app.city_key(me.city) = any(a.cities))
      and (cardinality(a.sports) = 0 or c_sport = any(a.sports) or (mine and my_sports && a.sports))
      and (cardinality(a.teams) = 0 or c_teams && a.teams or (mine and my_teams && a.teams))
      and (cardinality(a.squads) = 0 or c_squad = any(a.squads) or (mine and my_squads && a.squads))
    order by (cardinality(a.countries) > 0)::int + (cardinality(a.cities) > 0)::int + (cardinality(a.sports) > 0)::int
      + (cardinality(a.teams) > 0)::int + (cardinality(a.squads) > 0)::int desc, -ln(1 - random()) / a.weight limit 1);
end $$;

create function predvibe_rpc.ad_consent() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  return (select jsonb_build_object('personal', personal, 'decided_at', decided_at) from ad_consents where user_id = v);
end $$;
create function predvibe_rpc.set_ad_consent(p_personal boolean) returns void language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if p_personal is null then perform app.fail('INVALID_INPUT'); end if;
  insert into ad_consents (user_id, personal) values (v, p_personal)
    on conflict (user_id) do update set personal = excluded.personal, decided_at = now();
end $$;

create or replace function predvibe_rpc.admin_save_ad(p jsonb) returns bigint
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint; tgt jsonb := app.ad_target(p);
begin
  -- Règle du produit : ni pari, ni casino, ni argent réel. La déclaration reste dans l'audit.
  if p ->> 'no_gambling' is distinct from 'true' then perform app.fail('INVALID_INPUT'); end if;
  insert into ads (advertiser, title_fr, title_en, body_fr, body_en, image_url, link, placement, weight, max_views, starts_at, ends_at, created_by,
      countries, cities, sports, teams, squads)
    values (trim(p ->> 'advertiser'), trim(p ->> 'title_fr'), trim(p ->> 'title_en'), trim(coalesce(p ->> 'body_fr', '')), trim(coalesce(p ->> 'body_en', '')), nullif(p ->> 'image', ''),
      trim(p ->> 'link'), p ->> 'placement', coalesce((p ->> 'weight')::int, 1), (p ->> 'max_views')::int, (p ->> 'starts_at')::timestamptz, (p ->> 'ends_at')::timestamptz, v,
      array(select jsonb_array_elements_text(tgt -> 'countries')), array(select jsonb_array_elements_text(tgt -> 'cities')), array(select jsonb_array_elements_text(tgt -> 'sports')),
      array(select (jsonb_array_elements_text(tgt -> 'teams'))::int), array(select (jsonb_array_elements_text(tgt -> 'squads'))::uuid)) returning id into r;
  perform app.log(v, 'ad.save', r::text, p || jsonb_build_object('target', tgt));
  return r;
exception when check_violation or not_null_violation or invalid_text_representation or invalid_datetime_format then perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function predvibe_rpc.admin_ads() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support', 'operator');
  return jsonb_build_object('enabled', (select value = 'true' from settings where key = 'ads_enabled'), 'ads',
    (select coalesce(jsonb_agg(to_jsonb(a) - 'created_by' || jsonb_build_object('team_names', (select coalesce(jsonb_agg(coalesce(t.label, t.name)), '[]') from teams t where t.id = any(a.teams)),
      'squad_names', (select coalesce(jsonb_agg(s.name), '[]') from squads s where s.id = any(a.squads))) || (select jsonb_build_object('views', coalesce(sum(views), 0), 'clicks', coalesce(sum(clicks), 0)) from ad_days d where d.ad_id = a.id) order by a.ends_at desc), '[]') from ads a));
end $$;

create function public.pick_ad(p_placement text, p_context jsonb default '{}') returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.pick_ad(p_placement, p_context); end;
create function public.ad_consent() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.ad_consent(); end;
create function public.set_ad_consent(p_personal boolean) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.budget('profil'); select predvibe_rpc.set_ad_consent(p_personal); end;
revoke all on function app.ad_target(jsonb) from public, anon, authenticated;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'predvibe_rpc')
      and p.proname in ('pick_ad', 'ad_consent', 'set_ad_consent') loop
    execute format('revoke all on function %s from public, anon, service_role', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
