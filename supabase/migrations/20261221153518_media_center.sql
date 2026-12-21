-- Public application reads happen through session-checked RPCs only.
create table app.media_channels (
 channel text primary key check (channel ~ '^UC[A-Za-z0-9_-]{22}$'),
 sport text not null check(sport in ('football','basketball','tennis','cricket','motorsport','fighting','boxing','rugby','nfl','baseball','athletics','cycling','handball','volleyball','hockey','golf','esports')), label text not null,
 enabled boolean not null default true, due timestamptz not null default now(),
 last_ok timestamptz, failures int not null default 0
);
insert into app.media_channels(channel,sport,label) values
 ('UCWJ2lWNubArHWmf3FIHbfcQ','basketball','NBA'),
 ('UCG5qGWdu8nIRZqJ_GgDwQ-w','football','Premier League'),
 ('UCDVYQ4Zhbm3S2dlz7P1GBDg','nfl','NFL'),
 ('UCqFMzb-4AUf6WAIbl132QKA','hockey','NHL'),
 ('UCB_qr75-ydFVKSF9Dmo6izg','motorsport','FORMULA 1'),
 ('UCvgfXK4nTYKudb0rFR6noLA','fighting','UFC'),
 ('UCE28rwYoaV7jvU6GVzdu_GQ','rugby','World Rugby'),
 ('UCY_5h5zaSwN7Or4kIJDYNXA','tennis','ATP Tour'),
 ('UCt2JXOLNxqry7B_4rRZME3Q','cricket','ICC'),
 ('UCoLrcjPV5PbUrUyXq5mjc_A','baseball','MLB'),
 ('UCQk7fWv15ChjMJLCRVmtApw','athletics','World Athletics'),
 ('UCNMg6XDhRZI2QzL4pWOvP_w','volleyball','Volleyball World'),
 ('UCKwGZZMrhNYKzucCtTPY2Nw','golf','PGA Tour'),
 ('UCvqRdlKsE5Q8mf8YXbdIJLw','esports','LoL Esports'),
 ('UC7LReVje9aPB4B6XAsXX8WQ','boxing','Matchroom Boxing'),
 ('UCQsH5XtIc9hONE1BQjucM0g','football','Ligue 1'),
 ('UCTv-XvfzLX3i4IGWAm4sbmA','football','LALIGA'),
 ('UC6UL29enLNe4mqwTfAyeNuw','football','Bundesliga'),
 ('UCyGa1YEx9ST66rYrJTGIKOw','football','UEFA'),
 ('UC8pYaQzbBBXg9GIOHRvTmDQ','motorsport','MotoGP'),
 ('UCSpycUnuU0IVF7gGIhGojhg','cycling','Tour de France'),
 ('UC5F7T3y7PF_1A3JvHfgm5rQ','handball','EHF'),
 ('UCNxIzSQ_GOWPmpC_V1oQVIA','handball','IHF'),
 ('UCbcxFkd6B9xUU54InHv4Tig','tennis','Tennis TV');
create table app.media_videos(
 video text primary key check(video ~ '^[A-Za-z0-9_-]{11}$'),
 channel text not null references app.media_channels on delete cascade,
 title text not null check(char_length(title) between 3 and 160), published timestamptz not null
);
create index media_videos_channel on app.media_videos(channel,published desc);
create table app.media_venues(
 venue text primary key, due timestamptz not null, url text, credit text, page text,
 hidden boolean not null default false, last_result text, updated_at timestamptz not null default now()
);
create table app.media_campaigns(
 id bigint generated always as identity primary key,
 slot text not null check(slot in ('home','discover','info')),
 brand text not null check(length(brand) between 2 and 45),
 headline text not null check(length(headline) between 3 and 90),
 image text check(image ~ '^https://[a-z0-9]+[.]supabase[.]co/storage/v1/object/public/banners/hero/[0-9]+[.](webp|jpg|png)$'),
 destination text not null check(length(destination)<=350 and destination ~ '^https://[A-Za-z0-9.-]+[.][A-Za-z]{2,}(/[^[:space:]]*)?$'),
 starts timestamptz not null, expires timestamptz not null, active boolean not null default false,
 check(expires>starts and expires<=starts+interval '90 days')
);
do $$declare n text;begin
 foreach n in array array['media_channels','media_videos','media_venues','media_campaigns'] loop
  execute format('alter table app.%I enable row level security',n);
  execute format('revoke all on app.%I from public,anon,authenticated,service_role',n);
 end loop;
end $$;

