-- ============================================================================
-- Migration 065: Require Admin Approval for Auto-Offer Shop Banners
-- ============================================================================
-- 1) Updates sync_shop_offer_banner(p_shop_id) so auto-generated offer
--    banners start as approval_status = 'pending' and is_active = false until
--    an Admin approves and publishes them.
-- 2) Resets any existing unreviewed auto-offer banners (reviewed_by is null)
--    to approval_status = 'pending' and is_active = false so they must go
--    through Admin review.
-- ============================================================================

begin;

create or replace function public.sync_shop_offer_banner(p_shop_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shop public.shops;
  v_active_count integer := 0;
  v_max_discount integer := 0;
  v_offer_image text;
  v_banner_image text;
  v_title text;
  v_subtitle text;
begin
  if p_shop_id is null then
    return;
  end if;

  select * into v_shop
  from public.shops
  where id = p_shop_id;

  if v_shop.id is null then
    return;
  end if;

  if v_shop.status is distinct from 'approved' then
    update public.banners
    set is_active = false, updated_at = now()
    where shop_id = p_shop_id and is_auto_offer = true;
    return;
  end if;

  select
    count(*)::integer,
    coalesce(max(p.discount_percent), 0)::integer
  into v_active_count, v_max_discount
  from (
    select id, discount_percent
    from public.products
    where shop_id = p_shop_id
      and status = 'published'
      and discount_percent > 0
      and (offer_starts_at is null or offer_starts_at <= now())
      and (offer_ends_at is null or offer_ends_at > now())
    order by discount_percent desc
    limit 500
  ) p;

  if v_active_count > 0 then
    select pi.file_path into v_offer_image
    from public.products p
    join public.product_images pi on pi.product_id = p.id
    where p.shop_id = p_shop_id
      and p.status = 'published'
      and p.discount_percent > 0
      and (p.offer_starts_at is null or p.offer_starts_at <= now())
      and (p.offer_ends_at is null or p.offer_ends_at > now())
    order by p.discount_percent desc, pi.sort_order asc
    limit 1;

    v_banner_image := coalesce(
      nullif(trim(coalesce(v_shop.cover_path, '')), ''),
      nullif(trim(coalesce(v_offer_image, '')), ''),
      nullif(trim(coalesce(v_shop.logo_path, '')), '')
    );

    v_title := 'عروض ' || v_shop.name || ' — خصم حتى ' || v_max_discount || '%';
    if v_active_count = 1 then
      v_subtitle := 'عروض مميزة لفترة محدودة في ' || v_shop.name || ' — تصفح المحل الآن';
    else
      v_subtitle := v_active_count || '+ منتجات عليها عروض حالياً — تصفح المحل الآن';
    end if;

    insert into public.banners (
      shop_id,
      is_auto_offer,
      title,
      subtitle,
      image_path,
      cta_label,
      is_active,
      approval_status,
      rejection_reason,
      reviewed_at,
      reviewed_by,
      sort_order
    )
    values (
      p_shop_id,
      true,
      v_title,
      v_subtitle,
      v_banner_image,
      'تصفح المحل',
      false,
      'pending',
      null,
      null,
      null,
      0
    )
    on conflict (shop_id) where (is_auto_offer = true and shop_id is not null)
    do update set
      title = excluded.title,
      subtitle = excluded.subtitle,
      image_path = coalesce(nullif(trim(coalesce(public.banners.image_path, '')), ''), excluded.image_path),
      cta_label = coalesce(nullif(trim(coalesce(public.banners.cta_label, '')), ''), 'تصفح المحل'),
      approval_status = case
        when public.banners.approval_status = 'approved'
          and public.banners.reviewed_by is not null
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then 'approved'
        when public.banners.approval_status = 'rejected'
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then 'rejected'
        else 'pending'
      end,
      is_active = case
        when public.banners.approval_status = 'approved'
          and public.banners.reviewed_by is not null
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then public.banners.is_active
        else false
      end,
      rejection_reason = case
        when public.banners.approval_status = 'approved'
          and public.banners.reviewed_by is not null
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then public.banners.rejection_reason
        when public.banners.approval_status = 'rejected'
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then public.banners.rejection_reason
        else null
      end,
      reviewed_at = case
        when public.banners.approval_status in ('approved', 'rejected')
          and public.banners.reviewed_by is not null
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then public.banners.reviewed_at
        else null
      end,
      reviewed_by = case
        when public.banners.approval_status in ('approved', 'rejected')
          and public.banners.reviewed_by is not null
          and public.banners.title is not distinct from excluded.title
          and public.banners.subtitle is not distinct from excluded.subtitle
        then public.banners.reviewed_by
        else null
      end,
      updated_at = now();
  else
    update public.banners
    set is_active = false, updated_at = now()
    where shop_id = p_shop_id
      and is_auto_offer = true
      and is_active = true;
  end if;
end;
$$;

-- Existing unreviewed auto-offer banners must also await Admin approval
update public.banners
set
  approval_status = 'pending',
  is_active = false,
  updated_at = now()
where is_auto_offer = true
  and shop_id is not null
  and reviewed_by is null
  and approval_status = 'approved';

notify pgrst, 'reload schema';
commit;
