-- PredVibe : back-office, worker, ordonnanceur et droits d'exécution.

create function app.staff_role(variadic p_roles text[]) returns uuid language plpgsql stable as $$
declare v uuid := app.uid();
begin
  if not exists (select 1 from app.staff where user_id = v and (role = any (p_roles) or role = 'superadmin')) then perform app.fail('FORBIDDEN', 403); end if;
  if coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' then perform app.fail('MFA_REQUIRED', 403); end if;
  return v;
end $$;

create function app.log(p_actor uuid, p_action text, p_target text, p_detail jsonb) returns void language sql as $$
  insert into app.audit (actor, action, target, detail) values (p_actor, p_action, p_target, p_detail) $$;

create function public.admin_me() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid();
begin
  return (select jsonb_build_object('role', role, 'mfa', coalesce(auth.jwt() ->> 'aal', '') = 'aal2') from staff where user_id = v);
end $$;

create function public.admin_dashboard() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','moderator','operator','validator','superadmin');
  return jsonb_build_object(
    'players', (select count(*) from profiles),
    'active_7d', (select count(distinct user_id) from (select user_id from tickets where created_at > now() - interval '7 days'
                    union all select user_id from picks where updated_at > now() - interval '7 days') x),
    'squads_active', (select count(*) from squads where closed_at is null),
    'squads_3plus', (select count(*) from (select squad_id from members where not banned group by 1 having count(*) >= 3) x),
    'tickets_pending', (select count(*) from tickets where status = 'pending'),
    'fixtures_review', (select count(*) from fixtures where review is not null),
    'settle_backlog', (select count(*) from fixtures where settled_version < result_version),
    'reports_open', (select count(*) from reports where status = 'open'),
    'requests_open', (select count(*) from change_requests where status = 'open'),
    'job_errors', (select coalesce(jsonb_agg(key), '[]') from jobs where key like 'error:%'),
    'coins_total', (select coalesce(sum(balance), 0) from profiles),
    -- Doit toujours valoir 0 : soldes affichés contre somme du registre.
    'ledger_gap', (select count(*) from profiles p where balance <> (select coalesce(sum(delta), 0) from ledger where user_id = p.id)),
    'feeds', (select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'sport', c.sport, 'season', c.season, 'enabled', c.enabled,
        'last_sync', (select max(synced_at) from rounds r where r.competition_id = c.id and r.season = c.season),
        'rounds_done', (select count(*) from rounds r where r.competition_id = c.id and r.season = c.season and synced_at is not null),
        'rounds', c.rounds,
        'error', (select error from rounds r where r.competition_id = c.id and error is not null order by tried_at desc limit 1)) order by c.enabled desc, c.sport <> 'football', c.sport, c.priority)
      from competitions c));
end $$;

create function public.admin_fixtures(p_filter text default 'review', p_search text default '') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','operator','validator','superadmin');
begin
  return (select coalesce(jsonb_agg(app.fixture_json(f, v) || jsonb_build_object('review', f.review, 'hidden', f.hidden,
      'result_version', f.result_version, 'settled_version', f.settled_version,
      'tickets', (select count(*) from selections where fixture_id = f.id)) order by f.kickoff), '[]')
    from (select f.* from fixtures f join teams h on h.id = f.home_id join teams a on a.id = f.away_id
      where case p_filter when 'review' then f.review is not null
          when 'upcoming' then f.kickoff > now() and f.kickoff < now() + interval '10 days'
          else f.kickoff between now() - interval '10 days' and now() end
        and strpos(lower(h.name || ' ' || coalesce(h.label, '') || ' ' || a.name || ' ' || coalesce(a.label, '')), lower(trim(p_search))) > 0 order by f.kickoff limit 100) f);
end $$;

create function public.admin_set_fixture(p_fixture uuid, p_suspended boolean, p_hidden boolean, p_reason text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); f fixtures;
begin
  if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  select * into f from fixtures where id = p_fixture for update;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  update fixtures set suspended = p_suspended, hidden = p_hidden where id = p_fixture;
  perform app.log(v, 'fixture.visibility', p_fixture::text, jsonb_build_object('reason', p_reason,
    'before', jsonb_build_object('suspended', f.suspended, 'hidden', f.hidden), 'after', jsonb_build_object('suspended', p_suspended, 'hidden', p_hidden)));
