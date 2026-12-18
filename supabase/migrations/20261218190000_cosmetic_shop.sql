create table app.cosmetic_catalog (
  code text primary key,
  name_fr text not null,
  name_en text not null,
  unlock_xp int not null check (unlock_xp >= 0),
  color text not null check (color ~ '^#[0-9A-Fa-f]{6}$')
);

insert into app.cosmetic_catalog (code, name_fr, name_en, unlock_xp, color) values
  ('classic', 'Classique', 'Classic', 0, '#667085'),
  ('violet', 'Violet', 'Violet', 250, '#8B5CF6'),
  ('emerald', 'Émeraude', 'Emerald', 1000, '#10B981'),
  ('gold', 'Or', 'Gold', 2500, '#F5B942'),
  ('diamond', 'Diamant', 'Diamond', 5000, '#38BDF8');

alter table app.profiles
  add column equipped_cosmetic text not null default 'classic'
  references app.cosmetic_catalog(code);

alter table app.cosmetic_catalog enable row level security;
revoke all on app.cosmetic_catalog from public, anon, authenticated, service_role;

create or replace function app.user_json(p_me uuid, p_other uuid) returns jsonb
language sql stable set search_path = app, pg_temp as $$
  select jsonb_build_object(
    'id', id,
    'pseudo', app.label(p_me, id),
    'level', 1 + xp / 250,
    'grade', app.grade(xp),
    'cosmetic', equipped_cosmetic
  )
  from app.profiles where id = p_other
$$;
revoke all on function app.user_json(uuid, uuid) from public, anon, authenticated, service_role;

create function predvibe_rpc.cosmetic_shop() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_xp int;
  v_equipped text;
  v_items jsonb;
begin
  select xp, equipped_cosmetic into v_xp, v_equipped from profiles where id = v;
  select coalesce(jsonb_agg(jsonb_build_object(
    'code', code,
    'name_fr', name_fr,
    'name_en', name_en,
    'unlock_xp', unlock_xp,
    'color', color,
    'unlocked', v_xp >= unlock_xp
  ) order by unlock_xp, code), '[]'::jsonb)
    into v_items from cosmetic_catalog;
  return jsonb_build_object('xp', v_xp, 'equipped', v_equipped, 'items', v_items);
end $$;

create function predvibe_rpc.equip_cosmetic(p_code text) returns jsonb
language plpgsql volatile security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.actor();
  v_xp int;
  v_unlock int;
begin
  if p_code is null or length(p_code) > 24 then perform app.fail('INVALID_INPUT'); end if;
  select unlock_xp into v_unlock from cosmetic_catalog where code = p_code;
  if not found then perform app.fail('NOT_FOUND', 404); end if;
  select xp into v_xp from profiles where id = v for update;
  if v_xp < v_unlock then perform app.fail('COSMETIC_LOCKED', 403); end if;
  update profiles set equipped_cosmetic = p_code where id = v;
  return predvibe_rpc.cosmetic_shop();
end $$;

create function predvibe_rpc.me_with_cosmetic() returns jsonb
language plpgsql stable security definer set search_path = app, pg_temp as $$
declare
  v uuid := app.uid();
  v_profile jsonb := predvibe_rpc.me();
begin
  if v_profile is null then return null; end if;
  return v_profile || jsonb_build_object(
    'cosmetic', (select equipped_cosmetic from profiles where id = v)
  );
end $$;

revoke all on function predvibe_rpc.cosmetic_shop(), predvibe_rpc.equip_cosmetic(text),
  predvibe_rpc.me_with_cosmetic() from public, anon, authenticated, service_role;
grant execute on function predvibe_rpc.cosmetic_shop(), predvibe_rpc.equip_cosmetic(text),
  predvibe_rpc.me_with_cosmetic() to authenticated;

create or replace function public.me() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.me_with_cosmetic();
end;

create function public.cosmetic_shop() returns jsonb
language sql stable security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.require_session();
  select predvibe_rpc.cosmetic_shop();
end;

create function public.equip_cosmetic(p_code text) returns jsonb
language sql volatile security invoker set search_path = pg_catalog, pg_temp
begin atomic
  select predvibe_rpc.budget('profil');
  select predvibe_rpc.equip_cosmetic(p_code);
end;

revoke all on function public.cosmetic_shop(), public.equip_cosmetic(text) from public, anon, service_role;
grant execute on function public.cosmetic_shop(), public.equip_cosmetic(text) to authenticated;
