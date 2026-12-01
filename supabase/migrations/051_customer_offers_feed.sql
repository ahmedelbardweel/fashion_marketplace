-- =============================================================================
-- Migration 051: Customer "Offers" tab feed (server-side, keyset paginated)
-- =============================================================================
-- Returns only currently-active offers (published, discount > 0, inside the
-- offer window) ordered by biggest discount first, then newest, with a stable
-- keyset cursor. Response shape matches get_catalog_page so the app reuses the
-- same lite product parser and cursor pagination.
-- Safe to re-run.
-- =============================================================================
begin;

create index if not exists idx_offers_feed
  on public.products (discount_percent desc, created_at desc, id desc)
  where status = 'published' and discount_percent > 0;

create index if not exists idx_offers_feed_category
  on public.products (category_id, discount_percent desc, created_at desc, id desc)
  where status = 'published' and discount_percent > 0;

create or replace function public.get_offers_page(
  p_category_ids uuid[] default null,
  p_search text default null,
  p_limit integer default 18,
  p_cursor jsonb default null
) returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp as $$
declare
  v_limit integer := greatest(1, least(coalesce(p_limit, 18), 60));
  v_cur_discount integer;
  v_cur_created timestamptz;
  v_cur_id uuid;
  result jsonb;
begin
  if p_cursor is not null then
    if p_cursor->>'id' is null or p_cursor->>'sort' is distinct from 'offers' then
      raise exception 'Invalid offers cursor' using errcode = '22023';
    end if;
    v_cur_discount := (p_cursor->>'discount_percent')::integer;
    v_cur_created := (p_cursor->>'created_at')::timestamptz;
    v_cur_id := (p_cursor->>'id')::uuid;
  end if;

  with candidates as materialized (
    select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
      p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
      p.offer_ends_at, p.status, p.created_at,
      p.catalog_rating_avg rating_avg, p.catalog_rating_count rating_count
    from public.products p
    where p.status = 'published'
      and p.discount_percent > 0
      and (p.offer_starts_at is null or p.offer_starts_at <= now())
      and (p.offer_ends_at is null or p.offer_ends_at > now())
      and (p_category_ids is null or cardinality(p_category_ids) = 0
           or p.category_id = any(p_category_ids))
      and (p_search is null or btrim(p_search) = ''
           or p.catalog_search @@ websearch_to_tsquery('simple', p_search))
      and (p_cursor is null
           or (p.discount_percent, p.created_at, p.id) < (v_cur_discount, v_cur_created, v_cur_id))
    order by p.discount_percent desc, p.created_at desc, p.id desc
    limit v_limit
  )
  select coalesce(jsonb_agg(
    to_jsonb(p) || jsonb_build_object(
      'shop_name', s.name, 'category_name', c.name,
      'cover_image', img.file_path,
      'total_stock', coalesce(v.total_stock, 0),
      'available_colors', coalesce(v.colors, '{}'::text[]),
      'available_sizes', coalesce(v.sizes, '{}'::text[]),
      'is_favorite', exists(select 1 from public.favorites f
                            where f.customer_id = (select auth.uid()) and f.product_id = p.id),
      'cursor', jsonb_build_object('id', p.id, 'created_at', p.created_at,
        'discount_percent', p.discount_percent, 'sort', 'offers')
    ) order by p.discount_percent desc, p.created_at desc, p.id desc), '[]'::jsonb)
  into result
  from candidates p
  left join public.shops s on s.id = p.shop_id
  left join public.categories c on c.id = p.category_id
  left join lateral (
    select coalesce(i.thumbnail_path, public.catalog_thumbnail_url(i.file_path)) file_path
    from public.product_images i where i.product_id = p.id and i.kind <> '3d_model'
    order by case when i.kind = 'gallery' then 0 else 1 end, i.sort_order, i.id limit 1
  ) img on true
  left join lateral (
    select sum(stock)::int total_stock,
      array_agg(distinct color) filter (where stock > 0 and color <> '') colors,
      array_agg(distinct size) filter (where stock > 0 and size <> '') sizes
    from public.product_variants where product_id = p.id and is_active
  ) v on true;

  return result;
end $$;

revoke all on function public.get_offers_page(uuid[], text, integer, jsonb) from public;
grant execute on function public.get_offers_page(uuid[], text, integer, jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
commit;
