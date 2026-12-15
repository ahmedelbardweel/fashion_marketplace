-- ============================================================================
-- Zero-Bloat Real Supabase Batch Seeder (Fast & Safe for Free Tier)
-- ============================================================================
-- Single-pass INSERT (zero UPDATE dead-tuple bloat, ~3x faster!).
-- Each run of `SELECT public.seed_stress_test_batch(5000);` takes ~2-4 seconds
-- and prints BOTH `total_seeded_now` AND live `db_size` so you always stay
-- safely under Supabase Free Tier's 500 MB limit (e.g. 15,000–30,000 products).
--
-- HOW TO RUN:
--   1) Run PART 1 once (<1 second) to update the fast zero-bloat function.
--   2) Run PART 2 repeatedly: SELECT public.seed_stress_test_batch(5000);
--   3) Run PART 3 once when done seeding to sync counters & ANALYZE.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.seed_stress_test_batch(p_batch_count int DEFAULT 5000)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_existing int;
  v_shops uuid[];
  v_cats uuid[];
  v_imgs text[];
  v_shop_count int;
  v_cat_count int;
  v_img_count int;
  v_names_ar text[] := ARRAY[
    'هودي قطن أوفرسايز', 'قميص كاجوال كلاسيك', 'بنطلون جينز عصري', 'جاكيت شتوي مبطن',
    'فستان سهرة أنيق', 'حقيبة ظهر عملية', 'حذاء رياضي مريح', 'تيشيرت قطن فاخر',
    'طقم بيجامة ناعم', 'معطف ترنش كلاسيك', 'عباية مطرزة فاخرة', 'سويت شيرت رياضي',
    'حقيبة يد جلدية', 'ساعة يد أنيقة', 'بنطلون كارغو عملي', 'بلوزة صيفية خفيفة'
  ];
  v_names_en text[] := ARRAY[
    'Oversized Cotton Hoodie', 'Classic Casual Shirt', 'Modern Denim Jeans', 'Padded Winter Jacket',
    'Elegant Evening Dress', 'Everyday Utility Backpack', 'Comfort Running Sneakers', 'Premium Cotton T-Shirt',
    'Soft Loungewear Set', 'Classic Trench Coat', 'Embroidered Luxury Abaya', 'Athletic Crew Sweatshirt',
    'Leather Top-Handle Bag', 'Minimalist Dress Watch', 'Relaxed Cargo Trousers', 'Light Summer Blouse'
  ];
  v_brands text[] := ARRAY['ZARA', 'H&M', 'Nike', 'Adidas', 'Mango', 'Dior', 'Uniqlo', 'Pull&Bear'];
  v_materials text[] := ARRAY['قطن 100%', 'كتان طبيعي', 'جينز فاخر', 'صوف ناعم', 'بوليستر رياضي', 'جلد صناعي فاخر'];
  v_colors text[] := ARRAY['أسود', 'أبيض', 'كحلي', 'رمادي', 'بيج', 'بني', 'زيتي', 'أحمر', 'عنابي', 'سماوي'];
  v_sizes text[] := ARRAY['XS', 'S', 'M', 'L', 'XL', 'XXL'];
