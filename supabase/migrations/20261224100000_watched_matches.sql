-- Alertes de match : seulement les matchs favoris, les équipes suivies et les matchs de ses tickets.
-- Une compétition favorite filtre toujours le calendrier, mais n'envoie plus d'alerte (77 rappels en trois jours pour trois joueurs).
create view app.fan_watch as
  select t.user_id, f.id as fixture_id, t.since from app.team_follows t join app.fixtures f on f.home_id = t.team_id
  union all
  select t.user_id, f.id, t.since from app.team_follows t join app.fixtures f on f.away_id = t.team_id
  union all
  select p.id, x.id, '-infinity'::timestamptz from app.profiles p cross join lateral unnest(p.fav_fixtures) x(id)
  union all
  select t.user_id, s.fixture_id, t.created_at from app.tickets t join app.selections s on s.ticket_id = t.id
    where t.created_at > now() - interval '40 days';
revoke all on app.fan_watch from public, anon, authenticated, service_role;

-- Statistiques du direct : {"rows":[{"key","home","away"}],"home":58} ; « home » est la part de domination estimée.
alter table app.match_feed add column stats jsonb not null default '{}';
-- Identifiant TheSportsDB retrouvé par nom et date ; « - » quand la recherche n'a rien donné.
alter table app.match_feed add column source_id text;

-- Chaque but relevé par le score entre dans le fil, même quand la source d'actions ne le donne pas.
create function app.live_goals() returns void language plpgsql set search_path = app, pg_temp as $$
declare r record; ev jsonb; n int; side boolean; goals int; missing int;
begin
  if app.provider_usable('api-football') then return; end if;
  for r in
    select f.id, f.home_score hs, f.away_score aws, coalesce(m.events, '[]') events, coalesce(h.label, h.name) home, coalesce(a.label, a.name) away,
      (select substring(s.minute from '^\d{1,3}')::int from scores s where s.fixture_id = f.id order by s.observed_at desc limit 1) clock
    from fixtures f join competitions c on c.id = f.competition_id and c.enabled and c.sport = 'football'
    join teams h on h.id = f.home_id join teams a on a.id = f.away_id
    left join match_feed m on m.fixture_id = f.id
    where f.kickoff > now() - interval '4 hours' and not f.hidden and not f.suspended and f.review is null
      and (f.status = 'live' or (f.status = 'finished' and f.updated_at > now() - interval '10 minutes'))
      and f.home_score between 0 and 30 and f.away_score between 0 and 30
  loop
    -- Un but annulé fait baisser le score : on retire l'entrée correspondante.
    select coalesce(jsonb_agg(e order by i), '[]') into ev from jsonb_array_elements(r.events) with ordinality x(e, i)
      where not (e ? 'n') or (e ->> 'n')::int <= case when (e ->> 'home')::boolean then r.hs else r.aws end;
    missing := r.hs + r.aws - (select count(*) from jsonb_array_elements(ev) e where e ->> 'kind' = 'goal');
    foreach side in array array[true, false] loop
      select count(*) into goals from jsonb_array_elements(ev) e where e ->> 'kind' = 'goal' and (e ->> 'home')::boolean = side;
      for n in goals + 1 .. case when side then r.hs else r.aws end loop
        -- Plusieurs buts découverts d'un coup : la minute de chacun est inconnue, on ne l'invente pas.
        ev := ev || jsonb_build_object('key', 'score-' || side || '-' || n, 'kind', 'goal', 'home', side, 'n', n,
          'team', case when side then r.home else r.away end, 'minute', case when missing = 1 then r.clock end);
      end loop;
    end loop;
    if ev is distinct from r.events then
      insert into match_feed(fixture_id, events) values (r.id, ev) on conflict (fixture_id) do update set events = excluded.events;
    end if;
  end loop;
end $$;

