-- PredVibe : amis, squads, duels, coupes, discussions, signalements.

-- ---------------------------------------------------------------- amis
create function public.social() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return jsonb_build_object(
    'friends', (select coalesce(jsonb_agg(app.user_json(v, x) order by app.label(v, x)), '[]') from app.friends(v) x),
    'received', (select coalesce(jsonb_agg(app.user_json(v, a) || jsonb_build_object('pseudo', p.pseudo)), '[]')
      from friendships f join profiles p on p.id = f.a where f.b = v and not accepted),
    'sent', (select coalesce(jsonb_agg(app.user_json(v, b) || jsonb_build_object('pseudo', p.pseudo)), '[]')
      from friendships f join profiles p on p.id = f.b where f.a = v and not accepted),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'pseudo', p.pseudo)), '[]')
      from blocks b join profiles p on p.id = b.blocked where b.blocker = v));
end $$;

create function public.request_friend(p_pseudo text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); o uuid;
begin
  perform app.throttled(v, 'friend', 20, interval '1 hour');
  select id into o from profiles where pseudo_key = lower(trim(p_pseudo)) and status = 'active';
  if o is null or o = v or app.blocked(v, o) then perform app.fail('NOT_FOUND', 404); end if;
  -- Deux demandes croisées valent acceptation.
  update friendships set accepted = true where a = o and b = v and not accepted;
  if found then return; end if;
  insert into friendships (a, b) values (v, o) on conflict do nothing;
  if found then perform app.notify(o, 'friend', jsonb_build_object('pseudo', (select pseudo from profiles where id = v))); end if;
end $$;

create function public.respond_friend(p_user uuid, p_accept boolean) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if p_accept then update friendships set accepted = true where a = p_user and b = v;
  else delete from friendships where a = p_user and b = v and not accepted; end if;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
end $$;

create function public.remove_friend(p_user uuid) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin delete from friendships where (a, b) in ((v, p_user), (p_user, v)); end $$;

create function public.block_user(p_user uuid, p_block boolean default true) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if p_block then
    if v = p_user or not exists (select 1 from profiles where id = p_user) then perform app.fail('NOT_FOUND', 404); end if;
    insert into blocks values (v, p_user) on conflict do nothing;
    delete from friendships where (a, b) in ((v, p_user), (p_user, v));
  else delete from blocks where blocker = v and blocked = p_user; end if;
end $$;