BEGIN
  PERFORM set_config('statement_timeout', '120000', true);
  PERFORM set_config('synchronous_commit', 'off', true);

  SELECT count(*)::int INTO v_existing
  FROM public.products
  WHERE details->>'seed_batch' = 'stress_test_100k';

  SELECT array_agg(id) INTO v_shops FROM public.shops WHERE status = 'approved';
  IF v_shops IS NULL OR array_length(v_shops, 1) IS NULL THEN
    SELECT array_agg(id) INTO v_shops FROM public.shops;
  END IF;
  IF v_shops IS NULL OR array_length(v_shops, 1) IS NULL THEN
    RAISE EXCEPTION 'لا يوجد أي متجر في جدول public.shops.';
  END IF;

  SELECT array_agg(id) INTO v_cats FROM public.categories;

  SELECT array_agg(DISTINCT file_path) INTO v_imgs
  FROM (
    SELECT file_path
    FROM public.product_images
    WHERE kind = 'gallery' AND file_path IS NOT NULL AND length(trim(file_path)) > 0
    LIMIT 24
  ) s;

  IF v_imgs IS NULL OR array_length(v_imgs, 1) IS NULL THEN
    v_imgs := ARRAY[
      'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?w=600',
      'https://images.unsplash.com/photo-1556905055-8f358a7a47b2?w=600',
      'https://images.unsplash.com/photo-1542272604-787c3835535d?w=600',
      'https://images.unsplash.com/photo-1591047139829-d91aecb6caea?w=600'
    ];
  END IF;

  v_shop_count := array_length(v_shops, 1);
  v_cat_count := COALESCE(array_length(v_cats, 1), 0);
  v_img_count := array_length(v_imgs, 1);

  ALTER TABLE public.products DISABLE TRIGGER USER;
  ALTER TABLE public.product_variants DISABLE TRIGGER USER;
  ALTER TABLE public.product_images DISABLE TRIGGER USER;

  BEGIN
    CREATE TEMP TABLE IF NOT EXISTS _seed_chunk (
      seq int PRIMARY KEY,
      id uuid NOT NULL
    ) ON COMMIT DROP;
    TRUNCATE TABLE _seed_chunk;

    -- Single-pass INSERT (zero UPDATE bloat!)
    WITH raw_rows AS (
      SELECT
        (v_existing + g) AS seq,
        gen_random_uuid() AS id,
        v_shops[1 + (((v_existing + g) - 1) % v_shop_count)] AS shop_id,
        CASE WHEN v_cat_count > 0 THEN v_cats[1 + (((v_existing + g) - 1) % v_cat_count)] ELSE NULL END AS category_id,
        v_names_ar[1 + (((v_existing + g) - 1) % array_length(v_names_ar, 1))] || ' #' || (v_existing + g) AS name_ar,
        v_names_en[1 + (((v_existing + g) - 1) % array_length(v_names_en, 1))] || ' #' || (v_existing + g) AS name_en,
        'منتج اختبار ضغط رقم ' || (v_existing + g) || ' بخامة عالية الجودة.' AS desc_ar,
        (45 + (((v_existing + g) * 17) % 355))::numeric(10, 2) AS base_price,
        ((v_existing + g) % 4 = 0) AS has_offer,
        CASE WHEN (v_existing + g) % 4 = 0 THEN (10 + (((v_existing + g) * 7) % 36)) ELSE 0 END AS disc_pct,
        CASE
          WHEN (v_existing + g) % 4 <> 0 THEN NULL
          WHEN (v_existing + g) % 12 = 0 THEN now() + ((3 + ((v_existing + g) % 18)) || ' hours')::interval
          ELSE now() + ((1 + ((v_existing + g) % 14)) || ' days')::interval
        END AS offer_end_ts,
        v_brands[1 + (((v_existing + g) - 1) % array_length(v_brands, 1))] AS brand,
        v_materials[1 + (((v_existing + g) - 1) % array_length(v_materials, 1))] AS material,
        now() - (((v_existing + g) || ' seconds')::interval) AS ts
      FROM generate_series(1, p_batch_count) AS g
    ),
    computed AS (
      SELECT
        r.*,
        CASE WHEN r.has_offer THEN round(r.base_price * r.disc_pct / 100.0, 2) ELSE 0::numeric(10, 2) END AS disc_amount,
        CASE WHEN r.has_offer THEN round(r.base_price - (r.base_price * r.disc_pct / 100.0), 2) ELSE r.base_price END AS final_price
      FROM raw_rows r
    ),
    inserted AS (
      INSERT INTO public.products (
        id, shop_id, category_id, name, name_en, description,
        price, original_price, discount_amount, discount_percent,
        offer_starts_at, offer_ends_at, status, details,
        search_name_norm, views_count, purchases_count, created_at, updated_at
      )
      SELECT
        c.id, c.shop_id, c.category_id, c.name_ar, c.name_en, c.desc_ar,
        c.final_price,
        CASE WHEN c.has_offer THEN c.base_price ELSE NULL END,
        c.disc_amount, c.disc_pct,
        CASE WHEN c.has_offer THEN now() - interval '1 hour' ELSE NULL END,
        c.offer_end_ts,
        'published'::public.product_status,
        jsonb_build_object(
          'seed_batch', 'stress_test_100k',
          'brand', c.brand,
          'material', c.material
        ),
        lower(c.name_ar || ' ' || c.name_en || ' ' || c.brand),
        CASE
          WHEN c.seq <= 20 THEN 80 + ((21 - c.seq) * 25)
          WHEN c.seq <= 60 THEN 15 + (c.seq % 40)
          ELSE 0
        END,
        CASE
          WHEN c.seq <= 10 THEN 5 + ((11 - c.seq) * 4)
          WHEN c.seq <= 30 THEN 2 + (c.seq % 6)
          ELSE 0
        END,
        c.ts, c.ts
      FROM computed c
      RETURNING id
    )
    INSERT INTO _seed_chunk (seq, id)
    SELECT v_existing + row_number() OVER (), id FROM inserted;

    INSERT INTO public.product_variants (product_id, color, size, stock, is_active)
    SELECT
      sc.id,
      v_colors[1 + ((sc.seq - 1) % array_length(v_colors, 1))],
      v_sizes[1 + ((sc.seq - 1) % array_length(v_sizes, 1))],
      CASE
        WHEN sc.seq IN (3, 7, 12) THEN 3
        WHEN sc.seq % 25 = 0 THEN 0
        ELSE 10 + ((sc.seq * 3) % 45)
      END,
      true
    FROM _seed_chunk sc
    ON CONFLICT (product_id, color, size) DO NOTHING;

    INSERT INTO public.product_images (product_id, file_path, kind, sort_order)
    SELECT
      sc.id,
      v_imgs[1 + ((sc.seq - 1) % v_img_count)],
      'gallery',
      0
    FROM _seed_chunk sc;

    ALTER TABLE public.products ENABLE TRIGGER USER;
    ALTER TABLE public.product_variants ENABLE TRIGGER USER;
    ALTER TABLE public.product_images ENABLE TRIGGER USER;
  EXCEPTION WHEN OTHERS THEN
    ALTER TABLE public.products ENABLE TRIGGER USER;
    ALTER TABLE public.product_variants ENABLE TRIGGER USER;
    ALTER TABLE public.product_images ENABLE TRIGGER USER;
    RAISE;
  END;

  RETURN jsonb_build_object(
    'inserted_this_run', p_batch_count,
    'total_seeded_now', v_existing + p_batch_count,
    'db_size', pg_size_pretty(pg_database_size(current_database()))
  );
END;
$$;
