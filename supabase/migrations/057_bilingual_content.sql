-- =============================================================================
-- Migration 057: Automatic Bilingual Content (Arabic -> English Translate-on-Save)
-- =============================================================================
-- Adds lightweight nullable English columns across dynamic marketplace content:
--   - products:      name_en, description_en, offer_title_en
--   - categories:    name_en, description_en
--   - shops:         name_en, description_en
--   - banners:       title_en, subtitle_en, cta_label_en
--   - notifications: title_en, body_en
--
-- Also:
-- 1) Upgrades `shop_save_product_form` (same jsonb signature) to save name_en,
--    description_en, and new_category_name_en atomically.
-- 2) Adds `save_entity_translation(p_entity, p_id, p_fields)` for secure
--    Translate-on-Save & Admin Backfill without breaking any legacy RPCs.
-- 3) Upgrades search indexing (`compute_product_search_document`) & all fast
--    product feeds (`get_catalog_page`, `get_offers_page`, `get_shop_products_page`,
--    `get_admin_products_page`, `get_search_suggestions`) to project and search
--    English columns natively!
--
-- Safe to re-run (fully idempotent) & lightweight for Free Tier storage.
-- =============================================================================
begin;

set local statement_timeout = '300s';

-- 1) Add nullable English columns
alter table public.products
  add column if not exists name_en text,
  add column if not exists description_en text,
  add column if not exists offer_title_en text;

alter table public.categories
  add column if not exists name_en text,
  add column if not exists description_en text;

alter table public.shops
  add column if not exists name_en text,
  add column if not exists description_en text;

alter table public.banners
  add column if not exists title_en text,
  add column if not exists subtitle_en text,
  add column if not exists cta_label_en text;

alter table public.notifications
  add column if not exists title_en text,
  add column if not exists body_en text;

-- 2) Upgrade `shop_save_product_form(p_data jsonb)` to save English fields atomically
create or replace function public.shop_save_product_form(p_data jsonb)
returns public.products
language plpgsql
security definer
set search_path = public
as $$
declare
  sid uuid := public.require_approved_shop();
  result public.products;
  category uuid := nullif(p_data->>'category_id', '')::uuid;
  category_name text := trim(coalesce(p_data->>'new_category_name', ''));
  category_name_en text := nullif(trim(coalesce(p_data->>'new_category_name_en', '')), '');
  entry jsonb;
  position integer := 0;
  variants jsonb := p_data->'variants';
  images jsonb := p_data->'images';
  saved_variant public.product_variants;
  kept_variants uuid[] := '{}';
begin
  if jsonb_typeof(variants) is distinct from 'array' or jsonb_typeof(images) is distinct from 'array'
    or jsonb_typeof(p_data->'details') is distinct from 'object' then
    raise exception 'بيانات المنتج غير صالحة';
  end if;
  if jsonb_array_length(images) > 12 or jsonb_array_length(variants) > 200 then
    raise exception 'تجاوزت العدد المسموح للصور أو المقاسات';
  end if;
  if (p_data->>'price')::numeric < 0 or (p_data->>'price')::numeric = 'NaN'::numeric then
    raise exception 'السعر غير صالح';
  end if;
  if p_data->>'status' = 'published' and (
    not exists (select 1 from jsonb_array_elements(images) i where i->>'kind' = 'gallery') or jsonb_array_length(variants) = 0
    or coalesce((p_data->>'price')::numeric, 0) <= 0
    or trim(coalesce(p_data->>'description', '')) = ''
    or not exists (select 1 from jsonb_array_elements(variants) v where (v->>'stock')::integer > 0)
  ) then raise exception 'أكمل الوصف والسعر والصور والمخزون قبل النشر'; end if;

  if category_name <> '' then
    if length(category_name) > 80 then raise exception 'اسم التصنيف طويل جداً'; end if;
    perform pg_advisory_xact_lock(hashtext('shop_category_' || lower(category_name)));
    select id into category from public.categories where lower(name) = lower(category_name) and is_active limit 1;
    if category is null then
      if exists (select 1 from public.categories where lower(name) = lower(category_name)) then
        raise exception 'هذا التصنيف غير متاح، اختر تصنيفاً آخر';
      end if;
      insert into public.categories(name, name_en)
      values (category_name, category_name_en)
      returning id into category;
    end if;
  end if;

  if category is not null and not exists(select 1 from public.categories where id = category and is_active) then
    raise exception 'اختر تصنيفاً متاحاً';
  end if;
  if p_data->>'status' = 'published' and category is null then raise exception 'اختر تصنيف المنتج'; end if;

  result := public.shop_upsert_product(
    p_data->>'name',
    p_data->>'description',
    (p_data->>'price')::numeric,
    category,
    (p_data->>'status')::public.product_status,
    nullif(p_data->>'id', '')::uuid
  );

  update public.products
  set
    details = p_data->'details',
    name_en = coalesce(nullif(trim(coalesce(p_data->>'name_en', '')), ''), name_en),
    description_en = coalesce(nullif(trim(coalesce(p_data->>'description_en', '')), ''), description_en)
  where id = result.id;

  for entry in select value from jsonb_array_elements(variants) loop
    saved_variant := public.shop_upsert_variant(result.id, entry->>'color', entry->>'size', (entry->>'stock')::integer);
    if saved_variant.id = any(kept_variants) then raise exception 'اللون والمقاس مكرران'; end if;
    kept_variants := array_append(kept_variants, saved_variant.id);
  end loop;

  update public.product_variants set is_active = false, stock = 0
    where product_id = result.id and not (id = any(kept_variants));

  delete from public.product_images where product_id = result.id;
  for entry in select value from jsonb_array_elements(images) loop
    if coalesce(entry->>'path', '') !~ '^https://' or coalesce(entry->>'kind', '') not in ('gallery', 'ar', '3d_model') then
      raise exception 'صورة المنتج غير صالحة';
    end if;
    insert into public.product_images(product_id, file_path, kind, sort_order)
      values(result.id, entry->>'path', entry->>'kind', position);
    position := position + 1;
  end loop;

  select * into result from public.products where id = result.id and shop_id = sid;
  return result;
