-- ============================================================================
-- Migration 055: Server-Side Visual Search Index & Similarity RPC
-- ============================================================================
-- Adds a compact 40-float visual signature + dominant color & fabric pattern
-- columns to `public.products` (~180 bytes/product, Free Plan friendly),
-- a secure shop/admin update RPC, and `get_visual_search_page` which searches
-- the entire published catalog in milliseconds without downloading hundreds
-- of images to the customer's device.
-- ============================================================================

-- 1) Lightweight visual columns on `public.products`
alter table public.products
  add column if not exists visual_primary_color text,
  add column if not exists visual_secondary_colors text[],
  add column if not exists visual_pattern text,
  add column if not exists visual_signature real[];

create index if not exists idx_products_visual_primary_color
  on public.products (visual_primary_color, created_at desc)
  where status = 'published' and visual_primary_color is not null;

-- 2) Fast L2-normalized dot product (exact cosine similarity in 0..1)
create or replace function public.visual_cosine_sim(a real[], b real[])
returns double precision
language plpgsql
immutable
strict
set search_path = public, pg_temp
as $$
declare
  n integer := array_length(a, 1);
  m integer := array_length(b, 1);
  s double precision := 0.0;
  i integer;
begin
  if n is null or m is null or n <> m or n = 0 then
    return 0.0;
  end if;
  for i in 1..n loop
    s := s + (a[i]::double precision * b[i]::double precision);
  end loop;
  if s < 0.0 then
    return 0.0;
  elsif s > 1.0 then
    return 1.0;
  end if;
  return s;
end;
$$;

revoke all on function public.visual_cosine_sim(real[], real[]) from public;
grant execute on function public.visual_cosine_sim(real[], real[]) to anon, authenticated;

-- 3) Secure RPC for shops/admins to persist a product's computed visual signature
create or replace function public.update_product_visual_signature(
  p_product_id uuid,
  p_primary_color text,
  p_secondary_colors text[] default '{}',
  p_pattern text default 'plain',
  p_signature real[] default null
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := (select auth.uid());
  v_allowed boolean := false;
  v_clean_pattern text := case
    when p_pattern in ('plain', 'striped', 'patterned') then p_pattern
    else 'plain'
  end;
begin
  if v_uid is null or p_product_id is null then
    raise exception 'Unauthorized' using errcode = '42501';
  end if;

  if p_signature is not null and array_length(p_signature, 1) <> 40 then
    raise exception 'Visual signature must have 40 elements' using errcode = '22023';
  end if;

  select exists (
    select 1
    from public.products p
    join public.shops s on s.id = p.shop_id
    where p.id = p_product_id and s.owner_id = v_uid
  ) or exists (
    select 1
    from public.profiles pr
    where pr.id = v_uid and pr.role = 'admin'
  )
  into v_allowed;

  if not v_allowed then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  update public.products
  set
    visual_primary_color = nullif(btrim(coalesce(p_primary_color, '')), ''),
    visual_secondary_colors = coalesce(p_secondary_colors, '{}'::text[]),
    visual_pattern = v_clean_pattern,
    visual_signature = p_signature
  where id = p_product_id;
end;
$$;

revoke all on function public.update_product_visual_signature(uuid, text, text[], text, real[]) from public, anon;
grant execute on function public.update_product_visual_signature(uuid, text, text[], text, real[]) to authenticated;

-- 4) Fast full-catalog Visual Search RPC (`get_visual_search_page`)
create or replace function public.get_visual_search_page(
  p_primary_color text default null,
  p_secondary_colors text[] default '{}',
  p_garment_keyword text default null,
  p_pattern text default null,
  p_vector real[] default null,
  p_category_ids uuid[] default null,
  p_shop_id uuid default null,
  p_min_price numeric default null,
  p_max_price numeric default null,
  p_size text default null,
  p_in_stock_only boolean default false,
  p_min_rating numeric default null,
  p_limit integer default 24
) returns jsonb
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $$
declare
  v_color text := nullif(btrim(coalesce(p_primary_color, '')), '');
  v_color_norm text := case when v_color is not null then public.normalize_search_text(v_color) else null end;
  v_garment text := nullif(btrim(coalesce(p_garment_keyword, '')), '');
  v_garment_tsq tsquery := case when v_garment is not null then public.build_prefix_tsquery(v_garment) else null end;
  v_color_tsq tsquery := case when v_color is not null then public.build_prefix_tsquery(v_color) else null end;
  v_has_vec boolean := (p_vector is not null and array_length(p_vector, 1) = 40);
  v_lim integer := greatest(1, least(coalesce(p_limit, 24), 60));
  v_result jsonb;
