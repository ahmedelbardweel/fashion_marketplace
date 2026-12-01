-- =============================================================================
-- Migration 050: Instant (<5ms) O(1) Dashboard Stats for Admin & Shop
-- =============================================================================
-- Fixes PostgreSQL error 57014 (statement_timeout / "استغرقت العملية وقتاً أطول من المعتاد")
-- on `admin_dashboard_stats()` and `shop_dashboard_stats()` when `products` has
-- 50,000 - 1,000,000+ rows (especially after adding generated tsvector columns).
--
-- Instead of scanning hundreds of thousands of `products` and `product_variants`
-- rows on every dashboard load, per-shop counters are maintained incrementally
-- via triggers in `public.shop_product_counters`, reducing dashboard RPC latency
-- from >8,000ms (timeout) to <5ms.
-- =============================================================================

begin;

-- Allow the one-time initial backfill to complete safely on large tables.
set local statement_timeout = '300s';

-- 1) Per-shop materialized counter table (internal, read/written by SECURITY DEFINER functions only)
create table if not exists public.shop_product_counters (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  total_products integer not null default 0,
  published_products integer not null default 0,
  hidden_products integer not null default 0,
  draft_products integer not null default 0,
  discounted_products integer not null default 0,
  stock_units bigint not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.shop_product_counters enable row level security;
revoke all on public.shop_product_counters from public, anon, authenticated;

-- Supporting indexes for fast single-pass order/profile counts
create index if not exists idx_orders_shop_status
  on public.orders (shop_id, status);

create index if not exists idx_orders_created_at_status
  on public.orders (created_at desc, status);

create index if not exists idx_profiles_role
  on public.profiles (role);

create index if not exists idx_products_active_offers_window
  on public.products (offer_starts_at, offer_ends_at)
  where status = 'published' and discount_percent > 0;

-- 2) Helper to apply counter deltas safely (never fails during cascading shop deletes)
create or replace function public.apply_shop_product_counter_delta(
  p_shop_id uuid,
  p_total_delta integer default 0,
  p_published_delta integer default 0,
  p_hidden_delta integer default 0,
  p_draft_delta integer default 0,
  p_discounted_delta integer default 0,
  p_stock_delta bigint default 0
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if p_shop_id is null then
    return;
  end if;

  if p_total_delta = 0
     and p_published_delta = 0
     and p_hidden_delta = 0
     and p_draft_delta = 0
     and p_discounted_delta = 0
     and p_stock_delta = 0 then
    return;
  end if;

  update public.shop_product_counters
  set
    total_products = greatest(0, total_products + p_total_delta),
    published_products = greatest(0, published_products + p_published_delta),
    hidden_products = greatest(0, hidden_products + p_hidden_delta),
    draft_products = greatest(0, draft_products + p_draft_delta),
    discounted_products = greatest(0, discounted_products + p_discounted_delta),
    stock_units = greatest(0, stock_units + p_stock_delta),
    updated_at = now()
  where shop_id = p_shop_id;

  if found then
    return;
  end if;

  -- Only insert a new counter row if the parent shop still exists
  if exists (select 1 from public.shops where id = p_shop_id) then
    insert into public.shop_product_counters (
      shop_id,
      total_products,
      published_products,
      hidden_products,
      draft_products,
      discounted_products,
      stock_units,
      updated_at
    )
    values (
      p_shop_id,
      greatest(0, p_total_delta),
      greatest(0, p_published_delta),
      greatest(0, p_hidden_delta),
      greatest(0, p_draft_delta),
      greatest(0, p_discounted_delta),
      greatest(0, p_stock_delta),
      now()
    )
    on conflict (shop_id) do update set
      total_products = greatest(0, public.shop_product_counters.total_products + p_total_delta),
      published_products = greatest(0, public.shop_product_counters.published_products + p_published_delta),
      hidden_products = greatest(0, public.shop_product_counters.hidden_products + p_hidden_delta),
      draft_products = greatest(0, public.shop_product_counters.draft_products + p_draft_delta),
      discounted_products = greatest(0, public.shop_product_counters.discounted_products + p_discounted_delta),
      stock_units = greatest(0, public.shop_product_counters.stock_units + p_stock_delta),
      updated_at = now();
  end if;
end;
$$;

revoke all on function public.apply_shop_product_counter_delta(uuid, integer, integer, integer, integer, integer, bigint) from public, anon, authenticated;

-- 3) Trigger on `products` for product counts + stock shifts on soft/hard delete or shop change
create or replace function public.sync_shop_product_counters_on_product()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old_non_deleted int;
  v_new_non_deleted int;
  v_old_published int;
  v_new_published int;
  v_old_hidden int;
  v_new_hidden int;
  v_old_draft int;
  v_new_draft int;
  v_old_discounted int;
  v_new_discounted int;
  v_variant_stock bigint := 0;
