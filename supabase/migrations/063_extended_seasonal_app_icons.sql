-- =============================================================================
-- Migration 063: Allow All 21 Studio Seasonal App Icons (Android & iOS)
-- =============================================================================
-- Safe & idempotent. Extends `admin_set_app_icon` to support all custom studio
-- variants (Noir editions, Ramadan editions, Eid editions, Sale editions, etc.)
-- =============================================================================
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
    'dark_satin',
    'dark_brushed',
    'ramadan',
    'ramadan_mosque',
    'ramadan_royal',
    'eid',
    'eid_crescent',
    'eid_gifts',
    'black_friday',
    'white_friday',
    'vip_sale',
    'flash_sale',
    'white_sale',
    'white_sale_ribbon',
    'winter',
    'summer',
    'spring',
    'new_year',
    'back_to_school'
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
  on conflict (id) do update
  set icon_key = excluded.icon_key,
      starts_at = excluded.starts_at,
      ends_at = excluded.ends_at,
      updated_at = now(),
      updated_by = auth.uid();

  return public.get_active_app_icon();
end;
$$;

revoke all on function public.admin_set_app_icon(text, timestamptz, timestamptz) from public;
grant execute on function public.admin_set_app_icon(text, timestamptz, timestamptz) to authenticated;
