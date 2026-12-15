-- ============================================================================
-- Cleanup Script: Safely removes ONLY the 100,000 stress-test products
-- (leaves all real products, shops, orders, and users 100% untouched!)
-- If Supabase Free Tier times out on 100k at once, run the batch delete below
-- repeatedly until `deleted_this_run` returns 0.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.cleanup_stress_test_batch(p_batch_count int DEFAULT 25000)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deleted int := 0;
  v_remaining int := 0;
BEGIN
  PERFORM set_config('statement_timeout', '180000', true);
  PERFORM set_config('synchronous_commit', 'off', true);

  ALTER TABLE public.products DISABLE TRIGGER USER;
  ALTER TABLE public.product_variants DISABLE TRIGGER USER;
  ALTER TABLE public.product_images DISABLE TRIGGER USER;

  BEGIN
    CREATE TEMP TABLE IF NOT EXISTS _del_chunk (id uuid PRIMARY KEY) ON COMMIT DROP;
    TRUNCATE TABLE _del_chunk;

    INSERT INTO _del_chunk (id)
    SELECT id
    FROM public.products
    WHERE details->>'seed_batch' = 'stress_test_100k'
    LIMIT p_batch_count;

    SELECT count(*)::int INTO v_deleted FROM _del_chunk;

    IF v_deleted > 0 THEN
      DELETE FROM public.product_variants v USING _del_chunk d WHERE v.product_id = d.id;
      DELETE FROM public.product_images i USING _del_chunk d WHERE i.product_id = d.id;
      DELETE FROM public.products p USING _del_chunk d WHERE p.id = d.id;
    END IF;

    ALTER TABLE public.products ENABLE TRIGGER USER;
    ALTER TABLE public.product_variants ENABLE TRIGGER USER;
    ALTER TABLE public.product_images ENABLE TRIGGER USER;
  EXCEPTION WHEN OTHERS THEN
    ALTER TABLE public.products ENABLE TRIGGER USER;
    ALTER TABLE public.product_variants ENABLE TRIGGER USER;
    ALTER TABLE public.product_images ENABLE TRIGGER USER;
    RAISE;
  END;

  SELECT count(*)::int INTO v_remaining
  FROM public.products
  WHERE details->>'seed_batch' = 'stress_test_100k';

  IF v_remaining = 0 THEN
    PERFORM public.finalize_stress_test_100k();
  END IF;

  RETURN jsonb_build_object(
    'deleted_this_run', v_deleted,
    'remaining_seeded', v_remaining
  );
END;
$$;

-- Run this line until remaining_seeded = 0 (4 clicks for 100k):
SELECT public.cleanup_stress_test_batch(25000);

-- After remaining_seeded = 0, optionally run once:
-- ANALYZE public.products;
-- ANALYZE public.product_variants;
-- ANALYZE public.product_images;
-- DROP FUNCTION IF EXISTS public.seed_stress_test_batch(int);
-- DROP FUNCTION IF EXISTS public.finalize_stress_test_100k();
-- DROP FUNCTION IF EXISTS public.cleanup_stress_test_batch(int);
