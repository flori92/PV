-- Développement et tests uniquement : remplace le strict nécessaire de Supabase sur un PostgreSQL nu.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  end if;
end $$;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text unique, password text, created_at timestamptz default now(), email_confirmed_at timestamptz default now());
create table auth.sessions (
  token text unique not null, user_id uuid not null references auth.users on delete cascade,
  id uuid primary key default gen_random_uuid(), aal text not null default 'aal1', not_after timestamptz
);
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create schema vault; create view vault.decrypted_secrets as select null::text as name, null::text as decrypted_secret where false;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt() ->> 'sub')::uuid $$;
grant usage on schema auth, public to anon, authenticated, service_role;
