-- No client grants on storage tables. The public wrappers retain the session/budget checks.
create table app.player_portraits (
  user_id uuid primary key references app.profiles on delete cascade,
  portrait text not null check (octet_length(portrait) <= 300000)
);
create table app.team_follows (
  user_id uuid references app.profiles on delete cascade,
  team_id integer references app.teams on delete cascade,
  since timestamptz not null default now(),
  primary key(user_id,team_id)
);
create index team_follows_by_team on app.team_follows(team_id,user_id);
create table app.match_feed (
  fixture_id uuid primary key references app.fixtures on delete cascade,
  checked_at timestamptz,
  attempted_at timestamptz,
  lineups jsonb not null default '[]',
  events jsonb not null default '[]'
);
alter table app.player_portraits enable row level security;
alter table app.team_follows enable row level security;
alter table app.match_feed enable row level security;
revoke all on app.player_portraits,app.team_follows,app.match_feed from public,anon,authenticated,service_role;

create function predvibe_rpc.my_portrait() returns text language sql stable security definer set search_path=app,pg_temp as $$
  select coalesce((select portrait from player_portraits where user_id=app.uid()),'initial')
$$;
create function predvibe_rpc.set_look(p_portrait text,p_frame text) returns boolean
language plpgsql security definer set search_path=app,pg_temp as $$
declare v uuid := app.actor(); img bytea;
begin
  if p_portrait is null or octet_length(p_portrait)>300000 then perform app.fail('INVALID_INPUT'); end if;
  if p_portrait not in ('initial','0','1','2','3','4','5','6','7','8') then
    if p_portrait !~ '^png:[A-Za-z0-9+/]+={0,2}$' then perform app.fail('INVALID_INPUT'); end if;
    img := decode(substr(p_portrait,5),'base64');
    -- PNG signature, IHDR width/height 224x224 and terminal IEND.
    if octet_length(img)<67 or encode(substring(img from 1 for 24),'hex') <> '89504e470d0a1a0a0000000d49484452000000e0000000e0'
       or encode(substring(img from octet_length(img)-11),'hex') <> '0000000049454e44ae426082'
       then perform app.fail('INVALID_INPUT'); end if;
  end if;
  perform predvibe_rpc.equip_cosmetic(p_frame);
  if p_portrait='initial' then delete from player_portraits where user_id=v;
  else
    insert into player_portraits values (v,p_portrait) on conflict(user_id) do update set portrait=excluded.portrait;
  end if;
  return true;
exception when invalid_parameter_value then perform app.fail('INVALID_INPUT'); return false;
end $$;

create function predvibe_rpc.follow_team(p_team integer,p_follow boolean) returns boolean
language plpgsql security definer set search_path=app,pg_temp as $$
declare v uuid := app.actor();
begin
  perform 1 from profiles where id=v for update;
  if p_follow is null or p_team is null then perform app.fail('INVALID_INPUT'); end if;
  if not p_follow then delete from team_follows where user_id=v and team_id=p_team; return false; end if;
  if not exists (select from fixtures f join competitions c on c.id=f.competition_id and c.enabled
    where not f.hidden and p_team in (f.home_id,f.away_id)) then perform app.fail('NOT_FOUND',404); end if;
  insert into team_follows(user_id,team_id) values(v,p_team) on conflict do nothing;
  return true;
end $$;

create function predvibe_rpc.team_directory() returns jsonb language sql stable security definer set search_path=app,pg_temp as $$
  with teams_in_play as (
    select distinct c.sport, t.id, coalesce(t.label,t.name) as name
    from fixtures f join competitions c on c.id=f.competition_id and c.enabled
    join teams t on t.id in (f.home_id,f.away_id) where not f.hidden
  )
  select coalesce(jsonb_agg(to_jsonb(t) order by name,id),'[]') from teams_in_play t
$$;

