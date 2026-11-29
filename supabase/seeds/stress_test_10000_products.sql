-- ============================================================================
-- Stress Test Seeder: 10,000 Products + 30,000 Variants + 10,000 Images
-- Safe & Reversible: tagged with details->>'seed_batch' = 'stress_test_10k'
-- Disables push-notification trigger during bulk insert to avoid spamming users.
-- Run directly in Supabase SQL Editor (~3-6 seconds).
-- ============================================================================

BEGIN;

-- 1) Temporarily disable product publish/offer notification trigger (if present)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_products_notify_publish_or_offer'
      AND tgrelid = 'public.products'::regclass
  ) THEN
    EXECUTE 'ALTER TABLE public.products DISABLE TRIGGER trg_products_notify_publish_or_offer';
  END IF;
END $$;

-- 2) Bulk-insert 10,000 products, 30,000 variants, and 10,000 images
DO $$
DECLARE
  v_shops uuid[];
  v_cats uuid[];
  v_imgs text[];
  v_shop_count int;
  v_cat_count int;
  v_img_count int;
  v_names text[] := ARRAY[
    'هودي قطن أوفرسايز',
    'قميص كاجوال كلاسيك',
    'بنطلون جينز عصري',
    'جاكيت شتوي مبطن',
    'فستان سهرة أنيق',
    'حقيبة ظهر عملية',
    'حذاء رياضي مريح',
    'تيشيرت قطن فاخر',
    'طقم بيجامة ناعم',
    'معطف ترنش كلاسيك',
    'عباية مطرزة فاخرة',
    'سويت شيرت رياضي',
    'حقيبة يد جلدية',
    'ساعة يد أنيقة',
    'بنطلون كارغو عملي',
    'بلوزة صيفية خفيفة'
  ];
  v_brands text[] := ARRAY['Zara Style', 'Mango Line', 'Urban Gaza', 'Classic Wear', 'Aura', 'Nova', 'Veloce', 'Linen Co'];
  v_materials text[] := ARRAY['قطن 100%', 'كتان طبيعي', 'جينز فاخر', 'صوف ناعم', 'بوليستر رياضي', 'جلد صناعي فاخر'];
  v_colors text[] := ARRAY['أسود', 'أبيض', 'كحلي', 'رمادي', 'بيج', 'بني', 'زيتي', 'أحمر', 'عنابي', 'سماوي', 'وردي', 'جملي', 'تركوازي', 'بنفسجي'];
  v_sizes text[] := ARRAY['XS', 'S', 'M', 'L', 'XL', 'XXL'];