create or replace function app.favorite_match_reminders() returns void language plpgsql set search_path = app, pg_temp as $$
begin
  perform app.live_goals();
  insert into notifications(user_id, kind, payload)
  select distinct p.id, 'kickoff', jsonb_build_object('fixture', f.id, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'competition', c.name, 'kickoff', f.kickoff)
  from fixtures f join competitions c on c.id = f.competition_id and c.enabled
  join teams h on h.id = f.home_id join teams a on a.id = f.away_id
  join fan_watch w on w.fixture_id = f.id
  join profiles p on p.id = w.user_id and p.status = 'active' and p.notif ->> 'kickoff' is distinct from 'false'
  where f.status = 'scheduled' and not f.hidden and not f.suspended
    and f.kickoff > now() and f.kickoff <= now() + interval '1 hour'
  on conflict do nothing;

  -- Pas d'alerte « coup d'envoi » : le rappel suffit. Les sports où le score bouge sans arrêt gardent la mi-temps et la fin.
  with watched as (
    select distinct p.id uid, p.notif, f.id, f.status, f.kickoff, f.updated_at, f.home_score hs, f.away_score aws,
      coalesce(h.label, h.name) home, coalesce(a.label, a.name) away, c.sport, m.lineups, m.stats, m.events,
      (select s.minute from scores s where s.fixture_id = f.id order by s.observed_at desc limit 1) as clock_label
    from fixtures f join competitions c on c.id = f.competition_id and c.enabled
    join teams h on h.id = f.home_id join teams a on a.id = f.away_id
    join fan_watch w on w.fixture_id = f.id
    join profiles p on p.id = w.user_id and p.status = 'active'
    left join match_feed m on m.fixture_id = f.id
    where not f.hidden and not f.suspended and f.review is null and f.kickoff between now() - interval '24 hours' and now() + interval '90 minutes'
      and (f.status in ('scheduled', 'live') or f.updated_at >= w.since)
  )
  insert into notifications(user_id, kind, payload)
  select w.uid, e.kind, jsonb_strip_nulls(jsonb_build_object('fixture', w.id, 'home', home, 'away', away, 'sport', sport,
    'notice', w.id || ':' || e.tag, 'score', case when hs is not null and aws is not null then hs || '–' || aws end, 'minute', clock_label,
    'domination', case when e.kind in ('score', 'halftime', 'final') then w.stats -> 'home' end,
    'goal', case when e.kind = 'score' and w.sport = 'football' then
      (select jsonb_build_object('team', x ->> 'team', 'player', x ->> 'player') from jsonb_array_elements(w.events) with ordinality g(x, i)
        where x ->> 'kind' = 'goal' order by coalesce((x ->> 'minute')::int, 0) desc, i desc limit 1) end))
  from watched w cross join lateral (values
    ('lineups', 'lineups', w.status = 'scheduled' and jsonb_array_length(w.lineups) = 2),
    ('halftime', 'halftime', w.status = 'live' and w.clock_label = 'MT'),
    ('score', 'score:' || hs || ':' || aws, w.status = 'live' and (hs > 0 or aws > 0)
      and w.updated_at > now() - interval '6 minutes' and hs is not null and aws is not null
      and sport in ('football', 'hockey', 'baseball', 'rugby', 'nfl', 'volleyball')),
    ('final', 'final:' || hs || ':' || aws, w.status = 'finished' and hs is not null and aws is not null and w.updated_at > now() - interval '30 minutes'),
    ('postponed', 'postponed', w.status = 'postponed' and w.updated_at > now() - interval '30 minutes'),
    ('cancelled', 'cancelled', w.status = 'cancelled' and w.updated_at > now() - interval '30 minutes')
  ) e(kind, tag, send)
  where e.send and w.notif ->> (case when e.kind = 'lineups' then 'lineups' when e.kind = 'score' then 'score' else 'match_status' end) is distinct from 'false'
  on conflict do nothing;
end $$;
revoke all on function app.live_goals(), app.favorite_match_reminders() from public, anon, authenticated;

