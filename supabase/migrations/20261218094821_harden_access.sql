-- Horodatage Supabase attribué après l'installation du module 120000 en production.
-- À la reconstruction, les contrôles qui en dépendent sont rejoués par 120100.
-- Le schéma privé ne doit jamais dépendre du chemin de recherche de l'appelant.
alter function app.city_key(text) set search_path = app, pg_temp;
alter function app.plan_season() set search_path = app, pg_temp;
alter function app.weekly() set search_path = app, pg_temp;
alter function app.log_residence(uuid,text,text,text,text) set search_path = app, pg_temp;
alter function app.squad_json(app.squads,uuid) set search_path = app, pg_temp;
alter function app.zone_ok(app.squads,uuid) set search_path = app, pg_temp;
alter function app.join_squad(uuid,uuid) set search_path = app, pg_temp;
alter function app.clean_city(text) set search_path = app, pg_temp;
alter function app.allowed_country(text) set search_path = app, pg_temp;
alter function app.continent_of(text) set search_path = app, pg_temp;
alter function app.residence_locked(app.profiles) set search_path = app, pg_temp;

-- Classement local : ne pas publier la saisie libre des autres joueurs.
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
        'city', case when p_scope = 'city' and user_id = v then me.city end) j
      from b where rank <= 100 or user_id = v)
    select jsonb_build_object('computed_at', now(), 'players', (select count(*) from b), 'scope', p_scope, 'need_city', false,
      'rows', coalesce(jsonb_agg(j order by rank, user_id), '[]')) from x);
end $$;

-- Les fonctions du schéma app passent uniquement par les RPC du propriétaire.
revoke all on all functions in schema app from public, anon, authenticated;
