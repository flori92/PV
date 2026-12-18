-- 1. Prochain match d'un choix, même lointain (trêve, phase de coupe).
-- 2. Bulletin de 2 à 20 simples, compté pour un ticket dans la limite quotidienne ; combiné inchangé (2 à 5).
-- 3. Invitations au back-office : le rôle s'applique dès que l'adresse a un compte confirmé.
-- 4. Bannières en image. 5. Bandeaux défilants de l'accueil.

create or replace function public.next_fixtures(p_from timestamptz, p_competition int default null, p_sport text default null)
returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v_first timestamptz;
begin
  select min(f.kickoff) into v_first from fixtures f join competitions c on c.id = f.competition_id and c.enabled
    where f.kickoff >= p_from and f.kickoff < p_from + interval '1 year' and not f.hidden
      and (p_competition is null or f.competition_id = p_competition) and (p_sport is null or c.sport = p_sport);
  if v_first is null then return '[]'; end if;
  -- 36 h : le client garde les matchs du même jour local que le premier.
  return public.list_fixtures(v_first, v_first + interval '36 hours', p_competition, false, p_sport);
end $$;

alter table app.tickets add column if not exists slip_key uuid;

create or replace function public.place_ticket(p_stake int, p_selections jsonb, p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); me profiles; t tickets; s jsonb; f fixtures; v_hash text; v_factor numeric := 1; x numeric; n int;
        v_synced timestamptz; v_seen uuid[] := '{}';
        v_slip uuid := nullif(current_setting('predvibe.slip', true), '')::uuid;
begin
  -- Le verrou sur le portefeuille sérialise les tickets d'un même joueur.
  select * into me from profiles where id = v for update;
  v_hash := md5(p_stake || '|' || p_selections::text);
  select * into t from tickets where user_id = v and idempotency_key = p_idempotency_key;
  if found then
    if t.payload_hash <> v_hash then perform app.fail('IDEMPOTENCY_CONFLICT', 409); end if;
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
    if f.odds_id <> (s ->> 'odds_id')::bigint then perform app.fail('COEFFICIENT_CHANGED', 409, f.id::text); end if;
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

