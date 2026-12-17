-- PredVibe : règles de jeu v1 (coefficients, portefeuille, XP, règlement, saisons, squads).

-- ---------------------------------------------------------------- registres
create function app.no_update() returns trigger language plpgsql as $$
begin raise exception 'registre immuable'; end $$;
create trigger ledger_immutable before update on app.ledger for each row execute function app.no_update();
create trigger xp_immutable before update on app.xp_ledger for each row execute function app.no_update();
create trigger odds_immutable before update on app.odds for each row execute function app.no_update();

create function app.apply_ledger() returns trigger language plpgsql as $$
begin
  update app.profiles set balance = balance + new.delta where id = new.user_id;
  return new;
end $$;
create trigger ledger_apply after insert on app.ledger for each row execute function app.apply_ledger();

create function app.credit(p_user uuid, p_delta bigint, p_kind text, p_source text, p_key text) returns boolean
language plpgsql as $$
begin
  if p_delta = 0 then return false; end if;
  insert into app.ledger (user_id, kind, delta, source_id, idempotency_key)
  values (p_user, p_kind, p_delta, p_source, p_key) on conflict (idempotency_key) do nothing;
  return found;
end $$;

create function app.grades() returns table (idx int, name text, min_xp int, bonus int)
language sql immutable as $$
  values (0,'Rookie',0,0),(1,'Bronze',1000,250),(2,'Silver',3000,350),(3,'Gold',6000,500),
         (4,'Platinum',12000,750),(5,'Diamond',25000,1000),(6,'Master',50000,1250),(7,'Legend',100000,2000)
$$;

create function app.apply_xp() returns trigger language plpgsql as $$
declare v_xp int; n int; g record;
begin
  update app.profiles set xp = greatest(0, xp + new.delta) where id = new.user_id returning xp into v_xp;
  if new.delta < 0 then return new; end if;
  for n in (v_xp - new.delta) / 250 + 2 .. v_xp / 250 + 1 loop
    if (select coalesce(sum(delta), 0) from app.ledger where user_id = new.user_id and kind = 'level'
          and created_at >= date_trunc('week', now() at time zone 'utc') at time zone 'utc') < 500 then
      perform app.credit(new.user_id, 100, 'level', n::text, 'level:' || new.user_id || ':' || n);
    end if;
  end loop;
  for g in select * from app.grades() where bonus > 0 and min_xp <= v_xp and min_xp > v_xp - new.delta loop
    perform app.credit(new.user_id, g.bonus, 'grade', g.name, 'grade:' || new.user_id || ':' || g.name);
  end loop;
  return new;
end $$;
create trigger xp_apply after insert on app.xp_ledger for each row execute function app.apply_xp();

create function app.give_xp(p_user uuid, p_delta int, p_kind text, p_source text, p_key text) returns void
language sql as $$
  insert into app.xp_ledger (user_id, kind, delta, source_id, event_key)
  select p_user, p_kind, p_delta, p_source, p_key where p_delta <> 0 on conflict (event_key) do nothing
$$;

create function app.notify(p_user uuid, p_kind text, p_payload jsonb) returns void language sql as $$
  insert into app.notifications (user_id, kind, payload)
  select id, p_kind, p_payload from app.profiles
  where id = p_user and coalesce((notif ->> p_kind)::boolean, true)
$$;

create function app.award(p_user uuid, p_code text, p_xp int) returns void language plpgsql as $$
begin
  insert into app.trophies (user_id, code) values (p_user, p_code) on conflict do nothing;
  if found then
    perform app.give_xp(p_user, p_xp, 'trophy', p_code, 'trophy:' || p_user || ':' || p_code);
    perform app.notify(p_user, 'trophy', jsonb_build_object('code', p_code));
  end if;
end $$;