end $$;

-- Quatre yeux : l'opérateur demande, un validateur différent approuve.
create function public.admin_request(p_kind text, p_payload jsonb, p_reason text) returns bigint
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint; clean jsonb;
begin
  if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  if p_kind in ('result','cancel') then
    if not exists (select 1 from fixtures where id = (p_payload ->> 'fixture')::uuid and kickoff < now() + case when p_kind = 'cancel' then interval '1 year' else interval '0' end) then
      perform app.fail('NOT_FOUND', 404); end if;
    clean := jsonb_build_object('fixture', (p_payload ->> 'fixture')::uuid);
    if p_kind = 'result' then
      if coalesce((p_payload ->> 'home')::int, -1) not between 0 and 300 or coalesce((p_payload ->> 'away')::int, -1) not between 0 and 300 then perform app.fail('INVALID_INPUT'); end if;
      clean := clean || jsonb_build_object('home', (p_payload ->> 'home')::int, 'away', (p_payload ->> 'away')::int);
    end if;
  elsif p_kind = 'ledger' then
    if not exists (select 1 from profiles where id = (p_payload ->> 'user')::uuid) or coalesce((p_payload ->> 'delta')::bigint, 0) = 0 then perform app.fail('INVALID_INPUT'); end if;
    clean := jsonb_build_object('user', (p_payload ->> 'user')::uuid, 'delta', (p_payload ->> 'delta')::bigint);
  else perform app.fail('INVALID_INPUT'); end if;
  insert into change_requests (kind, payload, reason, requested_by) values (p_kind, clean, trim(p_reason), v) returning id into r;
  perform app.log(v, 'request.create', r::text, clean || jsonb_build_object('kind', p_kind, 'reason', p_reason));
  return r;
exception when invalid_text_representation then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

create function public.admin_requests() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','operator','validator','superadmin');
begin
  return (select coalesce(jsonb_agg(to_jsonb(r) || jsonb_build_object('mine', r.requested_by = v,
      'target', coalesce((select coalesce(h.label, h.name) || ' - ' || coalesce(a.label, a.name) || coalesce(' (' || f.home_score || '-' || f.away_score || ')', '') from fixtures f
          join teams h on h.id = f.home_id join teams a on a.id = f.away_id where f.id = (r.payload ->> 'fixture')::uuid),
        (select pseudo from profiles where id = (r.payload ->> 'user')::uuid))) order by r.status = 'open' desc, r.id desc), '[]')
    from (select * from change_requests order by status = 'open' desc, id desc limit 100) r);
end $$;

create function public.admin_decide(p_id bigint, p_approve boolean) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('validator'); r change_requests; f fixtures;
begin
  select * into r from change_requests where id = p_id and status = 'open' for update;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if r.requested_by = v then perform app.fail('FOUR_EYES', 403); end if;
  update change_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_by = v, decided_at = now() where id = p_id;
  if r.kind in ('result','cancel') then
    select * into f from fixtures where id = (r.payload ->> 'fixture')::uuid for update;
    if p_approve then
      update fixtures set status = case when r.kind = 'cancel' then 'cancelled' else 'finished' end,
        home_score = (r.payload ->> 'home')::int, away_score = (r.payload ->> 'away')::int,
        result_version = result_version + 1, updated_at = now() where id = f.id;
      perform app.settle_fixture(f.id);
    end if;
    update fixtures set review = null where id = f.id;
  elsif p_approve then
    perform app.credit((r.payload ->> 'user')::uuid, (r.payload ->> 'delta')::bigint, 'manual', p_id::text, 'manual:' || p_id);
    perform app.notify((r.payload ->> 'user')::uuid, 'admin', jsonb_build_object('adjustment', (r.payload ->> 'delta')::bigint));
  end if;
  perform app.log(v, case when p_approve then 'request.approve' else 'request.reject' end, p_id::text,
    r.payload || jsonb_build_object('kind', r.kind, 'before', jsonb_build_object('status', f.status, 'home', f.home_score, 'away', f.away_score)));
end $$;

create function public.admin_reports() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','moderator','superadmin');
  return (select coalesce(jsonb_agg(to_jsonb(r) - 'reporter_id' order by id), '[]') from (select * from reports where status = 'open' order by id limit 100) r);
end $$;

