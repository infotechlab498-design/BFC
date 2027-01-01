-- Super Admin product delete, bulk inactive, and area availability.
-- Products with order or deal history are deactivated instead of removed.
-- Customers only see products that an approved merchant can sell in their area,
-- and an explicit area hide keeps that product off the customer catalog there.

CREATE TABLE IF NOT EXISTS public.product_area_availability (
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  area_id TEXT NOT NULL REFERENCES public.delivery_areas(id) ON DELETE CASCADE,
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  reason TEXT NOT NULL DEFAULT '',
  updated_by_uid UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (product_id, area_id)
);

ALTER TABLE public.product_area_availability ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.is_product_available_in_area(
  p_product_id TEXT,
  p_area_id TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_product public.products%ROWTYPE;
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_hidden BOOLEAN := FALSE;
BEGIN
  SELECT * INTO v_product
  FROM public.products
  WHERE id = NULLIF(TRIM(COALESCE(p_product_id, '')), '');
  IF NOT FOUND OR v_product.is_active IS NOT TRUE OR v_product.is_available IS NOT TRUE THEN
    RETURN FALSE;
  END IF;

  IF v_area IS NULL THEN
    RETURN TRUE;
  END IF;

  SELECT COALESCE(NOT paa.is_available, FALSE) INTO v_hidden
  FROM public.product_area_availability paa
  WHERE paa.product_id = v_product.id
    AND paa.area_id = v_area;
  IF COALESCE(v_hidden, FALSE) THEN
    RETURN FALSE;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.merchant_products mp
    JOIN public.merchants m ON m.id = mp.merchant_id
    WHERE mp.product_id = v_product.id
      AND mp.is_available = TRUE
      AND COALESCE(mp.is_out_of_stock_today, FALSE) = FALSE
      AND mp.approval_status = 'APPROVED'
      AND m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND EXISTS (
        SELECT 1
        FROM public.delivery_area_merchants dam
        WHERE dam.area_id = v_area
          AND dam.merchant_id = m.id
          AND dam.is_active = TRUE
      )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.is_product_available_in_area(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_product_available_in_area(TEXT, TEXT) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_product_area_availability(
  p_product_id TEXT,
  p_area_id TEXT,
  p_available BOOLEAN,
  p_reason TEXT DEFAULT 'Area product availability'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_product TEXT := NULLIF(TRIM(COALESCE(p_product_id, '')), '');
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_reason TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_reason, '')), ''), 'Area product availability');
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_product IS NULL OR NOT EXISTS (SELECT 1 FROM public.products WHERE id = v_product) THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF v_area IS NULL OR NOT EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = v_area) THEN
    RAISE EXCEPTION 'AREA_NOT_FOUND';
  END IF;

  INSERT INTO public.product_area_availability (
    product_id, area_id, is_available, reason, updated_by_uid, updated_at
  ) VALUES (
    v_product, v_area, COALESCE(p_available, TRUE), v_reason, auth.uid(), NOW()
  )
  ON CONFLICT (product_id, area_id) DO UPDATE
  SET is_available = EXCLUDED.is_available,
      reason = EXCLUDED.reason,
      updated_by_uid = EXCLUDED.updated_by_uid,
      updated_at = NOW();

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, after_state, reason
  ) VALUES (
    auth.uid(),
    'SUPER_ADMIN',
    CASE WHEN COALESCE(p_available, TRUE) THEN 'SHOW_PRODUCT_IN_AREA' ELSE 'HIDE_PRODUCT_IN_AREA' END,
    'product_area_availability',
    v_area || ':' || v_product,
    jsonb_build_object('product_id', v_product, 'area_id', v_area, 'is_available', COALESCE(p_available, TRUE)),
    v_reason
  );

  RETURN jsonb_build_object(
    'product_id', v_product,
    'area_id', v_area,
    'is_available', COALESCE(p_available, TRUE)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_product_area_availability(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_product_area_availability(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_product(
  p_product_id TEXT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := NULLIF(TRIM(COALESCE(p_product_id, '')), '');
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_product public.products%ROWTYPE;
  v_has_history BOOLEAN := FALSE;
  v_mode TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = v_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;

  v_has_history :=
    EXISTS (SELECT 1 FROM public.order_items WHERE product_id = v_id)
    OR (
      to_regclass('public.merchant_deal_items') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_deal_items WHERE product_id = v_id)
    );

  UPDATE public.merchant_products
  SET is_available = FALSE,
      updated_at = NOW()
  WHERE product_id = v_id;

  IF v_has_history THEN
    UPDATE public.products
    SET is_active = FALSE,
        is_available = FALSE,
        updated_at = NOW()
    WHERE id = v_id;
    v_mode := 'ARCHIVED';
  ELSE
    BEGIN
      DELETE FROM public.products WHERE id = v_id;
      v_mode := 'REMOVED';
    EXCEPTION
      WHEN foreign_key_violation THEN
        UPDATE public.products
        SET is_active = FALSE,
            is_available = FALSE,
            updated_at = NOW()
        WHERE id = v_id;
        v_mode := 'ARCHIVED';
    END;
  END IF;

  UPDATE public.product_categories
  SET item_count = (
        SELECT COUNT(*)::INT
        FROM public.products
        WHERE category_id = v_product.category_id
          AND is_active = TRUE
      ),
      updated_at = NOW()
  WHERE id = v_product.category_id;

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  ) VALUES (
    auth.uid(),
    'SUPER_ADMIN',
    'DELETE_PRODUCT',
    'products',
    v_id,
    jsonb_build_object('name', v_product.name, 'is_active', v_product.is_active),
    jsonb_build_object('mode', v_mode, 'deleted', TRUE),
    v_reason
  );

  RETURN jsonb_build_object('product_id', v_id, 'mode', v_mode, 'deleted', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_product(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_product(TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_products(
  p_product_ids TEXT[],
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT;
  v_results JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF p_product_ids IS NULL OR cardinality(p_product_ids) = 0 THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  FOREACH v_id IN ARRAY p_product_ids
  LOOP
    v_results := v_results || jsonb_build_array(public.admin_delete_product(v_id, p_reason));
  END LOOP;
  RETURN jsonb_build_object('deleted', TRUE, 'results', v_results);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_products(TEXT[], TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_products(TEXT[], TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_products_active(
  p_product_ids TEXT[],
  p_active BOOLEAN,
  p_reason TEXT DEFAULT 'Admin product activation change'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT;
  v_results JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF p_product_ids IS NULL OR cardinality(p_product_ids) = 0 THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  FOREACH v_id IN ARRAY p_product_ids
  LOOP
    v_results := v_results || jsonb_build_array(
      public.admin_set_product_active(v_id, COALESCE(p_active, FALSE), p_reason)
    );
  END LOOP;
  RETURN jsonb_build_object('updated', TRUE, 'results', v_results);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_products_active(TEXT[], BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_products_active(TEXT[], BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_public_catalog_pricing(
  p_area_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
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
      CASE WHEN mp_sel.merchant_id IS NOT NULL THEN encode(extensions.digest(mp_sel.merchant_id, 'sha256'), 'hex') ELSE NULL END AS merchant_cohort_key,
      (mp_sel.merchant_id IS NOT NULL) AS has_approved_merchant_in_area,
      public.is_product_available_in_area(p.id, v_area) AS is_available_in_area,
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
    WHERE p.is_active = TRUE
      AND p.is_available = TRUE
      AND (
        v_area IS NULL
        OR public.is_product_available_in_area(p.id, v_area)
      )
    ORDER BY p.sort_order ASC, p.name ASC
  ) t;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.get_public_catalog_pricing(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_catalog_pricing(TEXT) TO anon, authenticated;

DO $$
DECLARE
  v_def TEXT;
  v_old TEXT := $old$
      SELECT * INTO v_prod FROM public.products
      WHERE id = v_item ->> 'product_id' AND is_active = TRUE AND is_available = TRUE;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'PRODUCT_UNAVAILABLE', 'product_id', v_item ->> 'product_id');
      END IF;$old$;
  v_new TEXT := $new$
      SELECT * INTO v_prod FROM public.products
      WHERE id = v_item ->> 'product_id' AND is_active = TRUE AND is_available = TRUE;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'PRODUCT_UNAVAILABLE', 'product_id', v_item ->> 'product_id');
      END IF;
      IF NOT public.is_product_available_in_area(v_prod.id, p_area_id) THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'PRODUCT_UNAVAILABLE', 'product_id', v_prod.id);
      END IF;$new$;
BEGIN
  SELECT pg_get_functiondef('public._select_best_merchant(text,double precision,double precision,jsonb,text)'::regprocedure)
  INTO v_def;
  -- Windows checkouts store this file with CRLF. Live function text uses LF.
  v_def := replace(v_def, E'\r', '');
  v_old := replace(v_old, E'\r', '');
  v_new := replace(v_new, E'\r', '');
  IF position('is_product_available_in_area' in v_def) = 0 THEN
    IF position(v_old in v_def) = 0 THEN
      RAISE EXCEPTION 'CHECKOUT_AREA_PATCH_FAILED';
    END IF;
    v_def := replace(v_def, v_old, v_new);
    EXECUTE v_def;
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
