-- ============================================================================
-- Migration 062: Shop Product Ratings & Favorites (Likes) Counter + Sorting
-- ============================================================================
-- 1) Adds denormalized `favorites_count` on `public.products` (O(1) DDL) with
--    a lightweight trigger on `public.favorites` so shop owners see exact
--    likes counts without expensive per-row subqueries.
-- 2) Upgrades `public.get_shop_products_page` to return `catalog_rating_avg`,
--    `catalog_rating_count`, and `favorites_count`, and adds `rating_desc`
--    (Highest Rated) and `likes_desc` (Most Liked) keyset-paginated sorting.
-- ============================================================================

alter table public.products
  add column if not exists favorites_count integer not null default 0;

-- Backfill only rows that currently have at least 1 favorite (zero bloat)
update public.products p
set favorites_count = fav.cnt
from (
  select product_id, count(*)::int as cnt
  from public.favorites
  group by product_id
) fav
where p.id = fav.product_id
  and p.favorites_count is distinct from fav.cnt;

-- Keep favorites_count synchronized automatically on insert/delete
create or replace function public.sync_product_favorites_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    update public.products
    set favorites_count = favorites_count + 1
    where id = new.product_id;
    return new;
  elsif tg_op = 'DELETE' then
    update public.products
    set favorites_count = greatest(0, favorites_count - 1)
    where id = old.product_id;
    return old;
  end if;
  return null;
end;
$$;

drop trigger if exists trg_sync_product_favorites_count on public.favorites;
create trigger trg_sync_product_favorites_count
after insert or delete on public.favorites
for each row execute function public.sync_product_favorites_count();

-- Fast partial indexes for shop rating & likes sorting
create index if not exists idx_products_shop_rating_cursor
  on public.products (
    shop_id,
    (case when catalog_rating_count > 0 then catalog_rating_avg else 0::numeric end) desc,
    catalog_rating_count desc,
    updated_at desc,
    id desc
  )
  where status <> 'deleted';

create index if not exists idx_products_shop_likes_cursor
  on public.products (
    shop_id,
    favorites_count desc,
    catalog_rating_count desc,
    updated_at desc,
    id desc
  )
  where status <> 'deleted';

-- Upgrade get_shop_products_page with rating + likes fields & sort modes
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
  v_norm text := case when p_search is not null and btrim(p_search) <> '' then public.normalize_search_text(p_search) else null end;
  v_tsq tsquery := case when p_search is not null and btrim(p_search) <> '' then public.build_prefix_tsquery(p_search) else null end;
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

  if v_norm is not null and v_norm <> '' then
    if length(v_norm) >= 3 then
      where_sql := where_sql || ' and (($11 is not null and p.search_document @@ $11) or p.search_name_norm like ''%'' || $10 || ''%'' or p.search_name_norm % $10)';
    else
      where_sql := where_sql || ' and (($11 is not null and p.search_document @@ $11) or p.search_name_norm like ''%'' || $10 || ''%'')';
    end if;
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
    when 'rating_desc' then
      ordering := '(case when p.catalog_rating_count > 0 then p.catalog_rating_avg else 0::numeric end) desc, p.catalog_rating_count desc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and ((case when p.catalog_rating_count > 0 then p.catalog_rating_avg else 0::numeric end), p.catalog_rating_count, p.updated_at, p.id) < (($9->>''rating_eff'')::numeric, ($9->>''rating_count'')::int, ($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)';
      end if;
    when 'likes_desc' then
      ordering := 'p.favorites_count desc, p.catalog_rating_count desc, p.updated_at desc, p.id desc';
      if p_cursor is not null then
        where_sql := where_sql || ' and (p.favorites_count, p.catalog_rating_count, p.updated_at, p.id) < (($9->>''favorites_count'')::int, ($9->>''rating_count'')::int, ($9->>''updated_at'')::timestamptz, ($9->>''id'')::uuid)';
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
      select p.id, p.shop_id, p.category_id, p.name, p.name_en, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_title_en, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at, p.updated_at,
        p.catalog_rating_avg, p.catalog_rating_count, p.favorites_count,
        row_number() over (order by %s) ordinal
      from public.products p
      where %s
      order by %s
      limit greatest(1, least(coalesce($8, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal') || jsonb_build_object(
        'categories', case when c.name is not null then jsonb_build_object('name', c.name, 'name_en', c.name_en) else null end,
        'product_variants', coalesce(v.items, '[]'::jsonb),
        'product_images', coalesce(img.items, '[]'::jsonb),
        'cursor', jsonb_build_object(
          'id', p.id,
          'updated_at', p.updated_at,
          'price', p.price,
          'name', p.name,
          'rating_eff', case when p.catalog_rating_count > 0 then p.catalog_rating_avg else 0::numeric end,
          'rating_count', p.catalog_rating_count,
          'favorites_count', p.favorites_count,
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
    p_search, p_sort, p_limit, p_cursor, v_norm, v_tsq;

  return result;
end $$;

revoke all on function public.get_shop_products_page(text, uuid, numeric, numeric, text, text, text, integer, jsonb) from public;
grant execute on function public.get_shop_products_page(text, uuid, numeric, numeric, text, text, text, integer, jsonb) to authenticated;
