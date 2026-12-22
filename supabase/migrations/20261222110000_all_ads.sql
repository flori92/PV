-- Toutes les annonces sont acceptées (décision du 22/12/2026). Pour les paris et jeux d'argent :
-- pays ciblés et licence déclarée, mention 18+, rien pendant une pause, et chaque joueur peut les masquer.
alter table app.ads add column gambling boolean not null default false;
alter table app.ad_consents add column hide_gambling boolean not null default false;
alter table app.ad_consents alter column personal set default false;
update app.ads set body_fr = 'Touchez des fans de sport, par pays, ville, sport ou équipe.', body_en = 'Reach sports fans by country, city, sport or team.'
  where advertiser = 'PredVibe' and placement = 'sidebar';

create or replace function predvibe_rpc.admin_save_ad(p jsonb) returns bigint
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint; tgt jsonb := app.ad_target(p);
begin
  -- Toutes les annonces sont acceptées. Les paris : pays ciblés obligatoires et licence déclarée, gardée dans l'audit.
  if p ->> 'gambling' = 'true' and (jsonb_array_length(tgt -> 'countries') = 0 or p ->> 'licensed' is distinct from 'true') then perform app.fail('INVALID_INPUT'); end if;
  insert into ads (advertiser, title_fr, title_en, body_fr, body_en, image_url, link, placement, weight, max_views, starts_at, ends_at, created_by,
      countries, cities, sports, teams, squads, gambling)
    values (trim(p ->> 'advertiser'), trim(p ->> 'title_fr'), trim(p ->> 'title_en'), trim(coalesce(p ->> 'body_fr', '')), trim(coalesce(p ->> 'body_en', '')), nullif(p ->> 'image', ''),
      trim(p ->> 'link'), p ->> 'placement', coalesce((p ->> 'weight')::int, 1), (p ->> 'max_views')::int, (p ->> 'starts_at')::timestamptz, (p ->> 'ends_at')::timestamptz, v,
      array(select jsonb_array_elements_text(tgt -> 'countries')), array(select jsonb_array_elements_text(tgt -> 'cities')), array(select jsonb_array_elements_text(tgt -> 'sports')),
      array(select (jsonb_array_elements_text(tgt -> 'teams'))::int), array(select (jsonb_array_elements_text(tgt -> 'squads'))::uuid), coalesce((p ->> 'gambling')::boolean, false)) returning id into r;
  perform app.log(v, 'ad.save', r::text, p || jsonb_build_object('target', tgt));
  return r;
exception when check_violation or not_null_violation or invalid_text_representation or invalid_datetime_format then perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function predvibe_rpc.pick_ad(p_placement text, p_context jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); me profiles; mine boolean; paused boolean; no_bets boolean; c_sport text := p_context ->> 'sport'; c_squad uuid; c_teams int[];
        my_sports text[]; my_teams int[]; my_squads uuid[];
begin
  select * into me from profiles where id = v;
  if (select value = 'true' from settings where key = 'ads_enabled') is not true then return null; end if;
  paused := coalesce(me.paused_until > now(), false);
  no_bets := paused or coalesce((select hide_gambling from ad_consents where user_id = v), false);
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
      'image', a.image_url, 'link', a.link, 'personal', mine, 'gambling', a.gambling,
      -- Pourquoi cette annonce : affiché au joueur, critère par critère.
      'why', to_jsonb(array_remove(array[
        case when cardinality(a.countries) > 0 then 'country' end, case when cardinality(a.cities) > 0 then 'city' end,
        case when cardinality(a.sports) > 0 then case when c_sport = any(a.sports) then 'sport' else 'habit_sport' end end,
        case when cardinality(a.teams) > 0 then case when c_teams && a.teams then 'team' else 'habit_team' end end,
        case when cardinality(a.squads) > 0 then case when c_squad = any(a.squads) then 'squad' else 'habit_squad' end end], null)))
    from ads a
    where a.active and a.placement = p_placement and not (a.gambling and no_bets) and now() between a.starts_at and a.ends_at
      and (a.max_views is null or a.max_views > (select coalesce(sum(views), 0) from ad_days d where d.ad_id = a.id))
      and (cardinality(a.countries) = 0 or me.country = any(a.countries))
      and (cardinality(a.cities) = 0 or app.city_key(me.city) = any(a.cities))
      and (cardinality(a.sports) = 0 or c_sport = any(a.sports) or (mine and my_sports && a.sports))
      and (cardinality(a.teams) = 0 or c_teams && a.teams or (mine and my_teams && a.teams))
      and (cardinality(a.squads) = 0 or c_squad = any(a.squads) or (mine and my_squads && a.squads))
    order by (cardinality(a.countries) > 0)::int + (cardinality(a.cities) > 0)::int + (cardinality(a.sports) > 0)::int
      + (cardinality(a.teams) > 0)::int + (cardinality(a.squads) > 0)::int desc, -ln(1 - random()) / a.weight limit 1);
end $$;

create or replace function predvibe_rpc.ad_consent() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  return (select jsonb_build_object('personal', personal, 'hide_gambling', hide_gambling, 'decided_at', decided_at) from ad_consents where user_id = v);
end $$;

create function predvibe_rpc.set_hide_gambling(p_hide boolean) returns void language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if p_hide is null then perform app.fail('INVALID_INPUT'); end if;
  insert into ad_consents (user_id, personal, hide_gambling) values (v, false, p_hide)
    on conflict (user_id) do update set hide_gambling = excluded.hide_gambling, decided_at = now();
end $$;
create function public.set_hide_gambling(p_hide boolean) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.budget('profil'); select predvibe_rpc.set_hide_gambling(p_hide); end;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'predvibe_rpc') and p.proname = 'set_hide_gambling' loop
    execute format('revoke all on function %s from public, anon, service_role', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
