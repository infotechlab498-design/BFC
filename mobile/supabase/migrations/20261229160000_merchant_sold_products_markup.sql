-- Super Admin product lists for a merchant include products that merchant sells,
-- including shared catalog items. A merchant product markup overrides the
-- product markup and the merchant's general percentage for that merchant only.

ALTER TABLE public.merchant_products
  ADD COLUMN IF NOT EXISTS platform_markup_percent NUMERIC(6,2);

ALTER TABLE public.merchant_products
  DROP CONSTRAINT IF EXISTS merchant_products_platform_markup_percent_check;

ALTER TABLE public.merchant_products
  ADD CONSTRAINT merchant_products_platform_markup_percent_check
  CHECK (
    platform_markup_percent IS NULL
    OR (platform_markup_percent >= 0 AND platform_markup_percent <= 100)
  );

CREATE OR REPLACE FUNCTION public._get_effective_product_markup_percent(
  p_merchant_id TEXT,
  p_product_id TEXT
)
RETURNS NUMERIC(6,2)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_pct NUMERIC(6,2);
BEGIN
  SELECT ROUND(mp.platform_markup_percent, 2) INTO v_pct
  FROM public.merchant_products mp
  WHERE mp.merchant_id = p_merchant_id
    AND mp.product_id = p_product_id
    AND mp.platform_markup_percent IS NOT NULL;

  IF v_pct IS NOT NULL THEN
    RETURN v_pct;
  END IF;

  SELECT ROUND(p.platform_markup_percent, 2) INTO v_pct
  FROM public.products p
  WHERE p.id = p_product_id
    AND p.platform_markup_percent IS NOT NULL;

  IF v_pct IS NOT NULL THEN
    RETURN v_pct;
  END IF;

  RETURN public._get_effective_merchant_platform_charge_percent_internal(p_merchant_id, NOW());
END;
$$;

