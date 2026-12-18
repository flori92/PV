-- Contrôle réservé au back-office. Le JWT et la session doivent concorder.
-- Aucun accès direct à auth.sessions n'est accordé aux rôles clients.
create or replace function app.staff_session_aal() returns text
language sql stable security invoker set search_path = app, pg_temp as $$
  select case when s.aal::text = 'aal2' and auth.jwt()->>'aal' = 'aal2'
              then 'aal2' else 'aal1' end
  from auth.sessions s
  where s.id = case when auth.jwt()->>'session_id' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                    then (auth.jwt()->>'session_id')::uuid end
    and s.user_id = auth.uid()
    and (s.not_after is null or s.not_after > statement_timestamp())
$$;
revoke all on function app.staff_session_aal() from public, anon, authenticated, service_role;

create or replace function app.staff_role(variadic p_roles text[]) returns uuid
language plpgsql stable security invoker set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if not exists (select 1 from app.staff where user_id = v and (role = any (p_roles) or role = 'superadmin')) then
    perform app.fail('FORBIDDEN', 403);
  end if;
  if app.staff_session_aal() is distinct from 'aal2' then perform app.fail('MFA_REQUIRED', 403); end if;
  return v;
end $$;
revoke all on function app.staff_role(text[]) from public, anon, authenticated, service_role;

-- Le premier facteur suffit uniquement pour afficher le contrôle MFA.
create or replace function public.admin_me() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); assurance text := app.staff_session_aal();
begin
  if assurance is null then return null; end if;
  return (select jsonb_build_object('role', role, 'mfa', assurance = 'aal2') from staff where user_id = v);
end $$;

-- À la reconstruction, le module de stockage peut arriver après cette migration.
do $gate$
begin
  if to_regprocedure('public.can_edit_banners()') is not null then
    create or replace function public.can_edit_banners() returns boolean
    language sql stable security definer set search_path = app, pg_temp as $$
      select exists (select 1 from staff where user_id = auth.uid() and role in ('operator','superadmin'))
        and coalesce(app.staff_session_aal() = 'aal2', false)
    $$;
  end if;
end $gate$;
