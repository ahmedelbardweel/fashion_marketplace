-- =============================================================================
-- Migration 052: Unified Fast Keyset-Paginated Product Feeds (Customer, Shop, Admin)
-- =============================================================================
-- Fixes 3 bottlenecks across the entire app:
-- 1) `get_catalog_page` (Customer Home, Catalog, Related Products):
--    Previously emitted `($1 is null or cardinality($1) = 0 or p.category_id = any($1))`
--    inside dynamic SQL, causing PostgreSQL to scan `idx_catalog_newest` across
--    100k+ rows for small categories and time out (57014) on the first opened
--    product's related items. Now dynamically appends ONLY active predicates and
--    uses `p.category_id = $1[1]` for single-category seeks -> <5ms always.
-- 2) `get_offers_page` (Customer Offers tab):
--    Converts to dynamic SQL so `idx_offers_feed` / `idx_offers_feed_category`
--    is always used with true keyset seek -> <5ms always.
-- 3) `get_shop_products_page` & `get_admin_products_page`:
--    Brings the exact same server-side materialized-candidates + keyset-cursor
--    architecture used by Customer Home to Shop Products, Shop Offers (with
--    server-side `with_offer` / `without_offer` filtering!), and Admin Products,
--    eliminating 57014 timeouts and PostgREST OR-cursor slowdowns on 100k+ rows.
--
-- Safe to re-run (fully idempotent).
-- =============================================================================
begin;

set local statement_timeout = '300s';

-- 1) Ensure all partial keyset indexes exist for Customer, Shop, and Admin feeds
create index if not exists idx_catalog_newest
  on public.products (created_at desc, id desc)
  where status = 'published';

create index if not exists idx_catalog_category
  on public.products (category_id, created_at desc, id desc)
  where status = 'published';

create index if not exists idx_catalog_shop
  on public.products (shop_id, created_at desc, id desc)
  where status = 'published';

create index if not exists idx_offers_feed
  on public.products (discount_percent desc, created_at desc, id desc)
  where status = 'published' and discount_percent > 0;

create index if not exists idx_offers_feed_category
  on public.products (category_id, discount_percent desc, created_at desc, id desc)
  where status = 'published' and discount_percent > 0;

