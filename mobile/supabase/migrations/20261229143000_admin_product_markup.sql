-- Super Admin merchant filters, catalog edits, and product-wise platform markup.
-- A product markup overrides the merchant's general percentage for that product only.

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS platform_markup_percent NUMERIC(6,2);

ALTER TABLE public.products
  DROP CONSTRAINT IF EXISTS products_platform_markup_percent_check;

ALTER TABLE public.products
  ADD CONSTRAINT products_platform_markup_percent_check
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

CREATE OR REPLACE FUNCTION public.reprice_merchant_product_markup(
  p_merchant_id TEXT,
  p_product_id TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_pct NUMERIC(6,2);
  v_std NUMERIC(12,2);
  v_half NUMERIC(12,2);
  v_full NUMERIC(12,2);
  v_min_customer INT;
BEGIN
  SELECT * INTO v_pct
  FROM public._get_effective_product_markup_percent(p_merchant_id, p_product_id);

  UPDATE public.merchant_product_variants
  SET applied_markup_percent = v_pct,
      approved_markup_amount_pkr = public.calculate_markup_amount(merchant_base_price_pkr, v_pct),
      approved_customer_price_pkr = public.calculate_markup_price(merchant_base_price_pkr, v_pct),
      updated_at = NOW()
  WHERE merchant_id = p_merchant_id
    AND product_id = p_product_id
    AND is_active
    AND approval_status = 'APPROVED'
    AND merchant_base_price_pkr IS NOT NULL;

  SELECT approved_base_std_pkr, approved_base_half_pkr, approved_base_full_pkr
    INTO v_std, v_half, v_full
  FROM public.merchant_products
  WHERE merchant_id = p_merchant_id
    AND product_id = p_product_id
    AND approval_status = 'APPROVED';

  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT MIN(ROUND(approved_customer_price_pkr)::INT)
    INTO v_min_customer
  FROM public.merchant_product_variants
  WHERE merchant_id = p_merchant_id
    AND product_id = p_product_id
    AND is_active
    AND approval_status = 'APPROVED'
    AND approved_customer_price_pkr IS NOT NULL;

  UPDATE public.merchant_products
  SET applied_markup_percent = v_pct,
      approved_markup_std_pkr = public.calculate_markup_amount(v_std, v_pct),
      approved_markup_half_pkr = public.calculate_markup_amount(v_half, v_pct),
      approved_markup_full_pkr = public.calculate_markup_amount(v_full, v_pct),
      approved_customer_std_pkr = COALESCE(
        v_min_customer,
        public.calculate_markup_price(v_std, v_pct)
      ),
      approved_customer_half_pkr = public.calculate_markup_price(v_half, v_pct),
      approved_customer_full_pkr = public.calculate_markup_price(v_full, v_pct),
      updated_at = NOW()
  WHERE merchant_id = p_merchant_id
    AND product_id = p_product_id;
END;
$$;

REVOKE ALL ON FUNCTION public.reprice_merchant_product_markup(TEXT, TEXT) FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_publish_owned_merchant_product ON public.merchant_products;
CREATE TRIGGER trg_publish_owned_merchant_product
  AFTER INSERT OR UPDATE OF approval_status, has_pending_price_change, is_available, approved_customer_std_pkr, applied_markup_percent
  ON public.merchant_products
  FOR EACH ROW
  EXECUTE FUNCTION public.publish_owned_merchant_product();

DROP FUNCTION IF EXISTS public.admin_list_pending_supply_prices(TEXT, INT, INT);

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
      p.platform_markup_percent AS product_markup_percent,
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

DROP FUNCTION IF EXISTS public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT);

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
      m.name AS merchant_name,
      p.platform_markup_percent AS product_markup_percent,
      CASE
        WHEN p.owner_merchant_id IS NULL THEN NULL
        ELSE public._get_effective_merchant_platform_charge_percent_internal(p.owner_merchant_id, NOW())
      END AS merchant_markup_percent,
      CASE
        WHEN p.owner_merchant_id IS NULL THEN p.platform_markup_percent
        ELSE public._get_effective_product_markup_percent(p.owner_merchant_id, p.id)
      END AS effective_markup_percent,
      mp.approved_supply_standard_pkr AS merchant_price_pkr,
      mp.approval_status,
      (
        SELECT COUNT(*)::INT
        FROM public.merchant_product_variants v
        WHERE v.product_id = p.id AND v.is_active
      ) AS variant_count
    FROM public.products p
    LEFT JOIN public.product_categories c ON c.id = p.category_id
    LEFT JOIN public.merchants m ON m.id = p.owner_merchant_id
    LEFT JOIN public.merchant_products mp
      ON mp.product_id = p.id
     AND mp.merchant_id = p.owner_merchant_id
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