-- Lease a bounded batch. Never use a venue guess for another fixture or team.
create function public.worker_media_batch() returns jsonb language plpgsql security definer set search_path=app,pg_temp as $$
declare v text; c jsonb;
begin
 if not pg_try_advisory_xact_lock(783932) then return '{}'::jsonb; end if;
 delete from media_videos where published < now()-interval '14 days';
 with chosen as (select channel from media_channels where due<=now() and enabled order by due,label limit 4),
 leased as (update media_channels a set due=now()+interval '2 hours' from chosen b where a.channel=b.channel returning a.channel)
 select jsonb_agg(channel) into c from leased;
 select trim(f.venue) into v from fixtures f join competitions co on co.id=f.competition_id
 left join media_venues m on m.venue=trim(f.venue)
 where co.enabled and not f.hidden and f.kickoff between now() and now()+interval '30 days'
 and length(trim(f.venue)) between 7 and 80 and coalesce(m.due<=now(),true) and not coalesce(m.hidden,false)
 and not exists(select from card_photos p where p.team_id=f.home_id and p.versus_id is null)
 group by trim(f.venue) order by count(*) desc,min(f.kickoff) limit 1;
 if v is not null then
  insert into media_venues(venue,due) values(v,now()+interval '2 hours')
  on conflict(venue) do update set due=excluded.due;
 end if;
 return jsonb_build_object('channels',coalesce(c,'[]'),'venue',v);
end $$;
create function public.worker_media_store(p jsonb) returns void language plpgsql security definer set search_path=app,pg_temp as $$
declare x jsonb; ch text:=p->>'channel'; v text:=p->>'venue';
begin
 if ch is not null then
  if not exists(select from media_channels where channel=ch and enabled) then return; end if;
  insert into media_videos(video,channel,title,published)
  select distinct on (i.id) i.id,ch,i.title,i.published from jsonb_to_recordset(coalesce(p->'videos','[]')) i(id text,title text,published timestamptz)
  where i.published between now()-interval '14 days' and now() and length(i.title) between 3 and 160 limit 15
  on conflict(video) do update set title=excluded.title where media_videos.channel=excluded.channel;
  update media_channels set last_ok=case when p->>'status'='ok' then now() else last_ok end,
    failures=case when p->>'status'='ok' then 0 else least(failures+1,10) end,
    due=case when p->>'status'='ok' then due else now()+interval '2 hours'*least(6,failures+1) end where channel=ch;
 elsif v is not null then
  if p->>'status'='ok' and (p->>'url') ~ '^https://[a-z0-9]+[.]supabase[.]co/storage/v1/object/public/banners/venues/[A-Za-z0-9_-]+[.]jpg$'
  and (p->>'page') like 'https://commons.wikimedia.org/wiki/File:%' and length(p->>'credit') between 5 and 350 then
   update media_venues set url=p->>'url',credit=p->>'credit',page=p->>'page',updated_at=now(),due=now()+interval '60 days',last_result='ok'
   where venue=v and not hidden;
  else
   update media_venues set last_result=case when p->>'status'='empty' then 'empty' else 'failed' end,
    due=now()+case when p->>'status'='empty' then interval '14 days' else interval '1 day' end where venue=v;
  end if;
 end if;
end $$;
revoke all on function public.worker_media_batch(),public.worker_media_store(jsonb) from public,anon,authenticated;
grant execute on function public.worker_media_batch(),public.worker_media_store(jsonb) to service_role;

create function app.home_backdrop(f app.fixtures) returns jsonb language sql stable set search_path=app,pg_temp as $$
 select coalesce(
  (select jsonb_build_object('url',url,'kind',kind,'caption',caption,'credit',credit,'page',page)
   from card_photos where team_id=f.home_id and versus_id is null and kind in ('player','stadium')
   order by created_by is null,kind<>'player',md5(f.id::text || id) limit 1),
  (select jsonb_build_object('url',url,'kind','stadium','caption',venue,'credit',credit,'page',page)
    from media_venues where venue=trim(f.venue) and not hidden and url is not null)
 )
$$;
revoke all on function app.home_backdrop(app.fixtures) from public,anon,authenticated,service_role;
create or replace function app.card_photo(f app.fixtures) returns jsonb language sql stable set search_path=app,pg_temp as $$
 select coalesce((select jsonb_build_object('url',p.url,'kind',p.kind,'caption',p.caption,'credit',p.credit,'page',p.page)
 from card_photos p where (p.team_id=f.home_id and p.versus_id=f.away_id) or (p.team_id=f.away_id and p.versus_id=f.home_id)
 order by p.created_by is null,md5(f.id::text||p.id) limit 1),app.home_backdrop(f))