create or replace function predvibe_rpc.me_with_cosmetic() returns jsonb
language plpgsql stable security definer set search_path=app,pg_temp as $$
declare v uuid:=app.uid(); m jsonb:=predvibe_rpc.me();
begin
  if m is null then return null; end if;
  return m || jsonb_build_object('cosmetic',(select equipped_cosmetic from profiles where id=v),
    'fav_teams', (select coalesce(jsonb_agg(team_id order by team_id),'[]') from team_follows where user_id=v));
end $$;

create function predvibe_rpc.fixture_with_feed(p_id uuid) returns jsonb
language sql stable security definer set search_path=app,pg_temp as $$
  select predvibe_rpc.get_fixture(p_id) || (select jsonb_build_object(
    'home_id', f.home_id,'away_id', f.away_id, 'lineups',coalesce(m.lineups,'[]'),
    'events',coalesce(m.events,'[]'),'feed_at',m.checked_at)
    from fixtures f left join match_feed m on m.fixture_id=f.id where f.id=p_id and not f.hidden)
$$;
create or replace function public.get_fixture(p_id uuid) returns jsonb language sql stable security invoker set search_path=pg_catalog,pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.fixture_with_feed(p_id);
end;
create function public.my_portrait() returns text language sql stable security invoker set search_path=pg_catalog,pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.my_portrait();
end;
create function public.set_look(p_portrait text,p_frame text) returns boolean language sql security invoker set search_path=pg_catalog,pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.set_look(p_portrait,p_frame);
end;
create function public.follow_team(p_team int,p_follow boolean) returns boolean language sql security invoker set search_path=pg_catalog,pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.follow_team(p_team,p_follow);
end;
create function public.team_directory() returns jsonb language sql stable security invoker set search_path=pg_catalog,pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.team_directory();
end;
revoke all on function predvibe_rpc.my_portrait(),predvibe_rpc.set_look(text,text),predvibe_rpc.team_directory(),
 predvibe_rpc.follow_team(int,boolean),predvibe_rpc.fixture_with_feed(uuid),public.my_portrait(),public.set_look(text,text),
 public.team_directory(),public.follow_team(int,boolean) from public,anon,service_role;
grant execute on function predvibe_rpc.my_portrait(),predvibe_rpc.set_look(text,text),predvibe_rpc.team_directory(),
 predvibe_rpc.follow_team(int,boolean),predvibe_rpc.fixture_with_feed(uuid),public.my_portrait(),public.set_look(text,text),
 public.team_directory(),public.follow_team(int,boolean) to authenticated;

create or replace function predvibe_rpc.list_fixtures(p_from timestamptz,p_to timestamptz,p_competition int default null,p_favorites boolean default false,p_sport text default null)
returns jsonb language plpgsql stable security definer set search_path=app,pg_temp as $$
declare v uuid:=app.uid();
begin
  if p_to-p_from>interval '31 days' then perform app.fail('INVALID_INPUT'); end if;
  return (select coalesce(jsonb_agg(app.fixture_json(f,v) order by f.kickoff,f.competition_id,f.id),'[]') from (
    select f.* from fixtures f join competitions c on c.id=f.competition_id and c.enabled join profiles me on me.id=v
    where f.kickoff>=p_from and f.kickoff<p_to and not f.hidden
      and (p_competition is null or f.competition_id=p_competition) and (p_sport is null or c.sport=p_sport)
      and (not p_favorites or f.id=any(me.fav_fixtures) or f.competition_id=any(me.fav_competitions)
        or exists(select from team_follows s where s.user_id=v and s.team_id in(f.home_id,f.away_id)))
    order by f.kickoff limit 300) f);
end $$;