end;
$$;

revoke all on function public.shop_save_product_form(jsonb) from public, anon;
grant execute on function public.shop_save_product_form(jsonb) to authenticated;

-- 3) Secure unified translation persistence RPC (for Translate-on-Save & Admin Backfill)
create or replace function public.save_entity_translation(
  p_entity text,
  p_id uuid,
  p_fields jsonb
) returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_is_admin boolean := false;
  v_sid uuid := public.current_shop_id();
  v_entity text := lower(btrim(coalesce(p_entity, '')));
  v_updated int := 0;
begin
  if p_id is null or p_fields is null or jsonb_typeof(p_fields) <> 'object' then
    return false;
  end if;

  select exists(
    select 1 from public.profiles where id = auth.uid() and role = 'admin'
  ) into v_is_admin;

  if not v_is_admin and v_sid is null then
    raise exception 'Access denied';
  end if;

  if v_entity = 'products' then
    update public.products
    set
      name_en = coalesce(nullif(btrim(coalesce(p_fields->>'name_en', '')), ''), name_en),
      description_en = coalesce(nullif(btrim(coalesce(p_fields->>'description_en', '')), ''), description_en),
      offer_title_en = case
        when p_fields ? 'offer_title_en' then nullif(btrim(coalesce(p_fields->>'offer_title_en', '')), '')
        else offer_title_en
      end,
      updated_at = now()
    where id = p_id
      and (v_is_admin or shop_id = v_sid);
    get diagnostics v_updated = row_count;

  elsif v_entity = 'banners' then
    update public.banners
    set
      title_en = coalesce(nullif(btrim(coalesce(p_fields->>'title_en', '')), ''), title_en),
      subtitle_en = case
        when p_fields ? 'subtitle_en' then nullif(btrim(coalesce(p_fields->>'subtitle_en', '')), '')
        else subtitle_en
      end,
      cta_label_en = coalesce(nullif(btrim(coalesce(p_fields->>'cta_label_en', '')), ''), cta_label_en),
      style_config = case
        when p_fields ? 'badge_text_en' and nullif(btrim(coalesce(p_fields->>'badge_text_en', '')), '') is not null
          then coalesce(style_config, '{}'::jsonb) || jsonb_build_object('badge_text_en', btrim(p_fields->>'badge_text_en'))
        else style_config
      end,
      updated_at = now()
    where id = p_id
      and (v_is_admin or shop_id = v_sid);
    get diagnostics v_updated = row_count;

  elsif v_entity = 'shops' then
    update public.shops
    set
      name_en = coalesce(nullif(btrim(coalesce(p_fields->>'name_en', '')), ''), name_en),
      description_en = coalesce(nullif(btrim(coalesce(p_fields->>'description_en', '')), ''), description_en),
      updated_at = now()
    where id = p_id
      and (v_is_admin or id = v_sid);
    get diagnostics v_updated = row_count;

  elsif v_entity = 'categories' then
    if not v_is_admin then
      raise exception 'Admin access required';
    end if;
    update public.categories
    set
      name_en = coalesce(nullif(btrim(coalesce(p_fields->>'name_en', '')), ''), name_en),
      description_en = coalesce(nullif(btrim(coalesce(p_fields->>'description_en', '')), ''), description_en)
    where id = p_id;
    get diagnostics v_updated = row_count;

  elsif v_entity = 'notifications' then
    update public.notifications
    set
      title_en = coalesce(nullif(btrim(coalesce(p_fields->>'title_en', '')), ''), title_en),
      body_en = coalesce(nullif(btrim(coalesce(p_fields->>'body_en', '')), ''), body_en)
    where id = p_id
      and (v_is_admin or shop_id = v_sid);
    get diagnostics v_updated = row_count;
  end if;

  return v_updated > 0;
