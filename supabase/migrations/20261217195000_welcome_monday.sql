-- Jeu gratuit : 1 000 VC à l'inscription, puis 100 VC chaque lundi 0 h UTC.
-- Pas de recharge quotidienne. Plafond 20 000 inchangé. Les soldes déjà ouverts ne sont pas recalculés.

create or replace function public.register(p_pseudo text, p_birthdate date, p_locale text, p_country text, p_rules_version text, p_competitions int[] default '{}', p_city text default null)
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
    insert into profiles (id, pseudo, locale, country, city, fav_competitions, residence_changed_at)
      values (v, trim(p_pseudo), coalesce(p_locale, 'fr'), v_country, v_city, coalesce(p_competitions, '{}'), now());
  exception when unique_violation then perform app.fail('PSEUDO_TAKEN', 409); end;
  perform app.log_residence(v, null, v_country, null, v_city);
  insert into consents (user_id, document, version) values (v, 'rules', p_rules_version), (v, 'privacy', p_rules_version), (v, 'adult', p_rules_version);
  perform app.credit(v, 1000, 'welcome', null, 'welcome:' || v);
  perform app.give_xp(v, 50, 'onboarding', null, 'onboarding:' || v);
  return public.me();
end $$;

create or replace function app.weekly() returns void language plpgsql as $$
declare v_key text := 'weekly:' || to_char(now() at time zone 'utc', 'IYYY-IW');
begin
  insert into app.jobs values (v_key) on conflict do nothing;
  if not found then return; end if;
  perform app.credit(id, least(100, 20000 - balance), 'weekly', v_key, v_key || ':' || id)
    from app.profiles where balance < 20000 and created_at < app.week_start();
  perform app.notify(user_id, 'weekly', jsonb_build_object('rank', rank, 'points', points))
    from app.standings(app.week_start() - interval '7 days', app.week_start());
  delete from app.throttle where at < now() - interval '2 days';
  delete from app.notifications where created_at < now() - interval '90 days';
end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proconfig @> array['search_path=app, pg_temp'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker\_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;