-- The existing minute job calls favorite_match_reminders. Uniqueness also covers
-- a fan following both clubs, a replayed feed or two concurrent workers.
create unique index fan_notice_once on app.notifications(user_id,(payload->>'notice')) where payload ? 'notice';
create or replace function app.favorite_match_reminders() returns void language plpgsql set search_path=app,pg_temp as $$
begin
  insert into notifications(user_id,kind,payload)
  select p.id,'kickoff',jsonb_build_object('fixture',f.id,'home',coalesce(h.label,h.name),'away',coalesce(a.label,a.name),'competition',c.name,'kickoff',f.kickoff)
  from profiles p join fixtures f on f.status='scheduled' and not f.hidden and not f.suspended
    and f.kickoff>now() and f.kickoff<=now()+interval '1 hour'
  join competitions c on c.id=f.competition_id and c.enabled
  join teams h on h.id=f.home_id join teams a on a.id=f.away_id
  where p.status='active' and p.notif->>'kickoff' is distinct from 'false'
    and (f.id=any(p.fav_fixtures) or c.id=any(p.fav_competitions)
      or exists(select from team_follows t where t.user_id=p.id and t.team_id in(f.home_id,f.away_id)))
  on conflict do nothing;

  -- Only current observations can produce a score alert. Limit fast scoring sports.
  with watched as (
    select distinct p.id uid, p.notif,f.id,f.status,f.kickoff,f.updated_at,f.home_score hs,f.away_score aws,
      coalesce(h.label,h.name) home, coalesce(a.label,a.name) away, c.sport, m.lineups,
      (select s.minute from scores s where s.fixture_id=f.id order by s.observed_at desc limit 1) as clock_label
    from fixtures f join competitions c on c.id=f.competition_id and c.enabled
    join teams h on h.id=f.home_id join teams a on a.id=f.away_id
    join team_follows t on t.team_id in(f.home_id,f.away_id)
    join profiles p on p.id=t.user_id and p.status='active'
    left join match_feed m on m.fixture_id=f.id
    where not f.hidden and not f.suspended and f.review is null and f.kickoff between now()-interval '24 hours' and now()+interval '90 minutes'
      and (f.status in ('scheduled','live') or f.updated_at>=t.since)
  )
  insert into notifications(user_id,kind,payload)
  select w.uid, e.kind, jsonb_build_object('fixture',w.id,'home',home,'away',away,
    'notice',w.id||':'||e.tag,'score',case when hs is not null and aws is not null then hs||'–'||aws end,'minute',clock_label)
  from watched w cross join lateral (values
    ('lineups','lineups',w.status='scheduled' and jsonb_array_length(w.lineups)=2),
    ('started','started',w.status='live' and w.kickoff>=now()-interval '10 minutes'),
    ('halftime','halftime',w.status='live' and w.clock_label='MT'),
    ('score','score:'||hs||':'||aws,w.status='live' and (hs>0 or aws>0)
      and w.updated_at>now()-interval '6 minutes' and hs is not null and aws is not null
      and (sport in ('football','hockey','baseball','rugby','nfl','volleyball') or not exists (
        select from notifications n where n.user_id=w.uid and n.kind='score' and n.payload->>'fixture'=w.id::text
          and n.created_at>now()-interval '10 minutes'))),
    ('final','final:'||hs||':'||aws,w.status='finished' and hs is not null and aws is not null and w.updated_at>now()-interval '30 minutes'),
    ('postponed','postponed',w.status='postponed' and w.updated_at>now()-interval '30 minutes'),
    ('cancelled','cancelled',w.status='cancelled' and w.updated_at>now()-interval '30 minutes')
  ) e(kind,tag,send)
  where e.send and w.notif->>(case when e.kind='lineups' then 'lineups' when e.kind='score' then 'score' else 'match_status' end) is distinct from 'false'
  on conflict do nothing;
end $$;

