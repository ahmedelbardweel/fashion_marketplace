-- Versioned, bounded catalog API. Apply on staging and measure before production.
begin;

alter table public.product_images add column if not exists thumbnail_path text;

create or replace function public.catalog_thumbnail_url(original text) returns text
language sql immutable set search_path = public, pg_temp as $thumbnail$
  select case when original ~ '/gallery/thumb-v1-(jpg|png)_[^/?]+[.](jpg|jpeg|png)$'
    then original || '.thumb.' || substring(original from '/gallery/thumb-v1-(jpg|png)_')
    else original end;
$thumbnail$;

alter table public.products
  add column if not exists catalog_rating_avg numeric not null default 5,
  add column if not exists catalog_rating_count integer not null default 0,
  add column if not exists catalog_search tsvector generated always as (
    to_tsvector('simple'::regconfig,
      coalesce(name, '') || ' ' || coalesce(description, '') || ' ' || coalesce(details::text, ''))
  ) stored;

drop trigger if exists protect_catalog_ratings on public.products;

update public.products p set catalog_rating_avg = r.avg, catalog_rating_count = r.cnt
from (select product_id, round(avg(rating)::numeric, 2) avg, count(*)::int cnt
      from public.product_reviews group by product_id) r
where p.id = r.product_id;

-- Owners may edit products, but cannot forge review summaries through REST.
create or replace function public.protect_catalog_ratings() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    new.catalog_rating_avg := 5;
    new.catalog_rating_count := 0;
  elsif pg_trigger_depth() = 1 then
    new.catalog_rating_avg := old.catalog_rating_avg;
    new.catalog_rating_count := old.catalog_rating_count;
  end if;
  return new;
end $$;
drop trigger if exists protect_catalog_ratings on public.products;
create trigger protect_catalog_ratings before insert or update of catalog_rating_avg, catalog_rating_count
on public.products for each row execute function public.protect_catalog_ratings();

create or replace function public.refresh_catalog_ratings() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare target uuid;
begin
  -- Consistent lock order for reviews moved between products.
  for target in select distinct id from unnest(array[
    case when tg_op <> 'INSERT' then old.product_id end,
    case when tg_op <> 'DELETE' then new.product_id end
  ]) id where id is not null order by id loop
    perform 1 from public.products where id = target for update;
    update public.products p set
      catalog_rating_avg = r.avg, catalog_rating_count = r.cnt
    from (select coalesce(round(avg(rating)::numeric, 2), 5) avg, count(*)::int cnt
          from public.product_reviews where product_id = target) r
    where p.id = target;
  end loop;
  return null;
end $$;
revoke all on function public.refresh_catalog_ratings() from public;
drop trigger if exists refresh_catalog_ratings on public.product_reviews;
create trigger refresh_catalog_ratings after insert or update or delete
on public.product_reviews for each row execute function public.refresh_catalog_ratings();

create index if not exists idx_catalog_newest on public.products(created_at desc, id desc) where status = 'published';
create index if not exists idx_catalog_category on public.products(category_id, created_at desc, id desc) where status = 'published';
create index if not exists idx_catalog_shop on public.products(shop_id, created_at desc, id desc) where status = 'published';
create index if not exists idx_catalog_price on public.products(price, id) where status = 'published';
create index if not exists idx_catalog_name on public.products(name, id) where status = 'published';
create index if not exists idx_catalog_rating on public.products(catalog_rating_avg desc, catalog_rating_count desc, id desc) where status = 'published';
create index if not exists idx_catalog_search on public.products using gin(catalog_search) where status = 'published';
create index if not exists idx_catalog_variant_search on public.product_variants
  using gin(to_tsvector('simple'::regconfig, coalesce(color, '') || ' ' || coalesce(size, ''))) where is_active;
create index if not exists idx_catalog_shop_search on public.shops
  using gin(to_tsvector('simple'::regconfig, coalesce(name, '')));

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
  seek text := '';
  result jsonb;