-- Matchs de football à relire chez TheSportsDB (deux appels chacun) : d'abord ceux que quelqu'un suit.
create function public.worker_feed_plan() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare plan jsonb;
begin
  if app.provider_usable('api-football') or not pg_try_advisory_xact_lock(771964) then return '[]'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('fixture', d.id, 'id', d.sdb, 'home', d.home, 'away', d.away, 'kickoff', d.kickoff)), '[]') into plan from (
    select f.id, f.kickoff, h.name home, a.name away, x.sdb from fixtures f
    join competitions c on c.id = f.competition_id and c.enabled and c.sport = 'football'
    join teams h on h.id = f.home_id join teams a on a.id = f.away_id
    left join match_feed m on m.fixture_id = f.id
    cross join lateral (select coalesce(m.source_id,
      (select l.external_id from fixture_links l where l.fixture_id = f.id and l.provider = 'thesportsdb' limit 1),
      case when f.source = 'thesportsdb' then f.provider_id end) sdb) x
    where coalesce(x.sdb, '0') ~ '^[0-9]{1,12}$' and not f.hidden and not f.suspended and f.review is null
      and f.kickoff between now() - interval '4 hours' and now()
      and (f.status = 'live' or (f.status = 'finished' and f.updated_at > now() - interval '40 minutes'))
      and (m.attempted_at is null or m.attempted_at < now() - interval '3 minutes')
    order by exists (select from fan_watch w where w.fixture_id = f.id) desc, m.attempted_at nulls first, f.kickoff limit 2
  ) d;
  if plan = '[]'::jsonb or not app.take_quota('thesportsdb', 'live', 2 * jsonb_array_length(plan)) then return '[]'; end if;
  insert into match_feed(fixture_id, attempted_at) select (v ->> 'fixture')::uuid, now() from jsonb_array_elements(plan) v
    on conflict (fixture_id) do update set attempted_at = now();
  return plan;
end $$;

create function public.worker_feed_store(p_fixture uuid, p_source text, p_events jsonb, p_stats jsonb) returns void
language plpgsql security definer set search_path = app, pg_temp as $$
declare r record; merged jsonb; ev jsonb;
begin
  select f.id, f.status, coalesce(m.events, '[]') events, coalesce(h.label, h.name) home, coalesce(a.label, a.name) away,
      (select substring(s.minute from '^\d{1,3}')::int from scores s where s.fixture_id = f.id order by s.observed_at desc limit 1) clock
    into r from fixtures f join teams h on h.id = f.home_id join teams a on a.id = f.away_id
    left join match_feed m on m.fixture_id = f.id where f.id = p_fixture and not f.hidden and not f.suspended;
  if not found then return; end if;
  if p_source !~ '^([0-9]{1,12}|-)$' then raise exception 'INVALID_INPUT'; end if;
  update match_feed set source_id = p_source where fixture_id = p_fixture;
  if p_source = '-' then return; end if;
  if jsonb_typeof(p_events) = 'array' and jsonb_array_length(p_events) between 1 and 160 then
    -- La source remplace nos buts déduits du score dès qu'elle les donne ; les autres restent.
    select jsonb_agg(e order by (e ->> 'minute')::int nulls last, i) into merged from (
      select e || jsonb_build_object('team', case when (e ->> 'home')::boolean then r.home else r.away end) e, i
        from jsonb_array_elements(p_events) with ordinality x(e, i)
      union all
      select e, 1000 + i from jsonb_array_elements(r.events) with ordinality x(e, i) where e ? 'n' and (e ->> 'n')::int >
        (select count(*) from jsonb_array_elements(p_events) g where g ->> 'kind' = 'goal' and g ->> 'home' = e ->> 'home')
    ) z;
  end if;
  insert into match_feed(fixture_id, checked_at, events, stats)
    values (p_fixture, now(), coalesce(merged, r.events), case when jsonb_array_length(p_stats -> 'rows') > 0 then p_stats else '{}' end)
    on conflict (fixture_id) do update set checked_at = now(), events = excluded.events,
      stats = case when excluded.stats = '{}' then match_feed.stats else excluded.stats end;
  if r.status <> 'live' or r.clock is null then return; end if;
  -- Temps forts seulement : rouge et VAR. Les buts partent avec le score ; jaunes et remplacements restent dans le fil.
  for ev in select value from jsonb_array_elements(coalesce(merged, '[]')) loop
    continue when not (ev ->> 'kind' = 'var' or (ev ->> 'kind' = 'card' and ev ->> 'red' = 'true'))
      or (ev ->> 'minute')::int < r.clock - 8 or r.events @> jsonb_build_array(jsonb_build_object('key', ev ->> 'key'));
    insert into notifications(user_id, kind, payload)
      select distinct p.id, 'incident', jsonb_build_object('fixture', p_fixture, 'home', r.home, 'away', r.away, 'notice', p_fixture || ':' || (ev ->> 'key'), 'event', ev)
      from fan_watch w join profiles p on p.id = w.user_id and p.status = 'active' and p.notif ->> 'incidents' is distinct from 'false'
      where w.fixture_id = p_fixture on conflict do nothing;
  end loop;