create function public.public_profile(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if not app.can_view(v, p_user) then perform app.fail('FORBIDDEN', 403); end if;
  return app.user_json(v, p_user) || jsonb_build_object(
    'friend', p_user in (select app.friends(v)),
    'trophies', (select coalesce(jsonb_agg(code), '[]') from trophies where user_id = p_user),
    'played', (select count(*) from picks where user_id = p_user and points is not null),
    'hits', (select count(*) from picks where user_id = p_user and hit));
end $$;

-- Fil : uniquement les amis qui ont choisi de partager leur activité. Aucun montant n'y figure.
create function public.feed() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return (with who as (select id from profiles where share_activity and (id = v or id in (select app.friends(v)))),
    items as (
      select 'trophy:' || t.user_id || ':' || t.code key, t.user_id, 'trophy' kind, jsonb_build_object('code', t.code) payload, t.earned_at at
        from trophies t join who on who.id = t.user_id
      union all
      select 'exact:' || p.user_id || ':' || p.fixture_id, p.user_id, 'exact',
        jsonb_build_object('fixture', f.id, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'home_score', f.home_score, 'away_score', f.away_score), f.updated_at
        from picks p join who on who.id = p.user_id join fixtures f on f.id = p.fixture_id
        join teams h on h.id = f.home_id join teams a on a.id = f.away_id where p.exact
      union all
      select 'win:' || s.id, s.winner_id, 'squad_win', jsonb_build_object('name', s.name), s.closed_at
        from squads s join who on who.id = s.winner_id where s.closed_at is not null
    ), top as (select * from items order by at desc limit 40)
    select coalesce(jsonb_agg(jsonb_build_object('key', key, 'user', app.user_json(v, user_id), 'kind', kind, 'payload', payload, 'at', at,
      'claps', (select count(*) from reactions r where r.item = key),
      'clapped', exists (select 1 from reactions r where r.item = key and r.user_id = v)) order by at desc), '[]') from top);
end $$;

create function public.clap(p_item text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if not exists (select 1 from jsonb_array_elements(public.feed()) e where e ->> 'key' = p_item) then perform app.fail('NOT_FOUND', 404); end if;
  delete from reactions where user_id = v and item = p_item;
  if not found then insert into reactions values (v, p_item); end if;
end $$;

-- ---------------------------------------------------------------- squads
create function app.squad_state(q app.squads) returns text language sql stable as $$
  select case when q.cancelled then 'cancelled' when q.closed_at is not null then 'archived' when now() < q.starts_at then 'open'
    when now() < q.ends_at then 'active' else 'closing' end $$;

create function app.squad_json(q app.squads, p_me uuid) returns jsonb language sql stable as $$
  select jsonb_build_object('id', q.id, 'kind', q.kind, 'name', q.name, 'description', q.description, 'visibility', q.visibility,
    'capacity', q.capacity, 'late_join', q.late_join, 'starts_at', q.starts_at, 'ends_at', q.ends_at, 'state', app.squad_state(q),
    'members', (select count(*) from app.members where squad_id = q.id and not banned),
    'role', (select role from app.members where squad_id = q.id and user_id = p_me and not banned),
    'winner', case when q.winner_id is not null then coalesce(app.label(p_me, q.winner_id), '') end) $$;

create function app.squad_role(p_squad uuid, p_user uuid) returns text language sql stable as $$
  select role from app.members where squad_id = p_squad and user_id = p_user and not banned $$;

create function app.new_code(p_squad uuid, p_by uuid) returns text language plpgsql as $$
declare c text := ''; b bytea := uuid_send(gen_random_uuid()); i int;
  alpha constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  -- Les octets 6 et 8 portent la version de l'UUID : on les évite.
  foreach i in array array[0,1,2,3,4,5,9,10] loop c := c || substr(alpha, get_byte(b, i) % 32 + 1, 1); end loop;
  insert into app.invites (code_hash, squad_id, created_by) values (encode(sha256(c::bytea), 'hex'), p_squad, p_by);
  return c;
end $$;

-- p_kind : squad (1 à 12 journées) | cup (8 à 64 joueurs). Les règles sont figées à la création.
create function public.create_squad(p_kind text, p_name text, p_description text, p_visibility text, p_capacity int, p_weeks int,
  p_start_now boolean default false, p_late_join boolean default true)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); q squads; v_start timestamptz := app.week_start() + interval '7 days'; v_code text;
begin
  perform app.throttled(v, 'squad', 5, interval '1 day');
  if p_kind not in ('squad','cup') or p_weeks not between 1 and 12 or p_visibility not in ('private','public')
     or char_length(trim(p_name)) not between 3 and 40 or char_length(coalesce(p_description, '')) > 280
     or (p_kind = 'cup' and p_capacity not in (8,16,32,64)) or p_capacity not between 2 and 100 then perform app.fail('INVALID_INPUT'); end if;
  if p_kind = 'cup' then p_weeks := round(log(2, p_capacity))::int; p_late_join := false;
  elsif p_start_now then v_start := now(); p_late_join := true; end if;
  insert into squads (owner_id, kind, name, description, visibility, capacity, late_join, starts_at, ends_at)
    values (v, p_kind, trim(p_name), trim(coalesce(p_description, '')), p_visibility, p_capacity, p_late_join, v_start,
      app.week_start(v_start) + p_weeks * interval '7 days') returning * into q;
  insert into members (squad_id, user_id, role) values (q.id, v, 'owner');
  v_code := app.new_code(q.id, v);
  return app.squad_json(q, v) || jsonb_build_object('code', v_code);
end $$;

create function public.create_duel(p_friend uuid, p_matches int) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); q squads; ids uuid[]; a timestamptz; b timestamptz; v_code text;
begin
  perform app.throttled(v, 'duel', 10, interval '1 day');
  if p_matches not between 1 and 5 then perform app.fail('INVALID_INPUT'); end if;
  if p_friend not in (select app.friends(v)) then perform app.fail('FORBIDDEN', 403); end if;
  select array_agg(id), min(kickoff), max(kickoff) into ids, a, b from (
    select f.id, f.kickoff from ranked_fixtures r join fixtures f on f.id = r.fixture_id
    where f.status = 'scheduled' and not f.hidden and f.kickoff > now() + interval '1 hour' order by f.kickoff, f.id limit p_matches) x;
  if coalesce(array_length(ids, 1), 0) < p_matches then perform app.fail('NOT_ENOUGH_FIXTURES'); end if;
  insert into squads (owner_id, kind, name, capacity, late_join, starts_at, ends_at)
    values (v, 'duel', (select pseudo from profiles where id = v) || ' / ' || (select pseudo from profiles where id = p_friend),
      2, false, a, b + interval '1 minute') returning * into q;
  insert into squad_fixtures select q.id, unnest(ids);
  insert into members (squad_id, user_id, role) values (q.id, v, 'owner');
  v_code := app.new_code(q.id, v);
  perform app.notify(p_friend, 'invite', jsonb_build_object('squad', q.name, 'kind', 'duel', 'code', v_code,
    'from', (select pseudo from profiles where id = v)));
  return app.squad_json(q, v) || jsonb_build_object('code', v_code);
