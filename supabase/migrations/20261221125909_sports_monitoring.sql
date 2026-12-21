-- Same consent gate and quota as the primary schedule connector.
create table app.agenda_health(
  feed text primary key, attempted timestamptz not null, last_ok timestamptz,
  next_run timestamptz not null, failures int not null default 0,
  events int, horizon timestamptz
);
alter table app.agenda_health enable row level security;
revoke all on app.agenda_health from public,anon,authenticated,service_role;

create function public.worker_agenda(p_feed text,p_mode text,p_events int default null,p_horizon timestamptz default null)
returns boolean language plpgsql security definer set search_path=app,pg_temp as $$
begin
  if p_feed is null or p_feed not in ('tennis','cricket','motorsport','ufc','boxing','athletics','cycling','golf','esports') then return false; end if;
  if p_mode='read' then return app.provider_usable('thesportsdb'); end if;
  if p_mode='reserve' then
    if not app.provider_usable('thesportsdb') or not pg_try_advisory_xact_lock(8177,hashtext(p_feed)) then return false; end if;
    if exists(select from agenda_health where feed=p_feed and next_run>now()) then return false; end if;
    if not app.take_quota('thesportsdb','calendar',case when p_feed='motorsport' then 2 else 1 end) then return false; end if;
    insert into agenda_health(feed,attempted,next_run) values(p_feed,now(),now()+interval '30 minutes')
      on conflict(feed) do update set attempted=excluded.attempted,next_run=excluded.next_run;
  elsif p_mode='ok' and p_events between 0 and 100 then
    update agenda_health set events=p_events,horizon=p_horizon,last_ok=now(),failures=0,
     next_run=now()+case when p_events=0 then interval '12 hours' else interval '6 hours' end where feed=p_feed;
  elsif p_mode='failed' then
    update agenda_health set failures=least(failures+1,12),next_run=now()+interval '30 minutes'*least(12,1<<least(4,failures))
      where feed=p_feed;
  else return false; end if;
  return found;
end $$;
revoke all on function public.worker_agenda(text,text,int,timestamptz) from public,anon,authenticated;
grant execute on function public.worker_agenda(text,text,int,timestamptz) to service_role;

create view app.sports_coverage with (security_invoker=true) as
with sports(sport) as (values ('football'),('basketball'),('tennis'),('cricket'),('motorsport'),('fighting'),('boxing'),('rugby'),('nfl'),('baseball'),('athletics'),('cycling'),('handball'),('volleyball'),('hockey'),('golf'),('esports')),
games as (
 select c.sport,
  count(*) filter(where f.status='scheduled' and f.kickoff>=now() and f.kickoff<now()+interval '30 days') coming,
  count(*) filter(where f.status in ('live','scheduled') and f.kickoff<now()-interval '6 hours') overdue,
  count(*) filter(where f.status='finished' and f.kickoff<now()) finals,
  count(*) filter(where f.review is not null) review
 from app.fixtures f join app.competitions c on f.competition_id=c.id and c.enabled
 where not f.hidden and f.kickoff between now()-interval '7 days' and now()+interval '30 days'
 group by c.sport
)
select s.sport,coalesce(g.coming,0) coming,coalesce(g.overdue,0) overdue,coalesce(g.finals,0) finals,coalesce(g.review,0) review,
 a.last_ok as agenda_at,case when a.horizon>=now() and a.last_ok>=now()-interval '48 hours' then a.events else 0 end as agenda,
 case when g.overdue>0 or g.review>0 then 'review'
      when a.failures>=2 or (a.attempted is not null and a.attempted<now()-interval '24 hours') then 'stale'
      when g.coming>0 or (a.horizon>=now() and a.last_ok>=now()-interval '48 hours') then 'available'
      else 'empty' end as state
from sports s left join games g using(sport) left join app.agenda_health a on a.feed=case when s.sport='fighting' then 'ufc' else s.sport end;
revoke all on app.sports_coverage from public,anon,authenticated,service_role;

create table app.coverage_history(sample timestamptz primary key, report jsonb not null);
alter table app.coverage_history enable row level security;
revoke all on app.coverage_history from public,anon,authenticated,service_role;
create function app.sample_coverage() returns void language plpgsql set search_path=app,pg_temp as $$
begin
  insert into coverage_history values(date_trunc('hour',now()),(select jsonb_agg(to_jsonb(c) order by c.sport) from sports_coverage c))
  on conflict(sample) do update set report=excluded.report;
  delete from coverage_history where sample<now()-interval '90 days';
end $$;
revoke all on function app.sample_coverage() from public,anon,authenticated,service_role;
select app.sample_coverage();

create or replace function predvibe_rpc.admin_sources() returns jsonb language plpgsql stable security definer set search_path=app,pg_temp as $$
begin
  perform app.staff_role('support','operator','validator');
  return jsonb_build_object('allow_test',(select value from settings where key='allow_test_sources'),'show_logos',(select value from settings where key='show_logos'),
    'coverage',(select jsonb_agg(to_jsonb(c) order by c.overdue desc,c.sport) from sports_coverage c),
    'sources',(select jsonb_agg(to_jsonb(p)-'state'||jsonb_build_object('used',case when used_on=current_date then used else 0 end,
      'competitions',(select count(*) from competitions where source=p.code and enabled),'links',(select count(*) from fixture_links where provider=p.code)) order by name) from providers p));
end $$;
