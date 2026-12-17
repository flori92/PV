-- Résidence : villes comparées sans accents ni tirets, coupes qui ne révèlent que leur zone, ville effaçable.

create or replace function app.city_key(p text) returns text language sql immutable as $$
  select nullif(trim(regexp_replace(regexp_replace(normalize(lower(p), NFD), '[\u0300-\u036f]', '', 'g'), '[-''’.[:space:]]+', ' ', 'g')), '')
$$;

alter table app.profiles drop column city_key;
alter table app.profiles add column city_key text generated always as (app.city_key(city)) stored;
create index profiles_city_rank on app.profiles (country, city_key) where city_key is not null;

update app.squads set zone_value = app.city_key(zone_city) where zone_kind = 'city';
update app.squads set zone_city = null, zone_country = case when zone_kind = 'country' then zone_country end where zone_kind in ('country', 'continent');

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
  v_first_city := cur.city is null and v_city is not null and not exists (select 1 from residence_changes where user_id = v and city_after is not null);
  -- Toujours immédiats : la toute première ville, et l'effacement de sa ville.
  if v_country_change or (v_city_change and v_city is not null and not v_first_city) then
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

create or replace function public.create_squad(p_kind text, p_name text, p_description text, p_visibility text, p_capacity int, p_weeks int,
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
    v_country := case when p_zone <> 'continent' then me.country end;
    v_city := case when p_zone = 'city' then me.city end;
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

revoke all on function app.city_key(text) from public;