begin
  with pool as materialized (
    -- Fast indexed candidate pool (up to 400 relevant items across entire catalog)
    select
      p.id, p.shop_id, p.category_id, p.name, p.price, p.original_price,
      p.discount_amount, p.discount_percent, p.offer_title, p.offer_starts_at,
      p.offer_ends_at, p.status, p.created_at,
      p.catalog_rating_avg as rating_avg,
      p.catalog_rating_count as rating_count,
      p.visual_primary_color,
      p.visual_secondary_colors,
      p.visual_pattern,
      p.visual_signature,
      (v_garment_tsq is not null and p.search_document @@ v_garment_tsq) as garment_hit,
      (v_color_tsq is not null and p.search_document @@ v_color_tsq) as color_doc_hit,
      (v_color is not null and p.visual_primary_color = v_color) as exact_visual_color_hit,
      (
        v_color_norm is not null and exists (
          select 1 from public.product_variants pv
          where pv.product_id = p.id
            and pv.is_active
            and public.normalize_search_text(coalesce(pv.color, '')) = v_color_norm
        )
      ) as variant_color_hit
    from public.products p
    where p.status = 'published'
      and (p_category_ids is null or cardinality(p_category_ids) = 0 or p.category_id = any(p_category_ids))
      and (p_shop_id is null or p.shop_id = p_shop_id)
      and (p_min_price is null or p.price >= p_min_price)
      and (p_max_price is null or p.price <= p_max_price)
      and (
        p_size is null or btrim(p_size) = '' or exists (
          select 1 from public.product_variants pv
          where pv.product_id = p.id and pv.is_active and pv.stock > 0
            and lower(btrim(pv.size)) = lower(btrim(p_size))
        )
      )
      and (
        not coalesce(p_in_stock_only, false) or exists (
          select 1 from public.product_variants pv
          where pv.product_id = p.id and pv.is_active and pv.stock > 0
        )
      )
      and (
        p_min_rating is null or (p.catalog_rating_count > 0 and p.catalog_rating_avg >= p_min_rating)
      )
      and (
        -- Narrow via indexes first whenever color, garment, or indexed visual signature exists
        (v_color is not null and p.visual_primary_color = v_color)
        or (v_garment_tsq is not null and p.search_document @@ v_garment_tsq)
        or (v_color_tsq is not null and p.search_document @@ v_color_tsq)
        or (v_has_vec and p.visual_signature is not null)
        or (v_color is null and v_garment is null)
      )
    order by
      (v_garment_tsq is not null and p.search_document @@ v_garment_tsq) desc,
      (v_color is not null and p.visual_primary_color = v_color) desc,
      (p.visual_signature is not null) desc,
      p.created_at desc
    limit 400
  ),
  scored as (
    select
      m.*,
      round(
        least(
          1.0,
          greatest(
            0.0,
            (
              -- Vector similarity component (0..0.55)
              case
                when v_has_vec and m.visual_signature is not null
                  then greatest(0.0, (public.visual_cosine_sim(m.visual_signature, p_vector) - 0.35) / 0.65) * 0.55
                else 0.0
              end
              -- Primary color agreement (0..0.32)
              + case
                  when m.exact_visual_color_hit then 0.32
                  when m.variant_color_hit then 0.28
                  when m.color_doc_hit then 0.20
                  else 0.0
                end
              -- Secondary color overlap (0..0.08)
              + case
                  when p_secondary_colors is not null
                    and cardinality(p_secondary_colors) > 0
                    and m.visual_secondary_colors is not null
                    and m.visual_secondary_colors && p_secondary_colors
                    then 0.08
                  else 0.0
                end
              -- Garment type match bonus (0..0.28)
              + case when m.garment_hit then 0.28 else 0.0 end
              -- Pattern match bonus (0..0.07)
              + case
                  when p_pattern is not null and m.visual_pattern = p_pattern then 0.07
                  else 0.0
                end
            )
            -- Penalize cross-category mismatch if user explicitly locked a garment type
            * case
                when v_garment is not null and not m.garment_hit then 0.35
                else 1.0
              end
          )
        )::numeric,
        4
      ) as visual_score
    from pool m
  ),
  ranked as (
    select
      s.*,
      row_number() over (order by s.visual_score desc, s.created_at desc, s.id desc) as ordinal
    from scored s
    where s.visual_score >= 0.16
    order by s.visual_score desc, s.created_at desc, s.id desc
    limit v_lim
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', r.id,
        'shop_id', r.shop_id,
        'category_id', r.category_id,
        'name', r.name,
        'price', r.price,
        'original_price', r.original_price,
        'discount_amount', r.discount_amount,
        'discount_percent', r.discount_percent,
        'offer_title', r.offer_title,
        'offer_starts_at', r.offer_starts_at,
        'offer_ends_at', r.offer_ends_at,
        'status', r.status,
        'created_at', r.created_at,
        'rating_avg', r.rating_avg,
        'rating_count', r.rating_count,
        'shop_name', sh.name,
        'category_name', cat.name,
        'cover_image', img.file_path,
        'total_stock', coalesce(v.total_stock, 0),
        'available_colors', coalesce(v.colors, '{}'::text[]),
        'available_sizes', coalesce(v.sizes, '{}'::text[]),
        'is_favorite', exists(
          select 1 from public.favorites f
          where f.customer_id = (select auth.uid()) and f.product_id = r.id
        ),
        'visual_score', r.visual_score,
        'cursor', jsonb_build_object(
          'id', r.id,
          'created_at', r.created_at,
          'price', r.price,
          'name', r.name,
          'rating_avg', r.rating_avg,
          'rating_count', r.rating_count,
          'rank', r.visual_score,
          'sort', 'visual'
        )
      ) order by r.ordinal
    ),
    '[]'::jsonb
  )
  into v_result
  from ranked r
  left join public.shops sh on sh.id = r.shop_id
  left join public.categories cat on cat.id = r.category_id
  left join lateral (
    select coalesce(i.thumbnail_path, public.catalog_thumbnail_url(i.file_path)) as file_path
    from public.product_images i
    where i.product_id = r.id and i.kind <> '3d_model'
    order by case when i.kind = 'gallery' then 0 else 1 end, i.sort_order, i.id
    limit 1
  ) img on true
  left join lateral (
    select sum(stock)::int as total_stock,
      array_agg(distinct color) filter(where stock > 0 and color <> '') as colors,
      array_agg(distinct size) filter(where stock > 0 and size <> '') as sizes
    from public.product_variants
    where product_id = r.id and is_active
  ) v on true;

  return v_result;
end;
$$;

revoke all on function public.get_visual_search_page(text, text[], text, text, real[], uuid[], uuid, numeric, numeric, text, boolean, numeric, integer) from public;
grant execute on function public.get_visual_search_page(text, text[], text, text, real[], uuid[], uuid, numeric, numeric, text, boolean, numeric, integer) to anon, authenticated;
