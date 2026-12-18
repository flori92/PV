-- Durcissement accès back-office / tickets. Toujours rejouable : create or replace, pas de garde
-- qui saute le remplacement des fonctions si le trigger d'invitation existe déjà.

-- Invalider les invitations dès le retrait du rôle, même s'il est accordé de nouveau.
create or replace function app.revoke_staff_invites() returns trigger
language plpgsql security definer set search_path = app, pg_temp as $$
begin
  if old.role = 'superadmin' and (tg_op = 'DELETE' or new.role <> 'superadmin') then
    delete from staff_invites where invited_by = old.user_id;
  end if;
  return null;
end $$;
revoke all on function app.revoke_staff_invites() from public, anon, authenticated, service_role;
drop trigger if exists staff_revoke_invites on app.staff;
create trigger staff_revoke_invites after delete or update of role on app.staff
  for each row execute function app.revoke_staff_invites();

create or replace function app.apply_staff_invite() returns trigger language plpgsql security definer set search_path = app, pg_temp as $$
declare i staff_invites;
begin
  if new.email_confirmed_at is null then return new; end if;
  select * into i from staff_invites where email = lower(new.email);
  if not found then return new; end if;
  -- Même ordre de verrouillage que pour la révocation. Ignorer une invitation remplacée.
  perform 1 from staff where user_id = i.invited_by and role = 'superadmin' for share;
  if not found then return new; end if;
  delete from staff_invites where email = i.email and invited_by = i.invited_by
    and created_at = i.created_at and role = i.role;
  if not found then return new; end if;
  if i.created_at + interval '7 days' <= clock_timestamp() or i.invited_by = new.id then
    perform app.log(i.invited_by, 'staff.invite_invalid', new.id::text, '{}');
    return new;
  end if;
  insert into staff (user_id, role) values (new.id, i.role) on conflict (user_id) do nothing;
  if found then
    perform app.log(i.invited_by, 'staff.grant', new.id::text, jsonb_build_object('role', i.role, 'via', 'invitation'));
  end if;
  return new;
end $$;

create or replace function public.admin_staff() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  return jsonb_build_object(
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', s.user_id, 'email', u.email, 'role', s.role, 'pseudo', p.pseudo, 'me', s.user_id = v) order by u.email), '[]')
      from staff s join auth.users u on u.id = s.user_id left join profiles p on p.id = s.user_id),
    'invites', (select coalesce(jsonb_agg(jsonb_build_object('email', email, 'role', role, 'created_at', created_at, 'expires_at', created_at + interval '7 days') order by created_at desc), '[]') from staff_invites));
end $$;

create or replace function public.admin_invite_staff(p_email text, p_role text) returns text
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin'); e text := lower(trim(p_email)); u auth.users; v_known boolean := false;
begin
  if e is null or p_role is null or e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or p_role not in ('support','moderator','operator','validator','superadmin') then perform app.fail('INVALID_INPUT'); end if;
  select * into u from auth.users where lower(email) = e;
  v_known := found;
  if v_known and u.id = v then perform app.fail('FORBIDDEN', 403); end if;
  -- Re-vérifier le rôle sous verrou avant tout octroi immédiat (évite un TOCTOU après révocation).
  perform 1 from staff where user_id = v and role = 'superadmin' for share;
  if not found then perform app.fail('FORBIDDEN', 403); end if;
  if v_known and u.email_confirmed_at is not null then
    delete from staff_invites where email = e;
    insert into staff (user_id, role) values (u.id, p_role) on conflict (user_id) do update set role = excluded.role;
    perform app.log(v, 'staff.grant', u.id::text, jsonb_build_object('role', p_role));
    return 'granted';
  end if;
  insert into staff_invites (email, role, invited_by) values (e, p_role, v) on conflict (email) do update set role = excluded.role, invited_by = v, created_at = now();
  perform app.log(v, 'staff.invite', e, jsonb_build_object('role', p_role));
  return 'invited';
end $$;

-- Le ticket doit confirmer explicitement la version du coefficient affiché.
create or replace function public.place_ticket(p_stake int, p_selections jsonb, p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); me profiles; t tickets; s jsonb; f fixtures; v_hash text; v_factor numeric := 1; x numeric; n int;
        v_synced timestamptz; v_seen uuid[] := '{}';
        v_slip uuid := nullif(current_setting('predvibe.slip', true), '')::uuid;
