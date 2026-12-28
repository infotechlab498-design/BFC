-- ============================================================================
-- BFC (BFCpak.com) — Migration 018: Product Image Gallery, Gallery Config &
-- Configurable Category Relationships
--
-- Purely additive / idempotent. Preserves all existing order, payment,
-- merchant-selection, and financial logic (Migrations 001–017).
-- NOT executed automatically against live Supabase here; apply in staging/prod
-- SQL Editor after 017_bfc_advanced_pricing_and_external_payments.sql.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Public Gallery Configuration in app_settings
-- ----------------------------------------------------------------------------

INSERT INTO public.app_settings (key, value, is_public, updated_at)
VALUES (
  'product_gallery_config',
  '{
    "featured_aspect_ratio": "FIVE_FOUR",
    "corner_radius_dp": 20,
    "gallery_layout": "BOTTOM_STRIP",
    "thumbnail_size_dp": 56,
    "thumbnail_spacing_dp": 8,
    "max_images_per_product": 6,
    "image_fit": "CROP",
    "show_badges": true,
    "show_image_labels": true,
    "show_position_counter": true,
    "enable_fullscreen_zoom": true,
    "same_category_max_items": 3
  }'::jsonb,
  TRUE,
  NOW()
)
ON CONFLICT (key) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 2. Product Gallery Images Table + RLS + Primary Image Sync
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.product_gallery_images (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  image_url TEXT NOT NULL CHECK (char_length(TRIM(image_url)) >= 4),
  thumbnail_url TEXT NULL,
  storage_object_path TEXT NULL,
  label TEXT NULL,
  is_primary BOOLEAN NOT NULL DEFAULT FALSE,
  sort_order INT NOT NULL DEFAULT 0 CHECK (sort_order >= 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_product_gallery_lookup
  ON public.product_gallery_images (product_id, is_active, is_primary DESC, sort_order ASC, created_at ASC);

CREATE UNIQUE INDEX IF NOT EXISTS ux_product_gallery_one_primary
  ON public.product_gallery_images (product_id)
  WHERE is_primary = TRUE AND is_active = TRUE;

DROP TRIGGER IF EXISTS trg_product_gallery_images_updated_at ON public.product_gallery_images;
CREATE TRIGGER trg_product_gallery_images_updated_at
  BEFORE UPDATE ON public.product_gallery_images
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.product_gallery_images ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "public_read_active_product_gallery" ON public.product_gallery_images;
CREATE POLICY "public_read_active_product_gallery" ON public.product_gallery_images
  FOR SELECT
  USING (
    is_active = TRUE
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id
        AND p.is_active = TRUE
    )
  );

DROP POLICY IF EXISTS "admin_manage_product_gallery" ON public.product_gallery_images;
CREATE POLICY "admin_manage_product_gallery" ON public.product_gallery_images
  FOR ALL
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- Backfill existing products.image_url into product_gallery_images cleanly (idempotent)
INSERT INTO public.product_gallery_images (product_id, image_url, is_primary, sort_order, is_active)
SELECT
  p.id,
  TRIM(p.image_url),
  TRUE,
  0,
  TRUE
FROM public.products p
WHERE NULLIF(TRIM(COALESCE(p.image_url, '')), '') IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.product_gallery_images pgi
    WHERE pgi.product_id = p.id AND pgi.is_active = TRUE
  );

-- ----------------------------------------------------------------------------
-- 3. Configurable Category Relationships Table + RLS + Initial Seed
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.category_relationships (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  source_category_id TEXT NOT NULL REFERENCES public.product_categories(id) ON DELETE CASCADE,
  related_category_id TEXT NOT NULL REFERENCES public.product_categories(id) ON DELETE CASCADE,
  display_order INT NOT NULL DEFAULT 0 CHECK (display_order >= 0),
  is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  max_products_to_display INT NOT NULL DEFAULT 3 CHECK (max_products_to_display BETWEEN 2 AND 3),
  section_title_override TEXT NULL,
  display_image_url TEXT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT chk_category_relationship_distinct CHECK (source_category_id <> related_category_id),
  CONSTRAINT uq_category_relationship_pair UNIQUE (source_category_id, related_category_id)
);

CREATE INDEX IF NOT EXISTS idx_category_relationships_source
  ON public.category_relationships (source_category_id, is_enabled, display_order ASC);

