-- =============================================================================
-- Migration 061: Real Product Trending Metrics (Purchases + Views)
-- =============================================================================
-- Run this whole file in Supabase SQL Editor. Safe to rerun (idempotent).
-- Tracks real views_count and purchases_count on public.products, automatically
-- increments purchases_count on new order_items, provides a lightweight
-- record_product_view() RPC, and exposes get_trending_product_ids() so product
-- cards highlight the most purchased & most viewed items with the Trend Wave.
-- =============================================================================
begin;

alter table public.products
  add column if not exists views_count integer not null default 0,
  add column if not exists purchases_count integer not null default 0;

create index if not exists products_trending_score_idx
  on public.products (status, purchases_count desc, views_count desc)
  where status = 'published';

-- Backfill purchases_count from existing order_items
update public.products p
set purchases_count = coalesce(agg.total_qty, 0)
from (
  select oi.product_id, sum(oi.quantity)::integer as total_qty
  from public.order_items oi
  group by oi.product_id
) agg
where p.id = agg.product_id
  and p.purchases_count < agg.total_qty;

-- Auto-increment purchases_count whenever an order item is created
create or replace function public.increment_product_purchases_on_order()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.products
  set purchases_count = purchases_count + greatest(1, coalesce(new.quantity, 1))
  where id = new.product_id;
  return new;
end;
$$;

drop trigger if exists trg_order_items_increment_purchases on public.order_items;
create trigger trg_order_items_increment_purchases
  after insert on public.order_items
  for each row
  execute function public.increment_product_purchases_on_order();

-- Lightweight public RPC to record a product view when opened
create or replace function public.record_product_view(p_product_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_product_id is null then
    return;
  end if;
  update public.products
  set views_count = views_count + 1
  where id = p_product_id
    and status = 'published';
end;
$$;

revoke all on function public.record_product_view(uuid) from public;
grant execute on function public.record_product_view(uuid) to anon, authenticated;

-- Fast RPC returning the top trending published product IDs across the store
create or replace function public.get_trending_product_ids(p_limit integer default 16)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with ranked as (
    select
      p.id,
      (coalesce(p.purchases_count, 0) * 5)
        + coalesce(p.views_count, 0)
        + (coalesce(p.catalog_rating_count, 0) * 2) as trend_score
    from public.products p
    where p.status = 'published'
  )
  select coalesce(jsonb_agg(r.id order by r.trend_score desc, r.id), '[]'::jsonb)
  from (
    select id, trend_score
    from ranked
    where trend_score > 0
    order by trend_score desc
    limit greatest(1, least(coalesce(p_limit, 16), 40))
  ) r;
$$;

revoke all on function public.get_trending_product_ids(integer) from public;
grant execute on function public.get_trending_product_ids(integer) to anon, authenticated;

-- Fast RPC returning ranked trending products WITH real views_count & purchases_count
-- so lightweight catalog feeds can render exact social proof on frame 0.
create or replace function public.get_trending_products_summary(p_limit integer default 16)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with ranked as (
    select
      p.id,
      coalesce(p.views_count, 0) as views_count,
      coalesce(p.purchases_count, 0) as purchases_count,
      (coalesce(p.purchases_count, 0) * 5)
        + coalesce(p.views_count, 0)
        + (coalesce(p.catalog_rating_count, 0) * 2) as trend_score
    from public.products p
    where p.status = 'published'
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', r.id,
        'views_count', r.views_count,
        'purchases_count', r.purchases_count
      )
      order by r.trend_score desc, r.id
    ),
    '[]'::jsonb
  )
  from (
    select id, views_count, purchases_count, trend_score
    from ranked
    where trend_score > 0
    order by trend_score desc
    limit greatest(1, least(coalesce(p_limit, 16), 40))
  ) r;
$$;

revoke all on function public.get_trending_products_summary(integer) from public;
grant execute on function public.get_trending_products_summary(integer) to anon, authenticated;

commit;