begin
  -- SQL fragments are selected from constants; all user values stay parameters.
  case p_sort
    when 'price_asc' then
      ordering := 'p.price asc, p.id asc';
      if p_cursor is not null then seek := ' and (p.price, p.id) > (($12->>''price'')::numeric, ($12->>''id'')::uuid)'; end if;
    when 'price_desc' then
      ordering := 'p.price desc, p.id desc';
      if p_cursor is not null then seek := ' and (p.price, p.id) < (($12->>''price'')::numeric, ($12->>''id'')::uuid)'; end if;
    when 'name_asc' then
      ordering := 'p.name asc, p.id asc';
      if p_cursor is not null then seek := ' and (p.name, p.id) > ($12->>''name'', ($12->>''id'')::uuid)'; end if;
    when 'rating_desc' then
      ordering := 'p.catalog_rating_avg desc, p.catalog_rating_count desc, p.id desc';
      if p_cursor is not null then seek := ' and (p.catalog_rating_avg, p.catalog_rating_count, p.id) < (($12->>''rating_avg'')::numeric, ($12->>''rating_count'')::int, ($12->>''id'')::uuid)'; end if;
    when 'newest' then
      ordering := 'p.created_at desc, p.id desc';
      if p_cursor is not null then seek := ' and (p.created_at, p.id) < (($12->>''created_at'')::timestamptz, ($12->>''id'')::uuid)'; end if;
    else raise exception 'Unsupported catalog sort' using errcode = '22023';
  end case;
  if p_cursor is not null and (p_cursor->>'id' is null or p_cursor->>'sort' is distinct from p_sort) then
    raise exception 'Invalid catalog cursor' using errcode = '22023';
  end if;

  execute format($query$
    with candidates as materialized (
      select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at,
        p.catalog_rating_avg rating_avg, p.catalog_rating_count rating_count,
        row_number() over (order by %s) ordinal
      from public.products p
      where p.status = 'published'
        and ($1 is null or cardinality($1) = 0 or p.category_id = any($1))
        and ($2 is null or p.shop_id = $2)
        and ($3 is null or btrim($3) = '' or p.id in (
          select id from public.products where status = 'published'
            and catalog_search @@ websearch_to_tsquery('simple', $3)
          union
          select v.product_id from public.product_variants v where v.is_active
            and to_tsvector('simple', coalesce(v.color, '') || ' ' || coalesce(v.size, '')) @@ websearch_to_tsquery('simple', $3)
          union
          select sp.id from public.products sp join public.shops s on s.id = sp.shop_id
            where sp.status = 'published' and to_tsvector('simple', coalesce(s.name, '')) @@ websearch_to_tsquery('simple', $3)
        ))
        and ($4 is null or p.price >= $4) and ($5 is null or p.price <= $5)
        and ($6 is null or btrim($6) = '' or exists (
          select 1 from public.product_variants v where v.product_id = p.id
            and v.is_active and v.stock > 0 and lower(btrim(v.color)) = lower(btrim($6))))
        and ($7 is null or btrim($7) = '' or exists (
          select 1 from public.product_variants v where v.product_id = p.id
            and v.is_active and v.stock > 0 and lower(btrim(v.size)) = lower(btrim($7))))
        and (not coalesce($8, false) or exists (
          select 1 from public.product_variants v where v.product_id = p.id and v.is_active and v.stock > 0))
        and ($9 is null or (p.catalog_rating_count > 0 and p.catalog_rating_avg >= $9))
        %s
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
  $query$, ordering, seek, ordering)
  into result using p_category_ids, p_shop_id, p_search, p_min_price, p_max_price,
    p_color, p_size, p_in_stock_only, p_min_rating, p_limit, p_sort, p_cursor;
  return result;
end $$;
revoke all on function public.get_catalog_page(uuid[], uuid, text, numeric, numeric, text, text, boolean, numeric, text, integer, jsonb) from public;
grant execute on function public.get_catalog_page(uuid[], uuid, text, numeric, numeric, text, text, boolean, numeric, text, integer, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