create index if not exists idx_staff_products_updated_cursor
  on public.products (updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_shop_updated_cursor
  on public.products (shop_id, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_shop_status_updated_cursor
  on public.products (shop_id, status, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_shop_category_updated_cursor
  on public.products (shop_id, category_id, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_shop_offer_cursor
  on public.products (shop_id, updated_at desc, id desc)
  where status <> 'deleted' and discount_percent > 0;

create index if not exists idx_staff_products_shop_no_offer_cursor
  on public.products (shop_id, updated_at desc, id desc)
  where status <> 'deleted' and coalesce(discount_percent, 0) = 0;

create index if not exists idx_staff_products_shop_price_asc_cursor
  on public.products (shop_id, price asc, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_shop_price_desc_cursor
  on public.products (shop_id, price desc, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_shop_name_cursor
  on public.products (shop_id, name asc, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_status_updated_cursor
  on public.products (status, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_price_asc_cursor
  on public.products (price asc, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_price_desc_cursor
  on public.products (price desc, updated_at desc, id desc)
  where status <> 'deleted';

create index if not exists idx_staff_products_name_cursor
  on public.products (name asc, updated_at desc, id desc)
  where status <> 'deleted';

-- 2) Optimized `get_catalog_page`: only appends active WHERE predicates so
--    PostgreSQL picks idx_catalog_category / idx_catalog_shop directly (<5ms).
create or replace function public.get_catalog_page(
  p_category_ids uuid[] default null, p_shop_id uuid default null,
  p_search text default null, p_min_price numeric default null,
  p_max_price numeric default null, p_color text default null, p_size text default null,
  p_in_stock_only boolean default false, p_min_rating numeric default null,
  p_sort text default 'newest', p_limit integer default 18, p_cursor jsonb default null
) returns jsonb language plpgsql stable security invoker
set search_path = public, pg_temp as $$
declare
  ordering text;
  where_sql text := 'p.status = ''published''';
  result jsonb;
begin
  -- SQL fragments are selected strictly from constants; all user values stay bound parameters.
  if p_category_ids is not null and cardinality(p_category_ids) = 1 then
    where_sql := where_sql || ' and p.category_id = $1[1]';
  elsif p_category_ids is not null and cardinality(p_category_ids) > 1 then
    where_sql := where_sql || ' and p.category_id = any($1)';
  end if;

  if p_shop_id is not null then
    where_sql := where_sql || ' and p.shop_id = $2';
  end if;

  if p_search is not null and btrim(p_search) <> '' then
    where_sql := where_sql || ' and p.id in (
      select id from public.products where status = ''published''
        and catalog_search @@ websearch_to_tsquery(''simple'', $3)
      union
      select v.product_id from public.product_variants v where v.is_active
        and to_tsvector(''simple'', coalesce(v.color, '''') || '' '' || coalesce(v.size, '''')) @@ websearch_to_tsquery(''simple'', $3)
      union
      select sp.id from public.products sp join public.shops s on s.id = sp.shop_id
        where sp.status = ''published'' and to_tsvector(''simple'', coalesce(s.name, '''')) @@ websearch_to_tsquery(''simple'', $3)
    )';
  end if;

  if p_min_price is not null then
    where_sql := where_sql || ' and p.price >= $4';
  end if;

  if p_max_price is not null then
    where_sql := where_sql || ' and p.price <= $5';
  end if;

  if p_color is not null and btrim(p_color) <> '' then
    where_sql := where_sql || ' and exists (
      select 1 from public.product_variants v where v.product_id = p.id
        and v.is_active and v.stock > 0 and lower(btrim(v.color)) = lower(btrim($6)))';
  end if;

  if p_size is not null and btrim(p_size) <> '' then
    where_sql := where_sql || ' and exists (
      select 1 from public.product_variants v where v.product_id = p.id
        and v.is_active and v.stock > 0 and lower(btrim(v.size)) = lower(btrim($7)))';
  end if;

  if coalesce(p_in_stock_only, false) then
    where_sql := where_sql || ' and exists (
      select 1 from public.product_variants v where v.product_id = p.id and v.is_active and v.stock > 0)';
  end if;

  if p_min_rating is not null then
    where_sql := where_sql || ' and p.catalog_rating_count > 0 and p.catalog_rating_avg >= $9';
  end if;

  if p_cursor is not null and (p_cursor->>'id' is null or p_cursor->>'sort' is distinct from p_sort) then
    raise exception 'Invalid catalog cursor' using errcode = '22023';
  end if;

  case p_sort
    when 'price_asc' then
      ordering := 'p.price asc, p.id asc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.price, p.id) > (($12->>''price'')::numeric, ($12->>''id'')::uuid)';
      end if;
    when 'price_desc' then
      ordering := 'p.price desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.price, p.id) < (($12->>''price'')::numeric, ($12->>''id'')::uuid)';
      end if;
    when 'name_asc' then
      ordering := 'p.name asc, p.id asc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.name, p.id) > ($12->>''name'', ($12->>''id'')::uuid)';
      end if;
    when 'rating_desc' then
      ordering := 'p.catalog_rating_avg desc, p.catalog_rating_count desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.catalog_rating_avg, p.catalog_rating_count, p.id) < (($12->>''rating_avg'')::numeric, ($12->>''rating_count'')::int, ($12->>''id'')::uuid)';
      end if;
    when 'newest' then
      ordering := 'p.created_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.created_at, p.id) < (($12->>''created_at'')::timestamptz, ($12->>''id'')::uuid)';
      end if;
    else raise exception 'Unsupported catalog sort' using errcode = '22023';
  end case;

  execute format($query$
    with candidates as materialized (
      select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at,
        p.catalog_rating_avg rating_avg, p.catalog_rating_count rating_count,
        row_number() over (order by %s) ordinal
      from public.products p
      where %s
      order by %s limit greatest(1, least(coalesce($10, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal') || jsonb_build_object(
        'shop_name', s.name, 'category_name', c.name,
        'cover_image', img.file_path,
        'total_stock', coalesce(v.total_stock, 0),
        'available_colors', coalesce(v.colors, '{}'::text[]),
        'available_sizes', coalesce(v.sizes, '{}'::text[]),
        'is_favorite', exists(select 1 from public.favorites f where f.customer_id = (select auth.uid()) and f.product_id = p.id),
        'cursor', jsonb_build_object('id', p.id, 'created_at', p.created_at,
          'price', p.price, 'name', p.name, 'rating_avg', p.rating_avg,
          'rating_count', p.rating_count, 'sort', $11)
      ) order by p.ordinal), '[]'::jsonb)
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
        array_agg(distinct color) filter(where stock > 0 and color <> '') colors,
        array_agg(distinct size) filter(where stock > 0 and size <> '') sizes
      from public.product_variants where product_id = p.id and is_active
    ) v on true
  $query$, ordering, where_sql, ordering)
  into result using p_category_ids, p_shop_id, p_search, p_min_price, p_max_price,
    p_color, p_size, p_in_stock_only, p_min_rating, p_limit, p_sort, p_cursor;
  return result;
end $$;

revoke all on function public.get_catalog_page(uuid[], uuid, text, numeric, numeric, text, text, boolean, numeric, text, integer, jsonb) from public;
grant execute on function public.get_catalog_page(uuid[], uuid, text, numeric, numeric, text, text, boolean, numeric, text, integer, jsonb) to anon, authenticated;

-- 3) Optimized `get_offers_page`: dynamic SQL so idx_offers_feed / idx_offers_feed_category is always picked
create or replace function public.get_offers_page(
  p_category_ids uuid[] default null,
  p_search text default null,
  p_limit integer default 18,
  p_cursor jsonb default null
) returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp as $$
declare
  where_sql text := 'p.status = ''published'' and p.discount_percent > 0 and (p.offer_starts_at is null or p.offer_starts_at <= now()) and (p.offer_ends_at is null or p.offer_ends_at > now())';
  result jsonb;
begin
  if p_category_ids is not null and cardinality(p_category_ids) = 1 then
    where_sql := where_sql || ' and p.category_id = $1[1]';
  elsif p_category_ids is not null and cardinality(p_category_ids) > 1 then
    where_sql := where_sql || ' and p.category_id = any($1)';
  end if;

  if p_search is not null and btrim(p_search) <> '' then
    where_sql := where_sql || ' and p.catalog_search @@ websearch_to_tsquery(''simple'', $2)';
  end if;

  if p_cursor is not null then
    if p_cursor->>'id' is null or p_cursor->>'sort' is distinct from 'offers' then
      raise exception 'Invalid offers cursor' using errcode = '22023';
    end if;
    where_sql := where_sql || ' and (p.discount_percent, p.created_at, p.id) < (($4->>''discount_percent'')::integer, ($4->>''created_at'')::timestamptz, ($4->>''id'')::uuid)';
  end if;

  execute format($query$
    with candidates as materialized (
      select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at,
        p.catalog_rating_avg rating_avg, p.catalog_rating_count rating_count,
        row_number() over (order by p.discount_percent desc, p.created_at desc, p.id desc) ordinal
      from public.products p
      where %s
      order by p.discount_percent desc, p.created_at desc, p.id desc
      limit greatest(1, least(coalesce($3, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal') || jsonb_build_object(
        'shop_name', s.name, 'category_name', c.name,
        'cover_image', img.file_path,
        'total_stock', coalesce(v.total_stock, 0),
        'available_colors', coalesce(v.colors, '{}'::text[]),
        'available_sizes', coalesce(v.sizes, '{}'::text[]),
        'is_favorite', exists(select 1 from public.favorites f
                              where f.customer_id = (select auth.uid()) and f.product_id = p.id),
        'cursor', jsonb_build_object('id', p.id, 'created_at', p.created_at,
          'discount_percent', p.discount_percent, 'sort', 'offers')
      ) order by p.ordinal), '[]'::jsonb)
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
    ) v on true
  $query$, where_sql)
  into result using p_category_ids, p_search, p_limit, p_cursor;

  return result;
end $$;

revoke all on function public.get_offers_page(uuid[], text, integer, jsonb) from public;
grant execute on function public.get_offers_page(uuid[], text, integer, jsonb) to anon, authenticated;

-- 4) Fast server-side keyset feed for Shop Products AND Shop Offers (`get_shop_products_page`)
create or replace function public.get_shop_products_page(
  p_status text default null,
  p_category_id uuid default null,
  p_min_price numeric default null,
  p_max_price numeric default null,
  p_search text default null,
  p_offer_filter text default null,
  p_sort text default 'newest',
  p_limit integer default 18,
  p_cursor jsonb default null
) returns jsonb
language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare
  v_shop_id uuid;
  ordering text;
  where_sql text := 'p.shop_id = $1 and p.status <> ''deleted''';
  result jsonb;
begin
  v_shop_id := public.require_shop_owner();

  if p_status is not null and btrim(p_status) <> '' then
    where_sql := where_sql || ' and p.status = $2';
  end if;

  if p_category_id is not null then
    where_sql := where_sql || ' and p.category_id = $3';
  end if;

  if p_min_price is not null then
    where_sql := where_sql || ' and p.price >= $4';
  end if;

  if p_max_price is not null then
    where_sql := where_sql || ' and p.price <= $5';
  end if;

  if p_search is not null and btrim(p_search) <> '' then
    where_sql := where_sql || ' and (p.catalog_search @@ websearch_to_tsquery(''simple'', $6) or p.name ilike ''%'' || $6 || ''%'')';
  end if;

  if p_offer_filter = 'with_offer' then
    where_sql := where_sql || ' and p.discount_percent > 0';
  elsif p_offer_filter = 'without_offer' then
    where_sql := where_sql || ' and coalesce(p.discount_percent, 0) = 0';
  end if;

  if p_cursor is not null and (p_cursor->>'id' is null or p_cursor->>'sort' is distinct from p_sort) then
    raise exception 'Invalid shop products cursor' using errcode = '22023';
  end if;

  case p_sort
    when 'price_asc' then
      ordering := 'p.price asc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and p.price >= ($9->>''price'')::numeric and (p.price > ($9->>''price'')::numeric or (p.price = ($9->>''price'')::numeric and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)))';
      end if;
    when 'price_desc' then
      ordering := 'p.price desc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and p.price <= ($9->>''price'')::numeric and (p.price < ($9->>''price'')::numeric or (p.price = ($9->>''price'')::numeric and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)))';
      end if;
    when 'name_asc' then
      ordering := 'p.name asc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and p.name >= ($9->>''name'') and (p.name > ($9->>''name'') or (p.name = ($9->>''name'') and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)))';
      end if;
    when 'newest' then
      ordering := 'p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)';
      end if;
    else
      raise exception 'Unsupported shop sort' using errcode = '22023';
  end case;

  execute format($query$
    with candidates as materialized (
      select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at, p.updated_at,
        row_number() over (order by %s) ordinal
      from public.products p
      where %s
      order by %s
      limit greatest(1, least(coalesce($8, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal') || jsonb_build_object(
        'categories', case when c.name is not null then jsonb_build_object('name', c.name) else null end,
        'product_variants', coalesce(v.items, '[]'::jsonb),
        'product_images', coalesce(img.items, '[]'::jsonb),
        'cursor', jsonb_build_object(
          'id', p.id,
          'updated_at', p.updated_at,
          'price', p.price,
          'name', p.name,
          'sort', $7
        )
      ) order by p.ordinal), '[]'::jsonb)
    from candidates p
    left join public.categories c on c.id = p.category_id
    left join lateral (
      select jsonb_agg(jsonb_build_object(
        'id', pv.id,
        'product_id', pv.product_id,
        'color', pv.color,
        'size', pv.size,
        'stock', pv.stock,
        'is_active', pv.is_active
      )) items
      from public.product_variants pv
      where pv.product_id = p.id
    ) v on true
    left join lateral (
      select jsonb_agg(jsonb_build_object(
        'id', pi.id,
        'product_id', pi.product_id,
        'file_path', coalesce(pi.thumbnail_path, public.catalog_thumbnail_url(pi.file_path)),
        'kind', pi.kind,
        'sort_order', pi.sort_order
      ) order by case when pi.kind = 'gallery' then 0 else 1 end, pi.sort_order, pi.id) items
      from (
        select id, product_id, file_path, thumbnail_path, kind, sort_order
        from public.product_images
        where product_id = p.id and kind <> '3d_model'
        order by case when kind = 'gallery' then 0 else 1 end, sort_order, id
        limit 2
      ) pi
    ) img on true
  $query$, ordering, where_sql, ordering)
  into result using v_shop_id, p_status, p_category_id, p_min_price, p_max_price,
    p_search, p_sort, p_limit, p_cursor;

  return result;
end $$;

revoke all on function public.get_shop_products_page(text, uuid, numeric, numeric, text, text, text, integer, jsonb) from public;
grant execute on function public.get_shop_products_page(text, uuid, numeric, numeric, text, text, text, integer, jsonb) to authenticated;

-- 5) Fast server-side keyset feed for Admin Products (`get_admin_products_page`)
create or replace function public.get_admin_products_page(
  p_status text default null,
  p_shop_id uuid default null,
  p_category_id uuid default null,
  p_min_price numeric default null,
  p_max_price numeric default null,
  p_search text default null,
  p_sort text default 'newest',
  p_limit integer default 18,
  p_cursor jsonb default null
) returns jsonb
language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare
  ordering text;
  where_sql text := 'p.status <> ''deleted''';
  result jsonb;
begin
  perform public.require_admin();

  if p_status is not null and btrim(p_status) <> '' then
    where_sql := where_sql || ' and p.status = $1';
  end if;

  if p_shop_id is not null then
    where_sql := where_sql || ' and p.shop_id = $2';
  end if;

  if p_category_id is not null then
    where_sql := where_sql || ' and p.category_id = $3';
  end if;

  if p_min_price is not null then
    where_sql := where_sql || ' and p.price >= $4';
  end if;

  if p_max_price is not null then
    where_sql := where_sql || ' and p.price <= $5';
  end if;

  if p_search is not null and btrim(p_search) <> '' then
    where_sql := where_sql || ' and (p.catalog_search @@ websearch_to_tsquery(''simple'', $6) or p.name ilike ''%'' || $6 || ''%'')';
  end if;

  if p_cursor is not null and (p_cursor->>'id' is null or p_cursor->>'sort' is distinct from p_sort) then
    raise exception 'Invalid admin products cursor' using errcode = '22023';
  end if;

  case p_sort
    when 'price_asc' then
      ordering := 'p.price asc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and p.price >= ($9->>''price'')::numeric and (p.price > ($9->>''price'')::numeric or (p.price = ($9->>''price'')::numeric and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)))';
      end if;
    when 'price_desc' then
      ordering := 'p.price desc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and p.price <= ($9->>''price'')::numeric and (p.price < ($9->>''price'')::numeric or (p.price = ($9->>''price'')::numeric and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)))';
      end if;
    when 'name_asc' then
      ordering := 'p.name asc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and p.name >= ($9->>''name'') and (p.name > ($9->>''name'') or (p.name = ($9->>''name'') and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)))';
      end if;
    when 'newest' then
      ordering := 'p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.updated_at, p.id) < (($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)';
      end if;
    else
      raise exception 'Unsupported admin sort' using errcode = '22023';
  end case;

  execute format($query$
    with candidates as materialized (
      select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_ends_at,
        p.status, p.created_at, p.updated_at,
        row_number() over (order by %s) ordinal
      from public.products p
      where %s
      order by %s
      limit greatest(1, least(coalesce($8, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal') || jsonb_build_object(
        'shops', case when s.id is not null then jsonb_build_object('name', s.name, 'city', s.city) else null end,
        'categories', case when c.name is not null then jsonb_build_object('name', c.name) else null end,
        'product_images', coalesce(img.items, '[]'::jsonb),
        'cursor', jsonb_build_object(
          'id', p.id,
          'updated_at', p.updated_at,
          'price', p.price,
          'name', p.name,
          'sort', $7
        )
      ) order by p.ordinal), '[]'::jsonb)
    from candidates p
    left join public.shops s on s.id = p.shop_id
    left join public.categories c on c.id = p.category_id
    left join lateral (
      select jsonb_build_array(jsonb_build_object(
        'file_path', coalesce(i.thumbnail_path, public.catalog_thumbnail_url(i.file_path)),
        'sort_order', i.sort_order
      )) items
      from public.product_images i
      where i.product_id = p.id and i.kind <> '3d_model'
      order by case when i.kind = 'gallery' then 0 else 1 end, i.sort_order, i.id
      limit 1
    ) img on true
  $query$, ordering, where_sql, ordering)
  into result using p_status, p_shop_id, p_category_id, p_min_price, p_max_price,
    p_search, p_sort, p_limit, p_cursor;

  return result;
end $$;

revoke all on function public.get_admin_products_page(text, uuid, uuid, numeric, numeric, text, text, integer, jsonb) from public;
grant execute on function public.get_admin_products_page(text, uuid, uuid, numeric, numeric, text, text, integer, jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
