-- =============================================================================
-- Migration 059: Add Women, Men, and Kids Root Departments at the Beginning
-- =============================================================================
-- Run this whole file in Supabase SQL Editor. Safe to rerun; preserves all
-- existing categories and product relationships.
-- =============================================================================
begin;

-- 1) Insert Women, Men, and Kids as the first 3 root departments
insert into public.categories (name, name_en, icon_key, sort_order, is_active, parent_id)
values
  ('نساء', 'Women', 'women', 1, true, null),
  ('رجال', 'Men', 'men', 2, true, null),
  ('أطفال', 'Kids', 'kids', 3, true, null)
on conflict (name) do update set
  name_en = coalesce(nullif(trim(public.categories.name_en), ''), excluded.name_en),
  icon_key = excluded.icon_key,
  sort_order = excluded.sort_order,
  is_active = true,
  parent_id = null;

-- 2) Keep the existing 6 root departments cleanly ordered right after them
insert into public.categories (name, name_en, icon_key, sort_order, is_active, parent_id)
values
  ('ملابس', 'Clothing', 'clothing', 10, true, null),
  ('أحذية', 'Shoes', 'shoes', 20, true, null),
  ('إكسسوارات', 'Accessories', 'accessories', 30, true, null),
  ('حقائب', 'Bags', 'bags', 40, true, null),
  ('إلكترونيات', 'Electronics', 'electronics', 50, true, null),
  ('عطور وتجميل', 'Perfumes & Beauty', 'beauty', 60, true, null)
on conflict (name) do update set
  name_en = coalesce(nullif(trim(public.categories.name_en), ''), excluded.name_en),
  icon_key = excluded.icon_key,
  sort_order = excluded.sort_order,
  is_active = true,
  parent_id = null;

commit;
