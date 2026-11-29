-- ============================================================================
-- Migration 043: 100,000+ Product Catalog Performance Engine (O(LIMIT) Lateral Joins)
-- ============================================================================
-- Fixes PostgreSQL `57014` (statement timeout) on catalogs with 100,000+ products
-- by pushing `ORDER BY` + `LIMIT/OFFSET` into the indexed `candidate_products` CTE
-- BEFORE running `LATERAL` joins on `product_images`, `product_variants`, and
-- `product_reviews`. Thus lateral aggregations run on ONLY 16 rows instead of 100,000!
-- ============================================================================

-- 1) Additional composite indexes for O(1) index scans on 100k+ products
create index if not exists idx_products_status_price_created_at
  on public.products (status, price, created_at desc);

create index if not exists idx_products_status_name_created_at
  on public.products (status, name, created_at desc);

create index if not exists idx_products_shop_status
  on public.products (shop_id, status);

create index if not exists idx_product_variants_active_color
  on public.product_variants (product_id, lower(trim(color)))
  where is_active = true and stock > 0;

create index if not exists idx_product_variants_active_size
  on public.product_variants (product_id, lower(trim(size)))
  where is_active = true and stock > 0;

-- 2) Rewritten `get_products_feed_lite` with index-first pagination
create or replace function public.get_products_feed_lite(
  p_category_ids uuid[] default null,
  p_shop_id uuid default null,
  p_min_price numeric default null,
  p_max_price numeric default null,
  p_color text default null,
  p_size text default null,
  p_in_stock_only boolean default false,
  p_min_rating numeric default null,
  p_sort text default 'newest',
  p_exclude_product_id uuid default null,
  p_limit int default 16,
  p_offset int default 0
)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  with current_uid as (
    select auth.uid() as uid
  ),
  candidate_products as (
    select
      p.id,
      p.shop_id,
      p.category_id,
      p.name,
      p.price,
      p.original_price,
      coalesce(p.discount_amount, 0) as discount_amount,
      coalesce(p.discount_percent, 0) as discount_percent,
      p.offer_title,
      p.offer_starts_at,
      p.offer_ends_at,
      p.status::text as status,
      p.created_at
    from public.products p
    where p.status = 'published'
      and (p_exclude_product_id is null or p.id <> p_exclude_product_id)
      and (p_shop_id is null or p.shop_id = p_shop_id)
      and (
        p_category_ids is null
        or cardinality(p_category_ids) = 0
        or p.category_id = any(p_category_ids)
      )
      and (p_min_price is null or p.price >= p_min_price)
      and (p_max_price is null or p.price <= p_max_price)
      and (
        not coalesce(p_in_stock_only, false)
        or exists (
          select 1
          from public.product_variants pv
          where pv.product_id = p.id
            and pv.is_active = true
            and pv.stock > 0
        )
      )
      and (
        p_color is null
        or trim(p_color) = ''
        or exists (
          select 1
          from public.product_variants pv
          where pv.product_id = p.id
            and pv.is_active = true
            and pv.stock > 0
            and lower(trim(pv.color)) = lower(trim(p_color))
        )
      )
      and (
        p_size is null
        or trim(p_size) = ''
        or exists (
          select 1
          from public.product_variants pv
          where pv.product_id = p.id
            and pv.is_active = true
            and pv.stock > 0
            and lower(trim(pv.size)) = lower(trim(p_size))
        )
      )
      and (
        p_min_rating is null
        or exists (
          select 1
          from public.product_reviews pr
          where pr.product_id = p.id
          group by pr.product_id
          having avg(pr.rating) >= p_min_rating
        )
      )
    order by
      case when p_sort = 'price_asc' then p.price end asc nulls last,
      case when p_sort = 'price_desc' then p.price end desc nulls last,
      case when p_sort = 'name_asc' then p.name end asc nulls last,
      case when p_sort = 'discount_desc' then coalesce(p.discount_percent, 0) end desc nulls last,
      p.created_at desc
    limit greatest(1, least(coalesce(p_limit, 16), 100))
    offset greatest(0, coalesce(p_offset, 0))
  ),
  enriched as (
    select
      p.id,
      p.shop_id,
      coalesce(s.name, 'متجر') as shop_name,
      p.category_id,
      c.name as category_name,
      p.name,
      p.price,
      p.original_price,
      p.discount_amount,
      p.discount_percent,
      p.offer_title,
      p.offer_starts_at,
      p.offer_ends_at,
      p.status,
      p.created_at,
      img.file_path as cover_image,
      coalesce(v.total_stock, 0)::int as total_stock,
      coalesce(v.available_colors, '{}'::text[]) as available_colors,
      coalesce(v.available_sizes, '{}'::text[]) as available_sizes,
      coalesce(r.rating_avg, 5.0)::double precision as rating_avg,
      coalesce(r.rating_count, 0)::int as rating_count,
      case
        when (select uid from current_uid) is null then false
        else exists (
          select 1
          from public.favorites f
          where f.customer_id = (select uid from current_uid)
            and f.product_id = p.id
        )
      end as is_favorite
    from candidate_products p
    left join public.shops s on s.id = p.shop_id
    left join public.categories c on c.id = p.category_id
    left join lateral (
      select pi.file_path
      from public.product_images pi
      where pi.product_id = p.id
      order by
        case when pi.kind = 'gallery' then 0 else 1 end asc,
        pi.sort_order asc
      limit 1
    ) img on true
    left join lateral (
      select
        coalesce(sum(pv.stock), 0) as total_stock,
        coalesce(
          array_agg(distinct pv.color) filter (where pv.stock > 0 and pv.color is not null and pv.color <> ''),
          '{}'::text[]
        ) as available_colors,
        coalesce(
          array_agg(distinct pv.size) filter (where pv.stock > 0 and pv.size is not null and pv.size <> ''),
          '{}'::text[]
        ) as available_sizes
      from public.product_variants pv
      where pv.product_id = p.id
        and pv.is_active = true
    ) v on true
    left join lateral (
      select
        round(avg(pr.rating)::numeric, 2) as rating_avg,
        count(*)::int as rating_count
      from public.product_reviews pr
      where pr.product_id = p.id
    ) r on true
    order by
      case when p_sort = 'price_asc' then p.price end asc nulls last,
      case when p_sort = 'price_desc' then p.price end desc nulls last,
      case when p_sort = 'name_asc' then p.name end asc nulls last,
      case when p_sort = 'rating_desc' then coalesce(r.rating_avg, 5.0) end desc nulls last,
      case when p_sort = 'discount_desc' then p.discount_percent end desc nulls last,
      p.created_at desc
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', id,
        'shop_id', shop_id,
        'shop_name', shop_name,
        'category_id', category_id,
        'category_name', category_name,
        'name', name,
        'price', price,
        'original_price', original_price,
        'discount_amount', discount_amount,
        'discount_percent', discount_percent,
        'offer_title', offer_title,
        'offer_starts_at', offer_starts_at,
        'offer_ends_at', offer_ends_at,
        'status', status,
        'cover_image', cover_image,
        'total_stock', total_stock,
        'available_colors', available_colors,
        'available_sizes', available_sizes,
        'rating_avg', rating_avg,
        'rating_count', rating_count,
        'is_favorite', is_favorite
      )
    ),
    '[]'::jsonb
  )
  from enriched;