end $$;

create function app.join_squad(p_squad uuid, p_user uuid) returns jsonb language plpgsql as $$
declare q app.squads;
begin
  select * into q from app.squads where id = p_squad for update; -- sérialise le contrôle de capacité
  if exists (select 1 from app.members where squad_id = p_squad and user_id = p_user and banned) then perform app.fail('FORBIDDEN', 403); end if;
  if app.squad_role(p_squad, p_user) is not null then return app.squad_json(q, p_user); end if;
  if q.owner_id is not null and app.blocked(p_user, q.owner_id) then perform app.fail('FORBIDDEN', 403); end if;
  if app.squad_state(q) not in ('open','active') or (app.squad_state(q) = 'active' and not q.late_join) then perform app.fail('SQUAD_CLOSED', 409); end if;
  if (select count(*) from app.members where squad_id = p_squad and not banned) >= q.capacity then perform app.fail('SQUAD_FULL', 409); end if;
  insert into app.members (squad_id, user_id) values (p_squad, p_user);
  if q.kind <> 'duel' and q.owner_id is not null and (select count(*) from app.members where squad_id = p_squad and not banned) = 3 then
    perform app.award(q.owner_id, 'captain', 50);
  end if;
  return app.squad_json(q, p_user);
end $$;

create function public.redeem_invite(p_code text) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); i invites; v_used int;
begin
  -- Les échecs annulent la transaction : le frein porte donc sur l'entropie du code (32^8) et la limite de l'API.
  select * into i from invites where code_hash = encode(sha256(convert_to(upper(trim(p_code)), 'utf8')), 'hex');
  if not found or i.revoked or i.expires_at <= now() then perform app.fail('INVITE_INVALID', 404); end if;
  return app.join_squad(i.squad_id, v);
end $$;

create function public.join_public(p_squad uuid) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if not exists (select 1 from squads where id = p_squad and visibility = 'public') then perform app.fail('NOT_FOUND', 404); end if;
  return app.join_squad(p_squad, v);
end $$;

create function public.create_invite(p_squad uuid) returns text language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if coalesce(app.squad_role(p_squad, v), '') not in ('owner','admin') then perform app.fail('FORBIDDEN', 403); end if;
  perform app.throttled(v, 'invite', 20, interval '1 day');
  return app.new_code(p_squad, v);
end $$;

create function public.revoke_invites(p_squad uuid) returns void language plpgsql security definer set search_path = app, pg_temp as $$
begin
  if coalesce(app.squad_role(p_squad, app.actor()), '') not in ('owner','admin') then perform app.fail('FORBIDDEN', 403); end if;
  update invites set revoked = true where squad_id = p_squad;
end $$;

create function public.leave_squad(p_squad uuid) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if app.squad_role(p_squad, v) = 'owner' then perform app.hand_over(p_squad, v); end if;
  delete from members where squad_id = p_squad and user_id = v and not banned;
end $$;

-- p_action : admin | member | exclude
create function public.manage_member(p_squad uuid, p_user uuid, p_action text, p_reason text default null) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); mine text := app.squad_role(p_squad, v); his text := app.squad_role(p_squad, p_user);
begin
  if his is null or his = 'owner' or mine is null or mine = 'member' or (mine = 'admin' and (his = 'admin' or p_action <> 'exclude')) then
    perform app.fail('FORBIDDEN', 403); end if;
  if p_action = 'exclude' then
    if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
    update members set banned = true, role = 'member' where squad_id = p_squad and user_id = p_user;
    insert into audit (actor, action, target, detail) values (v, 'squad.exclude', p_squad::text, jsonb_build_object('user', p_user, 'reason', p_reason));
    perform app.notify(p_user, 'admin', jsonb_build_object('excluded', (select name from squads where id = p_squad), 'reason', p_reason));
  elsif p_action in ('admin','member') then update members set role = p_action where squad_id = p_squad and user_id = p_user;
  else perform app.fail('INVALID_INPUT'); end if;
end $$;

create function public.my_squads() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return (select coalesce(jsonb_agg(app.squad_json(q, v) || jsonb_build_object('rank',
      case when q.kind <> 'cup' and now() >= q.starts_at then (select rank from app.squad_board(q.id) where user_id = v) end)
      order by q.closed_at nulls first, q.ends_at), '[]')
    from squads q where q.id in (select squad_id from members where user_id = v and not banned));