-- p_action : dismiss | hide (message masqué, ligue renommée) | suspend (compte visé ou auteur)
create function public.admin_resolve_report(p_id bigint, p_action text, p_reason text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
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
    update profiles set status = 'suspended' where id = u;
  end if;
  update reports set status = case when p_action = 'dismiss' then 'dismissed' else 'actioned' end where id = p_id;
  perform app.log(v, 'report.' || p_action, p_id::text, jsonb_build_object('reason', p_reason, 'target', r.target_type || ':' || r.target_id));
end $$;

create function public.admin_set_user_status(p_user uuid, p_status text, p_reason text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('moderator');
begin
  if p_status not in ('active','suspended') or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  if p_user = v or exists (select 1 from staff where user_id = p_user and role = 'superadmin') then perform app.fail('FORBIDDEN', 403); end if;
  update profiles set status = p_status where id = p_user;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'user.' || p_status, p_user::text, jsonb_build_object('reason', p_reason));
end $$;

create function public.admin_set_role(p_user uuid, p_role text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  if p_user = v then perform app.fail('FORBIDDEN', 403); end if;
  if p_role is null then delete from staff where user_id = p_user;
  elsif p_role not in ('support','moderator','operator','validator','superadmin') then perform app.fail('INVALID_INPUT');
  else insert into staff values (p_user, p_role) on conflict (user_id) do update set role = excluded.role; end if;
  perform app.log(v, 'staff.role', p_user::text, jsonb_build_object('role', p_role));
end $$;

-- ---------------------------------------------------------------- championnats, équipes, matchs classés
create function public.admin_competitions() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','operator','validator');
  return jsonb_build_object(
    'sports', (select jsonb_agg(jsonb_build_object('code', code, 'name', name_fr) order by position) from sports),
    'competitions', (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object(
        'fixtures', (select count(*) from fixtures f where f.competition_id = c.id and f.season = c.season),
        'teams', (select count(distinct x) from fixtures f, unnest(array[f.home_id, f.away_id]) x where f.competition_id = c.id and f.season = c.season),
        'rounds_read', (select count(*) from rounds d where d.competition_id = c.id and d.season = c.season and synced_at is not null),
        'last_sync', (select max(synced_at) from rounds d where d.competition_id = c.id and d.season = c.season),
        'error', (select error from rounds d where d.competition_id = c.id and d.season = c.season and error is not null order by tried_at desc limit 1))
      order by s.position, c.priority, c.name), '[]') from competitions c join sports s on s.code = c.sport));
end $$;

create function public.admin_delete_competition(p_id int) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin'); c competitions;
begin
  if exists (select 1 from selections s join fixtures f on f.id = s.fixture_id where f.competition_id = p_id)
     or exists (select 1 from ranked_fixtures r join fixtures f on f.id = r.fixture_id where f.competition_id = p_id) then
    perform app.fail('COMPETITION_IN_USE', 409); end if; -- l'historique des joueurs en dépend : désactiver suffit
  update fixtures set odds_id = null where competition_id = p_id;
  delete from competitions where id = p_id returning * into c;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  update profiles set fav_competitions = array_remove(fav_competitions, p_id) where p_id = any (fav_competitions);
  perform app.log(v, 'competition.delete', p_id::text, to_jsonb(c));
end $$;

create function public.admin_resync(p_id int) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  update rounds d set tried_at = null where competition_id = p_id and season = (select season from competitions where id = p_id)
    and (synced_at is null or exists (select 1 from fixtures f where f.competition_id = p_id and f.season = d.season and f.round = d.round
      and f.kickoff between now() - interval '5 days' and now() + interval '10 days'));
  perform app.log(v, 'competition.resync', p_id::text, '{}');
end $$;

create function public.admin_teams(p_competition int, p_search text default '') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','operator','validator');
  return (select coalesce(jsonb_agg(to_jsonb(t) || jsonb_build_object('matches', n) order by coalesce(t.label, t.name)), '[]') from (
    select t.id, t.name, t.label, count(*) n from teams t join fixtures f on t.id in (f.home_id, f.away_id)
    where (p_competition is null or f.competition_id = p_competition) and strpos(lower(t.name || ' ' || coalesce(t.label, '')), lower(trim(p_search))) > 0
    group by t.id order by coalesce(t.label, t.name) limit 300) t);
end $$;