BEGIN
  SELECT array_agg(id) INTO v_shops FROM public.shops WHERE status = 'approved';
  IF v_shops IS NULL OR array_length(v_shops, 1) IS NULL THEN
    SELECT array_agg(id) INTO v_shops FROM public.shops;
  END IF;
  IF v_shops IS NULL OR array_length(v_shops, 1) IS NULL THEN
    RAISE EXCEPTION 'لا يوجد أي متجر في جدول public.shops. أنشئ متجراً واحداً على الأقل أولاً.';
  END IF;

  SELECT array_agg(id) INTO v_cats FROM public.categories;

  -- Reuse existing real product images from your storage, or fall back to Unsplash fashion photos
  SELECT array_agg(DISTINCT file_path) INTO v_imgs
  FROM public.product_images
  WHERE kind = 'gallery' AND file_path IS NOT NULL AND length(trim(file_path)) > 0;

  IF v_imgs IS NULL OR array_length(v_imgs, 1) IS NULL THEN
    v_imgs := ARRAY[
      'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?w=600',
      'https://images.unsplash.com/photo-1556905055-8f358a7a47b2?w=600',
      'https://images.unsplash.com/photo-1542272604-787c3835535d?w=600',
      'https://images.unsplash.com/photo-1591047139829-d91aecb6caea?w=600',
      'https://images.unsplash.com/photo-1553062407-98eeb64c6a62?w=600',
      'https://images.unsplash.com/photo-1542291026-7eec264c27ff?w=600'
    ];
  END IF;

  v_shop_count := array_length(v_shops, 1);
  v_cat_count := COALESCE(array_length(v_cats, 1), 0);
  v_img_count := array_length(v_imgs, 1);

  CREATE TEMP TABLE _seed_products (
    seq int PRIMARY KEY,
    id uuid NOT NULL
  ) ON COMMIT DROP;

  WITH raw_rows AS (
    SELECT
      g AS seq,
      gen_random_uuid() AS id,
      v_shops[1 + ((g - 1) % v_shop_count)] AS shop_id,
      CASE WHEN v_cat_count > 0 THEN v_cats[1 + ((g - 1) % v_cat_count)] ELSE NULL END AS category_id,
      v_names[1 + ((g - 1) % array_length(v_names, 1))] || ' #' || g AS name,
      'منتج اختبار ضغط رقم ' || g || ' بجودة عالية وخامة مريحة مناسب للاستخدام اليومي.' AS description,
      (40 + ((g * 17) % 360))::numeric(10, 2) AS base_price,
      (g % 4 = 0) AS has_offer,
      CASE WHEN g % 4 = 0 THEN (10 + ((g * 7) % 35)) ELSE 0 END AS disc_pct,
      v_brands[1 + ((g - 1) % array_length(v_brands, 1))] AS brand,
      v_materials[1 + ((g - 1) % array_length(v_materials, 1))] AS material,
      now() - ((g || ' minutes')::interval) AS ts
    FROM generate_series(1, 10000) AS g
  ),
  computed AS (
    SELECT
      r.*,
      CASE
        WHEN r.has_offer THEN round(r.base_price * r.disc_pct / 100.0, 2)
        ELSE 0::numeric(10, 2)
      END AS disc_amount,
      CASE
        WHEN r.has_offer THEN round(r.base_price - (r.base_price * r.disc_pct / 100.0), 2)
        ELSE r.base_price
      END AS final_price
    FROM raw_rows r
  ),
  inserted AS (
    INSERT INTO public.products (
      id,
      shop_id,
      category_id,
      name,
      description,
      price,
      original_price,
      discount_amount,
      discount_percent,
      offer_starts_at,
      offer_ends_at,
      status,
      details,
      created_at,
      updated_at
    )
    SELECT
      c.id,
      c.shop_id,
      c.category_id,
      c.name,
      c.description,
      c.final_price,
      CASE WHEN c.has_offer THEN c.base_price ELSE NULL END,
      c.disc_amount,
      c.disc_pct,
      CASE WHEN c.has_offer THEN now() - interval '1 hour' ELSE NULL END,
      CASE WHEN c.has_offer THEN now() + interval '14 days' ELSE NULL END,
      'published'::public.product_status,
      jsonb_build_object(
        'seed_batch', 'stress_test_10k',
        'brand', c.brand,
        'material', c.material,
        'care', 'غسيل بارد'
      ) || CASE
        WHEN c.has_offer THEN jsonb_build_object(
          'original_price', c.base_price,
          'discount_amount', c.disc_amount,
          'discount_percent', c.disc_pct,
          'offer_starts_at', now() - interval '1 hour',
          'offer_ends_at', now() + interval '14 days'
        )
        ELSE '{}'::jsonb
      END,
      c.ts,
      c.ts
    FROM computed c
    RETURNING id
  )
  INSERT INTO _seed_products (seq, id)
  SELECT row_number() OVER (), id FROM inserted;

  -- Insert 3 distinct (color, size) variants per product = 30,000 variants
  INSERT INTO public.product_variants (product_id, color, size, stock, is_active)
  SELECT
    sp.id,
    v_colors[1 + (((sp.seq + v.idx) - 1) % array_length(v_colors, 1))],
    v_sizes[1 + (((sp.seq + v.idx * 2) - 1) % array_length(v_sizes, 1))],
    CASE WHEN (sp.seq + v.idx) % 20 = 0 THEN 0 ELSE 5 + ((sp.seq * 3 + v.idx * 7) % 60) END,
    true
  FROM _seed_products sp
  CROSS JOIN (VALUES (0), (1), (2)) AS v(idx)
  ON CONFLICT (product_id, color, size) DO NOTHING;

  -- Insert 1 gallery image per product = 10,000 images
  INSERT INTO public.product_images (product_id, file_path, kind, sort_order)
  SELECT
    sp.id,
    v_imgs[1 + ((sp.seq - 1) % v_img_count)],
    'gallery',
    0
  FROM _seed_products sp;
END $$;

-- 3) Re-enable notification trigger
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_products_notify_publish_or_offer'
      AND tgrelid = 'public.products'::regclass
  ) THEN
    EXECUTE 'ALTER TABLE public.products ENABLE TRIGGER trg_products_notify_publish_or_offer';
  END IF;
END $$;

COMMIT;

-- Quick count check:
SELECT
  count(*) AS seeded_products
FROM public.products
WHERE details->>'seed_batch' = 'stress_test_10k';


-- ============================================================================
-- CLEANUP (run ONLY when you want to delete all 10,000 stress-test products):
-- ============================================================================
-- DELETE FROM public.products WHERE details->>'seed_batch' = 'stress_test_10k';