CREATE OR REPLACE FUNCTION public.admin_update_catalog_product(
  p_product_id TEXT,
  p_name TEXT,
  p_description TEXT,
  p_category_id TEXT,
  p_platform_markup_percent NUMERIC DEFAULT NULL,
  p_clear_product_markup BOOLEAN DEFAULT FALSE,
  p_reason TEXT DEFAULT 'Admin product update'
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
  v_owner TEXT;
  v_markup NUMERIC(6,2);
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

  v_markup := CASE
    WHEN COALESCE(p_clear_product_markup, FALSE) THEN NULL
    WHEN p_platform_markup_percent IS NULL THEN (
      SELECT platform_markup_percent FROM public.products WHERE id = v_id
    )
    ELSE ROUND(p_platform_markup_percent, 2)
  END;

  UPDATE public.products
  SET name = v_name,
      description = TRIM(COALESCE(p_description, '')),
      category_id = v_category,
      platform_markup_percent = v_markup,
      updated_at = NOW()
  WHERE id = v_id;

  IF v_owner IS NOT NULL THEN
    PERFORM public.reprice_merchant_product_markup(v_owner, v_id);
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'UPDATE_CATALOG_PRODUCT', 'products', v_id,
    jsonb_build_object(
      'name', v_name,
      'category_id', v_category,
      'platform_markup_percent', v_markup,
      'owner_merchant_id', v_owner
    ),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin product update')
  );

  RETURN jsonb_build_object(
    'product_id', v_id,
    'platform_markup_percent', v_markup,
    'owner_merchant_id', v_owner
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_catalog_product(TEXT, TEXT, TEXT, TEXT, NUMERIC, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_catalog_product(TEXT, TEXT, TEXT, TEXT, NUMERIC, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_review_product_pricing(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_approve BOOLEAN,
  p_reason TEXT DEFAULT '',
  p_variant_id TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mp RECORD;
  v_var RECORD;
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_owner_uid UUID;
  v_product_name TEXT;
  v_markup_pct NUMERIC(6,2);
  v_target_mode TEXT;
  v_new_std NUMERIC(12,2);
  v_new_half NUMERIC(12,2);
  v_new_full NUMERIC(12,2);
  v_new_ver INT;
  v_var_base NUMERIC(12,2);
  v_var_markup NUMERIC(12,2);
  v_var_cust NUMERIC(12,2);
  v_var_ver INT;
  v_var_name TEXT;
  v_var_desc TEXT;
  v_var_meas TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = p_merchant_id;
  SELECT name INTO v_product_name FROM public.products WHERE id = p_product_id;
  v_markup_pct := public._get_effective_product_markup_percent(p_merchant_id, p_product_id);

  -- Branch 1: Individual variant review
  IF NULLIF(TRIM(COALESCE(p_variant_id, '')), '') IS NOT NULL THEN
    SELECT * INTO v_var FROM public.merchant_product_variants
    WHERE id = p_variant_id AND merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'VARIANT_NOT_FOUND'; END IF;

    IF p_approve THEN
      v_var_base := ROUND(COALESCE(v_var.pending_base_price_pkr, v_var.merchant_base_price_pkr), 2);
      IF v_var_base IS NULL OR v_var_base <= 0 THEN RAISE EXCEPTION 'INVALID_VARIANT_PRICE'; END IF;
      v_var_name := COALESCE(NULLIF(TRIM(v_var.pending_display_name), ''), v_var.display_name);
      v_var_desc := COALESCE(v_var.pending_description, v_var.description, '');
      v_var_meas := COALESCE(v_var.pending_size_measurement, v_var.size_measurement, '');
      v_var_markup := public.calculate_markup_amount(v_var_base, v_markup_pct);
      v_var_cust := public.calculate_markup_price(v_var_base, v_markup_pct);
      v_var_ver := COALESCE(v_var.variant_version, 0) + 1;

      UPDATE public.merchant_product_variants SET
        display_name = v_var_name,
        normalized_name = LOWER(v_var_name),
        description = v_var_desc,
        size_measurement = v_var_meas,
        merchant_base_price_pkr = v_var_base,
        pending_base_price_pkr = NULL,
        pending_display_name = NULL,
        pending_description = NULL,
        pending_size_measurement = NULL,
        applied_markup_percent = v_markup_pct,
        approved_markup_amount_pkr = v_var_markup,
        approved_customer_price_pkr = v_var_cust,
        approval_status = 'APPROVED',
        has_pending_change = FALSE,
        rejection_reason = NULL,
        variant_version = v_var_ver,
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE id = v_var.id;

      UPDATE public.merchant_products SET
        pricing_mode = 'VARIANT',
        pending_pricing_mode = NULL,
        approval_status = 'APPROVED',
        has_pending_price_change = FALSE,
        rejection_reason = NULL,
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE merchant_id = p_merchant_id AND product_id = p_product_id;

      INSERT INTO public.merchant_product_variant_history (
        variant_id, merchant_id, product_id, display_name, size_measurement,
        merchant_base_price_pkr, applied_markup_percent, markup_amount_pkr,
        customer_price_pkr, variant_version, action, changed_by_uid, reason
      ) VALUES (
        v_var.id, p_merchant_id, p_product_id, v_var_name, v_var_meas,
        v_var_base, v_markup_pct, v_var_markup, v_var_cust, v_var_ver,
        'APPROVE_VARIANT', auth.uid(), COALESCE(NULLIF(v_reason, ''), 'Approved by Super Admin')
      );
    ELSE
      UPDATE public.merchant_product_variants SET
        pending_base_price_pkr = NULL,
        pending_display_name = NULL,
        pending_description = NULL,
        pending_size_measurement = NULL,
        has_pending_change = FALSE,
        rejection_reason = v_reason,
        approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
        updated_at = NOW()
      WHERE id = v_var.id;
    END IF;

    IF v_owner_uid IS NOT NULL THEN
      PERFORM public._emit_bfc_notification(
        v_owner_uid, 'MERCHANT', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
        CASE WHEN p_approve THEN 'Variant Price Approved' ELSE 'Variant Price Rejected' END,
        COALESCE(v_product_name, p_product_id) || ' (' || v_var.display_name || ') ' ||
          CASE WHEN p_approve THEN 'approved.' ELSE 'rejected: ' || v_reason END,
        NULL, NULL, p_merchant_id,
        jsonb_build_object('screen', 'MERCHANT_DASHBOARD', 'product_id', p_product_id, 'variant_id', v_var.id, 'approved', p_approve),
        'VAR_REV:' || v_var.id || ':' || gen_random_uuid()::TEXT
      );
    END IF;

    INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
    VALUES (
      auth.uid(), 'SUPER_ADMIN',
      CASE WHEN p_approve THEN 'APPROVE_VARIANT_PRICE' ELSE 'REJECT_VARIANT_PRICE' END,
      'merchant_product_variants', v_var.id,
      jsonb_build_object('approved', p_approve, 'merchant_id', p_merchant_id, 'product_id', p_product_id, 'markup_percent', v_markup_pct),
      COALESCE(NULLIF(v_reason, ''), 'Variant reviewed by Super Admin')
    );
    RETURN;
  END IF;

  -- Branch 2: Whole-product pricing review (FIXED / HALF_FULL / VARIANT)
  v_target_mode := COALESCE(v_mp.pending_pricing_mode, v_mp.pricing_mode, 'FIXED');

  IF p_approve THEN
    v_new_ver := COALESCE(v_mp.price_version, 0) + 1;

    IF v_target_mode = 'VARIANT' THEN
      FOR v_var IN
        SELECT * FROM public.merchant_product_variants
        WHERE merchant_id = p_merchant_id AND product_id = p_product_id
          AND (has_pending_change = TRUE OR approval_status IN ('PENDING', 'DRAFT'))
        FOR UPDATE
      LOOP
        v_var_base := ROUND(COALESCE(v_var.pending_base_price_pkr, v_var.merchant_base_price_pkr), 2);
        IF v_var_base IS NULL OR v_var_base <= 0 THEN CONTINUE; END IF;
        v_var_name := COALESCE(NULLIF(TRIM(v_var.pending_display_name), ''), v_var.display_name);
        v_var_desc := COALESCE(v_var.pending_description, v_var.description, '');
        v_var_meas := COALESCE(v_var.pending_size_measurement, v_var.size_measurement, '');
        v_var_markup := public.calculate_markup_amount(v_var_base, v_markup_pct);
        v_var_cust := public.calculate_markup_price(v_var_base, v_markup_pct);
        v_var_ver := COALESCE(v_var.variant_version, 0) + 1;

        UPDATE public.merchant_product_variants SET
          display_name = v_var_name,
          normalized_name = LOWER(v_var_name),
          description = v_var_desc,
          size_measurement = v_var_meas,
          merchant_base_price_pkr = v_var_base,
          pending_base_price_pkr = NULL,
          pending_display_name = NULL,
          pending_description = NULL,
          pending_size_measurement = NULL,
          applied_markup_percent = v_markup_pct,
          approved_markup_amount_pkr = v_var_markup,
          approved_customer_price_pkr = v_var_cust,
          approval_status = 'APPROVED',
          has_pending_change = FALSE,
          rejection_reason = NULL,
          variant_version = v_var_ver,
          approved_by_uid = auth.uid(),
          approved_at = NOW(),
          updated_at = NOW()
        WHERE id = v_var.id;

        INSERT INTO public.merchant_product_variant_history (
          variant_id, merchant_id, product_id, display_name, size_measurement,
          merchant_base_price_pkr, applied_markup_percent, markup_amount_pkr,
          customer_price_pkr, variant_version, action, changed_by_uid, reason
        ) VALUES (
          v_var.id, p_merchant_id, p_product_id, v_var_name, v_var_meas,
          v_var_base, v_markup_pct, v_var_markup, v_var_cust, v_var_ver,
          'APPROVE_VARIANT_BATCH', auth.uid(), COALESCE(NULLIF(v_reason, ''), 'Approved by Super Admin')
        );
      END LOOP;

      UPDATE public.merchant_products SET
        pricing_mode = 'VARIANT',
        pending_pricing_mode = NULL,
        pending_half_label = NULL,
        pending_full_label = NULL,
        pending_is_half_active = NULL,
        pending_is_full_active = NULL,
        has_pending_price_change = FALSE,
        rejection_reason = NULL,
        approval_status = 'APPROVED',
        price_version = v_new_ver,
        effective_from = NOW(),
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE merchant_id = p_merchant_id AND product_id = p_product_id;
    ELSE
      v_new_std := COALESCE(v_mp.pending_base_std_pkr, v_mp.pending_supply_standard_pkr::NUMERIC(12,2), v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC(12,2));
      v_new_half := COALESCE(v_mp.pending_base_half_pkr, v_mp.pending_supply_half_pkr::NUMERIC(12,2), v_mp.approved_base_half_pkr, v_mp.approved_supply_half_pkr::NUMERIC(12,2));
      v_new_full := COALESCE(v_mp.pending_base_full_pkr, v_mp.pending_supply_full_pkr::NUMERIC(12,2), v_mp.approved_base_full_pkr, v_mp.approved_supply_full_pkr::NUMERIC(12,2));

      UPDATE public.merchant_products SET
        pricing_mode = v_target_mode,
        pending_pricing_mode = NULL,
        half_label = COALESCE(NULLIF(TRIM(v_mp.pending_half_label), ''), half_label, 'Half'),
        full_label = COALESCE(NULLIF(TRIM(v_mp.pending_full_label), ''), full_label, 'Full'),
        pending_half_label = NULL,
        pending_full_label = NULL,
        is_half_active = COALESCE(v_mp.pending_is_half_active, is_half_active, TRUE),
        is_full_active = COALESCE(v_mp.pending_is_full_active, is_full_active, TRUE),
        pending_is_half_active = NULL,
        pending_is_full_active = NULL,
        approved_supply_standard_pkr = CASE WHEN v_new_std IS NOT NULL THEN ROUND(v_new_std)::INT ELSE NULL END,
        approved_supply_half_pkr = CASE WHEN v_new_half IS NOT NULL THEN ROUND(v_new_half)::INT ELSE NULL END,
        approved_supply_full_pkr = CASE WHEN v_new_full IS NOT NULL THEN ROUND(v_new_full)::INT ELSE NULL END,
        approved_base_std_pkr = v_new_std,
        approved_base_half_pkr = v_new_half,
        approved_base_full_pkr = v_new_full,
        applied_markup_percent = v_markup_pct,
        approved_markup_std_pkr = public.calculate_markup_amount(v_new_std, v_markup_pct),
        approved_markup_half_pkr = public.calculate_markup_amount(v_new_half, v_markup_pct),
        approved_markup_full_pkr = public.calculate_markup_amount(v_new_full, v_markup_pct),
        approved_customer_std_pkr = public.calculate_markup_price(v_new_std, v_markup_pct),
        approved_customer_half_pkr = public.calculate_markup_price(v_new_half, v_markup_pct),
        approved_customer_full_pkr = public.calculate_markup_price(v_new_full, v_markup_pct),
        pending_supply_standard_pkr = NULL,
        pending_supply_half_pkr = NULL,
        pending_supply_full_pkr = NULL,
        pending_base_std_pkr = NULL,
        pending_base_half_pkr = NULL,
        pending_base_full_pkr = NULL,
        has_pending_price_change = FALSE,
        rejection_reason = NULL,
        approval_status = 'APPROVED',
        price_version = v_new_ver,
        effective_from = NOW(),
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE merchant_id = p_merchant_id AND product_id = p_product_id;

      UPDATE public.price_lists
      SET is_active = FALSE, effective_to = NOW()
      WHERE type = 'MERCHANT_SUPPLY_HISTORY'
        AND merchant_id = p_merchant_id
        AND product_id = p_product_id
        AND is_active = TRUE;

      INSERT INTO public.price_lists (
        type, merchant_id, product_id,
        standard_price_pkr, half_price_pkr, full_price_pkr,
        merchant_base_price_pkr, markup_percent, markup_amount_pkr, customer_price_pkr,
        price_version, effective_from, is_active, created_by_uid
      ) VALUES (
        'MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
        CASE WHEN v_new_std IS NOT NULL THEN ROUND(v_new_std)::INT ELSE NULL END,
        CASE WHEN v_new_half IS NOT NULL THEN ROUND(v_new_half)::INT ELSE NULL END,
        CASE WHEN v_new_full IS NOT NULL THEN ROUND(v_new_full)::INT ELSE NULL END,
        COALESCE(v_new_std, v_new_half, v_new_full),
        v_markup_pct,
        public.calculate_markup_amount(COALESCE(v_new_std, v_new_half, v_new_full), v_markup_pct),
        public.calculate_markup_price(COALESCE(v_new_std, v_new_half, v_new_full), v_markup_pct),
        v_new_ver,
        NOW(), TRUE, auth.uid()
      );
    END IF;
  ELSE
    UPDATE public.merchant_products SET
      pending_pricing_mode = NULL,
      pending_half_label = NULL,
      pending_full_label = NULL,
      pending_is_half_active = NULL,
      pending_is_full_active = NULL,
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      pending_base_std_pkr = NULL,
      pending_base_half_pkr = NULL,
      pending_base_full_pkr = NULL,
      has_pending_price_change = FALSE,
      rejection_reason = v_reason,
      approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;

    UPDATE public.merchant_product_variants SET
      pending_base_price_pkr = NULL,
      pending_display_name = NULL,
      pending_description = NULL,
      pending_size_measurement = NULL,
      has_pending_change = FALSE,
      rejection_reason = v_reason,
      approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id
      AND (has_pending_change = TRUE OR approval_status = 'PENDING');
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
      CASE WHEN p_approve THEN 'Pricing Approved' ELSE 'Pricing Rejected' END,
      COALESCE(v_product_name, p_product_id) ||
        CASE WHEN p_approve THEN ' pricing approved (v' || COALESCE(v_new_ver, v_mp.price_version) || ').'
             ELSE ' pricing rejected: ' || v_reason END,
      NULL, NULL, p_merchant_id,
      jsonb_build_object('screen', 'MERCHANT_DASHBOARD', 'product_id', p_product_id, 'approved', p_approve),
      'PRICE_REV:' || p_merchant_id || ':' || p_product_id || ':' || gen_random_uuid()::TEXT
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
    'merchant_products', p_merchant_id || ':' || p_product_id,
    jsonb_build_object('approved', p_approve, 'pricing_mode', v_target_mode, 'merchant_charge_percent', v_markup_pct, 'price_version', v_new_ver),
    COALESCE(NULLIF(v_reason, ''), 'Reviewed by Super Admin')
  );
END;
$$;


REVOKE ALL ON FUNCTION public.admin_review_product_pricing(TEXT, TEXT, BOOLEAN, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_product_pricing(TEXT, TEXT, BOOLEAN, TEXT, TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
