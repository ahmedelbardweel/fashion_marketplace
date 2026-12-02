-- =============================================================================
-- Migration 054: Professional Arabic & English Search Engine
-- =============================================================================
-- Upgrades search across Customer (Home, Catalog, Offers, Autocomplete),
-- Shop (Products & Offers), and Admin (Products):
-- 1) Arabic normalization: unifies أ/إ/آ/ٱ -> ا, ة -> ه, ى -> ي, strips tashkeel
--    & tatweel so "احمر" matches "أحمر" and "عبايه" matches "عباية".
-- 2) Prefix matching + fashion synonyms ("فس احم" -> "فستان أحمر", "شوز" <-> "حذاء").
-- 3) Typo tolerance via pg_trgm on normalized product names ("فستن" -> "فستان").
-- 4) Single denormalized weighted `search_document` tsvector (A: name, B: category
--    + shop, C: description + colors/sizes + offer_title) eliminating 3-way UNION
--    scans at query time.
-- 5) Relevance ranking when searching + fast `get_search_suggestions` RPC (<20ms).
--
-- Safe to re-run (fully idempotent) & lightweight for Free Tier storage.
-- =============================================================================
begin;

set local statement_timeout = '300s';

create extension if not exists pg_trgm;

-- 1) Arabic + English normalizer (pure immutable)
create or replace function public.normalize_search_text(p_input text)
returns text
language sql
immutable
strict
set search_path = public, pg_temp
as $$
  select btrim(
    regexp_replace(
      translate(
        regexp_replace(
          lower(p_input),
          '[\u064B-\u065F\u0670\u0640]',
          '',
          'g'
        ),
        'أإآٱةىؤئ',
        'ااااهيوي'
      ),
      '[^a-z0-9\u0621-\u064A]+',
      ' ',
      'g'
    )
  );
$$;

-- 2) Build prefix tsquery with common fashion synonyms (pure immutable)
create or replace function public.build_prefix_tsquery(p_raw text)
returns tsquery
language plpgsql
immutable
set search_path = public, pg_temp
as $$
declare
  v_norm text;
  v_tokens text[];
  v_tok text;
  v_alt text;
  v_parts text[] := '{}'::text[];
  v_group text;
begin
  if p_raw is null or btrim(p_raw) = '' then
    return null;
  end if;

  v_norm := public.normalize_search_text(p_raw);
  if v_norm is null or v_norm = '' then
    return null;
  end if;

  v_tokens := regexp_split_to_array(v_norm, '\s+');

  foreach v_tok in array v_tokens loop
    if v_tok is null or v_tok = '' then
      continue;
    end if;

    -- Strip leading Arabic definite article "ال" for extra recall when word >= 4 chars
    v_alt := case
      when length(v_tok) >= 4 and left(v_tok, 2) = 'ال' then substr(v_tok, 3)
      else null
    end;

    v_group := v_tok || ':*';
    if v_alt is not null and v_alt <> '' then
      v_group := v_group || ' | ' || v_alt || ':*';
    end if;

    -- Common fashion synonyms (normalized Arabic/English)
    case coalesce(v_alt, v_tok)
      when 'شوز', 'كوتشي', 'سنيكرز', 'حذاء', 'احذيه', 'بوت', 'shoes', 'sneakers' then
        v_group := v_group || ' | حذاء:* | احذيه:* | شوز:* | كوتشي:* | سنيكرز:* | بوت:*';
      when 'بنطلون', 'بنطال', 'جينز', 'سروال', 'pants', 'jeans' then
        v_group := v_group || ' | بنطال:* | بنطلون:* | جينز:* | سروال:*';
      when 'فستان', 'دريس', 'فساتين', 'dress' then
        v_group := v_group || ' | فستان:* | فساتين:* | دريس:*';
      when 'تيشيرت', 'تيشرت', 'بلوزه', 'قميص', 'توب', 'shirt', 'tshirt' then
        v_group := v_group || ' | تيشيرت:* | بلوزه:* | قميص:* | توب:*';
      when 'شنطه', 'حقيبه', 'حقائب', 'شنط', 'bag' then
        v_group := v_group || ' | حقيبه:* | حقائب:* | شنطه:* | شنط:*';
      when 'عبايه', 'عباءه', 'عبايات', 'abaya' then
        v_group := v_group || ' | عبايه:* | عباءه:* | عبايات:*';
      when 'جاكيت', 'معطف', 'كوت', 'بليزر', 'jacket', 'coat' then
        v_group := v_group || ' | جاكيت:* | معطف:* | بليزر:*';
      else
        null;
    end case;

    v_parts := array_append(v_parts, '(' || v_group || ')');
    exit when array_length(v_parts, 1) >= 6;
  end loop;

  if array_length(v_parts, 1) is null then
    return null;
  end if;

  return to_tsquery('simple', array_to_string(v_parts, ' & '));
