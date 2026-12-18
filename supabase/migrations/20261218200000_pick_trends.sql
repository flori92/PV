create function predvibe_rpc.pick_trends() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
    'fixture', trend.fixture,
    'sport', trend.sport,
    'competition', trend.competition,
    'home', trend.home,
    'away', trend.away,
    'kickoff', trend.kickoff,
    'sample_size', trend.sample_size,
    'home_pct', trend.home_pct,
    'draw_pct', trend.draw_pct,
    'away_pct', trend.away_pct
  ) order by trend.kickoff), '[]'::jsonb)
    into v_rows
    from (
      select f.id as fixture, c.sport, c.name as competition, h.name as home, a.name as away,
        f.kickoff, count(*)::int as sample_size,
        round(100.0 * count(*) filter (where p.home > p.away) / count(*))::int as home_pct,
        round(100.0 * count(*) filter (where p.home = p.away) / count(*))::int as draw_pct,
        round(100.0 * count(*) filter (where p.home < p.away) / count(*))::int as away_pct
      from fixtures f
      join ranked_fixtures rf on rf.fixture_id = f.id
      join seasons s on s.id = rf.season_id and now() >= s.starts_at and now() < s.ends_at
      join competitions c on c.id = f.competition_id
      join teams h on h.id = f.home_id
      join teams a on a.id = f.away_id
      join picks p on p.fixture_id = f.id
      join profiles participant on participant.id = p.user_id and participant.share_activity
      where f.status = 'scheduled' and not f.hidden and not f.suspended and f.kickoff > now()
      group by f.id, c.sport, c.name, h.name, a.name, f.kickoff
      having count(*) >= 10
      order by f.kickoff, f.id
      limit 20
    ) trend;
  return v_rows;
end $$;

revoke all on function predvibe_rpc.pick_trends() from public, anon, authenticated, service_role;
grant execute on function predvibe_rpc.pick_trends() to authenticated;

create function public.pick_trends() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.pick_trends();
end;

revoke all on function public.pick_trends() from public, anon, service_role;
grant execute on function public.pick_trends() to authenticated;
