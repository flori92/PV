-- Les API publiques conservent les paramètres, valeurs par défaut, types et OID.
-- Aucune résolution dynamique de noms lors des requêtes des utilisateurs.
create schema predvibe_rpc;
revoke all on schema predvibe_rpc from public, anon, authenticated, service_role;

create table app.rpc_limits (
  user_id uuid not null references auth.users(id) on delete cascade,
  action text not null,
  since timestamptz not null,
  hits int not null check (hits > 0),
  primary key (user_id, action)
);
alter table app.rpc_limits enable row level security;
revoke all on app.rpc_limits from public, anon, authenticated, service_role;

-- Vérification en lecture seule pour les appels stables, y compris après déconnexion.
create function predvibe_rpc.require_session() returns void
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  if app.staff_session_aal() is null then perform app.fail('UNAUTHENTICATED', 401); end if;
end $$;

-- Une ligne par compte et famille. La mise à jour atomique sérialise les appels
-- parallèles. En cas d'erreur métier la transaction annule aussi le compteur.
create function predvibe_rpc.budget(p_action text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare cap int; v uuid := app.uid(); stamp timestamptz := clock_timestamp();
begin
  perform predvibe_rpc.require_session();
  cap := case p_action
    when 'messages' then 20 when 'invitations' then 12 when 'social' then 40
    when 'scores' then 60 when 'profil' then 15 when 'export' then 3
    when 'tickets' then 240 when 'registration' then 5 else 0 end;
  if cap = 0 then perform app.fail('FORBIDDEN',403); end if;
  insert into app.rpc_limits as b (user_id, action, since, hits)
    values (v, p_action, stamp, 1)
    on conflict (user_id,action) do update set
      since = case when b.since <= stamp - interval '1 minute' then stamp else b.since end,
      hits = case when b.since <= stamp - interval '1 minute' then 1 else b.hits + 1 end
    where b.hits < cap or b.since <= stamp - interval '1 minute';
  if not found then perform app.fail('RATE_LIMIT',429); end if;
end $$;
revoke all on all functions in schema predvibe_rpc from public, anon, authenticated, service_role;
grant execute on function predvibe_rpc.require_session(), predvibe_rpc.budget(text) to authenticated;