end;
$$;

revoke all on function public.save_entity_translation(text, uuid, jsonb) from public, anon;
grant execute on function public.save_entity_translation(text, uuid, jsonb) to authenticated;

-- 4) Upgrade search indexing so English product/category/shop names are searchable
create or replace function public.compute_product_search_document(
  p_product_id uuid,
  p_name text,
  p_description text,
  p_offer_title text,
  p_category_id uuid,
  p_shop_id uuid,
  p_name_en text default null,
  p_description_en text default null,
  p_offer_title_en text default null
) returns tsvector
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_cat_text text;
  v_shop_text text;
  v_variants_text text;
begin
  if p_category_id is not null then
    select coalesce(name, '') || ' ' || coalesce(name_en, '')
    into v_cat_text
    from public.categories
    where id = p_category_id;
  end if;

  if p_shop_id is not null then
    select coalesce(name, '') || ' ' || coalesce(name_en, '')
    into v_shop_text
    from public.shops
    where id = p_shop_id;
  end if;

  if p_product_id is not null then
    select string_agg(coalesce(color, '') || ' ' || coalesce(size, ''), ' ')
    into v_variants_text
    from public.product_variants
    where product_id = p_product_id and is_active = true;
  end if;

  return
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(p_name, '') || ' ' || coalesce(p_name_en, '')), '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(v_cat_text, '') || ' ' || coalesce(v_shop_text, '')), '')), 'B') ||
    setweight(to_tsvector('simple', coalesce(public.normalize_search_text(coalesce(p_offer_title, '') || ' ' || coalesce(p_offer_title_en, '') || ' ' || coalesce(v_variants_text, '') || ' ' || left(coalesce(p_description, ''), 250) || ' ' || left(coalesce(p_description_en, ''), 250)), '')), 'C');
end;
$$;

revoke all on function public.compute_product_search_document(uuid, text, text, text, uuid, uuid, text, text, text) from public, anon, authenticated;

create or replace function public.sync_product_search_columns()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  new.search_name_norm := coalesce(
    public.normalize_search_text(coalesce(new.name, '') || ' ' || coalesce(new.name_en, '')),
    ''
  );
  new.search_document := public.compute_product_search_document(
    new.id,
    new.name,
    new.description,
    new.offer_title,
    new.category_id,
    new.shop_id,
    new.name_en,
    new.description_en,
    new.offer_title_en
  );
  return new;
end;
$$;

revoke all on function public.sync_product_search_columns() from public, anon, authenticated;

drop trigger if exists trg_sync_product_search_columns on public.products;
create trigger trg_sync_product_search_columns
before insert or update of name, name_en, description, description_en, offer_title, offer_title_en, category_id, shop_id
on public.products
for each row execute function public.sync_product_search_columns();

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
      p.id, p.name, p.description, p.offer_title, p.category_id, p.shop_id,
      p.name_en, p.description_en, p.offer_title_en
    )
    where p.id = v_pid;
  end if;
  return null;
end;
$$;

revoke all on function public.sync_product_search_on_variant() from public, anon, authenticated;