begin
  if p_idempotency_key is null then perform app.fail('INVALID_INPUT'); end if;
  -- Le verrou sur le portefeuille sérialise les tickets d'un même joueur.
  select * into me from profiles where id = v for update;
  v_hash := md5(p_stake || '|' || p_selections::text);
  select * into t from tickets where user_id = v and idempotency_key = p_idempotency_key;
  if found then
    if t.payload_hash is distinct from v_hash then perform app.fail('IDEMPOTENCY_CONFLICT', 409); end if;
    return app.ticket_json(t);
  end if;

  if me.paused_until > now() then perform app.fail('PAUSED', 403); end if;
  if p_stake is null or p_stake not between 100 and 1000 then perform app.fail('INVALID_STAKE'); end if;
  if jsonb_typeof(p_selections) is distinct from 'array' then perform app.fail('INVALID_INPUT'); end if;
  n := jsonb_array_length(p_selections);
  if n not between 1 and 5 then perform app.fail('INVALID_SELECTIONS'); end if;
  if app.staked_today(v) + p_stake > me.daily_limit then perform app.fail('LIMIT_REACHED', 422, 'daily'); end if;
  -- Un bulletin de simples compte pour un seul ticket dans la limite de 10 par jour.
  if (v_slip is null or not exists (select 1 from tickets where user_id = v and slip_key = v_slip))
     and (select count(distinct coalesce(slip_key, id)) from tickets where user_id = v and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc') >= 10 then
    perform app.fail('LIMIT_REACHED', 422, 'count'); end if;
  if me.balance < p_stake then perform app.fail('INSUFFICIENT_COINS'); end if;

  for s in select * from jsonb_array_elements(p_selections) loop
    select * into f from fixtures where id = (s ->> 'fixture')::uuid for share;
    if not found or f.hidden or f.suspended or f.status <> 'scheduled' or f.kickoff <= clock_timestamp() or f.odds_id is null then
      perform app.fail('MARKET_CLOSED', 409, s ->> 'fixture'); end if;
    if f.id = any (v_seen) then perform app.fail('INVALID_SELECTIONS'); end if;
    v_seen := v_seen || f.id;
    select synced_at into v_synced from rounds where (competition_id, season, round) = (f.competition_id, f.season, f.round);
    if v_synced is null or v_synced < now() - interval '13 hours' then perform app.fail('DATA_STALE', 503); end if;
    if f.odds_id is distinct from (s ->> 'odds_id')::bigint then perform app.fail('COEFFICIENT_CHANGED', 409, f.id::text); end if;
    select (factors ->> (s ->> 'key'))::numeric into x from odds where id = f.odds_id;
    if x is null then perform app.fail('MARKET_CLOSED', 409, f.id::text); end if;
    if (select count(*) from selections z join tickets k on k.id = z.ticket_id where k.user_id = v and z.fixture_id = f.id) >= 3 then
      perform app.fail('LIMIT_REACHED', 422, 'match'); end if;
    v_factor := v_factor * x;
  end loop;
  if v_factor > 20 then perform app.fail('LIMIT_REACHED', 422, 'factor'); end if;

  insert into tickets (user_id, stake, factor, idempotency_key, payload_hash, slip_key)
    values (v, p_stake, round(v_factor, 4), p_idempotency_key, v_hash, v_slip) returning * into t;
  insert into selections (ticket_id, fixture_id, key, factor, odds_id)
    select t.id, f2.id, e ->> 'key', (o.factors ->> (e ->> 'key'))::numeric, o.id
    from jsonb_array_elements(p_selections) e join fixtures f2 on f2.id = (e ->> 'fixture')::uuid join odds o on o.id = f2.odds_id;
  perform app.credit(v, -p_stake, 'stake', t.id::text, 'stake:' || t.id);
  return app.ticket_json(t);
exception when invalid_text_representation then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

do $$ begin
  if to_regprocedure('public.can_edit_banners()') is not null
     and to_regprocedure('app.staff_session_aal()') is not null then
    execute $f$
      create or replace function public.can_edit_banners() returns boolean
      language sql stable security definer set search_path = app, pg_temp as $fn$
        select exists (select 1 from staff where user_id = auth.uid() and role in ('operator','superadmin'))
          and coalesce(app.staff_session_aal() = 'aal2', false)
      $fn$
    $f$;
  end if;
end $$;