create or replace function public.place_slip(p_mode text, p_stake int, p_selections jsonb, p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare n int; i int; one jsonb; tickets jsonb := '[]'; v_potential bigint := 0; v_key uuid;
begin
  if p_mode is null or p_mode not in ('single', 'multiple', 'combo') or p_idempotency_key is null then perform app.fail('INVALID_INPUT'); end if;
  if jsonb_typeof(p_selections) is distinct from 'array' then perform app.fail('INVALID_INPUT'); end if;
  n := jsonb_array_length(p_selections);
  if p_mode = 'single' and n <> 1 then perform app.fail('INVALID_SELECTIONS'); end if;
  if (p_mode = 'multiple' and n not between 2 and 20) or (p_mode = 'combo' and n not between 2 and 5) then perform app.fail('INVALID_SELECTIONS'); end if;
  if p_mode <> 'multiple' then
    one := public.place_ticket(p_stake, p_selections, p_idempotency_key);
    return jsonb_build_object('mode', p_mode, 'stake', p_stake, 'potential', one -> 'potential', 'tickets', jsonb_build_array(one));
  end if;
  perform set_config('predvibe.slip', p_idempotency_key::text, true);
  for i in 0 .. n - 1 loop
    v_key := md5(p_idempotency_key::text || ':' || i::text)::uuid;
    one := public.place_ticket(p_stake, jsonb_build_array(p_selections -> i), v_key);
    tickets := tickets || jsonb_build_array(one);
    v_potential := v_potential + coalesce((one ->> 'potential')::bigint, 0);
  end loop;
  perform set_config('predvibe.slip', '', true);
  return jsonb_build_object('mode', 'multiple', 'stake', p_stake * n, 'potential', v_potential, 'tickets', tickets);
end $$;

create table if not exists app.staff_invites (
  email text primary key check (email = lower(email) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  role text not null check (role in ('support','moderator','operator','validator','superadmin')),
  invited_by uuid references auth.users on delete set null,
  created_at timestamptz not null default now()
);
alter table app.staff_invites enable row level security;

create or replace function app.apply_staff_invite() returns trigger language plpgsql security definer set search_path = app, pg_temp as $$
declare i staff_invites;
begin
  if new.email_confirmed_at is null then return new; end if;
  delete from staff_invites where email = lower(new.email) returning * into i;
  if found then
    insert into staff (user_id, role) values (new.id, i.role) on conflict (user_id) do update set role = excluded.role;
    perform app.log(i.invited_by, 'staff.grant', new.id::text, jsonb_build_object('role', i.role, 'via', 'invitation'));
  end if;
  return new;
end $$;
revoke all on function app.apply_staff_invite() from public;
drop trigger if exists predvibe_staff_invite on auth.users;
create trigger predvibe_staff_invite after insert or update of email_confirmed_at on auth.users
  for each row execute function app.apply_staff_invite();

create or replace function public.admin_staff() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  return jsonb_build_object(
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', s.user_id, 'email', u.email, 'role', s.role, 'pseudo', p.pseudo, 'me', s.user_id = v) order by u.email), '[]')
      from staff s join auth.users u on u.id = s.user_id left join profiles p on p.id = s.user_id),
    'invites', (select coalesce(jsonb_agg(jsonb_build_object('email', email, 'role', role, 'created_at', created_at) order by created_at desc), '[]') from staff_invites));
end $$;

create or replace function public.admin_invite_staff(p_email text, p_role text) returns text
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin'); e text := lower(trim(p_email)); u auth.users;
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or p_role not in ('support','moderator','operator','validator','superadmin') then perform app.fail('INVALID_INPUT'); end if;
  select * into u from auth.users where lower(email) = e;
  if found and u.id = v then perform app.fail('FORBIDDEN', 403); end if;
  if found and u.email_confirmed_at is not null then
    insert into staff (user_id, role) values (u.id, p_role) on conflict (user_id) do update set role = excluded.role;
    perform app.log(v, 'staff.grant', u.id::text, jsonb_build_object('role', p_role));
    return 'granted';
  end if;
  insert into staff_invites (email, role, invited_by) values (e, p_role, v) on conflict (email) do update set role = excluded.role, invited_by = v, created_at = now();
  perform app.log(v, 'staff.invite', e, jsonb_build_object('role', p_role));
  return 'invited';
end $$;

create or replace function public.admin_cancel_staff_invite(p_email text) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('superadmin');
begin
  delete from staff_invites where email = lower(trim(p_email));
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'staff.invite_cancel', lower(trim(p_email)), '{}');
end $$;


-- 4. Bannières : image envoyée depuis le back-office, en fond d'une carte À la une. Le visuel volley devient accepté.
alter table app.hero_overrides drop constraint if exists hero_overrides_asset_check;
alter table app.hero_overrides add constraint hero_overrides_asset_check
  check (asset in ('brand','football','basketball','rugby','handball','volleyball','hockey','nfl','baseball'));
alter table app.hero_overrides add column if not exists image_url text
  check (image_url is null or image_url ~ '^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/banners/[A-Za-z0-9/_.-]+$');