-- 5) Upgrade fast product feeds & autocomplete to include `*_en` projections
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

  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_en', c.name_en)), '[]'::jsonb)
  into v_categories
  from (
    select id, name, name_en
    from public.categories
    where is_active = true
      and (
        public.normalize_search_text(name) like '%' || v_norm || '%'
        or public.normalize_search_text(coalesce(name_en, '')) like '%' || v_norm || '%'
      )
    order by (public.normalize_search_text(name) like v_norm || '%' or public.normalize_search_text(coalesce(name_en, '')) like v_norm || '%') desc, sort_order asc, name asc
    limit 3
  ) c;

  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'name_en', s.name_en, 'logo_path', s.logo_path)), '[]'::jsonb)
  into v_shops
  from (
    select id, name, name_en, logo_path
    from public.shops
    where status = 'approved'
      and (
        public.normalize_search_text(name) like '%' || v_norm || '%'
        or public.normalize_search_text(coalesce(name_en, '')) like '%' || v_norm || '%'
      )
    order by (public.normalize_search_text(name) like v_norm || '%' or public.normalize_search_text(coalesce(name_en, '')) like v_norm || '%') desc, name asc
    limit 3
  ) s;

  with matched as (
    select
      p.id,
      p.name,
      p.name_en,
      p.price,
      (
        (case when p.search_name_norm like v_norm || '%' then 4.0 else 0.0 end) +
        (case when v_tsq is not null then ts_rank_cd(p.search_document, v_tsq) * 3.0 else 0.0 end) +
        similarity(p.search_name_norm, v_norm) * 2.0
      ) as score
    from public.products p
    where p.status = 'published'
      and (
        (v_tsq is not null and p.search_document @@ v_tsq)
        or p.search_name_norm like '%' || v_norm || '%'
        or (length(v_norm) >= 3 and p.search_name_norm % v_norm)
      )
    order by score desc, p.created_at desc
    limit v_lim
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'name', m.name,
    'name_en', m.name_en,
    'price', m.price,
    'cover_image', img.file_path
  ) order by m.score desc), '[]'::jsonb)
  into v_products
  from matched m
  left join lateral (
    select coalesce(i.thumbnail_path, public.catalog_thumbnail_url(i.file_path)) as file_path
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
  v_norm text := case when p_search is not null and btrim(p_search) <> '' then public.normalize_search_text(p_search) else null end;
  v_tsq tsquery := case when p_search is not null and btrim(p_search) <> '' then public.build_prefix_tsquery(p_search) else null end;
  v_has_search boolean := (v_norm is not null and v_norm <> '');
  rank_expr text := '0::numeric';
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
    rank_expr := 'round((coalesce(case when $14 is not null then ts_rank_cd(p.search_document, $14) * 3.0 else 0 end, 0) + (case when p.search_name_norm like $13 || ''%'' then 4.0 else 0.0 end) + similarity(p.search_name_norm, $13) * 2.0)::numeric, 4)';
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
      select p.id, p.shop_id, p.category_id, p.name, p.name_en, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_title_en, p.offer_starts_at,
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
        'shop_name', s.name, 'shop_name_en', s.name_en,
        'category_name', c.name, 'category_name_en', c.name_en,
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
      select p.id, p.shop_id, p.category_id, p.name, p.name_en, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_title_en, p.offer_starts_at,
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
        'shop_name', s.name, 'shop_name_en', s.name_en,
        'category_name', c.name, 'category_name_en', c.name_en,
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
      select p.id, p.shop_id, p.category_id, p.name, p.name_en, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_title_en, p.offer_starts_at,
        p.offer_ends_at, p.status, p.created_at, p.updated_at,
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
      select p.id, p.shop_id, p.category_id, p.name, p.name_en, p.price, p.original_price,
        p.discount_amount, p.discount_percent, p.offer_title, p.offer_title_en, p.offer_ends_at,
        p.status, p.created_at, p.updated_at,
        row_number() over (order by %s) ordinal
      from public.products p
      where %s
      order by %s
      limit greatest(1, least(coalesce($8, 18), 60))
    )
    select coalesce(jsonb_agg(
      (to_jsonb(p) - 'ordinal') || jsonb_build_object(
        'shops', case when s.id is not null then jsonb_build_object('name', s.name, 'name_en', s.name_en, 'city', s.city) else null end,
        'categories', case when c.name is not null then jsonb_build_object('name', c.name, 'name_en', c.name_en) else null end,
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