-- ---------------------------------------------------------------- coefficients
-- Moyennes marquées et encaissées de la saison, ramenées vers la moyenne de la compétition.
-- Football : loi de Poisson sur les buts. Autres sports : loi normale sur l'écart et le total.
-- Aucune cote de bookmaker n'entre dans le calcul.
create function app.cdf(x numeric, mu numeric, sd numeric) returns numeric language sql immutable as $$
  select (0.5 * (1 + erf(((x - mu) / (sd * 1.4142135623730951))::float8)))::numeric $$;

-- Barème v1 : 1/p, plafonné à 8,00 ; sous 1,10 l'issue n'est pas proposée.
create function app.multiplier(p numeric) returns numeric language sql immutable as $$
  select least(8.00, m) from (select round(1 / greatest(p, 0.001), 2) m) x where m >= 1.10 $$;

create function app.compute_odds(p_fixture uuid) returns void language plpgsql as $$
declare
  f app.fixtures; s app.sports; lg record; h record; a record; mu numeric; lh numeric; la numeric; v jsonb; cur jsonb; new_id bigint;
  mid numeric; step numeric; spread numeric; k constant numeric := 4;
begin
  select * into f from app.fixtures where id = p_fixture;
  select sp.* into s from app.sports sp join app.competitions c on c.sport = sp.code where c.id = f.competition_id;
  select avg(home_score) gh, avg(away_score) ga into lg from app.fixtures
    where competition_id = f.competition_id and season = f.season and status = 'finished';
  select count(*) n, sum(case when home_id = f.home_id then home_score else away_score end) gf,
         sum(case when home_id = f.home_id then away_score else home_score end) ga into h
    from app.fixtures where competition_id = f.competition_id and season = f.season and status = 'finished'
      and f.home_id in (home_id, away_id);
  select count(*) n, sum(case when home_id = f.away_id then home_score else away_score end) gf,
         sum(case when home_id = f.away_id then away_score else home_score end) ga into a
    from app.fixtures where competition_id = f.competition_id and season = f.season and status = 'finished'
      and f.away_id in (home_id, away_id);
  -- Données insuffisantes : pas de marché plutôt qu'un chiffre inventé.
  if h.n < 5 or a.n < 5 or lg.gh = 0 or lg.ga = 0 then
    update app.fixtures set odds_id = null where id = p_fixture;
    return;
  end if;

  mu := (lg.gh + lg.ga) / 2;
  lh := lg.gh * ((h.gf + k*mu) / ((h.n + k)*mu)) * ((a.ga + k*mu) / ((a.n + k)*mu));
  la := lg.ga * ((a.gf + k*mu) / ((a.n + k)*mu)) * ((h.ga + k*mu) / ((h.n + k)*mu));

  if s.model = 'poisson' then
    lh := least(5, greatest(0.2, lh)); la := least(5, greatest(0.2, la));
    with m as (
      select i, j, exp(-lh) * lh^i / factorial(i) * exp(-la) * la^j / factorial(j) p
      from generate_series(0, 10) i, generate_series(0, 10) j
    ), probs as (
    select x.key, sum(m.p) / (select sum(p) from m) p
    from m cross join lateral (values
      (case when i > j then '1N2:1' when i = j then '1N2:N' else '1N2:2' end),
      (case when i >= j then 'DC:1N' end), (case when i <= j then 'DC:N2' end), (case when i <> j then 'DC:12' end),
      (case when i + j > 1 then 'OU1.5:O' else 'OU1.5:U' end),
      (case when i + j > 2 then 'OU2.5:O' else 'OU2.5:U' end),
      (case when i + j > 3 then 'OU3.5:O' else 'OU3.5:U' end),
      (case when i > 0 and j > 0 then 'BTTS:Y' else 'BTTS:N' end),
      (case when i <= 4 and j <= 4 then 'CS:' || i || '-' || j end)
    ) x(key) where x.key is not null group by x.key
    ) select jsonb_object_agg(key, app.multiplier(p)) into v from probs where app.multiplier(p) is not null;
  else
    -- Lignes en demi-points : jamais d'égalité avec la ligne.
    mid := floor(lh + la) + 0.5;
    step := greatest(1, round(s.sd_total / 3));
    spread := floor(abs(lh - la)) + 0.5;
    if lh < la then spread := -spread; end if;
    with probs as (
      select * from (values
        (case when s.has_draw then '1N2:1' else 'ML:1' end, 1 - app.cdf(case when s.has_draw then 0.5 else 0 end, lh - la, s.sd_margin)),
        (case when s.has_draw then '1N2:2' else 'ML:2' end, app.cdf(case when s.has_draw then -0.5 else 0 end, lh - la, s.sd_margin)),
        (case when s.has_draw then '1N2:N' end, app.cdf(0.5, lh - la, s.sd_margin) - app.cdf(-0.5, lh - la, s.sd_margin)),
        ('HC' || -spread || ':1', 1 - app.cdf(spread, lh - la, s.sd_margin)),
        ('HC' || -spread || ':2', app.cdf(spread, lh - la, s.sd_margin))
      ) z(key, p) where key is not null
      union all
      select 'OU' || l || ':' || o, case o when 'O' then 1 - app.cdf(l, lh + la, s.sd_total) else app.cdf(l, lh + la, s.sd_total) end
      from unnest(array[mid - step, mid, mid + step]) l, unnest(array['O','U']) o where l > 0
    ) select jsonb_object_agg(key, app.multiplier(p)) into v from probs where app.multiplier(p) is not null;
  end if;

  select factors into cur from app.odds where id = f.odds_id;
  if cur is distinct from v then
    insert into app.odds (fixture_id, model, lambda_home, lambda_away, factors)
      values (p_fixture, s.model || '-v1', lh, la, v) returning id into new_id;
    update app.fixtures set odds_id = new_id where id = p_fixture;
  end if;