REVOKE ALL ON FUNCTION public._get_effective_product_markup_percent(TEXT, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reprice_product_markup_for_sellers(
  p_product_id TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT;
BEGIN
  FOR v_merchant IN
    SELECT mp.merchant_id
    FROM public.merchant_products mp
    WHERE mp.product_id = p_product_id
  LOOP
    PERFORM public.reprice_merchant_product_markup(v_merchant, p_product_id);
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.reprice_product_markup_for_sellers(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_products(
  p_search TEXT DEFAULT NULL,
  p_category_id TEXT DEFAULT NULL,
  p_include_inactive BOOLEAN DEFAULT TRUE,
  p_limit INT DEFAULT 40,
  p_offset INT DEFAULT 0,
  p_merchant_id TEXT DEFAULT NULL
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
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 300);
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
      p.image_url,
      p.base_retail_price_pkr,
      p.is_available,
      p.is_active,
      p.owner_merchant_id,
      COALESCE(v_merchant, p.owner_merchant_id) AS merchant_id,
      m.name AS merchant_name,
      COALESCE(mp.platform_markup_percent, p.platform_markup_percent) AS product_markup_percent,
      CASE
        WHEN COALESCE(v_merchant, p.owner_merchant_id) IS NULL THEN NULL
        ELSE public._get_effective_merchant_platform_charge_percent_internal(
          COALESCE(v_merchant, p.owner_merchant_id),
          NOW()
        )
      END AS merchant_markup_percent,
      CASE
        WHEN COALESCE(v_merchant, p.owner_merchant_id) IS NULL THEN p.platform_markup_percent
        ELSE public._get_effective_product_markup_percent(
          COALESCE(v_merchant, p.owner_merchant_id),
          p.id
        )
      END AS effective_markup_percent,
      COALESCE(
        mp.approved_supply_standard_pkr,
        mp.pending_supply_standard_pkr
      ) AS merchant_price_pkr,
      mp.approval_status,
      (
        SELECT COUNT(*)::INT
        FROM public.merchant_product_variants v
        WHERE v.product_id = p.id
          AND v.is_active
          AND (
            COALESCE(v_merchant, p.owner_merchant_id) IS NULL
            OR v.merchant_id = COALESCE(v_merchant, p.owner_merchant_id)
          )
      ) AS variant_count
    FROM public.products p
    LEFT JOIN public.product_categories c ON c.id = p.category_id
    LEFT JOIN public.merchant_products mp
      ON mp.product_id = p.id
     AND mp.merchant_id = COALESCE(v_merchant, p.owner_merchant_id)
    LEFT JOIN public.merchants m
      ON m.id = COALESCE(v_merchant, p.owner_merchant_id)
    WHERE (COALESCE(p_include_inactive, TRUE) OR p.is_active = TRUE)
      AND (v_cat IS NULL OR v_cat = 'ALL' OR p.category_id = v_cat)
      AND (
        v_merchant IS NULL
        OR p.owner_merchant_id = v_merchant
        OR EXISTS (
          SELECT 1
          FROM public.merchant_products sold
          WHERE sold.product_id = p.id
            AND sold.merchant_id = v_merchant
        )
      )
      AND (
        v_search IS NULL
        OR p.name ILIKE '%' || v_search || '%'
        OR p.description ILIKE '%' || v_search || '%'
        OR p.id ILIKE '%' || v_search || '%'
        OR COALESCE(m.name, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY p.sort_order ASC, p.name ASC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_pending_supply_prices(
  p_filter_status TEXT DEFAULT 'PENDING',
  p_limit INT DEFAULT 60,
  p_offset INT DEFAULT 0,
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_filter TEXT := UPPER(TRIM(COALESCE(p_filter_status, 'PENDING')));
  v_limit INT := GREATEST(1, LEAST(200, COALESCE(p_limit, 60)));
  v_offset INT := GREATEST(0, COALESCE(p_offset, 0));
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      mp.merchant_id,
      m.name AS merchant_name,
      mp.product_id,
      p.name AS product_name,
      p.description,
      p.category_id,
      p.owner_merchant_id,
      COALESCE(mp.platform_markup_percent, p.platform_markup_percent) AS product_markup_percent,
      public._get_effective_merchant_platform_charge_percent_internal(mp.merchant_id, NOW()) AS merchant_markup_percent,
      mp.pricing_mode,
      mp.pending_pricing_mode,
      p.base_retail_price_pkr,
      mp.approved_supply_standard_pkr,
      mp.pending_supply_standard_pkr,
      COALESCE(mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC(12,2)) AS approved_base_std_pkr,
      COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC(12,2)) AS pending_base_std_pkr,
      mc.pct AS current_platform_markup_percent,
      mp.applied_markup_percent,
      mp.approved_customer_std_pkr,
      public.calculate_markup_price(
        COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC, mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC),
        mc.pct
      ) AS preview_customer_price_std_pkr,
      mp.approval_status,
      mp.has_pending_price_change,
      mp.is_available,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'variant_id', v.id,
            'display_name', v.display_name,
            'pending_display_name', v.pending_display_name,
            'is_active', v.is_active,
            'merchant_base_price_pkr', v.merchant_base_price_pkr,
            'pending_base_price_pkr', v.pending_base_price_pkr,
            'approved_customer_price_pkr', v.approved_customer_price_pkr,
            'preview_customer_price_pkr', public.calculate_markup_price(COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr), mc.pct),
            'approval_status', v.approval_status
          ) ORDER BY v.sort_order ASC, v.created_at ASC)
          FROM public.merchant_product_variants v
          WHERE v.merchant_id = mp.merchant_id AND v.product_id = mp.product_id
        ),
        '[]'::jsonb
      ) AS variants
    FROM public.merchant_products mp
    JOIN public.merchants m ON m.id = mp.merchant_id
    JOIN public.products p ON p.id = mp.product_id
    CROSS JOIN LATERAL (
      SELECT public._get_effective_product_markup_percent(mp.merchant_id, mp.product_id) AS pct
    ) mc
    WHERE (v_merchant IS NULL OR mp.merchant_id = v_merchant)
      AND (
        (v_filter = 'PENDING' AND (
          mp.has_pending_price_change = TRUE
          OR mp.approval_status = 'PENDING'
          OR EXISTS (
            SELECT 1 FROM public.merchant_product_variants vp
            WHERE vp.merchant_id = mp.merchant_id AND vp.product_id = mp.product_id
              AND (vp.has_pending_change = TRUE OR vp.approval_status = 'PENDING')
          )
        ))
        OR (v_filter = 'APPROVED' AND mp.approval_status = 'APPROVED' AND mp.has_pending_price_change = FALSE)
        OR (v_filter = 'REJECTED' AND mp.approval_status = 'REJECTED')
        OR (v_filter = 'ALL')
      )
    ORDER BY
      CASE WHEN mp.has_pending_price_change = TRUE OR mp.approval_status = 'PENDING' THEN 0 ELSE 1 END,
      COALESCE(mp.pending_submitted_at, mp.updated_at) DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_pending_supply_prices(TEXT, INT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_pending_supply_prices(TEXT, INT, INT, TEXT) TO authenticated;

DROP FUNCTION IF EXISTS public.admin_update_catalog_product(TEXT, TEXT, TEXT, TEXT, NUMERIC, BOOLEAN, TEXT);

CREATE OR REPLACE FUNCTION public.admin_update_catalog_product(
  p_product_id TEXT,
  p_name TEXT,
  p_description TEXT,
  p_category_id TEXT,
  p_platform_markup_percent NUMERIC DEFAULT NULL,
  p_clear_product_markup BOOLEAN DEFAULT FALSE,
  p_reason TEXT DEFAULT 'Admin product update',
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := TRIM(COALESCE(p_product_id, ''));
  v_name TEXT := TRIM(COALESCE(p_name, ''));
  v_category TEXT := UPPER(TRIM(COALESCE(p_category_id, '')));
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
  v_owner TEXT;
  v_markup NUMERIC(6,2);
  v_touch_markup BOOLEAN := COALESCE(p_clear_product_markup, FALSE) OR p_platform_markup_percent IS NOT NULL;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_id = '' OR char_length(v_name) < 2 THEN
    RAISE EXCEPTION 'Product title is required.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product_categories WHERE id = v_category) THEN
    RAISE EXCEPTION 'Choose a valid category.';
  END IF;
  IF p_platform_markup_percent IS NOT NULL
     AND (p_platform_markup_percent < 0 OR p_platform_markup_percent > 100) THEN
    RAISE EXCEPTION 'Product markup must be between 0 and 100.';
  END IF;

  SELECT owner_merchant_id INTO v_owner
  FROM public.products
  WHERE id = v_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found.';
  END IF;

  IF v_merchant IS NOT NULL
     AND v_merchant IS DISTINCT FROM v_owner
     AND NOT EXISTS (
       SELECT 1
       FROM public.merchant_products
       WHERE merchant_id = v_merchant
         AND product_id = v_id
     ) THEN
    RAISE EXCEPTION 'This merchant does not sell this product.';
  END IF;

  v_markup := CASE
    WHEN COALESCE(p_clear_product_markup, FALSE) THEN NULL
    WHEN p_platform_markup_percent IS NULL THEN NULL
    ELSE ROUND(p_platform_markup_percent, 2)
  END;

  UPDATE public.products
  SET name = v_name,
      description = TRIM(COALESCE(p_description, '')),
      category_id = v_category,
      platform_markup_percent = CASE
        WHEN NOT v_touch_markup THEN platform_markup_percent
        WHEN v_merchant IS NULL OR v_merchant IS NOT DISTINCT FROM v_owner THEN v_markup
        ELSE platform_markup_percent
      END,
      updated_at = NOW()
  WHERE id = v_id;

  IF v_touch_markup AND v_merchant IS NOT NULL THEN
    UPDATE public.merchant_products
    SET platform_markup_percent = v_markup,
        updated_at = NOW()
    WHERE merchant_id = v_merchant
      AND product_id = v_id;
    PERFORM public.reprice_merchant_product_markup(v_merchant, v_id);
  ELSIF v_touch_markup THEN
    PERFORM public.reprice_product_markup_for_sellers(v_id);
  ELSIF v_owner IS NOT NULL THEN
    PERFORM public.reprice_merchant_product_markup(v_owner, v_id);
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'UPDATE_CATALOG_PRODUCT', 'products', v_id,
    jsonb_build_object(
      'name', v_name,
      'category_id', v_category,
      'platform_markup_percent', v_markup,
      'owner_merchant_id', v_owner,
      'merchant_id', v_merchant,
      'markup_updated', v_touch_markup
    ),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin product update')
  );

  RETURN jsonb_build_object(
    'product_id', v_id,
    'platform_markup_percent', v_markup,
    'owner_merchant_id', v_owner,
    'merchant_id', v_merchant
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_catalog_product(TEXT, TEXT, TEXT, TEXT, NUMERIC, BOOLEAN, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_catalog_product(TEXT, TEXT, TEXT, TEXT, NUMERIC, BOOLEAN, TEXT, TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
