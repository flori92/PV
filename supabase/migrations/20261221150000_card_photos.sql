-- Vraies photos sur les cartes de match : stade ou salle, joueurs, confrontations passées.
-- Une photo appartient à un club, ou à un duel précis (dans les deux sens). Crédit obligatoire.
create table app.card_photos (
  id bigint generated always as identity primary key,
  team_id int not null references app.teams on delete cascade,
  versus_id int references app.teams on delete cascade check (versus_id <> team_id),
  kind text not null check (kind in ('stadium', 'player', 'match')),
  -- Fichier de notre site (récolte libre) ou image envoyée depuis le back-office.
  url text not null check (url ~ '^(/stades/[a-z0-9-]+[.]webp|https://[a-z0-9]+[.]supabase[.]co/storage/v1/object/public/banners/[A-Za-z0-9/_.-]+)$'),
  caption text not null default '' check (char_length(caption) <= 80),
  credit text not null check (char_length(credit) between 3 and 200),
  page text check (page ~ '^https://[^[:space:]]+$' and char_length(page) <= 500),
  created_by uuid references app.profiles on delete set null,
  created_at timestamptz not null default now()
);
create index card_photos_team on app.card_photos (team_id);
create index card_photos_versus on app.card_photos (versus_id) where versus_id is not null;
create unique index card_photos_once on app.card_photos (team_id, coalesce(versus_id, 0), url);
alter table app.card_photos enable row level security;
revoke all on app.card_photos from public, anon, authenticated, service_role;

-- Le duel d'abord, puis les photos envoyées à la main, puis un tirage stable par match.
create function app.card_photo(f app.fixtures) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('url', p.url, 'kind', p.kind, 'caption', p.caption, 'credit', p.credit)
  from card_photos p
  where (p.team_id = f.home_id and (p.versus_id is null or p.versus_id = f.away_id))
     or (p.team_id = f.away_id and p.versus_id = f.home_id)
  order by p.versus_id is null, p.created_by is null, md5(f.id::text || p.id) limit 1
$$;

create or replace function app.fixture_json(f app.fixtures, p_me uuid) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object('id', f.id, 'competition_id', f.competition_id, 'competition', c.name, 'country', c.country, 'sport', c.sport,
    'round', case when not c.by_day then f.round end, 'home', coalesce(h.label, h.name), 'away', coalesce(a.label, a.name), 'home_logo', app.logo(h.logo), 'away_logo', app.logo(a.logo), 'kickoff', f.kickoff, 'venue', f.venue,
    'status', f.status, 'home_score', f.home_score, 'away_score', f.away_score,
    'live', case when f.status = 'live' then coalesce((select jsonb_build_object('minute', s.minute, 'source', pr.name, 'at', s.observed_at,
        'fresh', s.observed_at > now() - interval '3 minutes' and s.home is not null and s.provider <> 'football-data')
      from app.scores s join app.providers pr on pr.code = s.provider where s.fixture_id = f.id and s.status = 'live' order by s.observed_at desc limit 1),
      jsonb_build_object('fresh', false, 'at', f.updated_at)) end,
    'open', f.status = 'scheduled' and f.kickoff > now() and not f.suspended and f.odds_id is not null
      and r.synced_at > now() - interval '13 hours',
    'suspended', f.suspended, 'source', (select name from app.providers where code = f.source), 'synced_at', r.synced_at, 'odds_id', f.odds_id,
    'odds', (select jsonb_object_agg(key, value) from jsonb_each(o.factors) where key like '1N2:%' or key like 'ML:%'),
    'home_id', f.home_id, 'away_id', f.away_id, 'photo', app.card_photo(f), 'matchday', rf.matchday, 'favorite', f.id = any (me.fav_fixtures),
    'pick', (select jsonb_build_object('home', p.home, 'away', p.away, 'points', p.points, 'version', p.version)
             from app.picks p where p.user_id = p_me and p.fixture_id = f.id))
  from app.competitions c join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
  left join app.rounds r on (r.competition_id, r.season, r.round) = (f.competition_id, f.season, f.round)
  left join app.odds o on o.id = f.odds_id
  left join app.ranked_fixtures rf on rf.fixture_id = f.id
  left join app.profiles me on me.id = p_me
  where c.id = f.competition_id $$;
revoke all on function app.card_photo(app.fixtures), app.fixture_json(app.fixtures, uuid) from public, anon, authenticated;

create function predvibe_rpc.photo_credits() returns jsonb language sql stable security definer set search_path = app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('caption', caption, 'credit', credit, 'page', page) order by caption, credit), '[]')
  from (select distinct caption, credit, page from card_photos) p
$$;

create function predvibe_rpc.admin_card_photos(p_team int, p_versus int default null) returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support', 'operator');
  return (select coalesce(jsonb_agg(to_jsonb(p) - 'created_by' order by p.versus_id is null, p.created_by is null, p.id desc), '[]')
    from card_photos p where (p.team_id = p_team and p.versus_id is not distinct from p_versus)
      or (p.team_id = p_versus and p.versus_id = p_team));
end $$;

create function predvibe_rpc.admin_save_card_photo(p_team int, p_versus int, p_kind text, p_url text, p_caption text, p_credit text, p_rights boolean) returns bigint
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint;
begin
  -- L'attestation de droits engage la personne qui envoie : elle reste dans l'audit.
  if p_rights is not true or p_url !~ '^https://' then perform app.fail('INVALID_INPUT'); end if;
  insert into card_photos (team_id, versus_id, kind, url, caption, credit, created_by)
    values (p_team, p_versus, p_kind, p_url, trim(coalesce(p_caption, '')), trim(p_credit), v) returning id into r;
  perform app.log(v, 'card_photo.add', r::text, jsonb_build_object('team', p_team, 'versus', p_versus, 'kind', p_kind, 'url', p_url, 'credit', trim(p_credit), 'rights', true));
  return r;
exception when check_violation or not_null_violation or foreign_key_violation or unique_violation then perform app.fail('INVALID_INPUT'); return null;
end $$;

create function predvibe_rpc.admin_delete_card_photo(p_id bigint) returns void
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); old card_photos;
begin
  delete from card_photos where id = p_id returning * into old;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  perform app.log(v, 'card_photo.delete', p_id::text, to_jsonb(old));
end $$;

create function public.photo_credits() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.photo_credits(); end;
create function public.admin_card_photos(p_team int, p_versus int default null) returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_card_photos(p_team, p_versus); end;
create function public.admin_save_card_photo(p_team int, p_versus int, p_kind text, p_url text, p_caption text, p_credit text, p_rights boolean) returns bigint
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_save_card_photo(p_team, p_versus, p_kind, p_url, p_caption, p_credit, p_rights); end;
create function public.admin_delete_card_photo(p_id bigint) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic select predvibe_rpc.admin_delete_card_photo(p_id); end;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('public', 'predvibe_rpc') and p.proname in ('photo_credits', 'admin_card_photos', 'admin_save_card_photo', 'admin_delete_card_photo') loop
    execute format('revoke all on function %s from public, anon, service_role', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