create or replace function app.hero(p_me uuid) returns jsonb language sql stable set search_path = app, pg_temp as $$
  with me as (select * from app.profiles where id = p_me), live_overrides as (select * from app.hero_overrides where valid_until > now()),
  cand as (
    select f.*, c.sport, o.id pin,
      35 * (1 - least(c.priority + 8 * (sp.position - 1), 120) / 120.0)
      + 25 * case when f.status = 'live' then 1 else greatest(0, 1 - extract(epoch from f.kickoff - now()) / 259200) end
      + 20 * case when f.id = any (me.fav_fixtures) then 1 when c.id = any (me.fav_competitions) then 0.8 else 0 end
      + 10 * case when c.sport = 'football' then 1 else 0.6 end
      + 10 * case when r.synced_at > now() - interval '7 hours' then 1 else 0.3 end score
    from app.fixtures f join app.competitions c on c.id = f.competition_id and c.enabled join app.sports sp on sp.code = c.sport join me on true
    join app.rounds r on (r.competition_id, r.season, r.round) = (f.competition_id, f.season, f.round)
    left join lateral (select id from live_overrides where fixture_id = f.id and kind = 'pin' order by id desc limit 1) o on true
    where f.kickoff between now() - interval '4 hours' and now() + interval '3 days' and not f.hidden and not f.suspended and f.review is null
      and ((f.status = 'scheduled' and f.kickoff > now()) or f.status = 'live') and r.synced_at > now() - interval '13 hours'
      and not exists (select 1 from live_overrides h where h.fixture_id = f.id and h.kind = 'hide')
  ), ranked as (select cand.*, row_number() over (partition by competition_id order by pin nulls last, score desc, kickoff) k from cand),
  cards as (
    select x.score + case when x.pin is not null then 1000 else 0 end prio, jsonb_build_object('id', 'fixture:' || x.id,
        'kind', case when x.status = 'live' then 'live' else 'match' end, 'fixture', app.fixture_json(f0, p_me), 'asset', x.sport,
        'route', '/match/' || x.id, 'pinned', x.pin is not null) j
      from ranked x join app.fixtures f0 on f0.id = x.id where x.pin is not null or x.k <= 2
    union all
    select 900 - row_number() over (order by id desc), jsonb_build_object('id', 'custom:' || id, 'kind', 'custom', 'title_fr', title_fr, 'title_en', title_en,
        'subtitle_fr', subtitle_fr, 'subtitle_en', subtitle_en, 'asset', asset, 'image', image_url, 'route', route, 'pinned', true) from live_overrides where kind = 'custom'
    union all
    select 62, jsonb_build_object('id', 'rank', 'kind', 'rank', 'asset', 'brand', 'route', '/rank',
        'open', count(*), 'done', count(p.user_id)) from app.ranked_fixtures rf join app.fixtures f on f.id = rf.fixture_id
      left join app.picks p on p.fixture_id = f.id and p.user_id = p_me
      where f.status = 'scheduled' and f.kickoff between now() and now() + interval '7 days' having count(*) > 0
    union all
    select 40, jsonb_build_object('id', 'squad:' || q.id, 'kind', 'squad', 'asset', 'brand', 'route', '/squad/' || q.id, 'title_fr', q.name, 'title_en', q.name,
        'members', (select count(*) from app.members where squad_id = q.id and not banned))
      from (select s.* from app.squads s join app.members m on m.squad_id = s.id and m.user_id = p_me and not m.banned where s.closed_at is null order by s.created_at desc limit 1) q
    union all
    select 0, jsonb_build_object('id', 'brand', 'kind', 'brand', 'asset', 'brand', 'route', '/create-squad')
  )
  select jsonb_build_object('updated_at', now(), 'cards', jsonb_agg(j order by prio desc)) from (select * from cards order by prio desc limit 5) z $$;

create or replace function public.admin_hero_override(p_kind text, p_fixture uuid, p_hours int, p_reason text, p_custom jsonb default '{}') returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  if coalesce(p_hours, 0) not between 1 and 720 or char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  delete from hero_overrides where fixture_id = p_fixture;
  insert into hero_overrides (kind, fixture_id, title_fr, title_en, subtitle_fr, subtitle_en, asset, image_url, route, reason, valid_until, actor)
    values (p_kind, p_fixture, nullif(trim(p_custom ->> 'title_fr'), ''), nullif(trim(p_custom ->> 'title_en'), ''), p_custom ->> 'subtitle_fr', p_custom ->> 'subtitle_en',
      coalesce(p_custom ->> 'asset', 'brand'), nullif(trim(p_custom ->> 'image_url'), ''), p_custom ->> 'route', trim(p_reason), now() + p_hours * interval '1 hour', v);
  perform app.log(v, 'hero.' || p_kind, p_fixture::text, jsonb_build_object('hours', p_hours, 'reason', p_reason) || p_custom);
