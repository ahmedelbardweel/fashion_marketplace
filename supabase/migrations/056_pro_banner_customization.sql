-- ============================================================================
-- Migration 056: Professional Banner Customization (Layouts, Themes, Linking,
-- Scheduling, and Men/Women Audience Targeting)
-- ============================================================================

-- 1) Add lightweight customization, deep-link, audience & schedule columns
alter table public.banners
  add column if not exists style_config jsonb not null default '{}'::jsonb,
  add column if not exists target_type text not null default 'default',
  add column if not exists target_id text,
  add column if not exists audience_style text not null default 'all',
  add column if not exists starts_at timestamptz,
  add column if not exists ends_at timestamptz;

-- 2) Upgrade Shop Banner Upsert RPC (backwards-compatible defaults)
drop function if exists public.shop_upsert_banner(text, text, text, boolean, text, uuid);

create or replace function public.shop_upsert_banner(
  p_title text,
  p_subtitle text default null,
  p_image_path text default null,
  p_is_active boolean default true,
  p_cta_label text default 'تصفح المحل',
  p_id uuid default null,
  p_style_config jsonb default '{}'::jsonb,
  p_target_type text default 'default',
  p_target_id text default null,
  p_audience_style text default 'all',
  p_starts_at timestamptz default null,
  p_ends_at timestamptz default null
)
returns public.banners
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  sid uuid := public.current_shop_id();
  v_shop public.shops;
  v_result public.banners;
  v_cta text := coalesce(nullif(btrim(coalesce(p_cta_label, '')), ''), 'تصفح المحل');
  v_target_type text := case
    when p_target_type in ('default', 'shop', 'product', 'category', 'offers', 'catalog') then p_target_type
    else 'default'
  end;
  v_audience text := case
    when p_audience_style in ('all', 'men', 'women') then p_audience_style
    else 'all'
  end;
  v_style jsonb := coalesce(p_style_config, '{}'::jsonb);
  v_target_id text := nullif(btrim(coalesce(p_target_id, '')), '');
begin
  if sid is null then
    raise exception 'Shop account required';
  end if;

  select * into v_shop from public.shops where id = sid;
  if v_shop.id is null or v_shop.status is distinct from 'approved' then
    raise exception 'Approved shop required to manage banners';
  end if;

  if coalesce(btrim(p_title), '') = '' and coalesce(v_style->>'layout', 'classic') <> 'image_only' then
    raise exception 'عنوان البنر مطلوب';
  end if;

  if p_starts_at is not null and p_ends_at is not null and p_ends_at <= p_starts_at then
    raise exception 'تاريخ الانتهاء يجب أن يكون بعد تاريخ البداية';
  end if;

  if p_id is null then
    insert into public.banners (
      shop_id,
      is_auto_offer,
      title,
      subtitle,
      image_path,
      cta_label,
      is_active,
      sort_order,
      style_config,
      target_type,
      target_id,
      audience_style,
      starts_at,
      ends_at
    )
    values (
      sid,
      false,
      coalesce(nullif(btrim(p_title), ''), v_shop.name),
      nullif(btrim(coalesce(p_subtitle, '')), ''),
      nullif(btrim(coalesce(p_image_path, '')), ''),
      v_cta,
      coalesce(p_is_active, true),
      1,
      v_style,
      v_target_type,
      v_target_id,
      v_audience,
      p_starts_at,
      p_ends_at
    )
    returning * into v_result;
  else
    update public.banners
    set
      title = coalesce(nullif(btrim(p_title), ''), title),
      subtitle = nullif(btrim(coalesce(p_subtitle, '')), ''),
      image_path = nullif(btrim(coalesce(p_image_path, '')), ''),
      cta_label = v_cta,
      is_active = coalesce(p_is_active, true),
      style_config = v_style,
      target_type = v_target_type,
      target_id = v_target_id,
      audience_style = v_audience,
      starts_at = p_starts_at,
      ends_at = p_ends_at,
      updated_at = now()
    where id = p_id
      and shop_id = sid
    returning * into v_result;

    if v_result.id is null then
      raise exception 'Banner not found or access denied';
    end if;
  end if;

  return v_result;