-- One request for all users of the same match. Paid plans can batch up to 20 fixtures.
create function public.worker_fan_plan() returns jsonb language plpgsql security definer set search_path=app,pg_temp as $$
declare pro boolean; ids jsonb;
begin
  if not pg_try_advisory_xact_lock(771963) then return '[]'; end if;
  select daily_quota>100 into pro from providers where code='api-football';
  if not app.provider_usable('api-football') then return '[]'; end if;
  select coalesce(jsonb_agg(external_id),'[]') into ids from (
    select l.external_id from fixtures f join competitions c on c.id=f.competition_id and c.enabled and c.sport='football'
    join fixture_links l on l.fixture_id=f.id and l.provider='api-football' and l.external_id ~ '^[0-9]+$'
    left join match_feed m on m.fixture_id=f.id
    where f.kickoff between now()-interval '3 hours' and now()+interval '75 minutes'
      and f.status in ('scheduled','live') and not f.hidden and not f.suspended and f.review is null
      and (f.kickoff<=now() or coalesce(m.lineups,'[]')='[]')
      and exists(select from team_follows t join profiles p on p.id=t.user_id and p.status='active'
        where t.team_id in(f.home_id,f.away_id))
      and (greatest(m.attempted_at,m.checked_at) is null or greatest(m.attempted_at,m.checked_at)<now()-case when pro and f.status='live' then interval '55 seconds'
        when pro then interval '4 minutes' else interval '14 minutes' end)
    order by greatest(m.attempted_at,m.checked_at) nulls first, f.kickoff limit case when pro then 20 else 1 end
  ) d;
  if ids <> '[]'::jsonb and app.take_quota('api-football','live') then
    -- Reserve even when the provider times out or returns an empty fixture.
    insert into match_feed(fixture_id,attempted_at)
      select distinct l.fixture_id,now() from fixture_links l where l.provider='api-football' and ids ? l.external_id
      on conflict(fixture_id) do update set attempted_at=now();
    return ids;
  end if;
  return '[]';
end $$;

create function public.worker_fan_feed(p_rows jsonb) returns void language plpgsql security definer set search_path=app,pg_temp as $$
declare x jsonb; r fixtures; old_events jsonb; ev jsonb; base jsonb;
begin
  if not app.provider_usable('api-football') then return; end if;
  for x in select value from jsonb_array_elements(p_rows) limit 20 loop
    select f.* into r from fixtures f join fixture_links l on l.fixture_id=f.id join competitions c on c.id=f.competition_id and c.enabled and c.sport='football'
      where l.provider='api-football' and l.external_id=x->>'id' and not f.hidden and not f.suspended and f.review is null
      and f.kickoff between now()-interval '4 hours' and now()+interval '90 minutes' for update of f;
    continue when not found;
    select events into old_events from match_feed where fixture_id=r.id;
    insert into match_feed(fixture_id,checked_at,lineups,events) values(r.id,now(),x->'lineups',x->'events')
      on conflict(fixture_id) do update set checked_at=now(),
        lineups=case when jsonb_array_length(excluded.lineups)=2 then excluded.lineups else match_feed.lineups end,
        events=case when x->>'eventsAvailable'='false' then match_feed.events else excluded.events end;
    if jsonb_array_length(x->'lineups')=2 and r.status='live' and r.kickoff>=now()-interval '10 minutes' then
      insert into notifications(user_id,kind,payload)
        select distinct p.id,'lineups',jsonb_build_object('fixture',r.id,'notice',r.id||':lineups','home',h.name,'away',a.name)
        from team_follows t join profiles p on p.id=t.user_id and p.status='active'
        join teams h on h.id=r.home_id join teams a on a.id=r.away_id
        where t.team_id in (r.home_id,r.away_id) and p.notif->>'lineups' is distinct from 'false' on conflict do nothing;
    end if;
    for ev in select value from jsonb_array_elements(x->'events') loop
      continue when ev->>'kind' not in ('card','sub','var','goal') or old_events @> jsonb_build_array(jsonb_build_object('key',ev->>'key'));
      continue when (x->>'elapsed') is null or (ev->>'minute')::int < (x->>'elapsed')::int - 6;
      select jsonb_build_object('fixture',r.id,'home',h.name,'away',a.name,'notice',r.id||':'||(ev->>'key'),'event',ev)
        into base from teams h join teams a on a.id=r.away_id where h.id=r.home_id;
      insert into notifications(user_id,kind,payload)
        select distinct p.id,'incident',base from team_follows t join profiles p on t.user_id=p.id and p.status='active'
        where t.team_id in (r.home_id,r.away_id) and p.notif->>'incidents' is distinct from 'false'
          and t.since <= least(now(),r.kickoff+make_interval(mins=>(ev->>'minute')::int+case when (ev->>'minute')::int>45 then 15 else 0 end)+interval '3 minutes')
        on conflict do nothing;
    end loop;
  end loop;
