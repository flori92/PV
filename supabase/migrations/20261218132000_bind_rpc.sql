-- Corps SQL précompilés avec BEGIN ATOMIC. Les droits EXECUTE ne donnent pas
-- USAGE sur predvibe_rpc. Les clients passent par le point d'entrée public.
do $bind$
declare r record; args text; guard text; lane text; body text; total int := 0;
  allowed constant text[] := array[
    'admin_allow_test_sources',
    'admin_announcements',
    'admin_audit',
    'admin_cancel_staff_invite',
    'admin_competitions',
    'admin_create_cup',
    'admin_dashboard',
    'admin_decide',
    'admin_delete_announcement',
    'admin_delete_competition',
    'admin_delete_player',
    'admin_fixtures',
    'admin_hero',
    'admin_hero_override',
    'admin_hero_remove',
    'admin_invite_staff',
    'admin_me',
    'admin_player',
    'admin_players',
    'admin_rank_fixture',
    'admin_rename_team',
    'admin_reports',
    'admin_request',
    'admin_requests',
    'admin_reset_pseudo',
    'admin_resolve_report',
    'admin_resync',
    'admin_save_announcement',
    'admin_save_competition',
    'admin_set_fixture',
    'admin_set_role',
    'admin_set_source',
    'admin_set_user_status',
    'admin_show_logos',
    'admin_sources',
    'admin_squad_action',
    'admin_squads',
    'admin_staff',
    'admin_teams',
    'block_user',
    'can_edit_banners',
    'clap',
    'coin_leaderboard',
    'create_duel',
    'create_invite',
    'create_squad',
    'data_sources',
    'delete_me',
    'delete_message',
    'export_me',
    'feed',
    'get_fixture',
    'get_squad',
    'home_hero',
    'join_public',
    'leaderboard',
    'leave_squad',
    'list_announcements',
    'list_competitions',
    'list_fixtures',
    'list_sports',
    'manage_member',
    'me',
    'my_ledger',
    'my_notifications',
    'my_squads',
    'my_stats',
    'my_tickets',
    'next_fixtures',
    'place_slip',
    'place_ticket',
    'post_message',
    'public_profile',
    'public_squads',
    'put_pick',
    'redeem_invite',
    'register',
    'remove_friend',
    'report',
    'request_friend',
    'respond_friend',
    'revoke_invites',
    'season',
    'social',
    'squad_messages',
    'toggle_favorite',
    'update_settings'
  ];
begin
  for r in
    select p.oid,p.proname as name,p.pronargs,p.provolatile,pg_get_function_arguments(p.oid) as params,
      pg_get_function_identity_arguments(p.oid) as signature, pg_get_function_result(p.oid) as result,
      pg_get_functiondef(p.oid) as ddl
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(allowed)
      and p.prosecdef and p.prokind='f' and p.proowner='postgres'::regrole
      and p.proconfig @> array['search_path=app, pg_temp'] and not p.proretset
      and p.proargmodes is null and p.provolatile in ('s','v')
      and has_function_privilege('authenticated',p.oid,'execute')
      and not has_function_privilege('anon',p.oid,'execute')
    order by p.oid
  loop
    body := replace(r.ddl,format('CREATE OR REPLACE FUNCTION public.%I(',r.name),
      format('CREATE OR REPLACE FUNCTION predvibe_rpc.%I(',r.name));
    if body=r.ddl then raise exception 'Unexpected RPC declaration %',r.name; end if;
    execute body;
    execute format('revoke all on function predvibe_rpc.%I(%s) from public, anon, authenticated, service_role',r.name,r.signature);
    execute format('grant execute on function predvibe_rpc.%I(%s) to authenticated',r.name,r.signature);
    select coalesce(string_agg('$'||i::text,', ' order by i),'') into args from generate_series(1,r.pronargs) i;
    lane := case
      when r.name = 'post_message' then 'messages'
      when r.name in ('request_friend','create_invite','redeem_invite','create_duel','create_squad','join_public') then 'invitations'
      when r.name in ('clap','report','block_user','respond_friend','toggle_favorite','manage_member','remove_friend','delete_message','leave_squad','revoke_invites') then 'social'
      when r.name = 'put_pick' then 'scores'
      when r.name = 'place_ticket' then 'tickets'
      when r.name = 'update_settings' then 'profil'
      when r.name = 'export_me' then 'export'
      when r.name = 'register' then 'registration' end;
    -- Les appels admin et stockage contrôlent eux-mêmes la session et le MFA.
    guard := case when left(r.name,6)='admin_' or r.name='can_edit_banners' then ''
      when lane is not null then format('select predvibe_rpc.budget(%L);',lane)
      else 'select predvibe_rpc.require_session();' end;
    execute format('create or replace function public.%I(%s) returns %s
        language sql %s security invoker set search_path=pg_catalog,pg_temp
        begin atomic %s select predvibe_rpc.%I(%s); end',
        r.name,r.params,r.result,case when r.provolatile='s' then 'stable' else 'volatile' end,
        guard,r.name,args);
    total := total + 1;
  end loop;
  if (select count(distinct p.proname) from pg_proc p where p.pronamespace='public'::regnamespace
      and p.proname=any(allowed) and not p.prosecdef and p.prosqlbody is not null
      and has_function_privilege('authenticated',p.oid,'execute')
      and not has_function_privilege('anon',p.oid,'execute')) <> cardinality(allowed)
      or has_schema_privilege('authenticated','predvibe_rpc','usage')
      or has_schema_privilege('anon','predvibe_rpc','usage') then
    raise exception 'RPC contract mismatch (%)',total;
  end if;
end $bind$;