$$;

-- 3) Rewritten `get_home_bootstrap` using single grouped shop count instead of correlated subqueries
create or replace function public.get_home_bootstrap(
  p_products_limit int default 16
)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  with shop_counts as (
    select p.shop_id, count(*)::int as cnt
    from public.products p
    where p.status = 'published'
    group by p.shop_id
  )
  select jsonb_build_object(
    'banners', coalesce((
      select jsonb_agg(to_jsonb(b) order by b.sort_order asc, b.updated_at desc)
      from public.banners b
      where b.is_active = true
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
      left join shop_counts sc on sc.shop_id = s.id
      where s.status = 'approved'
    ), '[]'::jsonb),
    'products', public.get_products_feed_lite(
      p_limit => greatest(1, least(coalesce(p_products_limit, 16), 50)),
      p_offset => 0
    ),
    'favorite_ids', coalesce((
      select jsonb_agg(f.product_id)
      from public.favorites f
      where auth.uid() is not null and f.customer_id = auth.uid()
    ), '[]'::jsonb)
  );
$$;

grant execute on function public.get_products_feed_lite(
  uuid[], uuid, numeric, numeric, text, text, boolean, numeric, text, uuid, int, int
) to anon, authenticated;

grant execute on function public.get_home_bootstrap(int) to anon, authenticated;
