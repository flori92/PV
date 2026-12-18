create function predvibe_rpc.vibeai_player() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_picks jsonb;
  v_sports jsonb;
begin
  select jsonb_build_object(
    'played', count(*),
    'hits', count(*) filter (where p.hit),
    'exacts', count(*) filter (where p.exact),
    'points', coalesce(sum(p.points), 0)
  ) into v_picks
  from picks p join fixtures f on f.id = p.fixture_id
  where p.user_id = v and p.points is not null
    and f.kickoff >= now() - interval '365 days';

  select coalesce(jsonb_agg(jsonb_build_object(
    'sport', s.code,
    'name_fr', s.name_fr,
    'name_en', s.name_en,
    'played', stats.played,
    'hits', stats.hits,
    'exacts', stats.exacts,
    'points', stats.points,
    'qualified', stats.played >= 10
  ) order by stats.hits::numeric / greatest(stats.played, 1) desc, stats.played desc), '[]'::jsonb)
    into v_sports
    from (
      select c.sport, count(*)::int as played,
        count(*) filter (where p.hit)::int as hits,
        count(*) filter (where p.exact)::int as exacts,
        sum(p.points)::int as points
      from picks p
      join fixtures f on f.id = p.fixture_id
      join ranked_fixtures rf on rf.fixture_id = f.id
      join competitions c on c.id = f.competition_id
      where p.user_id = v and p.points is not null
        and f.kickoff >= now() - interval '365 days'
      group by c.sport
    ) stats join sports s on s.code = stats.sport;

  return jsonb_build_object('days', 365, 'picks', v_picks, 'sports', v_sports);
end $$;

create function predvibe_rpc.vibeai_teams() returns jsonb
language sql stable security definer set search_path = app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', t.id,
    'name', coalesce(t.label, t.name),
    'sport', s.code,
    'sport_fr', s.name_fr,
    'sport_en', s.name_en,
    'played', t.played,
    'last_match', t.last_match,
    'source', t.sources
  ) order by t.played desc, coalesce(t.label, t.name)), '[]'::jsonb)
  from (
    select team.id, team.label, team.name, c.sport,
      count(*)::int as played, max(f.kickoff) as last_match,
      string_agg(distinct provider.attribution, ', ' order by provider.attribution) as sources
    from teams team
    join fixtures f on team.id in (f.home_id, f.away_id)
    join competitions c on c.id = f.competition_id
    join providers provider on provider.code = f.source and provider.status = 'APPROVED'
    where f.status = 'finished' and f.home_score is not null and f.away_score is not null
      and not f.hidden and not f.suspended and f.result_version = f.settled_version
      and f.kickoff >= now() - interval '2 years'
    group by team.id, team.label, team.name, c.sport
    having count(*) >= 3
    order by count(*) desc, coalesce(team.label, team.name)
    limit 50
  ) t join sports s on s.code = t.sport
$$;

create function predvibe_rpc.vibeai_compare(p_home int, p_away int, p_days int default 365)
returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v_home_sport text;
  v_away_sport text;
  v_sport text;
  v_team int;
  v_stat jsonb;
  v_home jsonb;
  v_away jsonb;
  v_h2h jsonb;
  v_sources jsonb;
  v_as_of timestamptz;