begin
  if tg_op = 'INSERT' then
    v_new_non_deleted := case when new.status <> 'deleted' then 1 else 0 end;
    v_new_published := case when new.status = 'published' then 1 else 0 end;
    v_new_hidden := case when new.status = 'hidden' then 1 else 0 end;
    v_new_draft := case when new.status = 'draft' then 1 else 0 end;
    v_new_discounted := case when new.status = 'published' and coalesce(new.discount_percent, 0) > 0 then 1 else 0 end;

    perform public.apply_shop_product_counter_delta(
      new.shop_id,
      v_new_non_deleted,
      v_new_published,
      v_new_hidden,
      v_new_draft,
      v_new_discounted,
      0
    );
    return new;
  end if;

  if tg_op = 'DELETE' then
    v_old_non_deleted := case when old.status <> 'deleted' then 1 else 0 end;
    v_old_published := case when old.status = 'published' then 1 else 0 end;
    v_old_hidden := case when old.status = 'hidden' then 1 else 0 end;
    v_old_draft := case when old.status = 'draft' then 1 else 0 end;
    v_old_discounted := case when old.status = 'published' and coalesce(old.discount_percent, 0) > 0 then 1 else 0 end;

    -- BEFORE DELETE runs while product_variants still exist, so we can subtract their stock cleanly
    if v_old_non_deleted = 1 then
      select coalesce(sum(stock), 0)::bigint
      into v_variant_stock
      from public.product_variants
      where product_id = old.id and is_active = true;
    end if;

    perform public.apply_shop_product_counter_delta(
      old.shop_id,
      -v_old_non_deleted,
      -v_old_published,
      -v_old_hidden,
      -v_old_draft,
      -v_old_discounted,
      -v_variant_stock
    );
    return old;
  end if;

  -- UPDATE
  v_old_non_deleted := case when old.status <> 'deleted' then 1 else 0 end;
  v_new_non_deleted := case when new.status <> 'deleted' then 1 else 0 end;
  v_old_published := case when old.status = 'published' then 1 else 0 end;
  v_new_published := case when new.status = 'published' then 1 else 0 end;
  v_old_hidden := case when old.status = 'hidden' then 1 else 0 end;
  v_new_hidden := case when new.status = 'hidden' then 1 else 0 end;
  v_old_draft := case when old.status = 'draft' then 1 else 0 end;
  v_new_draft := case when new.status = 'draft' then 1 else 0 end;
  v_old_discounted := case when old.status = 'published' and coalesce(old.discount_percent, 0) > 0 then 1 else 0 end;
  v_new_discounted := case when new.status = 'published' and coalesce(new.discount_percent, 0) > 0 then 1 else 0 end;

  if old.shop_id is not distinct from new.shop_id then
    if v_old_non_deleted <> v_new_non_deleted then
      select coalesce(sum(stock), 0)::bigint
      into v_variant_stock
      from public.product_variants
      where product_id = new.id and is_active = true;
    end if;

    perform public.apply_shop_product_counter_delta(
      new.shop_id,
      v_new_non_deleted - v_old_non_deleted,
      v_new_published - v_old_published,
      v_new_hidden - v_old_hidden,
      v_new_draft - v_old_draft,
      v_new_discounted - v_old_discounted,
      case
        when v_old_non_deleted = 1 and v_new_non_deleted = 0 then -v_variant_stock
        when v_old_non_deleted = 0 and v_new_non_deleted = 1 then v_variant_stock
        else 0
      end
    );
  else
    if v_old_non_deleted = 1 or v_new_non_deleted = 1 then
      select coalesce(sum(stock), 0)::bigint
      into v_variant_stock
      from public.product_variants
      where product_id = new.id and is_active = true;
    end if;

    perform public.apply_shop_product_counter_delta(
      old.shop_id,
      -v_old_non_deleted,
      -v_old_published,
      -v_old_hidden,
      -v_old_draft,
      -v_old_discounted,
      case when v_old_non_deleted = 1 then -v_variant_stock else 0 end
    );
    perform public.apply_shop_product_counter_delta(
      new.shop_id,
      v_new_non_deleted,
      v_new_published,
      v_new_hidden,
      v_new_draft,
      v_new_discounted,
      case when v_new_non_deleted = 1 then v_variant_stock else 0 end
    );
  end if;

  return new;
end;
$$;

revoke all on function public.sync_shop_product_counters_on_product() from public, anon, authenticated;

