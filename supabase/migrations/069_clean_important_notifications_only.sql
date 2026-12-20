-- Stop noisy automatic marketing push broadcasts (new product, price drop/offer,
-- new/approved banner) so customers only receive:
--   1) Important transactional notifications (orders, payments, delivery, refunds)
--   2) Intentional manual notifications sent by Admin or Shop (with a daily cap for shops)
begin;

-- 1) Disable automatic customer broadcast on product publish / discount / offer
create or replace function public.trg_notify_on_product_published_or_offer()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  return new;
end;
$$;

-- 2) Banner insert trigger: ONLY notify Admins when a shop submits a pending banner
--    (never auto-broadcast to all customers)
create or replace function public.trg_notify_on_banner_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shop_name text;
begin
  if new.shop_id is not null and coalesce(new.approval_status, 'approved') = 'pending' then
    select name into v_shop_name from public.shops where id = new.shop_id;
    perform public.notify_all_admins(
      'بنر متجر جديد بانتظار الموافقة',
      'أرسل متجر "' || coalesce(v_shop_name, 'متجر') || '" بنراً جديداً "' ||
      coalesce(nullif(trim(new.title), ''), 'بنر إعلاني') || '" للمراجعة والنشر.',
      jsonb_build_object(
        'event_type', 'banner_pending_review',
        'banner_id', new.id,
        'shop_id', new.shop_id,
        'route', '/admin/banners'
      )
    );
  end if;

  return new;
end;
$$;

-- 3) Banner approval change trigger: ONLY notify Admins on pending edit
--    and Shop owner on approve/reject (never auto-broadcast to all customers)
create or replace function public.trg_notify_on_banner_approval_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shop public.shops;
begin
  if old.approval_status is not distinct from new.approval_status then
    return new;
  end if;

  if new.shop_id is null then
    return new;
  end if;

  select * into v_shop from public.shops where id = new.shop_id;
  if v_shop.id is null then
    return new;
  end if;

  if new.approval_status = 'pending' then
    perform public.notify_all_admins(
      'تعديل بنر متجر بانتظار الموافقة',
      'قام متجر "' || coalesce(v_shop.name, 'متجر') || '" بتعديل بنر "' ||
      coalesce(nullif(trim(new.title), ''), 'بنر إعلاني') || '" ويرغب بنشره.',
      jsonb_build_object(
        'event_type', 'banner_pending_review',
        'banner_id', new.id,
        'shop_id', new.shop_id,
        'route', '/admin/banners'
      )
    );
  elsif new.approval_status = 'approved' then
    insert into public.notifications (
      title,
      body,
      audience,
      created_by,
      target_user_id,
      shop_id,
      sender_role,
      target_scope,
      metadata
    )
    values (
      'تمت الموافقة على بنر متجرك',
      'تمت الموافقة على نشر البنر "' ||
      coalesce(nullif(trim(new.title), ''), 'بنر المتجر') ||
      '" وأصبح ظاهراً للعملاء الآن.',
      'shop',
      auth.uid(),
      v_shop.owner_id,
      new.shop_id,
      'admin',
      'user',
      jsonb_build_object(
        'event_type', 'banner_approved',
        'banner_id', new.id,
        'shop_id', new.shop_id,
        'route', '/shop/banners'
      )
    );
  elsif new.approval_status = 'rejected' then
    insert into public.notifications (
      title,
      body,
      audience,
      created_by,
      target_user_id,
      shop_id,
      sender_role,
      target_scope,
      metadata
    )
    values (
      'لم تتم الموافقة على بنر متجرك',
      coalesce(
        nullif(trim(new.rejection_reason), ''),
        'يرجى تعديل تصميم أو محتوى البنر "' ||
        coalesce(nullif(trim(new.title), ''), 'بنر المتجر') ||
        '" وإعادة إرساله للمراجعة.'
      ),
      'shop',
      auth.uid(),
      v_shop.owner_id,
      new.shop_id,
      'admin',
      'user',
      jsonb_build_object(
        'event_type', 'banner_rejected',
        'banner_id', new.id,
        'shop_id', new.shop_id,
        'route', '/shop/banners'
      )
    );
  end if;

  return new;
end;
$$;

-- 4) Keep manual shop broadcasts working with a smart daily limit (max 2 per 24h)
create or replace function public.shop_send_notification(
  p_title text,
  p_body text,
  p_scope text default 'shop_customers'
)
returns public.notifications
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sid uuid;
  v_scope text;
  v_title text;
  v_body text;
  v_recent_count int;
  v_result public.notifications;
begin
  v_sid := public.require_approved_shop();

  v_title := trim(coalesce(p_title, ''));
  v_body := trim(coalesce(p_body, ''));
  if v_title = '' or v_body = '' then
    raise exception 'عنوان ومحتوى الإشعار مطلوبان';
  end if;

  if char_length(v_title) > 120 then
    raise exception 'عنوان الإشعار طويل جداً (الحد الأقصى 120 حرفاً)';
  end if;

  if char_length(v_body) > 500 then
    raise exception 'محتوى الإشعار طويل جداً (الحد الأقصى 500 حرف)';
  end if;

  v_scope := lower(trim(coalesce(p_scope, 'shop_customers')));
  if v_scope not in ('shop_customers', 'all_customers') then
    raise exception 'نطاق الإرسال غير مسموح';
  end if;

  select count(*)
    into v_recent_count
    from public.notifications n
   where n.shop_id = v_sid
     and n.sender_role = 'shop'
     and n.target_scope in ('shop_customers', 'all_customers')
     and n.created_at > now() - interval '24 hours';

  if v_recent_count >= 2 then
    raise exception 'بلغت الحد الأقصى للإشعارات اليومية (إشعارين كل 24 ساعة) للحفاظ على راحة العملاء';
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
    v_title,
    v_body,
    'customer',
    auth.uid(),
    v_sid,
    'shop',
    v_scope,
    jsonb_build_object(
      'event_type', 'shop_manual_broadcast',
      'shop_id', v_sid,
      'route', '/customer/shops/' || v_sid::text
    )
  )
  returning * into v_result;

  return v_result;
end;
$$;

grant execute on function public.shop_send_notification(text, text, text) to authenticated;

notify pgrst, 'reload schema';
commit;
