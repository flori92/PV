create function predvibe_rpc.division_standings(p_season int)
returns table (
  user_id uuid,
  tier text,
  division_rank int,
  division_players int,
  points int,
  played int,
  matchdays int,
  overall_rank int,
  eligible boolean,
  projected_tier text
)
language sql stable security definer set search_path = app, pg_temp as $$
  with season_window as (
    select starts_at, ends_at from seasons where id = p_season
  ),
  current_standings as (
    select standings.user_id, standings.points, standings.exacts, standings.hits,
      standings.played, standings.matchdays, standings.rank as overall_rank
    from season_window w
    cross join lateral app.standings(w.starts_at, w.ends_at) standings
  ),
  previous_tier as (
    select distinct on (r.user_id) r.user_id, r.tier
    from season_ranks r join seasons old on old.id = r.season_id
    where old.closed_at is not null
    order by r.user_id, old.closed_at desc, old.id desc
  ),
  current_players as (
    select c.*, coalesce(previous_tier.tier, 'Rookie') as tier,
      c.played >= 10 and c.matchdays >= 3 as eligible
    from current_standings c
    left join previous_tier using (user_id)
  ),
  eligible_players as (
    select user_id, count(*) over ()::int as eligible_count,
      percent_rank() over (order by overall_rank desc) as percentile
    from current_players where eligible
  )
  select c.user_id, c.tier,
    rank() over (partition by c.tier order by c.points desc, c.exacts desc,
      c.hits::numeric / greatest(c.played, 1) desc)::int,
    count(*) over (partition by c.tier)::int,
    c.points, c.played, c.matchdays, c.overall_rank, c.eligible,
    case when e.eligible_count >= 100 then
      case when e.percentile < .30 then 'Rookie'
        when e.percentile < .55 then 'Bronze'
        when e.percentile < .75 then 'Silver'
        when e.percentile < .875 then 'Gold'
        when e.percentile < .95 then 'Platinum'
        when e.percentile < .98 then 'Diamond'
        when e.percentile < .995 then 'Master'
        else 'Legend' end
    end
  from current_players c left join eligible_players e using (user_id)
$$;

create function predvibe_rpc.my_division() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_season int;
  v_tier text;
  v_me record;
  v_has_standing boolean;
  v_board jsonb;
  v_players int;
  v_eligible int;
  v_movement text;
begin
  select id into v_season from seasons where now() >= starts_at and now() < ends_at;
  if not found then return null; end if;

  select coalesce((
    select r.tier from season_ranks r join seasons old on old.id = r.season_id
    where r.user_id = v and old.closed_at is not null
    order by old.closed_at desc, old.id desc limit 1
  ), 'Rookie') into v_tier;

  select * into v_me from predvibe_rpc.division_standings(v_season) where user_id = v;
  v_has_standing := found;
  select count(*) filter (where d.eligible), count(*) filter (where d.tier = v_tier)
    into v_eligible, v_players
    from predvibe_rpc.division_standings(v_season) d;
  select coalesce(jsonb_agg(jsonb_build_object(
    'user', jsonb_build_object(
      'pseudo', app.label(v, d.user_id),
      'level', 1 + p.xp / 250,
      'grade', app.grade(p.xp),
      'cosmetic', p.equipped_cosmetic
    ),
    'rank', d.division_rank,
    'points', d.points,
    'played', d.played,
    'me', d.user_id = v
  ) order by d.division_rank, d.user_id), '[]'::jsonb)
    into v_board
    from (
      select * from predvibe_rpc.division_standings(v_season)
      where tier = v_tier and (division_rank <= 10 or user_id = v)
        and not app.blocked(v, user_id)
      order by division_rank, user_id limit 11
    ) d
    join profiles p on p.id = d.user_id;

  v_movement := case
    when not v_has_standing or v_me.projected_tier is null then 'pending'
    when case v_me.projected_tier when 'Rookie' then 1 when 'Bronze' then 2 when 'Silver' then 3
      when 'Gold' then 4 when 'Platinum' then 5 when 'Diamond' then 6 when 'Master' then 7
      when 'Legend' then 8 else 0 end >
      case v_tier when 'Rookie' then 1 when 'Bronze' then 2 when 'Silver' then 3
        when 'Gold' then 4 when 'Platinum' then 5 when 'Diamond' then 6 when 'Master' then 7
        when 'Legend' then 8 else 0 end then 'promotion'
    when case v_me.projected_tier when 'Rookie' then 1 when 'Bronze' then 2 when 'Silver' then 3
      when 'Gold' then 4 when 'Platinum' then 5 when 'Diamond' then 6 when 'Master' then 7
      when 'Legend' then 8 else 0 end <
      case v_tier when 'Rookie' then 1 when 'Bronze' then 2 when 'Silver' then 3
        when 'Gold' then 4 when 'Platinum' then 5 when 'Diamond' then 6 when 'Master' then 7
        when 'Legend' then 8 else 0 end then 'relegation'
    else 'maintain'
  end;
  return jsonb_build_object(
    'season', v_season,
    'tier', v_tier,
    'rank', case when v_has_standing then v_me.division_rank end,
    'players', v_players,
    'points', case when v_has_standing then v_me.points end,
    'played', case when v_has_standing then v_me.played end,
    'eligible', case when v_has_standing then v_me.eligible else false end,
    'eligible_players', v_eligible,
    'projected_tier', case when v_has_standing then v_me.projected_tier end,
    'movement', v_movement,
    'board', v_board
  );