end $$;

create function public.public_squads(p_search text default '') returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return (select coalesce(jsonb_agg(app.squad_json(q, v) order by q.starts_at desc), '[]') from (
    select * from squads where visibility = 'public' and closed_at is null and strpos(lower(name), lower(trim(p_search))) > 0
    order by starts_at desc limit 50) q);
end $$;

create function public.get_squad(p_squad uuid) returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); q squads;
begin
  select * into q from squads where id = p_squad;
  -- Même réponse pour « inconnue » et « privée » : on ne révèle pas l'existence d'une ligue privée.
  if not found or (q.visibility = 'private' and app.squad_role(p_squad, v) is null) then perform app.fail('NOT_FOUND', 404); end if;
  return app.squad_json(q, v) || jsonb_build_object(
    'board', (select coalesce(jsonb_agg(jsonb_build_object('user', case when app.squad_role(p_squad, v) is null then app.user_json(v, b.user_id)
          else app.user_json(v, b.user_id) || jsonb_build_object('pseudo', p.pseudo) end, 'role', b.role, 'rank', b.rank,
        'points', b.points, 'exacts', b.exacts, 'hits', b.hits, 'played', b.played, 'me', b.user_id = v) order by b.rank, p.pseudo_key), '[]')
      from app.squad_board(p_squad) b join profiles p on p.id = b.user_id),
    'fixtures', (select coalesce(jsonb_agg(app.fixture_json(f, v) order by f.kickoff, f.id), '[]')
      from ranked_fixtures r join fixtures f on f.id = r.fixture_id where f.kickoff >= q.starts_at and f.kickoff < q.ends_at
        and (q.kind <> 'duel' or exists (select 1 from squad_fixtures sf where sf.squad_id = q.id and sf.fixture_id = f.id))),
    'ties', (select coalesce(jsonb_agg(jsonb_build_object('round', t.round, 'slot', t.slot, 'a', app.label(v, t.a), 'b', app.label(v, t.b),
        'winner', case when t.winner is null then null when t.winner = t.a then 'a' else 'b' end, 'done', t.done) order by t.round, t.slot), '[]')
      from cup_ties t where t.squad_id = p_squad));
end $$;

create function public.squad_messages(p_squad uuid, p_before bigint default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  if app.squad_role(p_squad, v) is null then perform app.fail('FORBIDDEN', 403); end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'user_id', m.user_id, 'pseudo', p.pseudo, 'body', m.body,
      'created_at', m.created_at, 'me', m.user_id = v) order by m.id desc), '[]')
    from (select * from messages where squad_id = p_squad and not hidden and (p_before is null or id < p_before)
            and not app.blocked(v, user_id) order by id desc limit 50) m join profiles p on p.id = m.user_id);
end $$;

create function public.post_message(p_squad uuid, p_body text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  if app.squad_role(p_squad, v) is null then perform app.fail('FORBIDDEN', 403); end if;
  if char_length(coalesce(trim(p_body), '')) not between 1 and 500 then perform app.fail('INVALID_INPUT'); end if;
  perform app.throttled(v, 'message', 10, interval '1 minute');
  insert into messages (squad_id, user_id, body) values (p_squad, v, trim(p_body));
end $$;

create function public.delete_message(p_id bigint) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor();
begin
  update messages set hidden = true where id = p_id and (user_id = v or app.squad_role(squad_id, v) in ('owner','admin'));
  if not found then perform app.fail('FORBIDDEN', 403); end if;
end $$;

create function public.report(p_type text, p_target text, p_reason text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); v_evidence text;
begin
  perform app.throttled(v, 'report', 20, interval '1 day');
  if p_type not in ('user','message','squad') or char_length(coalesce(trim(p_reason), '')) not between 3 and 500 then perform app.fail('INVALID_INPUT'); end if;
  -- Preuve minimale, et seulement sur ce que le joueur pouvait voir.
  v_evidence := case p_type
    when 'message' then (select body from messages m where m.id::text = p_target and app.squad_role(m.squad_id, v) is not null)
    when 'user' then (select pseudo from profiles where id::text = p_target)
    else (select name from squads q where id::text = p_target and (visibility = 'public' or app.squad_role(q.id, v) is not null)) end;
  if v_evidence is null then perform app.fail('NOT_FOUND', 404); end if;
  insert into reports (reporter_id, target_type, target_id, reason, evidence) values (v, p_type, p_target, trim(p_reason), v_evidence);
end $$;
