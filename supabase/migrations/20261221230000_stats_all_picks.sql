-- VibeWrapped opposait « 1 score » (classé) à « 5 » matchs joués (tickets) : il lui faut un total commun.
create or replace function predvibe_rpc.my_stats(p_days int default 30) returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
declare v uuid := app.uid(); v_from timestamptz := now() - least(greatest(p_days, 1), 366) * interval '1 day';
begin
  return jsonb_build_object('days', p_days,
    'picks', (select jsonb_build_object('played', count(*), 'hits', count(*) filter (where p.hit), 'exacts', count(*) filter (where p.exact),
        'points', coalesce(sum(p.points), 0)) from picks p join fixtures f on f.id = p.fixture_id
      where p.user_id = v and p.points is not null and f.kickoff >= v_from),
    'tickets', (select jsonb_build_object('settled', count(*), 'won', count(*) filter (where status = 'won'), 'staked', coalesce(sum(stake), 0),
        'returned', coalesce(sum(payout), 0)) from tickets where user_id = v and status in ('won','lost') and created_at >= v_from),
    'markets', (select coalesce(jsonb_agg(m), '[]') from (
      select case when s.key like 'OU%' then 'OU' when s.key like 'HC%' then 'HC' else split_part(s.key, ':', 1) end market, count(*) played,
        count(*) filter (where s.status = 'won') won
      from selections s join tickets t on t.id = s.ticket_id where t.user_id = v and s.status in ('won','lost') and t.created_at >= v_from
      group by 1 order by 2 desc) m),
    'sports', (select coalesce(jsonb_agg(m), '[]') from (
      select sp.name_fr fr, sp.name_en en, count(*) played, count(*) filter (where s.status = 'won') won
      from selections s join tickets t on t.id = s.ticket_id join fixtures f on f.id = s.fixture_id join competitions c on c.id = f.competition_id
      join sports sp on sp.code = c.sport where t.user_id = v and s.status in ('won','lost') and t.created_at >= v_from
      group by sp.code order by 3 desc) m),
    -- Tous les pronostics réglés : scores classés et choix de tickets. « sports » ne compte que les tickets.
    'all', (select coalesce(jsonb_agg(m order by m.played desc), '[]') from (
      select sp.name_fr fr, sp.name_en en, count(*) played, count(*) filter (where x.won) won from (
        select p.fixture_id, p.hit won from picks p join fixtures f on f.id = p.fixture_id where p.user_id = v and p.points is not null and f.kickoff >= v_from
        union all
        select s.fixture_id, s.status = 'won' from selections s join tickets t on t.id = s.ticket_id where t.user_id = v and s.status in ('won','lost') and t.created_at >= v_from) x
      join fixtures f on f.id = x.fixture_id join competitions c on c.id = f.competition_id join sports sp on sp.code = c.sport group by sp.code) m),
    'balance', (select coalesce(jsonb_agg(jsonb_build_object('day', d, 'balance', b) order by d), '[]') from (
      select distinct on (day) day d, b from (
        select (created_at at time zone 'utc')::date as day, sum(delta) over (order by id) b, id from ledger where user_id = v) l
      order by day, id desc) z where d >= v_from::date),
    'matchdays', (select coalesce(jsonb_agg(m order by m.week), '[]') from (
      select (app.week_start(f.kickoff) at time zone 'utc')::date week, sum(p.points) points, count(*) played
      from picks p join fixtures f on f.id = p.fixture_id where p.user_id = v and p.points is not null and f.kickoff >= v_from group by 1) m));
end $$;
