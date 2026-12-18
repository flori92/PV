-- Le superadmin ajuste un solde sans second administrateur ; les autres rôles gardent la double validation.
-- La liste des équipes du back-office renvoie le logo, selon le réglage d'affichage des logos.

create or replace function public.admin_request(p_kind text, p_payload jsonb, p_reason text) returns bigint
language plpgsql security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint; clean jsonb;
begin
  if char_length(coalesce(trim(p_reason), '')) < 3 then perform app.fail('INVALID_INPUT'); end if;
  if p_kind in ('result','cancel') then
    if not exists (select 1 from fixtures where id = (p_payload ->> 'fixture')::uuid and kickoff < now() + case when p_kind = 'cancel' then interval '1 year' else interval '0' end) then
      perform app.fail('NOT_FOUND', 404); end if;
    clean := jsonb_build_object('fixture', (p_payload ->> 'fixture')::uuid);
    if p_kind = 'result' then
      if coalesce((p_payload ->> 'home')::int, -1) not between 0 and 300 or coalesce((p_payload ->> 'away')::int, -1) not between 0 and 300 then perform app.fail('INVALID_INPUT'); end if;
      clean := clean || jsonb_build_object('home', (p_payload ->> 'home')::int, 'away', (p_payload ->> 'away')::int);
    end if;
  elsif p_kind = 'ledger' then
    if not exists (select 1 from profiles where id = (p_payload ->> 'user')::uuid) or coalesce((p_payload ->> 'delta')::bigint, 0) = 0 then perform app.fail('INVALID_INPUT'); end if;
    clean := jsonb_build_object('user', (p_payload ->> 'user')::uuid, 'delta', (p_payload ->> 'delta')::bigint);
  else perform app.fail('INVALID_INPUT'); end if;
  insert into change_requests (kind, payload, reason, requested_by) values (p_kind, clean, trim(p_reason), v) returning id into r;
  perform app.log(v, 'request.create', r::text, clean || jsonb_build_object('kind', p_kind, 'reason', p_reason));
  -- Le superadmin ajuste un solde seul : la demande est close aussitôt, sans validateur, et reste dans l'audit.
  if p_kind = 'ledger' and exists (select 1 from staff where user_id = v and role = 'superadmin') then
    update change_requests set status = 'approved', decided_at = now() where id = r;
    perform app.credit((clean ->> 'user')::uuid, (clean ->> 'delta')::bigint, 'manual', r::text, 'manual:' || r);
    perform app.notify((clean ->> 'user')::uuid, 'admin', jsonb_build_object('adjustment', (clean ->> 'delta')::bigint));
    perform app.log(v, 'request.apply', r::text, clean || jsonb_build_object('kind', p_kind, 'direct', true));
  end if;
  return r;
exception when invalid_text_representation then
  perform app.fail('INVALID_INPUT'); return null;
end $$;

create or replace function public.admin_teams(p_competition int, p_search text default '') returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support','operator','validator');
  return (select coalesce(jsonb_agg(to_jsonb(t) || jsonb_build_object('matches', n, 'logo', app.logo(t.logo)) order by coalesce(t.label, t.name)), '[]') from (
    select t.id, t.name, t.label, t.logo, count(*) n from teams t join fixtures f on t.id in (f.home_id, f.away_id)
    where (p_competition is null or f.competition_id = p_competition) and strpos(lower(t.name || ' ' || coalesce(t.label, '')), lower(trim(p_search))) > 0
    group by t.id order by coalesce(t.label, t.name) limit 300) t);
end $$;