create function public.admin_rename_team(p_id int, p_label text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  if char_length(trim(coalesce(p_label, ''))) > 40 then perform app.fail('INVALID_INPUT'); end if;
  update teams set label = nullif(trim(p_label), '') where id = p_id;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'team.rename', p_id::text, jsonb_build_object('label', p_label));
end $$;

-- Ajoute ou retire un match de la journée VibeRank, tant que personne ne l'a pronostiqué.
create function public.admin_rank_fixture(p_fixture uuid, p_on boolean) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); f fixtures; s seasons; w int;
begin
  select fx.* into f from fixtures fx join competitions c on c.id = fx.competition_id
    where fx.id = p_fixture and fx.status = 'scheduled' and fx.kickoff > now() and c.sport = 'football';
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if p_on then
    select * into s from seasons where f.kickoff >= starts_at and f.kickoff < ends_at;
    if not found then perform app.fail('NO_SEASON', 409); end if;
    w := 1 + floor(extract(epoch from f.kickoff - s.starts_at) / 604800);
    if (select count(*) from ranked_fixtures where season_id = s.id and matchday = w) >= 5 then perform app.fail('MATCHDAY_FULL', 409); end if;
    insert into ranked_fixtures values (f.id, s.id, w) on conflict do nothing;
  else
    if exists (select 1 from picks where fixture_id = f.id) or exists (select 1 from squad_fixtures where fixture_id = f.id) then perform app.fail('FIXTURE_IN_USE', 409); end if;
    delete from ranked_fixtures where fixture_id = f.id;
  end if;
  perform app.log(v, 'fixture.ranked', p_fixture::text, jsonb_build_object('on', p_on));
end $$;

-- ---------------------------------------------------------------- joueurs
create function public.admin_players(p_search text default '', p_filter text default 'all', p_page int default 0) returns jsonb
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','moderator','operator');
begin
  if trim(p_search) <> '' then perform app.log(v, 'user.search', null, jsonb_build_object('search', left(p_search, 40))); end if;
  return (with f as (select p.*, s.role from profiles p left join staff s on s.user_id = p.id
      where starts_with(p.pseudo_key, lower(trim(p_search)))
        and case p_filter when 'suspended' then p.status = 'suspended' when 'staff' then s.role is not null
          when 'paused' then p.paused_until > now() when 'negative' then p.balance < 0 else true end)
    select jsonb_build_object('total', (select count(*) from f), 'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'pseudo', pseudo,
        'status', status, 'balance', balance, 'xp', xp, 'country', country, 'created_at', created_at, 'staff', role,
        'tickets', (select count(*) from tickets where user_id = x.id), 'reports', (select count(*) from reports where target_type = 'user' and target_id = x.id::text))
        order by created_at desc, id), '[]') from (select * from f order by created_at desc, id limit 50 offset greatest(p_page, 0) * 50) x)));
end $$;

create function public.admin_player(p_user uuid) returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','moderator','operator'); p profiles;
begin
  select * into p from profiles where id = p_user;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'user.view', p_user::text, '{}'); -- toute consultation d'une fiche laisse une trace
  return jsonb_build_object('id', p.id, 'pseudo', p.pseudo, 'status', p.status, 'balance', p.balance, 'xp', p.xp, 'level', 1 + p.xp / 250,
    'grade', app.grade(p.xp), 'country', p.country, 'locale', p.locale, 'visibility', p.visibility, 'daily_limit', p.daily_limit,
    'paused_until', p.paused_until, 'created_at', p.created_at, 'staff', (select role from staff where user_id = p.id),
    'ledger_sum', (select coalesce(sum(delta), 0) from ledger where user_id = p.id),
    'picks', (select jsonb_build_object('played', count(*), 'hits', count(*) filter (where hit), 'points', coalesce(sum(points), 0)) from picks where user_id = p.id and points is not null),
    'trophies', (select coalesce(jsonb_agg(code), '[]') from trophies where user_id = p.id),
    'tickets', (select coalesce(jsonb_agg(app.ticket_json(k) order by k.created_at desc), '[]') from (select * from tickets where user_id = p.id order by created_at desc limit 20) k),
    'ledger', (select coalesce(jsonb_agg(to_jsonb(l) - 'user_id' order by id desc), '[]') from (select * from ledger where user_id = p.id order by id desc limit 30) l),
    'squads', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name, 'role', m.role, 'banned', m.banned)), '[]') from members m join squads q on q.id = m.squad_id where m.user_id = p.id),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('reason', reason, 'status', status, 'created_at', created_at) order by id desc), '[]') from reports where target_type = 'user' and target_id = p.id::text));