end $$;

-- Football : score à 90 min + arrêts de jeu. Sports sans nul : score final, prolongation comprise.
-- Clés : 1N2:1, ML:1, DC:1N, OU2.5:O, HC-4.5:1 (domicile avec 4,5 points de retard), BTTS:Y, CS:2-1.
create function app.resolve_key(p_key text, h int, a int) returns boolean language sql immutable as $$
  select case split_part(p_key, ':', 1)
    when '1N2' then split_part(p_key, ':', 2) = case when h > a then '1' when h = a then 'N' else '2' end
    when 'ML' then split_part(p_key, ':', 2) = case when h > a then '1' when h < a then '2' end
    when 'DC' then position(case when h > a then '1' when h = a then 'N' else '2' end in split_part(p_key, ':', 2)) > 0
    when 'BTTS' then (split_part(p_key, ':', 2) = 'Y') = (h > 0 and a > 0)
    when 'CS' then split_part(p_key, ':', 2) = h || '-' || a
    else case when p_key like 'HC%' then
      (split_part(p_key, ':', 2) = '1') = (h + substr(split_part(p_key, ':', 1), 3)::numeric > a)
      else (split_part(p_key, ':', 2) = 'O') = (h + a > substr(split_part(p_key, ':', 1), 3)::numeric) end
  end
$$;

-- ---------------------------------------------------------------- règlement
create function app.settle_ticket(p_ticket uuid) returns void language plpgsql as $$
declare t app.tickets; r record; v_factor numeric := 1; v_lost boolean := false; v_won boolean := false;
        v_status text; v_payout bigint;