exception
  when others then
    return plainto_tsquery('simple', coalesce(v_norm, ''));
end;
$$;

-- 3) Add compact denormalized search columns on `public.products`
alter table public.products
  add column if not exists search_name_norm text not null default '',
  add column if not exists search_document tsvector not null default ''::tsvector;

-- Helper to build weighted tsvector for one product
create or replace function public.compute_product_search_document(
  p_product_id uuid,
  p_name text,
  p_description text,
  p_offer_title text,
  p_category_id uuid,
  p_shop_id uuid
) returns tsvector
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_cat_name text;
  v_shop_name text;
  v_variants_text text;
begin
  if p_category_id is not null then
    select name into v_cat_name from public.categories where id = p_category_id;
  end if;

  if p_shop_id is not null then
    select name into v_shop_name from public.shops where id = p_shop_id;
  end if;

  if p_product_id is not null then
    select string_agg(coalesce(color, '') || ' ' || coalesce(size, ''), ' ')
    into v_variants_text
    from public.product_variants
    where product_id = p_product_id and is_active = true;
  end if;

  return
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(p_name, '')), '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(v_cat_name, '') || ' ' || coalesce(v_shop_name, '')), '')), 'B') ||
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(p_offer_title, '') || ' ' || coalesce(v_variants_text, '') || ' ' || left(coalesce(p_description, ''), 300)), '')), 'C');
end;
$$;

revoke all on function public.compute_product_search_document(uuid, text, text, text, uuid, uuid) from public, anon, authenticated;

-- Trigger on `products` to maintain search_name_norm & search_document
create or replace function public.sync_product_search_columns()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  new.search_name_norm := coalesce(public.normalize_search_text(coalesce(new.name, '')), '');
  new.search_document := public.compute_product_search_document(
    new.id,
    new.name,
    new.description,
    new.offer_title,
    new.category_id,
    new.shop_id
  );
  return new;
end;
$$;

revoke all on function public.sync_product_search_columns() from public, anon, authenticated;

drop trigger if exists trg_sync_product_search_columns on public.products;
create trigger trg_sync_product_search_columns
before insert or update of name, description, offer_title, category_id, shop_id
on public.products
for each row execute function public.sync_product_search_columns();

-- Trigger on `product_variants` so color/size changes update product search_document
create or replace function public.sync_product_search_on_variant()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pid uuid := case when tg_op = 'DELETE' then old.product_id else new.product_id end;
begin
  if v_pid is not null then
    update public.products p
    set search_document = public.compute_product_search_document(
      p.id, p.name, p.description, p.offer_title, p.category_id, p.shop_id
    )
    where p.id = v_pid;
  end if;
  return null;
end;
$$;

revoke all on function public.sync_product_search_on_variant() from public, anon, authenticated;

drop trigger if exists trg_sync_product_search_on_variant on public.product_variants;
create trigger trg_sync_product_search_on_variant
after insert or update of color, size, is_active or delete
on public.product_variants
for each row execute function public.sync_product_search_on_variant();

-- Backfill existing products in one fast set-based update (bypassing unrelated user triggers safely)
drop trigger if exists trg_sync_product_search_columns on public.products;

