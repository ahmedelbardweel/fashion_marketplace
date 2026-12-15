-- =============================================================================
-- Migration 060: Admin-Controlled Seasonal App Launcher Icons (Android & iOS)
-- =============================================================================
-- Run this whole file in Supabase SQL Editor. Safe to rerun (idempotent).
-- Allows admins to remotely switch the home-screen app icon across all users
-- (default, dark, ramadan, eid, black_friday, white_friday, winter, summer,
-- spring, new_year, back_to_school, vip_sale) immediately or on a schedule,
-- without shipping a new App Store / Play Store update.
-- =============================================================================
begin;

create table if not exists public.app_branding_config (
  id integer primary key default 1 check (id = 1),
  icon_key text not null default 'default',
  starts_at timestamptz,
  ends_at timestamptz,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);

insert into public.app_branding_config (id, icon_key)
values (1, 'default')
on conflict (id) do nothing;

alter table public.app_branding_config enable row level security;

drop policy if exists "app_branding_public_read" on public.app_branding_config;
create policy "app_branding_public_read"
  on public.app_branding_config
  for select
  to anon, authenticated
  using (true);

drop policy if exists "app_branding_admin_all" on public.app_branding_config;
create policy "app_branding_admin_all"
  on public.app_branding_config
  for all
  to authenticated
  using (public.current_user_role() = 'admin')
  with check (public.current_user_role() = 'admin');

create or replace function public.get_active_app_icon()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  cfg public.app_branding_config;
  effective text;
begin
  select * into cfg from public.app_branding_config where id = 1;
  if cfg.id is null then
    return jsonb_build_object(
      'icon_key', 'default',
      'effective_icon_key', 'default',
      'starts_at', null,
      'ends_at', null,
      'updated_at', now()
    );
  end if;

  effective := cfg.icon_key;
  if cfg.starts_at is not null and now() < cfg.starts_at then
    effective := 'default';
  end if;
  if cfg.ends_at is not null and now() > cfg.ends_at then
    effective := 'default';
  end if;

  return jsonb_build_object(
    'icon_key', cfg.icon_key,
    'effective_icon_key', effective,
    'starts_at', cfg.starts_at,
    'ends_at', cfg.ends_at,
    'updated_at', cfg.updated_at
  );
end;
$$;

revoke all on function public.get_active_app_icon() from public;
grant execute on function public.get_active_app_icon() to anon, authenticated;

create or replace function public.admin_set_app_icon(
  p_icon_key text,
  p_starts_at timestamptz default null,
  p_ends_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cleaned text := lower(trim(coalesce(p_icon_key, '')));
  allowed text[] := array[
    'default',
    'dark',
    'ramadan',
    'eid',
    'black_friday',
    'white_friday',
    'winter',
    'summer',
    'spring',
    'new_year',
    'back_to_school',
    'vip_sale'
  ];
begin
  perform public.require_admin();

  if not (cleaned = any(allowed)) then
    raise exception 'أيقونة الموسم غير مدعومة: %', cleaned;
  end if;

  if p_starts_at is not null and p_ends_at is not null and p_ends_at <= p_starts_at then
    raise exception 'تاريخ انتهاء الموسم يجب أن يكون بعد تاريخ البداية';
  end if;

  insert into public.app_branding_config (id, icon_key, starts_at, ends_at, updated_at, updated_by)
  values (1, cleaned, p_starts_at, p_ends_at, now(), auth.uid())
  on conflict (id) do update set
    icon_key = excluded.icon_key,
    starts_at = excluded.starts_at,
    ends_at = excluded.ends_at,
    updated_at = now(),
    updated_by = auth.uid();

  return public.get_active_app_icon();
end;
$$;

revoke all on function public.admin_set_app_icon(text, timestamptz, timestamptz) from public;
grant execute on function public.admin_set_app_icon(text, timestamptz, timestamptz) to authenticated;

commit;