begin
  select * into t from app.tickets where id = p_ticket for update;
  for r in select status, factor from app.selections where ticket_id = p_ticket loop
    if r.status = 'pending' then return; end if;
    v_lost := v_lost or r.status = 'lost';
    if r.status = 'won' then v_won := true; v_factor := v_factor * r.factor; end if;
  end loop;
  if v_lost then v_status := 'lost'; v_payout := 0;
  elsif not v_won then v_status := 'void'; v_payout := t.stake;
  else v_status := 'won'; v_payout := floor(t.stake * v_factor);
  end if;
  if t.status = v_status and t.payout = v_payout then return; end if;

  update app.tickets set status = v_status, payout = v_payout, version = version + 1, settled_at = now() where id = p_ticket;
  perform app.credit(t.user_id, v_payout - t.payout,
    case when t.version > 0 then 'correction' when v_status = 'void' then 'refund' else 'payout' end,
    p_ticket::text, 'settle:' || p_ticket || ':' || (t.version + 1));
  if v_status in ('won','lost') and (select count(distinct c.sport) from app.tickets k join app.selections x on x.ticket_id = k.id
      join app.fixtures fx on fx.id = x.fixture_id join app.competitions c on c.id = fx.competition_id
      where k.user_id = t.user_id and k.status in ('won','lost')) >= 3 then
    perform app.award(t.user_id, 'explorer', 50);
  end if;
  -- Jamais de notification pour un pronostic non réussi.
  if t.version > 0 or v_status <> 'lost' then
    perform app.notify(t.user_id, 'result', jsonb_build_object('ticket', p_ticket, 'status', v_status,
      'payout', v_payout, 'corrected', t.version > 0));
  end if;
end $$;