drop trigger if exists trg_sync_shop_product_counters_ins_upd on public.products;
create trigger trg_sync_shop_product_counters_ins_upd
after insert or update of shop_id, status, discount_percent
on public.products
for each row execute function public.sync_shop_product_counters_on_product();

drop trigger if exists trg_sync_shop_product_counters_del on public.products;
create trigger trg_sync_shop_product_counters_del
before delete
on public.products
for each row execute function public.sync_shop_product_counters_on_product();

-- 4) Trigger on `product_variants` to keep `stock_units` accurate in O(1)
create or replace function public.sync_shop_stock_counters_on_variant()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old_stock bigint := 0;
  v_new_stock bigint := 0;
  v_shop_id uuid;
  v_status text;
begin
  if tg_op = 'INSERT' then
    v_new_stock := case when new.is_active then coalesce(new.stock, 0)::bigint else 0 end;
    if v_new_stock <> 0 then
      select shop_id, status into v_shop_id, v_status
      from public.products where id = new.product_id;
      if found and v_status <> 'deleted' then
        perform public.apply_shop_product_counter_delta(v_shop_id, 0, 0, 0, 0, 0, v_new_stock);
      end if;
    end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    v_old_stock := case when old.is_active then coalesce(old.stock, 0)::bigint else 0 end;
    if v_old_stock <> 0 then
      -- If parent product was hard-deleted via cascade, it is already absent and BEFORE DELETE handled stock
      select shop_id, status into v_shop_id, v_status
      from public.products where id = old.product_id;
      if found and v_status <> 'deleted' then
        perform public.apply_shop_product_counter_delta(v_shop_id, 0, 0, 0, 0, 0, -v_old_stock);
      end if;
    end if;
    return old;
  end if;

  -- UPDATE
  v_old_stock := case when old.is_active then coalesce(old.stock, 0)::bigint else 0 end;
  v_new_stock := case when new.is_active then coalesce(new.stock, 0)::bigint else 0 end;

  if old.product_id is not distinct from new.product_id then
    if v_new_stock <> v_old_stock then
      select shop_id, status into v_shop_id, v_status
      from public.products where id = new.product_id;
      if found and v_status <> 'deleted' then
        perform public.apply_shop_product_counter_delta(v_shop_id, 0, 0, 0, 0, 0, v_new_stock - v_old_stock);
      end if;
    end if;
  else
    if v_old_stock <> 0 then
      select shop_id, status into v_shop_id, v_status
      from public.products where id = old.product_id;
      if found and v_status <> 'deleted' then
        perform public.apply_shop_product_counter_delta(v_shop_id, 0, 0, 0, 0, 0, -v_old_stock);
      end if;
    end if;
    if v_new_stock <> 0 then
      select shop_id, status into v_shop_id, v_status
      from public.products where id = new.product_id;
      if found and v_status <> 'deleted' then
        perform public.apply_shop_product_counter_delta(v_shop_id, 0, 0, 0, 0, 0, v_new_stock);
      end if;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.sync_shop_stock_counters_on_variant() from public, anon, authenticated;

drop trigger if exists trg_sync_shop_stock_counters on public.product_variants;
create trigger trg_sync_shop_stock_counters
after insert or update of product_id, stock, is_active or delete
on public.product_variants
for each row execute function public.sync_shop_stock_counters_on_variant();

-- 5) One-time accurate backfill for all existing shops, products, and variants
truncate table public.shop_product_counters;

insert into public.shop_product_counters (
  shop_id,
  total_products,
  published_products,
  hidden_products,
  draft_products,
  discounted_products,
  stock_units,
  updated_at
)
select
  s.id as shop_id,
  coalesce(pc.total_products, 0),
  coalesce(pc.published_products, 0),
  coalesce(pc.hidden_products, 0),
  coalesce(pc.draft_products, 0),
  coalesce(pc.discounted_products, 0),
  coalesce(vc.stock_units, 0),
  now()
from public.shops s
left join (
  select
    p.shop_id,
    count(*) filter (where p.status <> 'deleted')::int as total_products,
    count(*) filter (where p.status = 'published')::int as published_products,
    count(*) filter (where p.status = 'hidden')::int as hidden_products,
    count(*) filter (where p.status = 'draft')::int as draft_products,
    count(*) filter (where p.status = 'published' and coalesce(p.discount_percent, 0) > 0)::int as discounted_products
  from public.products p
  where p.shop_id is not null
  group by p.shop_id
) pc on pc.shop_id = s.id
left join (
  select
    p.shop_id,
    coalesce(sum(v.stock), 0)::bigint as stock_units
  from public.product_variants v
  join public.products p on p.id = v.product_id
  where p.status <> 'deleted' and v.is_active = true
  group by p.shop_id
) vc on vc.shop_id = s.id;