end $$;

-- Pseudo contraire aux règles : remplacé par un nom neutre, que le joueur ne choisit pas.
create function public.admin_reset_pseudo(p_user uuid, p_reason text) returns text language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('moderator'); n text := 'Joueur_' || substr(md5(gen_random_uuid()::text), 1, 8); old text;
begin
  if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  select pseudo into old from profiles where id = p_user for update;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  update profiles set pseudo = n where id = p_user;
  perform app.notify(p_user, 'admin', jsonb_build_object('pseudo', n, 'reason', p_reason));
  perform app.log(v, 'user.pseudo', p_user::text, jsonb_build_object('before', old, 'after', n, 'reason', p_reason));
  return n;
end $$;

create function public.admin_delete_player(p_user uuid, p_pseudo text, p_reason text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin'); q record;
begin
  if p_user = v or exists (select 1 from staff where user_id = p_user) then perform app.fail('FORBIDDEN', 403); end if;
  if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  if not exists (select 1 from profiles where id = p_user and pseudo = p_pseudo) then perform app.fail('INVALID_CONFIRMATION'); end if;
  for q in select id from squads where owner_id = p_user loop perform app.hand_over(q.id, p_user); end loop;
  delete from auth.users where id = p_user;
  perform app.log(v, 'user.delete', p_user::text, jsonb_build_object('reason', p_reason)); -- sans le pseudo : données effacées
end $$;

-- ---------------------------------------------------------------- ligues des joueurs
create function public.admin_squads(p_search text default '', p_filter text default 'live') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('support','moderator','operator');
begin
  return (select coalesce(jsonb_agg(app.squad_json(q, v) || jsonb_build_object('owner', (select pseudo from profiles where id = q.owner_id),
      'reports', (select count(*) from reports where target_type = 'squad' and target_id = q.id::text)) order by q.created_at desc), '[]')
    from (select * from squads where strpos(lower(name), lower(trim(p_search))) > 0 and case when p_filter = 'live' then closed_at is null else closed_at is not null end
          order by created_at desc limit 100) q);
end $$;

-- p_action : rename | close
create function public.admin_squad_action(p_squad uuid, p_action text, p_reason text) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('moderator'); q squads; m record;
begin
  if p_action not in ('rename','close') or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  select * into q from squads where id = p_squad and closed_at is null for update;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if p_action = 'rename' then update squads set name = 'Ligue ' || left(id::text, 4), description = '' where id = p_squad;
  else
    update squads set cancelled = true, closed_at = now() where id = p_squad;
    for m in select user_id from members where squad_id = p_squad and not banned loop
      perform app.notify(m.user_id, 'admin', jsonb_build_object('closed', q.name, 'reason', p_reason));
    end loop;
  end if;
  perform app.log(v, 'squad.' || p_action, p_squad::text, jsonb_build_object('name', q.name, 'reason', p_reason));
end $$;

create function public.admin_audit() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('validator','superadmin');
  return (select coalesce(jsonb_agg(to_jsonb(a) || jsonb_build_object('actor_name', (select pseudo from profiles where id = a.actor)) order by id desc), '[]')
    from (select * from audit order by id desc limit 200) a);
end $$;

-- ---------------------------------------------------------------- worker (clé service_role uniquement)
create function public.worker_error(p_competition int, p_season text, p_round int, p_error text) returns void
language sql security definer set search_path = app, pg_temp as $$
  update app.rounds set tried_at = now(), error = left(p_error, 300) where (competition_id, season, round) = (p_competition, p_season, p_round) $$;
create function public.worker_tick() returns void language sql security definer set search_path = app, pg_temp as $$
  select app.tick() $$;

-- ---------------------------------------------------------------- droits
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proconfig @> array['search_path=app, pg_temp'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker\_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;
revoke all on all functions in schema app from public;

-- ---------------------------------------------------------------- ordonnanceur (Supabase)
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') and exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_cron;
    create extension if not exists pg_net;
    perform cron.schedule('predvibe-tick', '* * * * *', 'select app.tick()');
  end if;
end $$;