DROP TRIGGER IF EXISTS trg_category_relationships_updated_at ON public.category_relationships;
CREATE TRIGGER trg_category_relationships_updated_at
  BEFORE UPDATE ON public.category_relationships
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.category_relationships ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "public_read_enabled_category_relationships" ON public.category_relationships;
CREATE POLICY "public_read_enabled_category_relationships" ON public.category_relationships
  FOR SELECT
  USING (
    is_enabled = TRUE
    AND EXISTS (SELECT 1 FROM public.product_categories cs WHERE cs.id = source_category_id AND cs.is_active = TRUE)
    AND EXISTS (SELECT 1 FROM public.product_categories cr WHERE cr.id = related_category_id AND cr.is_active = TRUE)
  );

DROP POLICY IF EXISTS "admin_manage_category_relationships" ON public.category_relationships;
CREATE POLICY "admin_manage_category_relationships" ON public.category_relationships
  FOR ALL
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- Initial marketplace relationships (only inserted if referenced categories exist)
INSERT INTO public.category_relationships (
  source_category_id, related_category_id, display_order, is_enabled, max_products_to_display, section_title_override
)
SELECT v.source_id, v.related_id, v.ord, TRUE, v.max_cnt, v.title_override
FROM (
  VALUES
    ('PIZZA', 'DRINKS', 1, 3, 'You May Also Like — Cool Drinks'),
    ('PIZZA', 'BURGERS', 2, 3, 'Pair With Crispy Burgers'),
    ('BURGERS', 'DRINKS', 1, 3, 'You May Also Like — Cool Drinks'),
    ('BURGERS', 'FRIES', 2, 3, 'Add Crispy Fries'),
    ('ROLLS', 'DRINKS', 1, 3, 'Cool Drinks With Your Roll'),
    ('ROLLS', 'FRIES', 2, 2, 'Add Crispy Fries'),
    ('SHAWARMA', 'DRINKS', 1, 3, 'Refreshing Cool Drinks'),
    ('CHICKEN', 'FRIES', 1, 3, 'Crispy Fries & Sides'),
    ('CHICKEN', 'DRINKS', 2, 3, 'Cool Drinks'),
    ('FRIES', 'DRINKS', 1, 3, 'Cool Drinks'),
    ('FRIES', 'BURGERS', 2, 2, 'Make It a Meal — Burgers'),
    ('DRINKS', 'PIZZA', 1, 3, 'Hot Fresh Pizzas'),
    ('DRINKS', 'BURGERS', 2, 2, 'Crispy Burgers'),
    ('DEALS', 'DRINKS', 1, 3, 'Add Extra Cool Drinks'),
    ('DEALS', 'FRIES', 2, 2, 'Add Crispy Fries')
) AS v(source_id, related_id, ord, max_cnt, title_override)
WHERE EXISTS (SELECT 1 FROM public.product_categories cs WHERE cs.id = v.source_id)
  AND EXISTS (SELECT 1 FROM public.product_categories cr WHERE cr.id = v.related_id)
ON CONFLICT (source_category_id, related_category_id) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 4. Public Experience Config + Gallery-Aware Catalog Pricing RPCs
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.get_public_product_experience_config()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_gallery_cfg JSONB;
  v_rels JSONB := '[]'::jsonb;
