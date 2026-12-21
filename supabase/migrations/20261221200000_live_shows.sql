-- Émissions PredVibe en direct : programmées au back-office, elles s'affichent et disparaissent seules.
-- YouTube se lit dans l'app. TikTok n'offre pas de lecteur pour ses directs : la carte ouvre TikTok.
create table app.live_shows (
  id bigint generated always as identity primary key,
  title_fr text not null check (char_length(title_fr) between 3 and 80),
  title_en text not null check (char_length(title_en) between 3 and 80),
  platform text not null check (platform in ('youtube', 'tiktok')),
  video text check (video ~ '^[A-Za-z0-9_-]{11}$'),
  link text not null check (char_length(link) <= 300),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at and ends_at <= starts_at + interval '12 hours'),
  created_by uuid references app.profiles on delete set null,
  created_at timestamptz not null default now(),
  check ((platform = 'youtube' and video is not null and link = 'https://www.youtube.com/watch?v=' || video)
    or (platform = 'tiktok' and video is null and link ~ '^https://www[.]tiktok[.]com/@[A-Za-z0-9._]{2,24}/live$'))
);
create index live_shows_end on app.live_shows (ends_at);
alter table app.live_shows enable row level security;
revoke all on app.live_shows from public, anon, authenticated, service_role;

-- Annoncée 24 heures avant, retirée à la fin.
create function predvibe_rpc.live_shows() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.actor();
  return (select coalesce(jsonb_agg(to_jsonb(s) - 'created_by' - 'created_at' order by s.starts_at), '[]') from (
    select * from live_shows where ends_at > now() and starts_at < now() + interval '24 hours' order by starts_at limit 3) s);
end $$;
create function predvibe_rpc.admin_live_shows() returns jsonb language plpgsql stable security definer set search_path = app, pg_temp as $$
begin
  perform app.staff_role('support', 'operator');
  return (select coalesce(jsonb_agg(to_jsonb(s) - 'created_by' order by s.starts_at desc), '[]') from (select * from live_shows order by starts_at desc limit 50) s);
end $$;
create function predvibe_rpc.admin_save_show(p jsonb) returns bigint language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator'); r bigint;
begin
  -- Aucune image de match sans droits : la déclaration reste dans l'audit.
  if p ->> 'rights' is distinct from 'true' then perform app.fail('INVALID_INPUT'); end if;
  insert into live_shows (title_fr, title_en, platform, video, link, starts_at, ends_at, created_by)
    values (trim(p ->> 'title_fr'), trim(p ->> 'title_en'), p ->> 'platform', p ->> 'video', p ->> 'link', (p ->> 'starts_at')::timestamptz, (p ->> 'ends_at')::timestamptz, v) returning id into r;
  perform app.log(v, 'show.save', r::text, p);
  return r;
exception when check_violation or not_null_violation or invalid_text_representation or invalid_datetime_format then perform app.fail('INVALID_INPUT'); return null;
end $$;
create function predvibe_rpc.admin_end_show(p_id bigint) returns void language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare v uuid := app.staff_role('operator');
begin
  -- Terminée si elle a commencé, supprimée sinon.
  delete from live_shows where id = p_id and starts_at >= now();
  if not found then
    update live_shows set ends_at = now() where id = p_id and ends_at > now();
    if not found then perform app.fail('NOT_FOUND', 404); end if;
  end if;
  perform app.log(v, 'show.end', p_id::text, '{}');
end $$;

create function public.live_shows() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.require_session(); select predvibe_rpc.live_shows(); end;
create function public.admin_live_shows() returns jsonb language sql stable security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_live_shows(); end;
create function public.admin_save_show(p jsonb) returns bigint language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_save_show(p); end;
create function public.admin_end_show(p_id bigint) returns void language sql volatile security invoker set search_path = pg_catalog, pg_temp begin atomic select predvibe_rpc.admin_end_show(p_id); end;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'predvibe_rpc')
      and p.proname in ('live_shows', 'admin_live_shows', 'admin_save_show', 'admin_end_show') loop
    execute format('revoke all on function %s from public, anon, service_role', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
