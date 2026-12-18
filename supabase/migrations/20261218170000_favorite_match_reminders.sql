create unique index notifications_kickoff_once
  on app.notifications (user_id, (payload ->> 'fixture'))
  where kind = 'kickoff';

create function app.favorite_match_reminders() returns void
language plpgsql set search_path = app, pg_temp as $$
begin
  insert into app.notifications (user_id, kind, payload)
  select p.id, 'kickoff', jsonb_build_object(
    'fixture', f.id,
    'home', h.name,
    'away', a.name,
    'competition', c.name,
    'kickoff', f.kickoff
  )
  from app.profiles p
  join app.fixtures f on f.status = 'scheduled'
    and not f.hidden and not f.suspended
    and f.kickoff > now() and f.kickoff <= now() + interval '1 hour'
  join app.competitions c on c.id = f.competition_id and c.enabled
  join app.teams h on h.id = f.home_id
  join app.teams a on a.id = f.away_id
  where p.status = 'active'
    and coalesce((p.notif ->> 'kickoff')::boolean, true)
    and (f.id = any(p.fav_fixtures) or c.id = any(p.fav_competitions))
  on conflict (user_id, (payload ->> 'fixture')) where kind = 'kickoff' do nothing;
end $$;
revoke all on function app.favorite_match_reminders() from public, anon, authenticated;

create or replace function app.tick() returns void language plpgsql set search_path = app, pg_temp as $$
declare r record; v_step text;
begin
  if not pg_try_advisory_xact_lock(7777) then return; end if;
  update app.fixtures set status = 'cancelled', home_score = null, away_score = null, result_version = result_version + 1
    where status = 'interrupted' and kickoff < now() - interval '48 hours';
  update app.fixtures set review = 'Aucun résultat 48 h après le coup d''envoi'
    where status in ('scheduled','live') and kickoff < now() - interval '48 hours' and review is null
      and (exists (select 1 from app.selections where fixture_id = fixtures.id and status = 'pending')
        or exists (select 1 from app.ranked_fixtures where fixture_id = fixtures.id));
  for r in select id from app.fixtures where settled_version < result_version order by kickoff limit 200 loop
    begin
      perform app.settle_fixture(r.id);
    exception when others then
      update app.fixtures set review = 'Règlement en échec : ' || sqlerrm where id = r.id;
    end;
  end loop;
  foreach v_step in array array['favorite_match_reminders','weekly','plan_season','close_seasons','close_squads','prune'] loop
    begin
      execute format('select app.%I()', v_step);
      delete from app.jobs where key like 'error:' || v_step || ':%';
    exception when others then
      insert into app.jobs values ('error:' || v_step || ':' || left(sqlerrm, 200)) on conflict (key) do update set done_at = now();
    end;
  end loop;
end $$;
revoke all on function app.tick() from public, anon, authenticated;
