-- Stable keyset order for staff inventories; RLS and data access are unchanged.
-- Apply in a maintenance window on large tables (index creation takes locks).
begin;
create index if not exists idx_staff_products_updated_cursor
  on public.products(updated_at desc, id desc) where status <> 'deleted';
create index if not exists idx_staff_products_shop_updated_cursor
  on public.products(shop_id, updated_at desc, id desc) where status <> 'deleted';
create index if not exists idx_staff_products_status_updated_cursor
  on public.products(status, updated_at desc, id desc) where status <> 'deleted';
create index if not exists idx_staff_products_price_asc_cursor
  on public.products(price asc, updated_at desc, id desc) where status <> 'deleted';
create index if not exists idx_staff_products_price_desc_cursor
  on public.products(price desc, updated_at desc, id desc) where status <> 'deleted';
create index if not exists idx_staff_products_name_cursor
  on public.products(name asc, updated_at desc, id desc) where status <> 'deleted';
commit;
