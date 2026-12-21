-- Combiné : une seule erreur ne fait plus tout perdre. Jamais plus que la moitié de la mise,
-- sinon un ticket raté rapporterait et tout le monde jouerait des combinés de cinq.
create function app.rescue_payout(p_stake int, p_matches int) returns bigint language sql immutable set search_path = app, pg_temp as $$
  select floor(p_stake * case when p_matches >= 5 then 50 when p_matches = 4 then 40 when p_matches = 3 then 25 else 0 end / 100.0)::bigint $$;
revoke all on function app.rescue_payout(int, int) from public, anon, authenticated;

-- Les tickets déjà posés gardent la règle affichée au moment du choix, même en cas de correction.
alter table app.tickets add column rescue boolean not null default false;
alter table app.tickets alter column rescue set default true;

create or replace function app.settle_ticket(p_ticket uuid) returns void language plpgsql set search_path = app, pg_temp as $$
declare t app.tickets; r record; v_factor numeric := 1; v_lost int := 0; v_played int := 0; v_won boolean := false;
        v_status text; v_payout bigint;
begin
  select * into t from app.tickets where id = p_ticket for update;
  for r in select status, factor from app.selections where ticket_id = p_ticket loop
    if r.status = 'pending' then return; end if;
    v_lost := v_lost + (r.status = 'lost')::int;
    v_played := v_played + (r.status <> 'void')::int;
    if r.status = 'won' then v_won := true; v_factor := v_factor * r.factor; end if;
  end loop;
  if v_lost > 0 then v_status := 'lost'; v_payout := case when v_lost = 1 and t.rescue then app.rescue_payout(t.stake, v_played) else 0 end;
  elsif not v_won then v_status := 'void'; v_payout := t.stake;
  else v_status := 'won'; v_payout := floor(t.stake * v_factor);
  end if;
  if t.status = v_status and t.payout = v_payout then return; end if;

  update app.tickets set status = v_status, payout = v_payout, version = version + 1, settled_at = now() where id = p_ticket;
  perform app.credit(t.user_id, v_payout - t.payout,
    case when t.version > 0 then 'correction' when v_status <> 'won' then 'refund' else 'payout' end,
    p_ticket::text, 'settle:' || p_ticket || ':' || (t.version + 1));
  if v_status in ('won','lost') and (select count(distinct c.sport) from app.tickets k join app.selections x on x.ticket_id = k.id
      join app.fixtures fx on fx.id = x.fixture_id join app.competitions c on c.id = fx.competition_id
      where k.user_id = t.user_id and k.status in ('won','lost')) >= 3 then
    perform app.award(t.user_id, 'explorer', 50);
  end if;
  -- Un ticket perdu ne se notifie pas, sauf si des jetons reviennent.
  if t.version > 0 or v_payout > 0 then
    perform app.notify(t.user_id, 'result', jsonb_build_object('ticket', p_ticket, 'status', v_status,
      'payout', v_payout, 'corrected', t.version > 0));
  end if;
end $$;

create or replace function app.ticket_json(t app.tickets) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('id', t.id, 'stake', t.stake, 'factor', t.factor, 'status', t.status, 'payout', t.payout,
    'potential', floor(t.stake * t.factor),
    -- Rendu si une seule sélection échoue, les matchs annulés mis à part.
    'rescue', case when t.rescue then app.rescue_payout(t.stake, (select count(*)::int from app.selections where ticket_id = t.id and status <> 'void')) else 0 end, 'corrected', t.version > 1, 'version', t.version, 'created_at', t.created_at, 'settled_at', t.settled_at,
    'selections', (select jsonb_agg(jsonb_build_object('fixture', f.id, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'kickoff', f.kickoff,
        'home_score', f.home_score, 'away_score', f.away_score, 'fixture_status', f.status,
        'key', s.key, 'factor', s.factor, 'status', s.status) order by f.kickoff, f.id)
      from app.selections s join app.fixtures f on f.id = s.fixture_id join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
      where s.ticket_id = t.id)) $$;