$$;
create or replace function predvibe_rpc.fixture_with_feed(p_id uuid) returns jsonb
language sql stable security definer set search_path=app,pg_temp as $$
 select predvibe_rpc.get_fixture(p_id) || (select jsonb_build_object(
 'home_id',f.home_id,'away_id',f.away_id,'lineups',coalesce(m.lineups,'[]'),
 'events',coalesce(m.events,'[]'),'feed_at',m.checked_at,'backdrop',app.home_backdrop(f))
 from fixtures f left join match_feed m on m.fixture_id=f.id where f.id=p_id and not f.hidden)
$$;
create or replace function predvibe_rpc.photo_credits() returns jsonb language sql stable security definer set search_path=app,pg_temp as $$
 select coalesce(jsonb_agg(to_jsonb(p) order by caption),'[]') from (
  select caption,credit,page from card_photos union select venue,credit,page from media_venues where url is not null and not hidden
 ) p
$$;

-- Separate, non-personalized inventory. A new campaign always starts paused.
create function predvibe_rpc.media_feed() returns jsonb language sql stable security definer set search_path=app,pg_temp as $$
 select jsonb_build_object('videos',coalesce((select jsonb_agg(to_jsonb(t)-'rn' order by t.published desc)
 from (select v.video,v.title,v.published,c.label,c.sport,row_number() over(partition by c.channel order by v.published desc) rn
  from media_videos v join media_channels c using(channel) where c.enabled and v.published between now()-interval '14 days' and now()
   and c.last_ok>=now()-interval '48 hours') t where t.rn<=3),'[]'),
 'ads',coalesce((select jsonb_agg(to_jsonb(a)-'active') from (
 select distinct on(slot) * from media_campaigns where active and starts<=now() and expires>now()
 order by slot,md5(id::text||floor(extract(epoch from now())/3600)::text)) a),'[]'))
$$;
create function predvibe_rpc.admin_media() returns jsonb language plpgsql stable security definer set search_path=app,pg_temp as $$
begin
 perform app.staff_role('superadmin');
 return jsonb_build_object('channels',(select jsonb_agg(to_jsonb(c) order by label) from media_channels c),
  'videos',(select count(*) from media_videos),'photos',(select count(*) from card_photos),
  'venues',coalesce((select jsonb_agg(to_jsonb(m) order by updated_at desc) from media_venues m where url is not null),'[]'),
  'campaigns',coalesce((select jsonb_agg(to_jsonb(a) order by id desc) from media_campaigns a where expires>now()),'[]'));
end $$;
create function predvibe_rpc.admin_change_media(p jsonb) returns boolean language plpgsql volatile security definer set search_path=app,pg_temp as $$
declare v uuid:=app.staff_role('superadmin'); k text:=p->>'action'; id_out text;
begin
 if k='campaign' and p->>'rights'='true' then
  insert into media_campaigns(slot,brand,headline,image,destination,starts,expires)
  values(p->>'slot',trim(p->>'brand'),trim(p->>'headline'),p->>'image',p->>'destination',(p->>'starts')::timestamptz,(p->>'expires')::timestamptz)
  returning id into id_out;
 elsif k='publish' then
  update media_campaigns set active=(p->>'enabled')::boolean where id=(p->>'id')::bigint and expires>now() returning id into id_out;
 elsif k='channel' then
  update media_channels set enabled=(p->>'enabled')::boolean,due=now() where channel=p->>'id' returning channel into id_out;
 elsif k='venue' then
  update media_venues set hidden=not (p->>'enabled')::boolean where venue=p->>'id' returning venue into id_out;
 end if;
 if id_out is null then perform app.fail('INVALID_INPUT'); end if;
 perform app.log(v,'media.'||k,id_out,p);
 return true;
exception when data_exception or check_violation or not_null_violation then perform app.fail('INVALID_INPUT');return false;
end $$;

create function public.media_feed() returns jsonb language sql stable security invoker set search_path=pg_catalog,pg_temp
begin atomic select predvibe_rpc.require_session();select predvibe_rpc.media_feed();end;
create function public.admin_media() returns jsonb language sql stable security invoker set search_path=pg_catalog,pg_temp
begin atomic select predvibe_rpc.require_session();select predvibe_rpc.admin_media();end;
create function public.admin_change_media(p jsonb) returns boolean language sql volatile security invoker set search_path=pg_catalog,pg_temp
begin atomic select predvibe_rpc.require_session();select predvibe_rpc.admin_change_media(p);end;
do $$declare f record; begin
 for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','predvibe_rpc') and p.proname in ('media_feed','admin_media','admin_change_media') loop
  execute format('revoke all on function %s from public,anon,service_role',f.sig);
  execute format('grant execute on function %s to authenticated',f.sig);
 end loop;
end $$;