end $$;

create or replace function app.close_seasons() returns void language plpgsql set search_path = app, pg_temp as $$
declare s app.seasons; n int; r record;
begin
  for s in select * from app.seasons where closed_at is null and ends_at + interval '48 hours' < now() for update loop
    insert into app.season_ranks (season_id, user_id, rank, points, exacts)
      select s.id, x.user_id, rank() over (order by x.points desc, x.exacts desc, x.hits::numeric / x.played desc), x.points, x.exacts
      from app.standings(s.starts_at, s.ends_at) x where x.played >= 10 and x.matchdays >= 3;
    get diagnostics n = row_count;
    if n >= 100 then
      update app.season_ranks x set tier = case
          when q < .30 then 'Rookie'
          when q < .55 then 'Bronze'
          when q < .75 then 'Silver'
          when q < .875 then 'Gold'
          when q < .95 then 'Platinum'
          when q < .98 then 'Diamond'
          when q < .995 then 'Master'
          else 'Legend' end
        from (select user_id, percent_rank() over (order by rank desc) q from app.season_ranks where season_id = s.id) y
        where x.season_id = s.id and x.user_id = y.user_id;
    end if;
    for r in select * from app.season_ranks where season_id = s.id loop
      if r.rank = 1 then perform app.award(r.user_id, 'champion', 100); end if;
      perform app.notify(r.user_id, 'weekly', jsonb_build_object('season', s.id, 'rank', r.rank, 'points', r.points));
    end loop;
    update app.seasons set closed_at = now() where id = s.id;
  end loop;
end $$;
revoke all on function app.close_seasons() from public, anon, authenticated, service_role;

create function predvibe_rpc.hall_of_fame() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.actor(); v_board jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
    'pseudo', app.label(v, winners.user_id),
    'wins', winners.wins,
    'podiums', winners.podiums,
    'points', winners.points,
    'best_rank', winners.best_rank
  ) order by winners.wins desc, winners.podiums desc, winners.points desc, winners.user_id), '[]'::jsonb)
    into v_board
    from (
      select r.user_id, count(*) filter (where r.rank = 1)::int as wins,
        count(*) filter (where r.rank <= 3)::int as podiums,
        sum(r.points)::int as points, min(r.rank)::int as best_rank
      from season_ranks r
      join seasons s on s.id = r.season_id and s.closed_at is not null
      join profiles p on p.id = r.user_id
      where p.visibility = 'public' and p.share_activity and not app.blocked(v, r.user_id)
      group by r.user_id
    ) winners
    where winners.wins > 0;
  return v_board;
end $$;

revoke all on function predvibe_rpc.division_standings(int), predvibe_rpc.my_division(),
  predvibe_rpc.hall_of_fame() from public, anon, authenticated, service_role;
grant execute on function predvibe_rpc.my_division(), predvibe_rpc.hall_of_fame() to authenticated;

create function public.my_division() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.my_division();
end;

create function public.hall_of_fame() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('social');
  select predvibe_rpc.hall_of_fame();
end;

revoke all on function public.my_division(), public.hall_of_fame() from public, anon, service_role;
grant execute on function public.my_division(), public.hall_of_fame() to authenticated;
