-- ============================================================================
-- Migration 064: Admin Banner Approval Workflow
-- ============================================================================
-- 1) Adds approval_status ('pending' | 'approved' | 'rejected'), rejection_reason,
--    reviewed_at, and reviewed_by to public.banners.
-- 2) Enforces approval_status = 'approved' in public RLS and get_home_bootstrap
--    so customers ONLY ever see Admin-approved active banners.
-- 3) Updates shop_upsert_banner so every new or content-edited shop banner
--    enters 'pending' review (is_active = false) until Admin approves it.
--    Pausing/resuming an already-approved banner without content edits keeps
--    approval_status = 'approved'.
-- 4) Adds admin_review_banner(p_id, p_status, p_rejection_reason) RPC.
-- 5) Updates banner notification triggers so pending shop banners notify Admins
--    instead of Customers, and approvals/rejections notify the Shop owner.
-- ============================================================================

begin;

-- 1) Schema columns & index
alter table public.banners
  add column if not exists approval_status text not null default 'approved',
  add column if not exists rejection_reason text,
  add column if not exists reviewed_at timestamptz,
  add column if not exists reviewed_by uuid references auth.users(id) on delete set null;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'banners_approval_status_check'
      and conrelid = 'public.banners'::regclass
  ) then
    alter table public.banners
      add constraint banners_approval_status_check
      check (approval_status in ('pending', 'approved', 'rejected'));
  end if;
end;
$$;

create index if not exists idx_banners_approval_status
  on public.banners (approval_status, updated_at desc);

-- 2) Strict RLS: public/customers can only read active AND approved banners
drop policy if exists "banners_public_read" on public.banners;
create policy "banners_public_read"
  on public.banners for select
  using (
    (is_active = true and approval_status = 'approved')
    or public.current_user_role() = 'admin'
  );

-- 3) Enforce approval_status = 'approved' inside get_home_bootstrap
create or replace function public.get_home_bootstrap(
  p_products_limit int default 18
)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  select jsonb_build_object(
    'banners', coalesce((
      select jsonb_agg(to_jsonb(b) order by b.sort_order asc, b.updated_at desc)
      from public.banners b
      where b.is_active = true
        and b.approval_status = 'approved'
    ), '[]'::jsonb),
    'categories', coalesce((
      select jsonb_agg(to_jsonb(c) order by c.sort_order asc)
      from public.categories c
      where c.is_active = true
    ), '[]'::jsonb),
    'shops', coalesce((
      select jsonb_agg(
        to_jsonb(s) || jsonb_build_object(
          'products_count', coalesce(sc.cnt, 0)
        )
        order by s.name asc
      )
      from public.shops s
      left join lateral (
        select count(*)::int as cnt
        from (
          select 1
          from public.products p
          where p.shop_id = s.id
            and p.status = 'published'
          limit 1000
        ) bounded_shop_products
      ) sc on true
      where s.status = 'approved'
    ), '[]'::jsonb),
    'products', public.get_products_feed_lite(
      p_limit => greatest(1, least(coalesce(p_products_limit, 18), 50)),
      p_offset => 0
    ),
    'favorite_ids', coalesce((
      select jsonb_agg(f.product_id)
      from public.favorites f
      where auth.uid() is not null and f.customer_id = auth.uid()
    ), '[]'::jsonb)
  );
$$;

grant execute on function public.get_home_bootstrap(int) to anon, authenticated;

-- 4) Shop Banner Upsert RPC: new & content-edited banners require Admin approval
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
  v_existing public.banners;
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
  v_title text;
  v_subtitle text := nullif(btrim(coalesce(p_subtitle, '')), '');
  v_image text := nullif(btrim(coalesce(p_image_path, '')), '');
  v_content_changed boolean := true;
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
    v_title := coalesce(nullif(btrim(p_title), ''), v_shop.name);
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
      v_title,
      v_subtitle,
      v_image,
      v_cta,
      false,
      'pending',
      null,
      null,
      null,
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
    select * into v_existing
    from public.banners
    where id = p_id
      and shop_id = sid;

    if v_existing.id is null then
      raise exception 'Banner not found or access denied';
    end if;

    v_title := coalesce(nullif(btrim(p_title), ''), v_existing.title);
    v_content_changed :=
      v_title is distinct from v_existing.title
      or v_subtitle is distinct from v_existing.subtitle
      or v_image is distinct from v_existing.image_path
      or v_cta is distinct from coalesce(v_existing.cta_label, 'تصفح المحل')
      or v_style is distinct from coalesce(v_existing.style_config, '{}'::jsonb)
      or v_target_type is distinct from coalesce(v_existing.target_type, 'default')
      or v_target_id is distinct from v_existing.target_id
      or v_audience is distinct from coalesce(v_existing.audience_style, 'all')
      or p_starts_at is distinct from v_existing.starts_at
      or p_ends_at is distinct from v_existing.ends_at;

    if v_existing.approval_status = 'approved' and not v_content_changed then
      -- Shop is only pausing or resuming an already-approved banner
      update public.banners
      set
        is_active = coalesce(p_is_active, v_existing.is_active),
        updated_at = now()
      where id = p_id
        and shop_id = sid
      returning * into v_result;
    else
      -- Any content/design edit or resubmission requires fresh Admin approval
      update public.banners
      set
        title = v_title,
        subtitle = v_subtitle,
        image_path = v_image,
        cta_label = v_cta,
        is_active = false,
        approval_status = 'pending',
        rejection_reason = null,
        reviewed_at = null,
        reviewed_by = null,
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
    end if;
  end if;

  return v_result;
