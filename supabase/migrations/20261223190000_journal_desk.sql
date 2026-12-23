-- Journal : scores du jour et photos libres de droits déjà en base, lus par la fonction vibe-desk.
create function public.worker_desk_scores() returns jsonb
language sql stable security definer set search_path to 'app', 'pg_temp' as $$
  -- Deux scores par compétition, douze au plus, les grandes ligues d'abord. Un 0-0 au basket est un relevé manquant.
  select coalesce(jsonb_agg(jsonb_build_object('sport', sport, 'league', league, 'home', home, 'away', away, 'hs', hs, 'as', aw) order by pos, priority, kickoff desc), '[]')
  from (select * from (
    select c.sport, c.name league, coalesce(h.label, h.name) home, coalesce(a.label, a.name) away, f.home_score hs, f.away_score aw, f.kickoff, c.priority, s.position pos,
      row_number() over (partition by c.id order by f.kickoff desc, f.id) rang
    from fixtures f join competitions c on c.id = f.competition_id join sports s on s.code = c.sport join teams h on h.id = f.home_id join teams a on a.id = f.away_id
    where f.status = 'finished' and not f.hidden and c.enabled and f.kickoff > now() - interval '24 hours' and f.home_score is not null and f.away_score is not null
      and (c.sport in ('football', 'hockey') or f.home_score + f.away_score > 0)) x
    where rang <= 2 order by pos, priority, kickoff desc limit 12) y
$$;

create function public.worker_desk_photo(p_name text) returns jsonb
language sql stable security definer set search_path to 'app', 'pg_temp' as $$
  -- Un joueur par son nom, sinon un club par son nom exact. Seulement les photos libres du robot, avec leur crédit.
  select jsonb_build_object('url', p.url, 'caption', p.caption, 'credit', p.credit, 'page', p.page)
  from card_photos p join teams t on t.id = p.team_id
  where p.auto and p.versus_id is null and p.credit <> '' and length(p_name) between 3 and 80
    and (p.kind = 'player' and lower(p.caption) = lower(p_name) or lower(p_name) in (lower(t.name), lower(t.label)))
  order by lower(p.caption) = lower(p_name) desc, p.kind = 'stadium' desc, md5(p.url || current_date) limit 1
$$;

revoke all on function public.worker_desk_scores(), public.worker_desk_photo(text) from public, anon, authenticated;
grant execute on function public.worker_desk_scores(), public.worker_desk_photo(text) to service_role;
