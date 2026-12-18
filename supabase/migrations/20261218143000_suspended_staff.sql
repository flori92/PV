-- Un compte suspendu garde sa ligne staff, mais plus aucun pouvoir : ni RPC, ni bannières.
-- Un signalement ne peut pas suspendre le superadmin (contournement de admin_set_user_status).

create or replace function app.staff_role(variadic p_roles text[]) returns uuid
language plpgsql stable security invoker set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if not exists (select 1 from app.staff where user_id = v and (role = any (p_roles) or role = 'superadmin')) then
    perform app.fail('FORBIDDEN', 403);
  end if;
  if exists (select 1 from app.profiles where id = v and status = 'suspended') then
    perform app.fail('SUSPENDED', 403);
  end if;
  if app.staff_session_aal() is distinct from 'aal2' then perform app.fail('MFA_REQUIRED', 403); end if;
  return v;
end $$;
revoke all on function app.staff_role(text[]) from public, anon, authenticated, service_role;

do $fix$
declare sch text;
begin
  sch := case when to_regprocedure('predvibe_rpc.admin_me()') is not null then 'predvibe_rpc' else 'public' end;
  execute format($fn$
    create or replace function %I.admin_me() returns jsonb
    language plpgsql stable security definer set search_path = app, pg_temp as $body$
    declare v uuid := app.uid(); assurance text := app.staff_session_aal();
    begin
      if assurance is null then return null; end if;
      return (
        select jsonb_build_object('role', s.role, 'mfa', assurance = 'aal2')
        from staff s join profiles p on p.id = s.user_id
        where s.user_id = v and p.status <> 'suspended');
    end $body$
  $fn$, sch);

  sch := case when to_regprocedure('predvibe_rpc.can_edit_banners()') is not null then 'predvibe_rpc' else 'public' end;
  execute format($fn$
    create or replace function %I.can_edit_banners() returns boolean
    language sql stable security definer set search_path = app, pg_temp as $body$
      select exists (
        select 1 from staff s join profiles p on p.id = s.user_id
        where s.user_id = auth.uid() and s.role in ('operator','superadmin') and p.status <> 'suspended')
        and coalesce(app.staff_session_aal() = 'aal2', false)
    $body$
  $fn$, sch);

  sch := case when to_regprocedure('predvibe_rpc.admin_resolve_report(bigint,text,text)') is not null then 'predvibe_rpc' else 'public' end;
  execute format($fn$
    create or replace function %I.admin_resolve_report(p_id bigint, p_action text, p_reason text) returns void
    language plpgsql security definer set search_path = app, pg_temp as $body$
    declare v uuid := app.staff_role('moderator'); r reports; u uuid;
    begin
      if p_action not in ('dismiss','hide','suspend') or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
      select * into r from reports where id = p_id and status = 'open' for update;
      if not found then perform app.fail('NOT_FOUND', 404); end if;
      if p_action = 'hide' then
        if r.target_type = 'message' then update messages set hidden = true where id = r.target_id::bigint;
        elsif r.target_type = 'squad' then update squads set name = 'Ligue ' || left(id::text, 4), description = '' where id = r.target_id::uuid;
        else perform app.fail('INVALID_INPUT'); end if;
      elsif p_action = 'suspend' then
        u := case r.target_type when 'user' then r.target_id::uuid when 'message' then (select user_id from messages where id = r.target_id::bigint)
          else (select owner_id from squads where id = r.target_id::uuid) end;
        if u = v or exists (select 1 from staff where user_id = u and role = 'superadmin') then perform app.fail('FORBIDDEN', 403); end if;
        update profiles set status = 'suspended' where id = u;
      end if;
      update reports set status = case when p_action = 'dismiss' then 'dismissed' else 'actioned' end where id = p_id;
      perform app.log(v, 'report.' || p_action, p_id::text, jsonb_build_object('reason', p_reason, 'target', r.target_type || ':' || r.target_id));
    end $body$
  $fn$, sch);
end $fix$;