update public.products p
set
  search_name_norm = coalesce(public.normalize_search_text(coalesce(p.name, '')), ''),
  search_document =
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(p.name, '')), '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(c.name, '') || ' ' || coalesce(s.name, '')), '')), 'B') ||
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(p.offer_title, '') || ' ' || coalesce(v.vtext, '') || ' ' || left(coalesce(p.description, ''), 300)), '')), 'C')
from public.products p2
left join public.categories c on c.id = p2.category_id
left join public.shops s on s.id = p2.shop_id
left join (
  select product_id, string_agg(coalesce(color, '') || ' ' || coalesce(size, ''), ' ') as vtext
  from public.product_variants
  where is_active = true
  group by product_id
) v on v.product_id = p2.id
where p.id = p2.id;

create trigger trg_sync_product_search_columns
before insert or update of name, description, offer_title, category_id, shop_id
on public.products
for each row execute function public.sync_product_search_columns();

-- Drop redundant old search indexes to save disk space, then create unified fast indexes
drop index if exists public.idx_catalog_search;
drop index if exists public.idx_catalog_variant_search;
drop index if exists public.idx_catalog_shop_search;

create index if not exists idx_products_search_doc
  on public.products using gin (search_document)
  where status <> 'deleted';

create index if not exists idx_products_search_name_trgm
  on public.products using gin (search_name_norm gin_trgm_ops)
  where status <> 'deleted';

-- 4) Fast Autocomplete RPC: `get_search_suggestions` (<20ms)
create or replace function public.get_search_suggestions(
  p_query text,
  p_limit integer default 6
) returns jsonb
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $$
declare
  v_norm text := coalesce(public.normalize_search_text(coalesce(p_query, '')), '');
  v_tsq tsquery := public.build_prefix_tsquery(p_query);
  v_lim integer := greatest(1, least(coalesce(p_limit, 6), 12));
  v_categories jsonb := '[]'::jsonb;
  v_shops jsonb := '[]'::jsonb;
  v_products jsonb := '[]'::jsonb;
begin
  if length(v_norm) < 2 then
    return jsonb_build_object(
      'categories', '[]'::jsonb,
      'shops', '[]'::jsonb,
      'products', '[]'::jsonb
    );
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name)), '[]'::jsonb)
  into v_categories
  from (
    select id, name
    from public.categories
    where is_active = true
      and public.normalize_search_text(name) like '%' || v_norm || '%'
    order by (public.normalize_search_text(name) like v_norm || '%') desc, sort_order asc, name asc
    limit 3
  ) c;

  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'logo_path', s.logo_path)), '[]'::jsonb)
  into v_shops
  from (
    select id, name, logo_path
    from public.shops
    where status = 'approved'
      and public.normalize_search_text(name) like '%' || v_norm || '%'
    order by (public.normalize_search_text(name) like v_norm || '%') desc, name asc
    limit 3
  ) s;

  with matched as (
    select
      p.id,
      p.name,
      p.price,
      p.discount_percent,
      c.name as category_name,
      (
        (case when p.search_name_norm like v_norm || '%' then 3.0 else 0.0 end) +
        (case when v_tsq is not null then ts_rank_cd(p.search_document, v_tsq) * 2.0 else 0.0 end) +
        similarity(p.search_name_norm, v_norm)
      ) as score,
      p.created_at
    from public.products p
    left join public.categories c on c.id = p.category_id
    where p.status = 'published'
      and (
        (v_tsq is not null and p.search_document @@ v_tsq)
        or p.search_name_norm like '%' || v_norm || '%'
        or (length(v_norm) >= 3 and p.search_name_norm % v_norm)
      )
    order by score desc, p.created_at desc
    limit v_lim
  )
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', m.id,
      'name', m.name,
      'price', m.price,
      'discount_percent', m.discount_percent,
      'category_name', m.category_name,
      'cover_image', img.file_path
    ) order by m.score desc, m.created_at desc
  ), '[]'::jsonb)
  into v_products
  from matched m
  left join lateral (
    select coalesce(i.thumbnail_path, public.catalog_thumbnail_url(i.file_path)) file_path
    from public.product_images i
    where i.product_id = m.id and i.kind <> '3d_model'
    order by case when i.kind = 'gallery' then 0 else 1 end, i.sort_order, i.id
    limit 1
  ) img on true;

  return jsonb_build_object(
    'categories', v_categories,
    'shops', v_shops,
    'products', v_products
  );
end;
$$;