begin
  if p_home is null or p_away is null or p_home = p_away or p_days is null or p_days not between 30 and 730 then
    perform app.fail('INVALID_INPUT');
  end if;

  select c.sport into v_home_sport
  from fixtures f
  join competitions c on c.id = f.competition_id
  join providers provider on provider.code = f.source and provider.status = 'APPROVED'
  where p_home in (f.home_id, f.away_id) and f.status = 'finished'
    and not f.hidden and not f.suspended and f.result_version = f.settled_version
  group by c.sport order by count(*) desc limit 1;
  if not found then perform app.fail('NOT_FOUND', 404); end if;

  select c.sport into v_away_sport
  from fixtures f
  join competitions c on c.id = f.competition_id
  join providers provider on provider.code = f.source and provider.status = 'APPROVED'
  where p_away in (f.home_id, f.away_id) and f.status = 'finished'
    and not f.hidden and not f.suspended and f.result_version = f.settled_version
  group by c.sport order by count(*) desc limit 1;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  if v_home_sport <> v_away_sport then perform app.fail('INVALID_INPUT'); end if;
  v_sport := v_home_sport;

  foreach v_team in array array[p_home, p_away] loop
    with games as (
      select f.id, f.kickoff, f.updated_at,
        case when f.home_id = v_team then f.home_score else f.away_score end as scored,
        case when f.home_id = v_team then f.away_score else f.home_score end as conceded,
        provider.attribution
      from fixtures f
      join competitions c on c.id = f.competition_id and c.sport = v_sport
      join providers provider on provider.code = f.source and provider.status = 'APPROVED'
      where v_team in (f.home_id, f.away_id) and f.status = 'finished'
        and f.home_score is not null and f.away_score is not null
        and not f.hidden and not f.suspended and f.result_version = f.settled_version
        and f.kickoff >= now() - make_interval(days => p_days)
    ),
    ranked_games as (
      select games.*,
        case when scored > conceded then 'W' when scored = conceded then 'D' else 'L' end as outcome,
        row_number() over (order by kickoff desc, id desc) as recent_rank
      from games
    )
    select jsonb_build_object(
      'id', team.id,
      'name', coalesce(team.label, team.name),
      'sport', v_sport,
      'played', count(g.id),
      'wins', count(*) filter (where g.outcome = 'W'),
      'draws', count(*) filter (where g.outcome = 'D'),
      'losses', count(*) filter (where g.outcome = 'L'),
      'average_scored', coalesce(round(avg(g.scored), 2), 0),
      'average_conceded', coalesce(round(avg(g.conceded), 2), 0),
      'form', coalesce(string_agg(g.outcome, '' order by g.kickoff desc, g.id desc) filter (where g.recent_rank <= 5), ''),
      'sources', coalesce(string_agg(distinct g.attribution, ', ' order by g.attribution), ''),
      'as_of', max(g.updated_at)
    ) into v_stat
    from teams team left join ranked_games g on true
    where team.id = v_team
    group by team.id, team.label, team.name;
    if v_team = p_home then v_home := v_stat; else v_away := v_stat; end if;
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object(
    'kickoff', h.kickoff,
    'home', coalesce(home_team.label, home_team.name),
    'away', coalesce(away_team.label, away_team.name),
    'home_score', h.home_score,
    'away_score', h.away_score,
    'source', provider.attribution
  ) order by h.kickoff desc), '[]'::jsonb)
    into v_h2h
    from (
      select f.* from fixtures f
      join competitions c on c.id = f.competition_id and c.sport = v_sport
      join providers provider on provider.code = f.source and provider.status = 'APPROVED'
      where ((f.home_id = p_home and f.away_id = p_away)
        or (f.home_id = p_away and f.away_id = p_home))
        and f.status = 'finished' and not f.hidden and not f.suspended
        and f.result_version = f.settled_version
        and f.kickoff >= now() - make_interval(days => p_days)
      order by f.kickoff desc limit 10
    ) h
    join teams home_team on home_team.id = h.home_id
    join teams away_team on away_team.id = h.away_id
    join providers provider on provider.code = h.source;

  select coalesce(jsonb_agg(distinct provider.attribution), '[]'::jsonb), max(f.updated_at)
    into v_sources, v_as_of
    from fixtures f
    join competitions c on c.id = f.competition_id and c.sport = v_sport
    join providers provider on provider.code = f.source and provider.status = 'APPROVED'
    where (f.home_id in (p_home, p_away) or f.away_id in (p_home, p_away))
      and f.status = 'finished' and not f.hidden and not f.suspended
      and f.result_version = f.settled_version
      and f.kickoff >= now() - make_interval(days => p_days);

  return jsonb_build_object(
    'days', p_days,
    'home', v_home,
    'away', v_away,
    'head_to_head', v_h2h,
    'sources', v_sources,
    'as_of', v_as_of
  );
end $$;

revoke all on function predvibe_rpc.vibeai_player(), predvibe_rpc.vibeai_teams(),
  predvibe_rpc.vibeai_compare(int, int, int) from public, anon, authenticated, service_role;
grant execute on function predvibe_rpc.vibeai_player(), predvibe_rpc.vibeai_teams(),
  predvibe_rpc.vibeai_compare(int, int, int) to authenticated;

create function public.vibeai_player() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.vibeai_player();
end;

create function public.vibeai_teams() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.vibeai_teams();
end;

create function public.vibeai_compare(p_home int, p_away int, p_days int default 365) returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.vibeai_compare(p_home, p_away, p_days);
end;

revoke all on function public.vibeai_player(), public.vibeai_teams(),
  public.vibeai_compare(int, int, int) from public, anon, service_role;
grant execute on function public.vibeai_player(), public.vibeai_teams(),
  public.vibeai_compare(int, int, int) to authenticated;
