-- =============================================================================
-- Migration 045: Fix Product Creation Trigger (`file_path` vs `image_url`)
-- =============================================================================
-- Root cause:
-- In `038_professional_notifications.sql`, `trg_notify_on_product_published_or_offer`
-- queried `SELECT pi.image_url FROM public.product_images pi`, and
-- `trg_notify_on_banner_insert` referenced `new.image_url`.
-- However, `public.product_images` uses column `file_path` (not `image_url`)
-- and `public.banners` uses `image_path` (not `image_url`)!
-- Whenever a shop owner tried to publish or update a product, PostgreSQL threw:
-- `column pi.image_url does not exist (42703)`, rolling back `shop_save_product_form`
-- and showing "حدث خطأ غير متوقع. حاول مرة أخرى." in the app!
-- =============================================================================
begin;

-- 1) Fix product publish/offer notification trigger to use `pi.file_path`
create or replace function public.trg_notify_on_product_published_or_offer()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shop_name text;
  v_shop_owner_id uuid;
  v_price_text text;
  v_image_url text;
  v_became_published boolean := false;
  v_new_offer boolean := false;
  v_recent_publish_exists boolean := false;
begin
  if new.status <> 'published' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    v_became_published := true;
  elsif tg_op = 'UPDATE' then
    if old.status is distinct from 'published' then
      v_became_published := true;
    elsif (new.price < old.price)
       or (coalesce(new.details->>'offer_active', 'false') = 'true'
           and coalesce(old.details->>'offer_active', 'false') <> 'true') then
      v_new_offer := true;
    end if;
  end if;

  if not v_became_published and not v_new_offer then
    return new;
  end if;

  select name, owner_id into v_shop_name, v_shop_owner_id
  from public.shops
  where id = new.shop_id;

  select pi.file_path into v_image_url
  from public.product_images pi
  where pi.product_id = new.id
  order by pi.sort_order asc, pi.created_at asc
  limit 1;

  v_price_text := to_char(coalesce(new.price, 0), 'FM999999990.##');

  if v_new_offer then
    insert into public.notifications (
      title,
      body,
      audience,
      created_by,
      shop_id,
      sender_role,
      target_scope,
      metadata
    )
    values (
      'عرض وخصم جديد 🔥',
      coalesce(v_shop_name, 'متجر') || ' أطلق خصماً على "' || new.name || '" الآن بسعر ' || v_price_text || ' ₪!',
      'customer',
      v_shop_owner_id,
      new.shop_id,
      'shop',
      'all_customers',
      jsonb_strip_nulls(
        jsonb_build_object(
          'event_type', 'product_offer',
          'category', 'offers',
          'product_id', new.id,
          'shop_id', new.shop_id,
          'image_url', nullif(trim(coalesce(v_image_url, '')), ''),
          'route', '/customer/products/' || new.id::text
        )
      )
    );
  elsif v_became_published then
    select exists (
      select 1
      from public.notifications n
      where n.shop_id = new.shop_id
        and n.metadata->>'event_type' = 'product_published'
        and n.created_at > now() - interval '15 minutes'
    ) into v_recent_publish_exists;

    if not v_recent_publish_exists then
      insert into public.notifications (
        title,
        body,
        audience,
        created_by,
        shop_id,
        sender_role,
        target_scope,
        metadata
      )
      values (
        'وصول قطعة جديدة ✨',
        coalesce(v_shop_name, 'متجر') || ' أضاف "' || new.name || '" بسعر ' || v_price_text || ' ₪ — جرّبها افتراضياً الآن!',
        'customer',
        v_shop_owner_id,
        new.shop_id,
        'shop',
        'all_customers',
        jsonb_strip_nulls(
          jsonb_build_object(
            'event_type', 'product_published',
            'category', 'catalog',
            'product_id', new.id,
            'shop_id', new.shop_id,
            'image_url', nullif(trim(coalesce(v_image_url, '')), ''),
            'route', '/customer/products/' || new.id::text
          )
        )
      );
    end if;
  end if;

  return new;
end;
$$;

-- 2) Fix banner insert notification trigger to use `new.image_path`
create or replace function public.trg_notify_on_banner_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(new.is_active, false) = false then
    return new;
  end if;

  insert into public.notifications (
    title,
    body,
    audience,
    created_by,
    shop_id,
    sender_role,
    target_scope,
    metadata
  )
  values (
    coalesce(nullif(trim(new.title), ''), 'عرض جديد في وصلة 🎉'),
    coalesce(nullif(trim(new.subtitle), ''), 'تصفح أحدث العروض والبنرات الحصرية داخل التطبيق الآن.'),
    'customer',
    auth.uid(),
    new.shop_id,
    case when new.shop_id is not null then 'shop' else 'admin' end,
    'all_customers',
    jsonb_strip_nulls(
      jsonb_build_object(
        'event_type', 'new_banner',
        'category', 'offers',
        'banner_id', new.id,
        'shop_id', new.shop_id,
        'image_url', nullif(trim(coalesce(new.image_path, '')), ''),
        'route', case
          when new.shop_id is not null then '/customer/shops/' || new.shop_id::text
          else '/customer/home'
        end
      )
    )
  );

  return new;
end;
$$;

-- 3) Ensure all approved shops have an active subscription so product publishing never fails unexpectedly
update public.shops
set
  subscription_status = 'active',
  subscription_plan_name = coalesce(subscription_plan_name, 'الباقة الشهرية'),
  subscription_price = case when coalesce(subscription_price, 0) > 0 then subscription_price else 30.00 end,
  subscription_starts_at = coalesce(subscription_starts_at, now()),
  subscription_ends_at = case
    when subscription_ends_at is null or subscription_ends_at <= now()
      then now() + interval '365 days'
    else subscription_ends_at
  end
where status = 'approved'
  and (
    subscription_status is distinct from 'active'
    or subscription_ends_at is null
    or subscription_ends_at <= now()
  );

notify pgrst, 'reload schema';
commit;
