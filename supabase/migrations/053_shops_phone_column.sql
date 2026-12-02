-- =============================================================================
-- Migration 053: Add `phone` column to `public.shops` synced from owner profile
-- =============================================================================
-- Fixes PostgreSQL 42703 (undefined_column: shops.phone) in Customer Order
-- Details (`getOrderDetails`), which selects `shops:shop_id(name, phone, city, address)`.
-- Customers cannot read `public.profiles` directly due to RLS, so storing the
-- shop's contact phone on `public.shops` exposes it safely for approved shops.
-- Safe to re-run (idempotent).
-- =============================================================================
begin;

alter table public.shops
  add column if not exists phone text;

-- Backfill existing shops from their owner's profile phone
update public.shops s
set phone = p.phone
from public.profiles p
where s.owner_id = p.id
  and (s.phone is null or btrim(s.phone) = '')
  and p.phone is not null
  and btrim(p.phone) <> '';

-- Keep shops.phone automatically synced when a shop is created without explicit phone
create or replace function public.sync_shop_phone_from_owner()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.phone is null or btrim(new.phone) = '' then
    select phone into new.phone
    from public.profiles
    where id = new.owner_id;
  end if;
  return new;
end;
$$;

revoke all on function public.sync_shop_phone_from_owner() from public, anon, authenticated;

drop trigger if exists trg_sync_shop_phone_from_owner on public.shops;
create trigger trg_sync_shop_phone_from_owner
before insert or update of owner_id on public.shops
for each row execute function public.sync_shop_phone_from_owner();

-- Keep shops.phone synced when the shop owner updates their profile phone
create or replace function public.sync_owner_phone_to_shop()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.phone is distinct from old.phone then
    update public.shops
    set phone = new.phone
    where owner_id = new.id;
  end if;
  return new;
end;
$$;

revoke all on function public.sync_owner_phone_to_shop() from public, anon, authenticated;

drop trigger if exists trg_sync_owner_phone_to_shop on public.profiles;
create trigger trg_sync_owner_phone_to_shop
after update of phone on public.profiles
for each row execute function public.sync_owner_phone_to_shop();

notify pgrst, 'reload schema';
commit;