end;
$$;

revoke all on function public.shop_upsert_banner(text, text, text, boolean, text, uuid, jsonb, text, text, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.shop_upsert_banner(text, text, text, boolean, text, uuid, jsonb, text, text, text, timestamptz, timestamptz) to authenticated;

-- 3) Upgrade Admin Banner Upsert RPC (backwards-compatible defaults)
drop function if exists public.admin_upsert_banner(text, text, boolean, uuid, text, text, int);

create or replace function public.admin_upsert_banner(
  p_title text,
  p_subtitle text default null,
  p_is_active boolean default true,
  p_id uuid default null,
  p_image_path text default null,
  p_cta_label text default null,
  p_sort_order int default 0,
  p_style_config jsonb default '{}'::jsonb,
  p_target_type text default 'default',
  p_target_id text default null,
  p_audience_style text default 'all',
  p_starts_at timestamptz default null,
  p_ends_at timestamptz default null
)
returns public.banners
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  result public.banners;
  clean_cta text := nullif(btrim(coalesce(p_cta_label, '')), '');
  clean_img text := nullif(btrim(coalesce(p_image_path, '')), '');
  v_target_type text := case
    when p_target_type in ('default', 'shop', 'product', 'category', 'offers', 'catalog') then p_target_type
    else 'default'
  end;
  v_audience text := case
    when p_audience_style in ('all', 'men', 'women') then p_audience_style
    else 'all'
  end;
  v_style jsonb := coalesce(p_style_config, '{}'::jsonb);
  v_target_id text := nullif(btrim(coalesce(p_target_id, '')), '');
begin
  perform public.require_admin();

  if coalesce(btrim(p_title), '') = '' and coalesce(v_style->>'layout', 'classic') <> 'image_only' then
    raise exception 'عنوان البنر مطلوب';
  end if;

  if p_starts_at is not null and p_ends_at is not null and p_ends_at <= p_starts_at then
    raise exception 'تاريخ الانتهاء يجب أن يكون بعد تاريخ البداية';
  end if;

  if p_id is null then
    insert into public.banners (
      title,
      subtitle,
      image_path,
      cta_label,
      is_active,
      sort_order,
      style_config,
      target_type,
      target_id,
      audience_style,
      starts_at,
      ends_at
    )
    values (
      coalesce(nullif(btrim(p_title), ''), 'بنر إعلاني'),
      nullif(btrim(coalesce(p_subtitle, '')), ''),
      clean_img,
      clean_cta,
      coalesce(p_is_active, true),
      coalesce(p_sort_order, 0),
      v_style,
      v_target_type,
      v_target_id,
      v_audience,
      p_starts_at,
      p_ends_at
    )
    returning * into result;
  else
    update public.banners
    set
      title = coalesce(nullif(btrim(p_title), ''), title),
      subtitle = nullif(btrim(coalesce(p_subtitle, '')), ''),
      image_path = clean_img,
      cta_label = coalesce(clean_cta, cta_label),
      is_active = coalesce(p_is_active, true),
      sort_order = coalesce(p_sort_order, sort_order),
      style_config = v_style,
      target_type = v_target_type,
      target_id = v_target_id,
      audience_style = v_audience,
      starts_at = p_starts_at,
      ends_at = p_ends_at,
      updated_at = now()
    where id = p_id
    returning * into result;
  end if;

  return result;
end;
$$;

revoke all on function public.admin_upsert_banner(text, text, boolean, uuid, text, text, int, jsonb, text, text, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.admin_upsert_banner(text, text, boolean, uuid, text, text, int, jsonb, text, text, text, timestamptz, timestamptz) to authenticated;