BEGIN
  SELECT value INTO v_gallery_cfg
  FROM public.app_settings
  WHERE key = 'product_gallery_config' AND is_public = TRUE;

  IF v_gallery_cfg IS NULL THEN
    v_gallery_cfg := '{
      "featured_aspect_ratio": "FIVE_FOUR",
      "corner_radius_dp": 20,
      "gallery_layout": "BOTTOM_STRIP",
      "thumbnail_size_dp": 56,
      "thumbnail_spacing_dp": 8,
      "max_images_per_product": 6,
      "image_fit": "CROP",
      "show_badges": true,
      "show_image_labels": true,
      "show_position_counter": true,
      "enable_fullscreen_zoom": true,
      "same_category_max_items": 3
    }'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t) ORDER BY t.source_category_id ASC, t.display_order ASC), '[]'::jsonb)
  INTO v_rels
  FROM (
    SELECT
      r.id::TEXT AS id,
      r.source_category_id,
      r.related_category_id,
      cr.name AS related_category_name,
      r.display_order,
      r.is_enabled,
      LEAST(GREATEST(r.max_products_to_display, 2), 3) AS max_products_to_display,
      r.section_title_override,
      COALESCE(NULLIF(TRIM(r.display_image_url), ''), NULLIF(TRIM(cr.image_url), '')) AS display_image_url
    FROM public.category_relationships r
    JOIN public.product_categories cs ON cs.id = r.source_category_id AND cs.is_active = TRUE
    JOIN public.product_categories cr ON cr.id = r.related_category_id AND cr.is_active = TRUE
    WHERE r.is_enabled = TRUE
    ORDER BY r.source_category_id ASC, r.display_order ASC, cr.name ASC
  ) t;

  RETURN jsonb_build_object(
    'gallery_config', v_gallery_cfg,
    'category_relationships', v_rels
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_public_product_experience_config() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_product_experience_config() TO anon, authenticated;

-- Extend get_public_catalog_pricing with customer-safe gallery_images & primary image_url
-- Preserves all 017 fields & zero-base-price / zero-markup-exposure invariants.
CREATE OR REPLACE FUNCTION public.get_public_catalog_pricing(
  p_area_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_rows JSONB := '[]'::jsonb;
BEGIN
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      p.id AS product_id,
      COALESCE(mp_sel.pricing_mode, p.pricing_mode, 'FIXED') AS pricing_mode,
      COALESCE(mp_sel.half_label, p.half_label, 'Half') AS half_label,
      COALESCE(mp_sel.full_label, p.full_label, 'Full') AS full_label,
      COALESCE(mp_sel.is_half_active, TRUE) AS is_half_active,
      COALESCE(mp_sel.is_full_active, TRUE) AS is_full_active,
      COALESCE(
        ROUND(mp_sel.approved_customer_std_pkr)::INT,
        ov.standard_price_pkr,
        p.base_retail_price_pkr
      ) AS standard_price_pkr,
      CASE
        WHEN COALESCE(mp_sel.is_half_active, TRUE) = FALSE THEN NULL
        ELSE COALESCE(ROUND(mp_sel.approved_customer_half_pkr)::INT, ov.half_price_pkr, p.half_retail_price_pkr)
      END AS half_price_pkr,
      CASE
        WHEN COALESCE(mp_sel.is_full_active, TRUE) = FALSE THEN NULL
        ELSE COALESCE(ROUND(mp_sel.approved_customer_full_pkr)::INT, ov.full_price_pkr, p.full_retail_price_pkr)
      END AS full_price_pkr,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'variant_id', v.id,
            'display_name', v.display_name,
            'description', v.description,
            'size_measurement', v.size_measurement,
            'sort_order', v.sort_order,
            'customer_price_pkr', ROUND(v.approved_customer_price_pkr, 2)
          ) ORDER BY v.sort_order ASC, v.created_at ASC)
          FROM public.merchant_product_variants v
          WHERE v.merchant_id = mp_sel.merchant_id
            AND v.product_id = p.id
            AND v.approval_status = 'APPROVED'
            AND v.is_active = TRUE
            AND v.approved_customer_price_pkr IS NOT NULL
        ),
        '[]'::jsonb
      ) AS variants,
      -- Opaque per-product merchant cohort digest (NEVER leaks raw merchant_id or private configs)
      CASE WHEN mp_sel.merchant_id IS NOT NULL THEN encode(digest(mp_sel.merchant_id, 'sha256'), 'hex') ELSE NULL END AS merchant_cohort_key,
      (mp_sel.merchant_id IS NOT NULL) AS has_approved_merchant_in_area,
      COALESCE(
        (
          SELECT pgi_p.image_url
          FROM public.product_gallery_images pgi_p
          WHERE pgi_p.product_id = p.id AND pgi_p.is_active = TRUE
          ORDER BY pgi_p.is_primary DESC, pgi_p.sort_order ASC, pgi_p.created_at ASC
          LIMIT 1
        ),
        NULLIF(TRIM(p.image_url), '')
      ) AS primary_image_url,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'id', pgi.id::TEXT,
            'image_url', pgi.image_url,
            'thumbnail_url', pgi.thumbnail_url,
            'label', pgi.label,
            'is_primary', pgi.is_primary,
            'sort_order', pgi.sort_order
          ) ORDER BY pgi.is_primary DESC, pgi.sort_order ASC, pgi.created_at ASC)
          FROM public.product_gallery_images pgi
          WHERE pgi.product_id = p.id
            AND pgi.is_active = TRUE
        ),
        '[]'::jsonb
      ) AS gallery_images
    FROM public.products p
    LEFT JOIN LATERAL (
      SELECT mp.*
      FROM public.merchant_products mp
      JOIN public.merchants m ON m.id = mp.merchant_id
      WHERE mp.product_id = p.id
        AND mp.is_available = TRUE
        AND mp.is_out_of_stock_today = FALSE
        AND mp.approval_status = 'APPROVED'
        AND m.is_active = TRUE
        AND m.status = 'ACTIVE'
        AND (
          v_area IS NULL OR EXISTS (
            SELECT 1 FROM public.delivery_area_merchants dam
            WHERE dam.area_id = v_area AND dam.merchant_id = m.id AND dam.is_active = TRUE
          )
        )
      ORDER BY
        CASE mp.pricing_mode WHEN 'VARIANT' THEN 0 WHEN 'HALF_FULL' THEN 1 ELSE 2 END,
        mp.approved_at DESC NULLS LAST
      LIMIT 1
    ) mp_sel ON TRUE
    LEFT JOIN LATERAL (
      SELECT pl.standard_price_pkr, pl.half_price_pkr, pl.full_price_pkr
      FROM public.price_lists pl
      WHERE pl.type = 'AREA_RETAIL_OVERRIDE'
        AND v_area IS NOT NULL
        AND pl.area_id = v_area
        AND pl.product_id = p.id
        AND pl.is_active = TRUE
        AND pl.effective_from <= NOW()
        AND (pl.effective_to IS NULL OR pl.effective_to >= NOW())
      ORDER BY pl.effective_from DESC
      LIMIT 1
    ) ov ON TRUE
    WHERE p.is_active = TRUE AND p.is_available = TRUE
    ORDER BY p.sort_order ASC, p.name ASC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.get_public_catalog_pricing(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_catalog_pricing(TEXT) TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- 5. Super Admin RPCs — Product Gallery Management
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.admin_list_product_gallery(
  p_product_id TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      pgi.id::TEXT AS id,
      pgi.product_id,
      pgi.image_url,
      pgi.thumbnail_url,
      pgi.storage_object_path,
      pgi.label,
      pgi.is_primary,
      pgi.sort_order,
      pgi.is_active
    FROM public.product_gallery_images pgi
    WHERE pgi.product_id = p_product_id
      AND pgi.is_active = TRUE
    ORDER BY pgi.is_primary DESC, pgi.sort_order ASC, pgi.created_at ASC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_product_gallery(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_product_gallery(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_save_product_gallery(
  p_product_id TEXT,
  p_images JSONB,
  p_reason TEXT DEFAULT 'Admin product gallery update'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_before JSONB;
  v_after JSONB;
  v_primary_url TEXT;
  v_elem JSONB;
  v_idx INT := 0;
  v_has_primary BOOLEAN := FALSE;
  v_max_images INT := 8;
  v_img_url TEXT;
  v_thumb_url TEXT;
  v_storage_path TEXT;
  v_label TEXT;
  v_is_primary BOOLEAN;
  v_id UUID;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.products WHERE id = p_product_id) THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF p_images IS NULL OR jsonb_typeof(p_images) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_GALLERY_ARRAY';
  END IF;

  SELECT COALESCE((value ->> 'max_images_per_product')::INT, 8)
  INTO v_max_images
  FROM public.app_settings
  WHERE key = 'product_gallery_config';
  v_max_images := LEAST(GREATEST(COALESCE(v_max_images, 8), 1), 12);

  IF jsonb_array_length(p_images) > v_max_images THEN
    RAISE EXCEPTION 'MAX_GALLERY_IMAGES_EXCEEDED';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', id, 'image_url', image_url, 'is_primary', is_primary, 'sort_order', sort_order
  ) ORDER BY sort_order ASC), '[]'::jsonb)
  INTO v_before
  FROM public.product_gallery_images
  WHERE product_id = p_product_id AND is_active = TRUE;

  -- Soft-deactivate prior rows cleanly (safe reference handling; never breaks external references)
  UPDATE public.product_gallery_images
  SET is_active = FALSE, is_primary = FALSE, updated_at = NOW()
  WHERE product_id = p_product_id AND is_active = TRUE;

  FOR v_elem IN SELECT value FROM jsonb_array_elements(p_images)
  LOOP
    v_img_url := NULLIF(TRIM(COALESCE(v_elem ->> 'image_url', '')), '');
    IF v_img_url IS NULL THEN
      CONTINUE;
    END IF;
    v_thumb_url := NULLIF(TRIM(COALESCE(v_elem ->> 'thumbnail_url', '')), '');
    v_storage_path := NULLIF(TRIM(COALESCE(v_elem ->> 'storage_object_path', '')), '');
    v_label := NULLIF(LEFT(TRIM(COALESCE(v_elem ->> 'label', '')), 40), '');
    v_is_primary := COALESCE((v_elem ->> 'is_primary')::BOOLEAN, FALSE) AND NOT v_has_primary;
    IF v_is_primary THEN
      v_has_primary := TRUE;
      v_primary_url := v_img_url;
    END IF;

    BEGIN
      v_id := NULLIF(TRIM(COALESCE(v_elem ->> 'id', '')), '')::UUID;
    EXCEPTION WHEN OTHERS THEN
      v_id := NULL;
    END;

    IF v_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.product_gallery_images WHERE id = v_id AND product_id = p_product_id
    ) THEN
      UPDATE public.product_gallery_images
      SET
        image_url = v_img_url,
        thumbnail_url = v_thumb_url,
        storage_object_path = v_storage_path,
        label = v_label,
        is_primary = v_is_primary,
        sort_order = v_idx,
        is_active = TRUE,
        updated_at = NOW()
      WHERE id = v_id AND product_id = p_product_id;
    ELSE
      INSERT INTO public.product_gallery_images (
        product_id, image_url, thumbnail_url, storage_object_path, label, is_primary, sort_order, is_active
      )
      VALUES (
        p_product_id, v_img_url, v_thumb_url, v_storage_path, v_label, v_is_primary, v_idx, TRUE
      );
    END IF;
    v_idx := v_idx + 1;
  END LOOP;

  -- Ensure first active image is marked primary if caller did not designate one
  IF NOT v_has_primary THEN
    WITH first_img AS (
      SELECT id, image_url
      FROM public.product_gallery_images
      WHERE product_id = p_product_id AND is_active = TRUE
      ORDER BY sort_order ASC, created_at ASC
      LIMIT 1
    )
    UPDATE public.product_gallery_images pgi
    SET is_primary = TRUE, updated_at = NOW()
    FROM first_img
    WHERE pgi.id = first_img.id
    RETURNING first_img.image_url INTO v_primary_url;
  END IF;

  -- Sync primary URL onto public.products for backward compatibility
  UPDATE public.products
  SET image_url = v_primary_url, updated_at = NOW()
  WHERE id = p_product_id;

  SELECT public.admin_list_product_gallery(p_product_id) INTO v_after;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'UPDATE_PRODUCT_GALLERY',
    'product_gallery_images', p_product_id,
    v_before, v_after,
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin product gallery update')
  );

  RETURN v_after;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_save_product_gallery(TEXT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_product_gallery(TEXT, JSONB, TEXT) TO authenticated;

-- Extend admin_list_products to include gallery_images (preserving all 009 fields)
CREATE OR REPLACE FUNCTION public.admin_list_products(
  p_search TEXT DEFAULT NULL,
  p_category_id TEXT DEFAULT NULL,
  p_include_inactive BOOLEAN DEFAULT TRUE,
  p_limit INT DEFAULT 40,
  p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB;
  v_search TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
  v_cat TEXT := NULLIF(TRIM(COALESCE(p_category_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 150);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      p.id,
      p.category_id,
      COALESCE(c.name, p.category_id) AS category_name,
      p.name,
      p.description,
      p.image_key,
      COALESCE(
        (
          SELECT pgi_p.image_url
          FROM public.product_gallery_images pgi_p
          WHERE pgi_p.product_id = p.id AND pgi_p.is_active = TRUE
          ORDER BY pgi_p.is_primary DESC, pgi_p.sort_order ASC, pgi_p.created_at ASC
          LIMIT 1
        ),
        p.image_url
      ) AS image_url,
      p.base_retail_price_pkr,
      p.original_retail_price_pkr,
      p.half_retail_price_pkr,
      p.full_retail_price_pkr,
      p.rating,
      p.prep_minutes_label,
      p.is_available,
      p.is_popular,
      p.is_best_seller,
      p.is_recommended,
      p.badge_label,
      p.spice_level,
      p.is_active,
      p.sort_order,
      (SELECT COUNT(*)::INT FROM public.merchant_products mp WHERE mp.product_id = p.id AND mp.is_available = TRUE AND mp.approval_status = 'APPROVED') AS approved_merchants_count,
      (SELECT COUNT(*)::INT FROM public.merchant_products mp WHERE mp.product_id = p.id AND (mp.has_pending_price_change = TRUE OR mp.approval_status = 'PENDING')) AS pending_approvals_count,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'area_id', pl.area_id,
            'area_name', COALESCE(da.name, pl.area_id),
            'standard_price_pkr', pl.standard_price_pkr,
            'half_price_pkr', pl.half_price_pkr,
            'full_price_pkr', pl.full_price_pkr
          ) ORDER BY da.name ASC)
          FROM public.price_lists pl
          LEFT JOIN public.delivery_areas da ON da.id = pl.area_id
          WHERE pl.product_id = p.id
            AND pl.type = 'AREA_RETAIL_OVERRIDE'
            AND pl.is_active = TRUE
        ),
        '[]'::jsonb
      ) AS area_overrides,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'id', pgi.id::TEXT,
            'image_url', pgi.image_url,
            'thumbnail_url', pgi.thumbnail_url,
            'storage_object_path', pgi.storage_object_path,
            'label', pgi.label,
            'is_primary', pgi.is_primary,
            'sort_order', pgi.sort_order
          ) ORDER BY pgi.is_primary DESC, pgi.sort_order ASC, pgi.created_at ASC)
          FROM public.product_gallery_images pgi
          WHERE pgi.product_id = p.id AND pgi.is_active = TRUE
        ),
        '[]'::jsonb
      ) AS gallery_images
    FROM public.products p
    LEFT JOIN public.product_categories c ON c.id = p.category_id
    WHERE (COALESCE(p_include_inactive, TRUE) OR p.is_active = TRUE)
      AND (v_cat IS NULL OR v_cat = 'ALL' OR p.category_id = v_cat)
      AND (
        v_search IS NULL
        OR p.name ILIKE '%' || v_search || '%'
        OR p.description ILIKE '%' || v_search || '%'
        OR p.id ILIKE '%' || v_search || '%'
      )
    ORDER BY p.sort_order ASC, p.name ASC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 6. Super Admin RPCs — Category Relationships Management
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.admin_list_category_relationships()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      r.id::TEXT AS id,
      r.source_category_id,
      COALESCE(cs.name, r.source_category_id) AS source_category_name,
      r.related_category_id,
      COALESCE(cr.name, r.related_category_id) AS related_category_name,
      r.display_order,
      r.is_enabled,
      r.max_products_to_display,
      r.section_title_override,
      r.display_image_url
    FROM public.category_relationships r
    LEFT JOIN public.product_categories cs ON cs.id = r.source_category_id
    LEFT JOIN public.product_categories cr ON cr.id = r.related_category_id
    ORDER BY r.source_category_id ASC, r.display_order ASC, cr.name ASC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_category_relationships() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_category_relationships() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_category_relationship(
  p_id UUID DEFAULT NULL,
  p_source_category_id TEXT DEFAULT '',
  p_related_category_id TEXT DEFAULT '',
  p_display_order INT DEFAULT 0,
  p_is_enabled BOOLEAN DEFAULT TRUE,
  p_max_products_to_display INT DEFAULT 3,
  p_section_title_override TEXT DEFAULT NULL,
  p_display_image_url TEXT DEFAULT NULL,
  p_reason TEXT DEFAULT 'Admin category relationship update'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_source TEXT := UPPER(TRIM(COALESCE(p_source_category_id, '')));
  v_related TEXT := UPPER(TRIM(COALESCE(p_related_category_id, '')));
  v_max INT := COALESCE(p_max_products_to_display, 3);
  v_title TEXT := NULLIF(LEFT(TRIM(COALESCE(p_section_title_override, '')), 80), '');
  v_img TEXT := NULLIF(TRIM(COALESCE(p_display_image_url, '')), '');
  v_id UUID := p_id;
  v_before JSONB;
  v_after JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_source = '' OR v_related = '' THEN
    RAISE EXCEPTION 'CATEGORY_REQUIRED';
  END IF;
  IF v_source = v_related THEN
    RAISE EXCEPTION 'SELF_CATEGORY_RELATIONSHIP_NOT_ALLOWED';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product_categories WHERE id = v_source) THEN
    RAISE EXCEPTION 'SOURCE_CATEGORY_NOT_FOUND';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product_categories WHERE id = v_related) THEN
    RAISE EXCEPTION 'RELATED_CATEGORY_NOT_FOUND';
  END IF;
  IF v_max < 2 OR v_max > 3 THEN
    RAISE EXCEPTION 'INVALID_MAX_PRODUCTS_RANGE';
  END IF;

  IF v_id IS NOT NULL THEN
    SELECT to_jsonb(r) INTO v_before
    FROM public.category_relationships r WHERE r.id = v_id FOR UPDATE;
  ELSE
    SELECT to_jsonb(r) INTO v_before
    FROM public.category_relationships r
    WHERE r.source_category_id = v_source AND r.related_category_id = v_related
    FOR UPDATE;
  END IF;

  IF v_id IS NOT NULL AND v_before IS NOT NULL THEN
    UPDATE public.category_relationships
    SET
      source_category_id = v_source,
      related_category_id = v_related,
      display_order = GREATEST(COALESCE(p_display_order, 0), 0),
      is_enabled = COALESCE(p_is_enabled, TRUE),
      max_products_to_display = v_max,
      section_title_override = v_title,
      display_image_url = v_img,
      updated_at = NOW()
    WHERE id = v_id
    RETURNING to_jsonb(category_relationships.*) INTO v_after;
  ELSE
    INSERT INTO public.category_relationships (
      source_category_id, related_category_id, display_order, is_enabled,
      max_products_to_display, section_title_override, display_image_url, updated_at
    )
    VALUES (
      v_source, v_related, GREATEST(COALESCE(p_display_order, 0), 0),
      COALESCE(p_is_enabled, TRUE), v_max, v_title, v_img, NOW()
    )
    ON CONFLICT (source_category_id, related_category_id) DO UPDATE SET
      display_order = EXCLUDED.display_order,
      is_enabled = EXCLUDED.is_enabled,
      max_products_to_display = EXCLUDED.max_products_to_display,
      section_title_override = EXCLUDED.section_title_override,
      display_image_url = EXCLUDED.display_image_url,
      updated_at = NOW()
    RETURNING to_jsonb(category_relationships.*) INTO v_after;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN v_before IS NULL THEN 'CREATE_CATEGORY_RELATIONSHIP' ELSE 'UPDATE_CATEGORY_RELATIONSHIP' END,
    'category_relationships', v_after ->> 'id',
    v_before, v_after,
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin category relationship update')
  );

  RETURN v_after;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_category_relationship(UUID, TEXT, TEXT, INT, BOOLEAN, INT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_category_relationship(UUID, TEXT, TEXT, INT, BOOLEAN, INT, TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_category_relationship(
  p_id UUID,
  p_reason TEXT DEFAULT 'Removed category relationship'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_before JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT to_jsonb(r) INTO v_before
  FROM public.category_relationships r WHERE r.id = p_id FOR UPDATE;
  IF v_before IS NULL THEN
    RAISE EXCEPTION 'CATEGORY_RELATIONSHIP_NOT_FOUND';
  END IF;

  DELETE FROM public.category_relationships WHERE id = p_id;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'DELETE_CATEGORY_RELATIONSHIP',
    'category_relationships', p_id::TEXT,
    v_before, NULL,
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Removed category relationship')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_delete_category_relationship(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_category_relationship(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_reorder_category_relationships(
  p_source_category_id TEXT,
  p_ordered_ids JSONB,
  p_reason TEXT DEFAULT 'Reordered related categories'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_source TEXT := UPPER(TRIM(COALESCE(p_source_category_id, '')));
  v_id_text TEXT;
  v_idx INT := 0;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF p_ordered_ids IS NULL OR jsonb_typeof(p_ordered_ids) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_ORDER_ARRAY';
  END IF;

  FOR v_id_text IN SELECT jsonb_array_elements_text(p_ordered_ids)
  LOOP
    UPDATE public.category_relationships
    SET display_order = v_idx, updated_at = NOW()
    WHERE id = v_id_text::UUID AND source_category_id = v_source;
    v_idx := v_idx + 1;
  END LOOP;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'REORDER_CATEGORY_RELATIONSHIPS',
    'category_relationships', v_source,
    jsonb_build_object('ordered_ids', p_ordered_ids),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Reordered related categories')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reorder_category_relationships(TEXT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reorder_category_relationships(TEXT, JSONB, TEXT) TO authenticated;