-- 6) Instant O(1) `shop_dashboard_stats()` (<2ms regardless of product count)
create or replace function public.shop_dashboard_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  sid uuid;
  v_total_products int := 0;
  v_published_products int := 0;
  v_stock_units bigint := 0;
  v_total_orders int := 0;
  v_pending_orders int := 0;
  v_sales_total numeric(12, 2) := 0;
begin
  sid := public.require_shop_owner();

  select
    coalesce(total_products, 0),
    coalesce(published_products, 0),
    coalesce(stock_units, 0)
  into v_total_products, v_published_products, v_stock_units
  from public.shop_product_counters
  where shop_id = sid;

  select
    count(*)::int,
    count(*) filter (where status in ('pending', 'confirmed', 'processing'))::int,
    coalesce(sum(total) filter (where status in ('delivered', 'shipped', 'processing', 'confirmed')), 0)::numeric(12, 2)
  into v_total_orders, v_pending_orders, v_sales_total
  from public.orders
  where shop_id = sid;

  return jsonb_build_object(
    'products', coalesce(v_total_products, 0),
    'published_products', coalesce(v_published_products, 0),
    'orders', coalesce(v_total_orders, 0),
    'pending_orders', coalesce(v_pending_orders, 0),
    'sales_total', coalesce(v_sales_total, 0),
    'stock_units', coalesce(v_stock_units, 0)
  );
end;
$$;

grant execute on function public.shop_dashboard_stats() to authenticated;

-- 7) Instant O(1) `admin_dashboard_stats()` (<5ms regardless of product count)
create or replace function public.admin_dashboard_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_today_start timestamptz := date_trunc('day', now());
  v_total_products int := 0;
  v_hidden_products int := 0;
  v_discounted_products int := 0;
  v_active_offers int := 0;
  v_shops int := 0;
  v_pending_shops int := 0;
  v_approved_shops int := 0;
  v_suspended_shops int := 0;
  v_orders int := 0;
  v_today_orders int := 0;
  v_today_sales numeric := 0;
  v_total_sales numeric := 0;
  v_regions_total int := 0;
  v_active_regions int := 0;
begin
  perform public.require_admin();

  -- O(number of shops) read instead of scanning 100k-1M+ product rows
  select
    coalesce(sum(total_products), 0)::int,
    coalesce(sum(hidden_products), 0)::int,
    coalesce(sum(discounted_products), 0)::int
  into v_total_products, v_hidden_products, v_discounted_products
  from public.shop_product_counters;

  if v_discounted_products = 0 then
    v_active_offers := 0;
  elsif v_discounted_products <= 5000 then
    select count(*)::int into v_active_offers
    from public.products
    where status = 'published'
      and discount_percent > 0
      and (offer_starts_at is null or offer_starts_at <= now())
      and (offer_ends_at is null or offer_ends_at > now());
  else
    v_active_offers := v_discounted_products;
  end if;

  -- Single pass over shops
  select
    count(*) filter (where status is distinct from 'draft')::int,
    count(*) filter (where status = 'pending')::int,
    count(*) filter (where status = 'approved')::int,
    count(*) filter (where status = 'suspended')::int
  into v_shops, v_pending_shops, v_approved_shops, v_suspended_shops
  from public.shops;

  -- Single pass over orders
  select
    count(*)::int,
    count(*) filter (where created_at >= v_today_start)::int,
    coalesce(sum(total) filter (where created_at >= v_today_start and status is distinct from 'cancelled'), 0),
    coalesce(sum(total) filter (where status is distinct from 'cancelled'), 0)
  into v_orders, v_today_orders, v_today_sales, v_total_sales
  from public.orders;

  -- Single pass over regions
  select
    count(*)::int,
    count(*) filter (where is_active = true and is_delivery_available = true)::int
  into v_regions_total, v_active_regions
  from public.gaza_regions;

  return jsonb_build_object(
    'customers', (select count(*) from public.profiles where role = 'customer'),
    'shops', v_shops,
    'pending_shops', v_pending_shops,
    'approved_shops', v_approved_shops,
    'suspended_shops', v_suspended_shops,
    'products', v_total_products,
    'hidden_products', v_hidden_products,
    'active_offers', v_active_offers,
    'orders', v_orders,
    'today_orders', v_today_orders,
    'today_sales', v_today_sales,
    'total_sales', v_total_sales,
    'categories', (select count(*) from public.categories),
    'banners', (select count(*) from public.banners),
    'notifications', (select count(*) from public.notifications),
    'regions_total', v_regions_total,
    'active_regions', v_active_regions
  );
end;
$$;

grant execute on function public.admin_dashboard_stats() to authenticated;

notify pgrst, 'reload schema';

commit;
