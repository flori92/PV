-- Un championnat hors saison (Brésil en décembre) ne doit pas retarder le choix des matchs classés.
create or replace function app.plan_season() returns void language plpgsql set search_path = app, pg_temp as $$
declare s app.seasons; w int; v_from timestamptz; r record; i int; k int;
begin
  select * into s from app.seasons where now() >= starts_at and now() < ends_at;
  if not found then
    insert into app.seasons (starts_at, ends_at) values (app.week_start(), app.week_start() + interval '8 weeks') returning * into s;
  end if;
  -- Premier démarrage : on attend que chaque championnat ait été lu, sinon la sélection serait déséquilibrée.
  if exists (select 1 from app.competitions c join app.rounds rd on rd.competition_id = c.id and rd.season = c.season
      where c.enabled and c.sport = 'football' and current_date between c.starts_on and c.ends_on group by c.id having count(rd.tried_at) < least(5, c.rounds)) then return; end if;
  for i in 0..1 loop
    v_from := app.week_start() + i * interval '7 days';
    exit when v_from >= s.ends_at;
    w := 1 + floor(extract(epoch from v_from - s.starts_at) / 604800);
    for k in 1 .. 5 - (select count(*)::int from app.ranked_fixtures where season_id = s.id and matchday = w) loop
      select f.id into r from app.fixtures f join app.competitions c on c.id = f.competition_id
        where c.sport = 'football' and c.enabled and f.kickoff > greatest(v_from, now() + interval '2 hours') and f.kickoff < v_from + interval '7 days'
          and f.status = 'scheduled' and not f.hidden and not f.suspended
          and not exists (select 1 from app.ranked_fixtures rf where rf.fixture_id = f.id)
        -- d'abord les compétitions encore peu représentées dans la journée
        order by (select count(*) from app.ranked_fixtures rf join app.fixtures x on x.id = rf.fixture_id
                  where rf.season_id = s.id and rf.matchday = w and x.competition_id = f.competition_id), c.priority, f.kickoff, f.id
        limit 1;
      exit when not found;
      insert into app.ranked_fixtures values (r.id, s.id, w);
    end loop;
  end loop;
end $$;