revoke all on function public.get_search_suggestions(text, integer) from public;
grant execute on function public.get_search_suggestions(text, integer) to anon, authenticated;

-- 5) Upgrade `get_catalog_page` with normalized Arabic/prefix/fuzzy search + relevance ranking
create or replace function public.get_catalog_page(
  p_category_ids uuid[] default null, p_shop_id uuid default null,
  p_search text default null, p_min_price numeric default null,
  p_max_price numeric default null, p_color text default null, p_size text default null,
  p_in_stock_only boolean default false, p_min_rating numeric default null,
  p_sort text default 'newest', p_limit integer default 18, p_cursor jsonb default null
) returns jsonb language plpgsql stable security invoker
set search_path = public, pg_temp as $$
declare
  v_norm text := case when p_search is not null and btrim(p_search) <> '' then public.normalize_search_text(p_search) else null end;
  v_tsq tsquery := case when p_search is not null and btrim(p_search) <> '' then public.build_prefix_tsquery(p_search) else null end;
  v_has_search boolean := (v_norm is not null and v_norm <> '');
  ordering text;
  rank_expr text := '0::numeric';
  where_sql text := 'p.status = ''published''';
  result jsonb;
begin
  if p_category_ids is not null and cardinality(p_category_ids) = 1 then
    where_sql := where_sql || ' and p.category_id = $1[1]';
  elsif p_category_ids is not null and cardinality(p_category_ids) > 1 then
    where_sql := where_sql || ' and p.category_id = any($1)';
  end if;

  if p_shop_id is not null then
    where_sql := where_sql || ' and p.shop_id = $2';
  end if;

  if v_has_search then
    if length(v_norm) >= 3 then
      where_sql := where_sql || ' and (($14 is not null and p.search_document @@ $14) or p.search_name_norm like ''%'' || $13 || ''%'' or p.search_name_norm % $13)';
    else
      where_sql := where_sql || ' and (($14 is not null and p.search_document @@ $14) or p.search_name_norm like ''%'' || $13 || ''%'')';
    end if;
    rank_expr := 'round(((case when p.search_name_norm like $13 || ''%'' then 3.0 else 0.0 end) + (case when $14 is not null then ts_rank_cd(p.search_document, $14) * 2.0 else 0.0 end) + similarity(p.search_name_norm, $13))::numeric, 4)';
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
      if v_has_search then
        ordering := 'search_rank desc, p.created_at desc, p.id desc';
        if p_cursor is not null then
          where_sql := where_sql || ' and (' || rank_expr || ', p.created_at, p.id) < (coalesce(($12->>''rank'')::numeric, 0), ($12->>''created_at'')::timestamptz, ($12->>''id'')::uuid)';
        end if;
      else
        ordering := 'p.created_at desc, p.id desc';
        if p_cursor is not null then
          where_sql := where_sql || ' and (p.created_at, p.id) < (($12->>''created_at'')::timestamptz, ($12->>''id'')::uuid)';
        end if;
      end if;
    else raise exception 'Unsupported catalog sort' using errcode = '22023';
  end case;

  execute format($query$
    with candidates as materialized (
      select p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at,
        p.catalog_rating_avg rating_avg, p.catalog_rating_count rating_count,
        %s as search_rank,
        row_number() over (order by %s) ordinal
      from public.products p
      where %s
      order by %s limit greatest(1, least(coalesce($10, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal' - 'search_rank') || jsonb_build_object(
        'shop_name', s.name, 'category_name', c.name,
        'cover_image', img.file_path,
        'total_stock', coalesce(v.total_stock, 0),
        'available_colors', coalesce(v.colors, '{}'::text[]),
        'available_sizes', coalesce(v.sizes, '{}'::text[]),
        'is_favorite', exists(select 1 from public.favorites f where f.customer_id = (select auth.uid()) and f.product_id = p.id),
        'cursor', jsonb_build_object('id', p.id, 'created_at', p.created_at,
          'price', p.price, 'name', p.name, 'rating_avg', p.rating_avg,
          'rating_count', p.rating_count, 'rank', p.search_rank, 'sort', $11)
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
  $query$, rank_expr, replace(ordering, 'search_rank', rank_expr), where_sql, ordering)
  into result using p_category_ids, p_shop_id, p_search, p_min_price, p_max_price,
    p_color, p_size, p_in_stock_only, p_min_rating, p_limit, p_sort, p_cursor, v_norm, v_tsq;
  return result;
end $$;

revoke all on function public.get_catalog_page(uuid[], uuid, text, numeric, numeric, text, text, boolean, numeric, text, integer, jsonb) from public;
grant execute on function public.get_catalog_page(uuid[], uuid, text, numeric, numeric, text, text, boolean, numeric, text, integer, jsonb) to anon, authenticated;

-- 6) Upgrade `get_offers_page` with normalized Arabic/prefix/fuzzy search
create or replace function public.get_offers_page(
  p_category_ids uuid[] default null,
  p_search text default null,
  p_limit integer default 18,
  p_cursor jsonb default null
) returns jsonb
language plpgsql stable security invoker
set search_path = public, pg_temp as $$
declare
  v_norm text := case when p_search is not null and btrim(p_search) <> '' then public.normalize_search_text(p_search) else null end;
  v_tsq tsquery := case when p_search is not null and btrim(p_search) <> '' then public.build_prefix_tsquery(p_search) else null end;
  where_sql text := 'p.status = ''published'' and p.discount_percent > 0 and (p.offer_starts_at is null or p.offer_starts_at <= now()) and (p.offer_ends_at is null or p.offer_ends_at > now())';
  result jsonb;
begin
  if p_category_ids is not null and cardinality(p_category_ids) = 1 then
    where_sql := where_sql || ' and p.category_id = $1[1]';
  elsif p_category_ids is not null and cardinality(p_category_ids) > 1 then
    where_sql := where_sql || ' and p.category_id = any($1)';
  end if;

  if v_norm is not null and v_norm <> '' then
    if length(v_norm) >= 3 then
      where_sql := where_sql || ' and (($6 is not null and p.search_document @@ $6) or p.search_name_norm like ''%'' || $5 || ''%'' or p.search_name_norm % $5)';
    else
      where_sql := where_sql || ' and (($6 is not null and p.search_document @@ $6) or p.search_name_norm like ''%'' || $5 || ''%'')';
    end if;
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
  into result using p_category_ids, p_search, p_limit, p_cursor, v_norm, v_tsq;

  return result;
end $$;

revoke all on function public.get_offers_page(uuid[], text, integer, jsonb) from public;
grant execute on function public.get_offers_page(uuid[], text, integer, jsonb) to anon, authenticated;

-- 7) Upgrade `get_shop_products_page` with normalized Arabic/prefix/fuzzy search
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
    p_search, p_sort, p_limit, p_cursor, v_norm, v_tsq;

  return result;
end $$;

revoke all on function public.get_shop_products_page(text, uuid, numeric, numeric, text, text, text, integer, jsonb) from public;
grant execute on function public.get_shop_products_page(text, uuid, numeric, numeric, text, text, text, integer, jsonb) to authenticated;

-- 8) Upgrade `get_admin_products_page` with normalized Arabic/prefix/fuzzy search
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
  v_norm text := case when p_search is not null and btrim(p_search) <> '' then public.normalize_search_text(p_search) else null end;
  v_tsq tsquery := case when p_search is not null and btrim(p_search) <> '' then public.build_prefix_tsquery(p_search) else null end;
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

  if v_norm is not null and v_norm <> '' then
    if length(v_norm) >= 3 then
      where_sql := where_sql || ' and (($11 is not null and p.search_document @@ $11) or p.search_name_norm like ''%'' || $10 || ''%'' or p.search_name_norm % $10)';
    else
      where_sql := where_sql || ' and (($11 is not null and p.search_document @@ $11) or p.search_name_norm like ''%'' || $10 || ''%'')';
    end if;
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
    p_search, p_sort, p_limit, p_cursor, v_norm, v_tsq;

  return result;
end $$;

revoke all on function public.get_admin_products_page(text, uuid, uuid, numeric, numeric, text, text, integer, jsonb) from public;
grant execute on function public.get_admin_products_page(text, uuid, uuid, numeric, numeric, text, text, integer, jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