end;
$$;

revoke all on function public.shop_upsert_banner(text, text, text, boolean, text, uuid, jsonb, text, text, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.shop_upsert_banner(text, text, text, boolean, text, uuid, jsonb, text, text, text, timestamptz, timestamptz) to authenticated;

-- 5) Admin Banner Upsert RPC: Admin creations are approved immediately; activating approves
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
      approval_status,
      rejection_reason,
      reviewed_at,
      reviewed_by,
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
      'approved',
      null,
      now(),
      auth.uid(),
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
      approval_status = case
        when coalesce(p_is_active, true) then 'approved'
        else approval_status
      end,
      rejection_reason = case
        when coalesce(p_is_active, true) then null
        else rejection_reason
      end,
      reviewed_at = case
        when coalesce(p_is_active, true) then now()
        else reviewed_at
      end,
      reviewed_by = case
        when coalesce(p_is_active, true) then auth.uid()
        else reviewed_by
      end,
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

-- 6) Admin Banner Review RPC (Approve & Publish / Reject with optional reason)
create or replace function public.admin_review_banner(
  p_id uuid,
  p_status text,
  p_rejection_reason text default null
)
returns public.banners
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_clean_status text := lower(btrim(coalesce(p_status, '')));
  v_reason text := nullif(btrim(coalesce(p_rejection_reason, '')), '');
  v_result public.banners;
begin
  perform public.require_admin();

  if p_id is null then
    raise exception 'معرّف البنر مطلوب';
  end if;

  if v_clean_status not in ('approved', 'rejected', 'pending') then
    raise exception 'حالة المراجعة غير صالحة';
  end if;

  update public.banners
  set
    approval_status = v_clean_status,
    is_active = case
      when v_clean_status = 'approved' then true
      else false
    end,
    rejection_reason = case
      when v_clean_status = 'rejected' then v_reason
      else null
    end,
    reviewed_at = case
      when v_clean_status = 'pending' then null
      else now()
    end,
    reviewed_by = case
      when v_clean_status = 'pending' then null
      else auth.uid()
    end,
    updated_at = now()
  where id = p_id
  returning * into v_result;

  if v_result.id is null then
    raise exception 'البنر غير موجود';
  end if;

  return v_result;
end;
$$;

revoke all on function public.admin_review_banner(uuid, text, text) from public, anon;
grant execute on function public.admin_review_banner(uuid, text, text) to authenticated;

-- 7) Notification Triggers: route pending shop banners to Admin, never Customers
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
      'أرسل متجر "' || coalesce(v_shop_name, 'متجر') || '" بنراً جديداً "' || coalesce(nullif(trim(new.title), ''), 'بنر إعلاني') || '" للمراجعة والنشر.',
      jsonb_build_object(
        'event_type', 'banner_pending_review',
        'banner_id', new.id,
        'shop_id', new.shop_id,
        'route', '/admin/banners'
      )
    );
    return new;
  end if;

  if coalesce(new.is_active, false) = false
     or coalesce(new.approval_status, 'approved') <> 'approved' then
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
    coalesce(nullif(trim(new.title), ''), 'عرض جديد في INSHOW'),
    coalesce(nullif(trim(new.subtitle), ''), 'تصفح أحدث العروض والبنرات الحصرية داخل التطبيق الآن.'),
    'customer',
    auth.uid(),
    new.shop_id,
    case when new.shop_id is not null then 'shop' else 'admin' end,
    'all_customers',
    jsonb_build_object(
      'event_type', 'new_banner',
      'banner_id', new.id,
      'shop_id', new.shop_id,
      'route', case
        when new.shop_id is not null then '/customer/shops/' || new.shop_id::text
        else '/customer/home'
      end
    )
  );

  return new;
end;
$$;

drop trigger if exists trg_banners_notify_insert on public.banners;
create trigger trg_banners_notify_insert
  after insert on public.banners
  for each row
  execute function public.trg_notify_on_banner_insert();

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
      'قام متجر "' || coalesce(v_shop.name, 'متجر') || '" بتعديل بنر "' || coalesce(nullif(trim(new.title), ''), 'بنر إعلاني') || '" ويرغب بنشره.',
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
      'تمت الموافقة على نشر البنر "' || coalesce(nullif(trim(new.title), ''), 'بنر المتجر') || '" وأصبح ظاهراً للعملاء الآن.',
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

    if coalesce(new.is_active, false) = true then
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
        coalesce(nullif(trim(new.title), ''), 'عرض جديد في INSHOW'),
        coalesce(nullif(trim(new.subtitle), ''), 'تصفح أحدث العروض والبنرات الحصرية داخل التطبيق الآن.'),
        'customer',
        auth.uid(),
        new.shop_id,
        'shop',
        'all_customers',
        jsonb_build_object(
          'event_type', 'new_banner',
          'banner_id', new.id,
          'shop_id', new.shop_id,
          'route', '/customer/shops/' || new.shop_id::text
        )
      );
    end if;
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
        'يرجى تعديل تصميم أو محتوى البنر "' || coalesce(nullif(trim(new.title), ''), 'بنر المتجر') || '" وإعادة إرساله للمراجعة.'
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

drop trigger if exists trg_banners_notify_approval on public.banners;
create trigger trg_banners_notify_approval
  after update of approval_status on public.banners
  for each row
  execute function public.trg_notify_on_banner_approval_change();

notify pgrst, 'reload schema';
commit;