exception when check_violation or foreign_key_violation then perform app.fail('INVALID_INPUT');
end $$;

create or replace function public.can_edit_banners() returns boolean language sql stable security definer set search_path = app, pg_temp as $$
  select exists (select 1 from staff where user_id = auth.uid() and role in ('operator', 'superadmin'))
    and coalesce(auth.jwt() ->> 'aal', '') = 'aal2'
$$;

do $$ begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('banners', 'banners', true, 2097152, array['image/webp', 'image/png', 'image/jpeg'])
    on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  drop policy if exists "banners_write" on storage.objects;
  create policy "banners_write" on storage.objects for insert to authenticated with check (bucket_id = 'banners' and public.can_edit_banners());
  drop policy if exists "banners_delete" on storage.objects;
  create policy "banners_delete" on storage.objects for delete to authenticated using (bucket_id = 'banners' and public.can_edit_banners());
end $$;

-- 5. Bandeaux défilants : messages courts programmés, en haut de l'accueil.
create table if not exists app.announcements (
  id bigint generated always as identity primary key,
  text_fr text not null check (char_length(text_fr) between 1 and 140),
  text_en text not null check (char_length(text_en) between 1 and 140),
  tone text not null default 'info' check (tone in ('info', 'event', 'alert')),
  route text check (route is null or route in ('/matches', '/rank', '/squads', '/create-squad', '/profile', '/notifications')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  created_by uuid references auth.users on delete set null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
alter table app.announcements enable row level security;
create index if not exists announcements_live on app.announcements (ends_at, starts_at);

create or replace function public.list_announcements() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.uid();
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'text_fr', text_fr, 'text_en', text_en, 'tone', tone, 'route', route)
      order by tone = 'alert' desc, starts_at desc), '[]')
    from (select * from announcements where starts_at <= now() and ends_at > now() order by tone = 'alert' desc, starts_at desc limit 5) a);
end $$;

create or replace function public.admin_announcements() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support', 'operator');
  return (select coalesce(jsonb_agg(to_jsonb(a) - 'created_by' || jsonb_build_object('live', starts_at <= now() and ends_at > now()) order by ends_at desc), '[]')
    from (select * from announcements where ends_at > now() - interval '30 days' order by ends_at desc limit 100) a);
end $$;

create or replace function public.admin_save_announcement(p jsonb) returns bigint language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint := (p ->> 'id')::bigint;
begin
  if r is null then
    insert into announcements (text_fr, text_en, tone, route, starts_at, ends_at, created_by)
      values (trim(p ->> 'text_fr'), trim(p ->> 'text_en'), coalesce(p ->> 'tone', 'info'), nullif(p ->> 'route', ''),
        coalesce((p ->> 'starts_at')::timestamptz, now()), (p ->> 'ends_at')::timestamptz, v) returning id into r;
  else
    update announcements set text_fr = trim(p ->> 'text_fr'), text_en = trim(p ->> 'text_en'), tone = coalesce(p ->> 'tone', 'info'),
      route = nullif(p ->> 'route', ''), starts_at = coalesce((p ->> 'starts_at')::timestamptz, starts_at), ends_at = (p ->> 'ends_at')::timestamptz where id = r;
    if not found then perform app.fail('NOT_FOUND', 404); end if;
  end if;
  perform app.log(v, 'announcement.save', r::text, p - 'id');
  return r;
exception when check_violation or not_null_violation or invalid_text_representation or invalid_datetime_format then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function public.admin_delete_announcement(p_id bigint) returns void language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  delete from announcements where id = p_id;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'announcement.delete', p_id::text, '{}');
end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proconfig @> array['search_path=app, pg_temp'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to %I', f.sig, case when f.proname like 'worker\_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;
