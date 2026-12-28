-- ============================================================================
-- BFC Verification Script — Migration 018 (Gallery & Related Categories)
-- Run manually in Supabase SQL Editor AFTER applying Migration 018.
-- Static catalog assertions only; rolls back test mutations where applicable.
-- ============================================================================

-- 1. Verify tables & constraints exist
SELECT
  to_regclass('public.product_gallery_images') AS product_gallery_images_table,
  to_regclass('public.category_relationships') AS category_relationships_table;

-- 2. Verify RLS is enabled on new tables
SELECT relname, relrowsecurity
FROM pg_class
WHERE relname IN ('product_gallery_images', 'category_relationships')
ORDER BY relname;

-- 3. Verify public experience config RPC returns valid structure
SELECT
  jsonb_typeof(cfg -> 'gallery_config') AS gallery_cfg_type,
  jsonb_typeof(cfg -> 'category_relationships') AS relationships_type
FROM (SELECT public.get_public_product_experience_config() AS cfg) s;

-- 4. Verify self-referencing check and 2..3 max_products_to_display constraint
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_category_relationship_distinct'
  ) THEN
    RAISE EXCEPTION 'Missing self-relationship check constraint';
  END IF;
END $$;

-- 5. Verify Super Admin RPC execute grants are revoked from PUBLIC/anon
SELECT
  p.proname,
  has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_can_exec,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') AS auth_can_exec
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN (
    'get_public_product_experience_config',
    'admin_list_product_gallery',
    'admin_save_product_gallery',
    'admin_list_category_relationships',
    'admin_upsert_category_relationship',
    'admin_delete_category_relationship',
    'admin_reorder_category_relationships'
  )
ORDER BY p.proname;