end $$;
revoke all on function public.worker_fan_plan(),public.worker_fan_feed(jsonb) from public,anon,authenticated;
grant execute on function public.worker_fan_plan(),public.worker_fan_feed(jsonb) to service_role;
-- Push subscriptions belong to the signed-in session, never to a public profile.
create table app.fan_devices(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references app.profiles on delete cascade,
  session_id uuid not null,
  endpoint text unique not null,
  keys jsonb not null,
  since timestamptz not null default now()
);
create index fan_devices_account on app.fan_devices(user_id,session_id);
create table app.fan_delivery(
  notice bigint references app.notifications on delete cascade,
  device uuid references app.fan_devices on delete cascade,
  attempts int not null, retry_at timestamptz not null,
  primary key(notice,device)
);
create index fan_delivery_device on app.fan_delivery(device);
create table app.fan_identity(
  singleton boolean primary key default true check(singleton),
  public_key text not null, private_key text not null
);
alter table app.fan_devices enable row level security;
alter table app.fan_delivery enable row level security;
alter table app.fan_identity enable row level security;
revoke all on app.fan_devices,app.fan_delivery,app.fan_identity from public,anon,authenticated,service_role;

create function predvibe_rpc.fan_push() returns jsonb language sql stable security definer set search_path=app,pg_temp as $$
  select jsonb_build_object('key',(select public_key from fan_identity),
    'enabled',exists(select from fan_devices where user_id=app.uid() and session_id=(auth.jwt()->>'session_id')::uuid))
$$;

create function predvibe_rpc.set_fan_push(p_subscription jsonb) returns boolean language plpgsql security definer set search_path=app,pg_temp as $$
declare v uuid:=app.actor(); sid uuid:=(auth.jwt()->>'session_id')::uuid; ep text:=p_subscription->>'endpoint'; k jsonb:=p_subscription->'keys';
begin
  delete from fan_devices where user_id=v and session_id=sid;
  if p_subscription is null then return false; end if;
  if ep is null or length(ep)>2048 or ep !~ '^https://(fcm[.]googleapis[.]com|([a-z0-9-]+[.])*push[.]apple[.]com|updates[.]push[.]services[.]mozilla[.]com|([a-z0-9-]+[.])+notify[.]windows[.]com)/[a-zA-Z0-9_?&:%=./+-]+$'
     or coalesce(k->>'p256dh','') !~ '^[a-zA-Z0-9_-]{87}=?$' or coalesce(k->>'auth','') !~ '^[a-zA-Z0-9_-]{22}={0,2}$'
    then perform app.fail('INVALID_INPUT'); end if;
  delete from fan_devices where endpoint=ep;
  insert into fan_devices(user_id,session_id,endpoint,keys)
    values(v,sid,ep,jsonb_build_object('auth',k->>'auth','p256dh',k->>'p256dh'));
  return true;
end $$;
create function public.fan_push() returns jsonb language sql stable security invoker set search_path=pg_catalog,pg_temp
begin atomic
 select predvibe_rpc.require_session();
 select predvibe_rpc.fan_push();
end;
create function public.set_fan_push(p_subscription jsonb) returns boolean language sql security invoker set search_path=pg_catalog,pg_temp
begin atomic
 select predvibe_rpc.budget('profil');
 select predvibe_rpc.set_fan_push(p_subscription);
