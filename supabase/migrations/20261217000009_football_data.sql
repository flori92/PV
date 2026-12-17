-- Neuf compétitions passent sur football-data.org (gratuit), clé vérifiée le 17/12/2026.
create or replace function app.next_sync(p_limit int) returns table (competition int, source text, source_id text, season text, round int, sport text, day date)
language sql set search_path = app, pg_temp as $$
  with due as (
    select r.competition_id cid, r.season ssn, r.round rnd, r.tried_at, r.synced_at, r.error, c.source src, c.source_id sid, c.sport spt, c.priority,
      case when c.by_day then c.starts_on + r.round - 1 end dy,
      -- écart à la journée attendue, pour charger d'abord le calendrier utile
      abs(r.round - c.rounds * (current_date - c.starts_on)::numeric / (c.ends_on - c.starts_on)) gap,
      coalesce(bool_or(f.kickoff < now() and f.kickoff > now() - interval '4 hours' and f.status in ('scheduled','live')), false) live,
      coalesce(bool_or(f.kickoff between now() and now() + interval '10 days' and f.status in ('scheduled','postponed')), false) near,
      coalesce(bool_or(f.kickoff between now() - interval '10 days' and now() and f.status not in ('finished','cancelled')), false) late,
      max(f.kickoff) last_ko, count(f.id) n
    from app.rounds r join app.competitions c on c.id = r.competition_id and c.enabled and c.season = r.season
    left join app.fixtures f on f.competition_id = r.competition_id and f.season = r.season and f.round = r.round
    where app.provider_usable(c.source) and c.starts_on <= current_date + 30 -- saison future : inutile d'interroger
    group by r.competition_id, r.season, r.round, c.id
  )
  select cid, src, sid, ssn, rnd, spt, dy from due
  -- par date : inutile de lire plus de deux semaines à l'avance
  where (dy is null or dy < current_date + 14) and (tried_at is null or tried_at < now() - case
      when live then interval '2 minutes'
      when synced_at is null then interval '20 minutes' -- échec précédent
      when late then interval '1 hour'
      when near then interval '6 hours'
      when n = 0 then interval '2 days'
      when last_ko > now() - interval '4 days' then interval '1 day'
      else interval '10 days' end)
  order by live desc, (tried_at is null) desc, late desc, near desc, round(gap), priority, rnd limit p_limit
$$;

-- Les matchs d'une source ne se mélangent pas à ceux d'une autre : on repart à vide, sauf si un joueur est déjà engagé.
do $$ declare x record; begin
  for x in select c.id, c.season, c.rounds, m.code from app.competitions c
      join (values ('4328','PL'),('4335','PD'),('4332','SA'),('4331','BL1'),('4334','FL1'),('4480','CL'),('4344','PPL'),('4337','DED'),('4351','BSA')) m(old, code)
        on c.source = 'thesportsdb' and c.source_id = m.old
      where not exists (select 1 from app.selections s join app.fixtures f on f.id = s.fixture_id where f.competition_id = c.id)
        and not exists (select 1 from app.picks k join app.fixtures f on f.id = k.fixture_id where f.competition_id = c.id) loop
    update app.fixtures set odds_id = null where competition_id = x.id;
    delete from app.fixtures where competition_id = x.id;
    delete from app.rounds where competition_id = x.id;
    update app.competitions set source = 'football-data', source_id = x.code where id = x.id;
    insert into app.rounds (competition_id, season, round) select x.id, x.season, generate_series(1, x.rounds);
  end loop;
end $$;
