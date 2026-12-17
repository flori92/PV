-- Classement sur tous les sports, scores jusqu'à 300, verrou de résidence dès l'inscription,
-- et bulletin simple / multiple / combiné.

alter table app.picks drop constraint if exists picks_home_check;
alter table app.picks drop constraint if exists picks_away_check;
alter table app.picks add constraint picks_home_check check (home between 0 and 300);
alter table app.picks add constraint picks_away_check check (away between 0 and 300);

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
  perform app.credit(v, 10000, 'welcome', null, 'welcome:' || v);
  perform app.give_xp(v, 50, 'onboarding', null, 'onboarding:' || v);
  return public.me();
end $$;

create or replace function public.put_pick(p_fixture uuid, p_home int, p_away int, p_version int default null)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); f fixtures; k picks;
begin
  if p_home is null or p_away is null or p_home not between 0 and 300 or p_away not between 0 and 300 then perform app.fail('INVALID_INPUT'); end if;
  select f1.* into f from fixtures f1 join ranked_fixtures r on r.fixture_id = f1.id where f1.id = p_fixture for share of f1;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if f.status <> 'scheduled' or f.kickoff <= clock_timestamp() then perform app.fail('MARKET_CLOSED', 409); end if;
  insert into picks (user_id, fixture_id, home, away) values (v, p_fixture, p_home, p_away) on conflict do nothing returning * into k;
  if not found then
    update picks set home = p_home, away = p_away, version = version + 1, updated_at = now()
      where user_id = v and fixture_id = p_fixture and version = p_version returning * into k;
    if not found then perform app.fail('VERSION_CONFLICT', 409); end if;
  end if;
  return jsonb_build_object('home', k.home, 'away', k.away, 'points', k.points, 'version', k.version);
end $$;

-- Jusqu'à 5 matchs classés par journée, tous sports confondus, les mêmes pour tous.
-- Le sport le moins représenté passe d'abord, puis le championnat le moins représenté.
create or replace function app.plan_season() returns void language plpgsql as $$
declare s app.seasons; w int; v_from timestamptz; r record; i int; k int;
begin
  select * into s from app.seasons where now() >= starts_at and now() < ends_at;
  if not found then
    insert into app.seasons (starts_at, ends_at) values (app.week_start(), app.week_start() + interval '8 weeks') returning * into s;
  end if;
  if exists (select 1 from app.competitions c join app.rounds rd on rd.competition_id = c.id and rd.season = c.season
      where c.enabled and c.sport = 'football' group by c.id having count(rd.tried_at) < least(5, c.rounds)) then return; end if;
  for i in 0..1 loop
    v_from := app.week_start() + i * interval '7 days';
    exit when v_from >= s.ends_at;
    w := 1 + floor(extract(epoch from v_from - s.starts_at) / 604800);
    for k in 1 .. 5 - (select count(*)::int from app.ranked_fixtures where season_id = s.id and matchday = w) loop
      select f.id into r from app.fixtures f join app.competitions c on c.id = f.competition_id
        where c.enabled and f.kickoff > greatest(v_from, now() + interval '2 hours') and f.kickoff < v_from + interval '7 days'
          and f.status = 'scheduled' and not f.hidden and not f.suspended
          and not exists (select 1 from app.ranked_fixtures rf where rf.fixture_id = f.id)
        order by (select count(*) from app.ranked_fixtures rf join app.fixtures x on x.id = rf.fixture_id
                  join app.competitions cx on cx.id = x.competition_id
                  where rf.season_id = s.id and rf.matchday = w and cx.sport = c.sport),
                 (select count(*) from app.ranked_fixtures rf join app.fixtures x on x.id = rf.fixture_id
                  where rf.season_id = s.id and rf.matchday = w and x.competition_id = f.competition_id),
                 c.priority, f.kickoff, f.id
        limit 1;
      exit when not found;
      insert into app.ranked_fixtures values (r.id, s.id, w);
    end loop;
  end loop;
end $$;

-- p_mode : single (1 match), multiple (un simple par match, même mise), combo (un ticket, cotes multipliées).
-- Le multiple est atomique : si un simple est refusé, aucun n'est débité.
create function public.place_slip(p_mode text, p_stake int, p_selections jsonb, p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare n int; i int; one jsonb; tickets jsonb := '[]'; v_potential bigint := 0; v_key uuid;
begin
  if p_mode is null or p_mode not in ('single', 'multiple', 'combo') or p_idempotency_key is null then perform app.fail('INVALID_INPUT'); end if;
  if jsonb_typeof(p_selections) is distinct from 'array' then perform app.fail('INVALID_INPUT'); end if;
  n := jsonb_array_length(p_selections);
  if p_mode = 'single' and n <> 1 then perform app.fail('INVALID_SELECTIONS'); end if;
  if p_mode in ('multiple', 'combo') and n not between 2 and 5 then perform app.fail('INVALID_SELECTIONS'); end if;
  if p_mode <> 'multiple' then
    one := public.place_ticket(p_stake, p_selections, p_idempotency_key);
    return jsonb_build_object('mode', p_mode, 'stake', p_stake, 'potential', one -> 'potential', 'tickets', jsonb_build_array(one));
  end if;
  for i in 0 .. n - 1 loop
    v_key := md5(p_idempotency_key::text || ':' || i::text)::uuid;
    one := public.place_ticket(p_stake, jsonb_build_array(p_selections -> i), v_key);
    tickets := tickets || jsonb_build_array(one);
    v_potential := v_potential + coalesce((one ->> 'potential')::bigint, 0);
  end loop;
  return jsonb_build_object('mode', 'multiple', 'stake', p_stake * n, 'potential', v_potential, 'tickets', tickets);
end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proconfig @> array['search_path=app, pg_temp'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker\_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;