create function app.settle_fixture(p_fixture uuid) returns void language plpgsql as $$
declare f app.fixtures; r record; v_hit boolean; v_exact boolean; v_have int; v_key text;
begin
  select * into f from app.fixtures where id = p_fixture for update;
  if f.settled_version >= f.result_version then return; end if;

  update app.selections set status = case
      when f.status in ('cancelled','postponed') then 'void'
      when app.resolve_key(key, f.home_score, f.away_score) then 'won' else 'lost' end
    where fixture_id = p_fixture and status <> 'void';
  for r in select ticket_id from app.selections where fixture_id = p_fixture order by ticket_id loop
    perform app.settle_ticket(r.ticket_id);
  end loop;

  for r in select * from app.picks where fixture_id = p_fixture order by user_id for update loop
    if f.status in ('cancelled','postponed') then v_hit := null; v_exact := null;
    else
      v_hit := sign(r.home - r.away) = sign(f.home_score - f.away_score);
      v_exact := r.home = f.home_score and r.away = f.away_score;
    end if;
    update app.picks set hit = v_hit, exact = v_exact, points = 3 * v_hit::int + 2 * v_exact::int
      where user_id = r.user_id and fixture_id = p_fixture;

    -- XP : on ramène le total déjà versé pour ce match à ce qui est dû.
    v_key := p_fixture || ':' || r.user_id || ':' || f.result_version;
    select coalesce(sum(delta), 0) into v_have from app.xp_ledger
      where user_id = r.user_id and kind = 'pick' and source_id = p_fixture::text;
    if v_have > 0 and v_hit is not true then
      perform app.give_xp(r.user_id, -v_have, 'pick', p_fixture::text, 'pick:' || v_key);
    elsif v_have = 0 and v_hit and (select coalesce(sum(delta), 0) from app.xp_ledger where user_id = r.user_id
        and kind = 'pick' and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc') <= 80 then
      perform app.give_xp(r.user_id, 20, 'pick', p_fixture::text, 'pick:' || v_key);
    end if;
    select coalesce(sum(delta), 0) into v_have from app.xp_ledger
      where user_id = r.user_id and kind = 'exact' and source_id = p_fixture::text;
    perform app.give_xp(r.user_id, 10 * coalesce(v_exact, false)::int - v_have, 'exact', p_fixture::text, 'exact:' || v_key);

    if (select count(*) from app.picks where user_id = r.user_id and hit) >= 20 then
      perform app.award(r.user_id, 'analyst', 100); end if;
    if (select count(*) from app.picks where user_id = r.user_id and exact) >= 5 then
      perform app.award(r.user_id, 'sniper', 100); end if;
  end loop;

  update app.fixtures set settled_version = result_version where id = p_fixture;
end $$;

-- ---------------------------------------------------------------- classements
create function app.standings(p_from timestamptz, p_to timestamptz, p_users uuid[] default null)
returns table (user_id uuid, points int, exacts int, hits int, played int, matchdays int, rank int)
language sql stable as $$
  -- shortcut: agrégat à la volée, matérialiser au-delà de ~100 000 pronostics par saison.
  with s as (
    select p.user_id, sum(p.points)::int points, count(*) filter (where p.exact)::int exacts,
      count(*) filter (where p.hit)::int hits, count(*)::int played,
      count(distinct (rf.season_id, rf.matchday))::int matchdays
    from app.picks p join app.ranked_fixtures rf using (fixture_id) join app.fixtures f on f.id = p.fixture_id
    where p.points is not null and f.kickoff >= p_from and f.kickoff < p_to
      and (p_users is null or p.user_id = any (p_users))
    group by p.user_id
  )
  select s.*, rank() over (order by s.points desc, s.exacts desc, s.hits::numeric / s.played desc)::int from s
$$;

create function app.squad_board(p_squad uuid)
returns table (user_id uuid, role text, joined_at timestamptz, points int, exacts int, hits int, played int, rank int)
language sql stable as $$
  with q as (select * from app.squads where id = p_squad), s as (
    select m.user_id, m.role, m.joined_at, coalesce(sum(p.points), 0)::int points,
      count(*) filter (where p.exact)::int exacts, count(*) filter (where p.hit)::int hits,
      count(p.points)::int played
    from q join app.members m on m.squad_id = q.id and not m.banned
    left join (app.picks p join app.fixtures f on f.id = p.fixture_id)
      on p.user_id = m.user_id and p.points is not null
      and f.kickoff >= greatest(q.starts_at, m.joined_at) and f.kickoff < q.ends_at
      and (q.kind <> 'duel' or exists (select 1 from app.squad_fixtures sf where sf.squad_id = q.id and sf.fixture_id = f.id))
    group by m.user_id, m.role, m.joined_at
  )
  select s.*, rank() over (order by s.points desc, s.exacts desc, s.hits::numeric / greatest(s.played, 1) desc)::int from s
$$;

-- ---------------------------------------------------------------- cycle de vie
create function app.week_start(p timestamptz default now()) returns timestamptz language sql stable as $$
  select date_trunc('week', p at time zone 'utc') at time zone 'utc' $$;

create function app.plan_season() returns void language plpgsql as $$
declare s app.seasons; w int; v_from timestamptz; r record; i int; k int;
begin
  select * into s from app.seasons where now() >= starts_at and now() < ends_at;
  if not found then
    insert into app.seasons (starts_at, ends_at) values (app.week_start(), app.week_start() + interval '8 weeks') returning * into s;
  end if;
  -- Premier démarrage : on attend que chaque championnat ait été lu, sinon la sélection serait déséquilibrée.
  if exists (select 1 from app.competitions c join app.rounds rd on rd.competition_id = c.id and rd.season = c.season
      where c.enabled and c.sport = 'football' group by c.id having count(rd.tried_at) < least(5, c.rounds)) then return; end if;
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

create function app.close_seasons() returns void language plpgsql as $$
declare s app.seasons; n int; r record;
begin
  for s in select * from app.seasons where closed_at is null and ends_at + interval '48 hours' < now() for update loop
    insert into app.season_ranks (season_id, user_id, rank, points, exacts)
      select s.id, x.user_id, rank() over (order by x.points desc, x.exacts desc, x.hits::numeric / x.played desc), x.points, x.exacts
      from app.standings(s.starts_at, s.ends_at) x where x.played >= 10 and x.matchdays >= 3;
    get diagnostics n = row_count;
    if n >= 100 then
      update app.season_ranks x set tier = case when q < .40 then 'Bronze' when q < .60 then 'Silver' when q < .80 then 'Gold'
          when q < .95 then 'Platinum' when q < .99 then 'Diamond' else 'Master' end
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

-- VibeCup : élimination directe, un tour par semaine.
-- Égalité : points, scores exacts, réussites, puis inscription la plus ancienne.
create function app.advance_cup(p_squad uuid) returns void language plpgsql as $$
declare q app.squads; v_round int; n int; size int; t app.cup_ties; v_from timestamptz; w uuid;
begin
  select * into q from app.squads where id = p_squad for update;
  select max(round) into v_round from app.cup_ties where squad_id = p_squad;
  if v_round is null then
    if now() < q.starts_at then return; end if;
    select count(*) into n from app.members where squad_id = p_squad and not banned;
    if n < 4 then update app.squads set cancelled = true, closed_at = now() where id = p_squad; return; end if;
    size := 4; while size < n loop size := size * 2; end loop;
    -- Tirage reproductible ; les places vides donnent des exemptions au premier tour.
    insert into app.cup_ties (squad_id, round, slot, a, b, winner, done)
      with m as (select user_id, row_number() over (order by md5(p_squad::text || user_id)) pos
                 from app.members where squad_id = p_squad and not banned)
      select p_squad, 1, i, x.user_id, y.user_id, case when y.user_id is null then x.user_id end, y.user_id is null
      from generate_series(1, size / 2) i join m x on x.pos = i left join m y on y.pos = size + 1 - i;
    update app.squads set ends_at = starts_at + round(log(2, size))::int * interval '7 days' where id = p_squad;
    return;
  end if;
  v_from := q.starts_at + (v_round - 1) * interval '7 days';
  -- On attend la fin de la semaine et le dernier résultat, 48 h au plus.
  if now() < v_from + interval '7 days' or (now() < v_from + interval '9 days' and exists (
      select 1 from app.ranked_fixtures rf join app.fixtures f on f.id = rf.fixture_id
      where f.kickoff >= v_from and f.kickoff < v_from + interval '7 days'
        and f.status not in ('finished','cancelled','postponed'))) then return; end if;
  for t in select * from app.cup_ties where squad_id = p_squad and round = v_round and not done loop
    select m.user_id into w from app.members m
      left join app.standings(v_from, v_from + interval '7 days', array[t.a, t.b]) s on s.user_id = m.user_id
      where m.squad_id = p_squad and not m.banned and m.user_id in (t.a, t.b)
      order by coalesce(s.points, 0) desc, coalesce(s.exacts, 0) desc, coalesce(s.hits, 0) desc, m.joined_at, m.user_id limit 1;
    update app.cup_ties set winner = w, done = true where squad_id = p_squad and round = v_round and slot = t.slot;
  end loop;
  select count(*) into n from app.cup_ties where squad_id = p_squad and round = v_round;
  if n = 1 then
    update app.squads set winner_id = (select winner from app.cup_ties where squad_id = p_squad and round = v_round),
      ends_at = least(ends_at, now()) where id = p_squad;
  else
    insert into app.cup_ties (squad_id, round, slot, a, b)
      select p_squad, v_round + 1, i, x.winner, y.winner from generate_series(1, n / 2) i
      join app.cup_ties x on x.squad_id = p_squad and x.round = v_round and x.slot = i
      join app.cup_ties y on y.squad_id = p_squad and y.round = v_round and y.slot = n + 1 - i;
    -- Un qualifié sans adversaire (compte supprimé) passe directement.
    update app.cup_ties set winner = coalesce(a, b), done = true
      where squad_id = p_squad and round = v_round + 1 and (a is null or b is null);
  end if;
end $$;

create function app.close_squads() returns void language plpgsql as $$
declare q app.squads; r record; total int; n int; v_season int;
begin
  for q in select * from app.squads where kind = 'cup' and closed_at is null and winner_id is null loop
    perform app.advance_cup(q.id);
  end loop;
  for q in select * from app.squads where closed_at is null and ends_at < now() for update loop
    continue when q.kind = 'cup' and q.winner_id is null;
    continue when now() < q.ends_at + interval '48 hours' and exists (
      select 1 from app.ranked_fixtures rf join app.fixtures f on f.id = rf.fixture_id
      where f.kickoff >= q.starts_at and f.kickoff < q.ends_at and f.status not in ('finished','cancelled','postponed'));
    select count(*) into n from app.members where squad_id = q.id and not banned;
    select count(*) into total from app.ranked_fixtures rf join app.fixtures f on f.id = rf.fixture_id
      where f.kickoff >= q.starts_at and f.kickoff < q.ends_at and f.status = 'finished'
        and (q.kind <> 'duel' or exists (select 1 from app.squad_fixtures sf where sf.squad_id = q.id and sf.fixture_id = f.id));
    select id into v_season from app.seasons where q.ends_at > starts_at order by starts_at desc limit 1;
    if q.kind <> 'cup' then
      select case when count(*) = 1 then max(b.user_id::text)::uuid end into q.winner_id
        from app.squad_board(q.id) b where b.rank = 1 and b.points > 0;
    end if;
    for r in select * from app.squad_board(q.id) loop
      if q.kind <> 'duel' and total > 0 and r.played * 2 >= total then
        perform app.give_xp(r.user_id, 100, 'squad', q.id::text, 'squad:' || q.id || ':' || r.user_id);
        perform app.award(r.user_id, 'fairplay', 50);
      end if;
      -- 500 VC au plus par saison officielle, dès 3 participants, jamais en duel.
      if q.kind <> 'duel' and n >= 3 and r.user_id = q.winner_id then
        perform app.credit(r.user_id, 500, 'squad_win', q.id::text, 'squadwin:' || coalesce(v_season, 0) || ':' || r.user_id);
      end if;
      perform app.notify(r.user_id, 'weekly', jsonb_build_object('squad', q.id, 'name', q.name, 'rank', r.rank, 'points', r.points));
    end loop;
    update app.squads set closed_at = now(), winner_id = q.winner_id where id = q.id;
  end loop;
end $$;

create function app.weekly() returns void language plpgsql as $$
declare v_key text := 'weekly:' || to_char(now() at time zone 'utc', 'IYYY-IW');
begin
  insert into app.jobs values (v_key) on conflict do nothing;
  if not found then return; end if;
  perform app.credit(id, least(1000, 20000 - balance), 'weekly', v_key, v_key || ':' || id)
    from app.profiles where balance < 20000 and created_at < app.week_start();
  perform app.notify(user_id, 'weekly', jsonb_build_object('rank', rank, 'points', points))
    from app.standings(app.week_start() - interval '7 days', app.week_start());
  delete from app.throttle where at < now() - interval '2 days';
  delete from app.notifications where created_at < now() - interval '90 days';
end $$;

-- Point d'entrée unique de l'ordonnanceur (chaque minute). Rejouable sans effet de bord.
create function app.tick() returns void language plpgsql as $$
declare r record; v_step text;
begin
  if not pg_try_advisory_xact_lock(7777) then return; end if;
  update app.fixtures set status = 'cancelled', home_score = null, away_score = null, result_version = result_version + 1
    where status = 'interrupted' and kickoff < now() - interval '48 hours';
  update app.fixtures set review = 'Aucun résultat 48 h après le coup d''envoi'
    where status in ('scheduled','live') and kickoff < now() - interval '48 hours' and review is null
      -- seuls les matchs qui engagent un joueur appellent une décision
      and (exists (select 1 from app.selections where fixture_id = fixtures.id and status = 'pending')
        or exists (select 1 from app.ranked_fixtures where fixture_id = fixtures.id));
  for r in select id from app.fixtures where settled_version < result_version order by kickoff limit 200 loop
    begin
      perform app.settle_fixture(r.id);
    exception when others then
      update app.fixtures set review = 'Règlement en échec : ' || sqlerrm where id = r.id;
    end;
  end loop;
  -- Chaque étape est isolée : une panne de clôture ne doit pas annuler des règlements.
  foreach v_step in array array['weekly','plan_season','close_seasons','close_squads','prune'] loop
    begin
      execute format('select app.%I()', v_step);
      delete from app.jobs where key like 'error:' || v_step || ':%';
    exception when others then
      insert into app.jobs values ('error:' || v_step || ':' || left(sqlerrm, 200)) on conflict (key) do update set done_at = now();
    end;
  end loop;
end $$;