end;
revoke all on function public.fan_push(),public.set_fan_push(jsonb),predvibe_rpc.fan_push(),predvibe_rpc.set_fan_push(jsonb) from public,anon,service_role;
grant execute on function public.fan_push(),public.set_fan_push(jsonb),predvibe_rpc.fan_push(),predvibe_rpc.set_fan_push(jsonb) to authenticated;

-- Service credentials only. No keys, URLs or subscription data in HTTP responses or logs.
create function public.worker_fan_keys(p_keys jsonb) returns jsonb language plpgsql security definer set search_path=app,pg_temp as $$
begin
  if p_keys is not null then
    insert into fan_identity(public_key,private_key) values(p_keys->>'publicKey',p_keys->>'privateKey') on conflict do nothing;
  end if;
  return (select jsonb_build_object('publicKey',public_key,'privateKey',private_key) from fan_identity);
end $$;

create function public.worker_fan_outbox() returns jsonb language plpgsql security definer set search_path=app,pg_temp as $$
declare batch jsonb;
begin
  delete from fan_devices d where not exists(select from auth.sessions s where s.user_id=d.user_id and s.id=d.session_id and (s.not_after is null or s.not_after>now()));
  delete from fan_delivery where retry_at<now()-interval '1 day';
  with due as (
    select n.id notice,d.id device
    from fan_devices d join profiles p on p.id=d.user_id and p.status='active'
    join notifications n on n.user_id=d.user_id and n.created_at>=d.since
    join fixtures f on f.id=case when n.payload->>'fixture' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (n.payload->>'fixture')::uuid end and not f.hidden and not f.suspended
    join competitions c on c.id=f.competition_id and c.enabled
    left join fan_delivery q on q.device=d.id and q.notice=n.id
    where n.kind in ('kickoff','lineups','started','halftime','final','postponed','cancelled','score','incident')
      and n.created_at>=now()-interval '10 minutes' and n.read_at is null
      and (q.device is null or (q.attempts<3 and q.retry_at<=now()))
      and p.notif->>(case n.kind when 'incident' then 'incidents' when 'score' then 'score' when 'kickoff' then 'kickoff' when 'lineups' then 'lineups' else 'match_status' end) is distinct from 'false'
      and (exists(select from team_follows t where t.user_id=p.id and t.team_id in(f.home_id,f.away_id))
        or (n.kind='kickoff' and (f.id=any(p.fav_fixtures) or c.id=any(p.fav_competitions))))
    order by n.id,d.id limit 80
  ), claimed as (
    insert into fan_delivery(notice,device,attempts,retry_at)
    select notice,device,1,now()+interval '90 seconds' from due
    on conflict(notice,device) do update set attempts=fan_delivery.attempts+1,retry_at=excluded.retry_at
      where fan_delivery.attempts<3 and fan_delivery.retry_at<=now()
    returning notice,device
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',n.id::text,'device',d.id,'kind',n.kind,'payload',n.payload,
    'locale',p.locale,'subscription',jsonb_build_object('endpoint',d.endpoint,'keys',d.keys))),'[]') into batch
  from claimed q join notifications n on n.id=q.notice join fan_devices d on d.id=q.device join profiles p on p.id=d.user_id;
  return batch;
end $$;
create function public.worker_fan_ack(p_rows jsonb) returns void language plpgsql security definer set search_path=app,pg_temp as $$
begin
  delete from fan_devices d using jsonb_to_recordset(p_rows) a(device uuid,status int)
    where d.id=a.device and a.status in(404,410);
  update fan_delivery q set attempts=3 from jsonb_to_recordset(p_rows) a(device uuid,id bigint,status int)
    where q.device=a.device and q.notice=a.id and a.status between 200 and 299;
end $$;
revoke all on function public.worker_fan_keys(jsonb),public.worker_fan_outbox(),public.worker_fan_ack(jsonb) from public,anon,authenticated;
grant execute on function public.worker_fan_keys(jsonb),public.worker_fan_outbox(),public.worker_fan_ack(jsonb) to service_role;