end $$;
revoke all on function public.worker_feed_plan(), public.worker_feed_store(uuid, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.worker_feed_plan(), public.worker_feed_store(uuid, text, jsonb, jsonb) to service_role;

do $$
declare v_def text; v_new text;
begin
  v_def := pg_get_functiondef('predvibe_rpc.fixture_with_feed(uuid)'::regprocedure);
  v_new := replace(v_def, '''feed_at'',m.checked_at', '''stats'',coalesce(m.stats,''{}''),''feed_at'',m.checked_at');
  if v_new = v_def then raise exception 'fixture_with_feed : champ introuvable'; end if;
  execute v_new;
end $$;

-- Une alerte par édition du journal, pas une par article.
create function public.worker_desk_notice(p_slug text, p_title text, p_lead text, p_stories int, p_briefs int) returns int
language plpgsql security definer set search_path = app, pg_temp as $$
declare n int;
begin
  if p_slug !~ '^\d{4}-\d\d-\d\d-(matin|soir)$' then raise exception 'INVALID_INPUT'; end if;
  insert into notifications(user_id, kind, payload)
    select id, 'journal', jsonb_build_object('notice', 'journal:' || p_slug, 'slug', p_slug, 'title', left(p_title, 80), 'lead', left(p_lead, 160), 'stories', p_stories, 'briefs', p_briefs)
    from profiles where status = 'active' and notif ->> 'journal' is distinct from 'false'
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.worker_desk_notice(text, text, text, int, int) from public, anon, authenticated;
grant execute on function public.worker_desk_notice(text, text, text, int, int) to service_role;

create or replace function public.worker_fan_outbox() returns jsonb language plpgsql security definer set search_path = app, pg_temp as $$
declare batch jsonb;
begin
  delete from fan_devices d where not exists(select from auth.sessions s where s.user_id=d.user_id and s.id=d.session_id and (s.not_after is null or s.not_after>now()));
  delete from fan_delivery where retry_at<now()-interval '1 day';
  with due as (
    select n.id notice, d.id device
    from fan_devices d join profiles p on p.id=d.user_id and p.status='active'
    join notifications n on n.user_id=d.user_id and n.created_at>=d.since
    left join fan_delivery q on q.device=d.id and q.notice=n.id
    where n.kind in ('kickoff','lineups','halftime','final','postponed','cancelled','score','incident','journal')
      and n.created_at>=now()-interval '10 minutes' and n.read_at is null
      and (q.device is null or (q.attempts<3 and q.retry_at<=now()))
      and p.notif->>(case n.kind when 'incident' then 'incidents' when 'halftime' then 'match_status' when 'final' then 'match_status'
        when 'postponed' then 'match_status' when 'cancelled' then 'match_status' else n.kind end) is distinct from 'false'
      and (n.kind='journal' or exists(select from fan_watch w join fixtures f on f.id=w.fixture_id and not f.hidden and not f.suspended
        join competitions c on c.id=f.competition_id and c.enabled
        where w.user_id=p.id and w.fixture_id=case when n.payload->>'fixture' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (n.payload->>'fixture')::uuid end))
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
