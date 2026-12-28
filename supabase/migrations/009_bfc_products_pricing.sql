-- ============================================================================
-- BFC (BFCpak.com) — Migration 009: Products, Categories & Price Approvals (Phase C)
-- Run AFTER 008_bfc_merchant_management.sql in Supabase SQL Editor.
-- Purely additive / idempotent — preserves all existing tables, seed data & order snapshots.
-- ============================================================================

-- 1. Ensure helper columns exist on merchant_products (defensive / idempotent)
ALTER TABLE public.merchant_products
  ADD COLUMN IF NOT EXISTS has_pending_price_change BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS pending_submitted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

-- 2. Admin RPC: list all categories (including inactive) with product counts
CREATE OR REPLACE FUNCTION public.admin_list_categories()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      c.id,
      c.name,
      c.subtitle,
      c.image_key,
      c.image_url,
      c.sort_order,
      c.is_active,
      (SELECT COUNT(*)::INT FROM public.products p WHERE p.category_id = c.id) AS total_products_count,
      (SELECT COUNT(*)::INT FROM public.products p WHERE p.category_id = c.id AND p.is_active = TRUE) AS active_products_count
    FROM public.product_categories c
    ORDER BY c.sort_order ASC, c.name ASC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_categories() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_categories() TO authenticated;

-- 3. Admin RPC: create or update product category
CREATE OR REPLACE FUNCTION public.admin_upsert_category(
  p_id TEXT,
  p_name TEXT,
  p_subtitle TEXT,
  p_image_key TEXT,
  p_image_url TEXT,
  p_sort_order INT,
  p_is_active BOOLEAN,
  p_reason TEXT DEFAULT 'Admin category update'
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := UPPER(REGEXP_REPLACE(TRIM(COALESCE(p_id, '')), '[^A-Za-z0-9_]+', '_', 'g'));
  v_name TEXT := TRIM(COALESCE(p_name, ''));
  v_before JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF char_length(v_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_CATEGORY_NAME';
  END IF;
  IF v_id = '' THEN
    v_id := UPPER(REGEXP_REPLACE(v_name, '[^A-Za-z0-9]+', '_', 'g'));
    v_id := TRIM(BOTH '_' FROM v_id);
  END IF;
  IF v_id = '' THEN
    RAISE EXCEPTION 'INVALID_CATEGORY_ID';
  END IF;

  SELECT to_jsonb(c) INTO v_before FROM public.product_categories c WHERE id = v_id FOR UPDATE;

  INSERT INTO public.product_categories (id, name, subtitle, image_key, image_url, sort_order, is_active, updated_at)
  VALUES (
    v_id,
    v_name,
    COALESCE(TRIM(p_subtitle), ''),
    COALESCE(NULLIF(TRIM(p_image_key), ''), 'PIZZA_TIKKA'),
    NULLIF(TRIM(COALESCE(p_image_url, '')), ''),
    COALESCE(p_sort_order, 0),
    COALESCE(p_is_active, TRUE),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    name = EXCLUDED.name,
    subtitle = EXCLUDED.subtitle,
    image_key = EXCLUDED.image_key,
    image_url = EXCLUDED.image_url,
    sort_order = EXCLUDED.sort_order,
    is_active = EXCLUDED.is_active,
    updated_at = NOW();

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN v_before IS NULL THEN 'CREATE_CATEGORY' ELSE 'UPDATE_CATEGORY' END,
    'product_categories', v_id,
    v_before,
    jsonb_build_object('name', v_name, 'is_active', COALESCE(p_is_active, TRUE), 'sort_order', COALESCE(p_sort_order, 0)),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin category update')
  );

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_category(TEXT, TEXT, TEXT, TEXT, TEXT, INT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_category(TEXT, TEXT, TEXT, TEXT, TEXT, INT, BOOLEAN, TEXT) TO authenticated;

-- 4. Admin RPC: paginated global product catalog with area overrides & merchant stats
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
      p.image_url,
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
      ) AS area_overrides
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

-- 5. Admin RPC: create or update global product (retail prices only; order snapshots unaffected)
CREATE OR REPLACE FUNCTION public.admin_upsert_product(
  p_id TEXT,
  p_category_id TEXT,
  p_name TEXT,
  p_description TEXT,
  p_image_key TEXT,
  p_image_url TEXT,
  p_base_retail_price_pkr INT,
  p_original_retail_price_pkr INT,
  p_half_retail_price_pkr INT,
  p_full_retail_price_pkr INT,
  p_prep_minutes_label TEXT,
  p_is_available BOOLEAN,
  p_is_popular BOOLEAN,
  p_is_best_seller BOOLEAN,
  p_is_recommended BOOLEAN,
  p_badge_label TEXT,
  p_spice_level INT,
  p_is_active BOOLEAN,
  p_sort_order INT,
  p_reason TEXT DEFAULT 'Admin product update'
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_id, '')), '[^a-zA-Z0-9_]+', '_', 'g'));
  v_name TEXT := TRIM(COALESCE(p_name, ''));
  v_before JSONB;
  v_old_cat TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF char_length(v_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_PRODUCT_NAME';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product_categories WHERE id = p_category_id) THEN
    RAISE EXCEPTION 'CATEGORY_NOT_FOUND';
  END IF;
  IF p_base_retail_price_pkr < 0
     OR (p_original_retail_price_pkr IS NOT NULL AND p_original_retail_price_pkr < 0)
     OR (p_half_retail_price_pkr IS NOT NULL AND p_half_retail_price_pkr < 0)
     OR (p_full_retail_price_pkr IS NOT NULL AND p_full_retail_price_pkr < 0) THEN
    RAISE EXCEPTION 'INVALID_PRICE';
  END IF;
  IF p_spice_level NOT BETWEEN 0 AND 2 THEN
    RAISE EXCEPTION 'INVALID_SPICE_LEVEL';
  END IF;

  IF v_id = '' THEN
    v_id := 'p_' || LEFT(LOWER(REGEXP_REPLACE(v_name, '[^a-zA-Z0-9]+', '_', 'g')), 24)
            || '_' || RIGHT(EXTRACT(EPOCH FROM NOW())::BIGINT::TEXT, 4);
  END IF;

  SELECT to_jsonb(p), p.category_id INTO v_before, v_old_cat
  FROM public.products p WHERE id = v_id FOR UPDATE;

  INSERT INTO public.products (
    id, category_id, name, description, image_key, image_url,
    base_retail_price_pkr, original_retail_price_pkr,
    half_retail_price_pkr, full_retail_price_pkr,
    prep_minutes_label, is_available, is_popular, is_best_seller,
    is_recommended, badge_label, spice_level, is_active, sort_order, updated_at
  )
  VALUES (
    v_id, p_category_id, v_name, COALESCE(TRIM(p_description), ''),
    COALESCE(NULLIF(TRIM(p_image_key), ''), 'PIZZA_TIKKA'),
    NULLIF(TRIM(COALESCE(p_image_url, '')), ''),
    p_base_retail_price_pkr, p_original_retail_price_pkr,
    p_half_retail_price_pkr, p_full_retail_price_pkr,
    COALESCE(NULLIF(TRIM(p_prep_minutes_label), ''), '20-25 min'),
    COALESCE(p_is_available, TRUE),
    COALESCE(p_is_popular, FALSE),
    COALESCE(p_is_best_seller, FALSE),
    COALESCE(p_is_recommended, FALSE),
    NULLIF(TRIM(COALESCE(p_badge_label, '')), ''),
    p_spice_level,
    COALESCE(p_is_active, TRUE),
    COALESCE(p_sort_order, 0),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    category_id = EXCLUDED.category_id,
    name = EXCLUDED.name,
    description = EXCLUDED.description,
    image_key = EXCLUDED.image_key,
    image_url = EXCLUDED.image_url,
    base_retail_price_pkr = EXCLUDED.base_retail_price_pkr,
    original_retail_price_pkr = EXCLUDED.original_retail_price_pkr,
    half_retail_price_pkr = EXCLUDED.half_retail_price_pkr,
    full_retail_price_pkr = EXCLUDED.full_retail_price_pkr,
    prep_minutes_label = EXCLUDED.prep_minutes_label,
    is_available = EXCLUDED.is_available,
    is_popular = EXCLUDED.is_popular,
    is_best_seller = EXCLUDED.is_best_seller,
    is_recommended = EXCLUDED.is_recommended,
    badge_label = EXCLUDED.badge_label,
    spice_level = EXCLUDED.spice_level,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order,
    updated_at = NOW();

  -- Keep denormalized item_count accurate on affected categories
  UPDATE public.product_categories
  SET item_count = (SELECT COUNT(*)::INT FROM public.products WHERE category_id = p_category_id AND is_active = TRUE),
      updated_at = NOW()
  WHERE id = p_category_id;

  IF v_old_cat IS NOT NULL AND v_old_cat <> p_category_id THEN
    UPDATE public.product_categories
    SET item_count = (SELECT COUNT(*)::INT FROM public.products WHERE category_id = v_old_cat AND is_active = TRUE),
        updated_at = NOW()
    WHERE id = v_old_cat;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN v_before IS NULL THEN 'CREATE_PRODUCT' ELSE 'UPDATE_PRODUCT' END,
    'products', v_id,
    v_before,
    jsonb_build_object(
      'name', v_name, 'category_id', p_category_id,
      'base_retail_price_pkr', p_base_retail_price_pkr,
      'half_retail_price_pkr', p_half_retail_price_pkr,
      'full_retail_price_pkr', p_full_retail_price_pkr,
      'is_active', COALESCE(p_is_active, TRUE),
      'is_available', COALESCE(p_is_available, TRUE)
    ),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin product update')
  );

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_product(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INT, INT, INT, INT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, TEXT, INT, BOOLEAN, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INT, INT, INT, INT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, TEXT, INT, BOOLEAN, INT, TEXT) TO authenticated;

-- 6. Admin RPC: set or deactivate area-specific retail price override (keeps full price history)
CREATE OR REPLACE FUNCTION public.admin_set_area_retail_override(
  p_area_id TEXT,
  p_product_id TEXT,
  p_standard_price_pkr INT,
  p_half_price_pkr INT,
  p_full_price_pkr INT,
  p_is_active BOOLEAN DEFAULT TRUE,
  p_reason TEXT DEFAULT 'Area retail price override'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = p_area_id) THEN
    RAISE EXCEPTION 'AREA_NOT_FOUND';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.products WHERE id = p_product_id) THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF (p_standard_price_pkr IS NOT NULL AND p_standard_price_pkr < 0)
     OR (p_half_price_pkr IS NOT NULL AND p_half_price_pkr < 0)
     OR (p_full_price_pkr IS NOT NULL AND p_full_price_pkr < 0) THEN
    RAISE EXCEPTION 'INVALID_PRICE';
  END IF;

  -- Close out previous active override so historical rows stay preserved
  UPDATE public.price_lists
  SET is_active = FALSE, effective_to = NOW()
  WHERE type = 'AREA_RETAIL_OVERRIDE'
    AND area_id = p_area_id
    AND product_id = p_product_id
    AND is_active = TRUE;

  IF COALESCE(p_is_active, TRUE) THEN
    INSERT INTO public.price_lists (
      type, area_id, product_id,
      standard_price_pkr, half_price_pkr, full_price_pkr,
      effective_from, is_active, created_by_uid
    )
    VALUES (
      'AREA_RETAIL_OVERRIDE', p_area_id, p_product_id,
      p_standard_price_pkr, p_half_price_pkr, p_full_price_pkr,
      NOW(), TRUE, auth.uid()
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN COALESCE(p_is_active, TRUE) THEN 'SET_AREA_RETAIL_OVERRIDE' ELSE 'REMOVE_AREA_RETAIL_OVERRIDE' END,
    'price_lists', p_area_id || ':' || p_product_id,
    jsonb_build_object(
      'area_id', p_area_id, 'product_id', p_product_id,
      'standard_price_pkr', p_standard_price_pkr,
      'half_price_pkr', p_half_price_pkr,
      'full_price_pkr', p_full_price_pkr,
      'is_active', COALESCE(p_is_active, TRUE)
    ),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Area retail price override')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_area_retail_override(TEXT, TEXT, INT, INT, INT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_area_retail_override(TEXT, TEXT, INT, INT, INT, BOOLEAN, TEXT) TO authenticated;

-- 7. Admin RPC: list merchant supply price approvals queue with live retail margin preview
CREATE OR REPLACE FUNCTION public.admin_list_pending_supply_prices(
  p_filter_status TEXT DEFAULT 'PENDING',
  p_limit INT DEFAULT 50,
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
  v_filter TEXT := UPPER(TRIM(COALESCE(p_filter_status, 'PENDING')));
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 150);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      mp.merchant_id,
      m.name AS merchant_name,
      mp.product_id,
      p.name AS product_name,
      p.base_retail_price_pkr,
      p.half_retail_price_pkr,
      p.full_retail_price_pkr,
      mp.approved_supply_standard_pkr,
      mp.approved_supply_half_pkr,
      mp.approved_supply_full_pkr,
      mp.pending_supply_standard_pkr,
      mp.pending_supply_half_pkr,
      mp.pending_supply_full_pkr,
      mp.approval_status,
      mp.has_pending_price_change,
      mp.is_available,
      mp.is_out_of_stock_today,
      mp.rejection_reason,
      COALESCE(to_char(mp.pending_submitted_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS submitted_label,
      COALESCE(to_char(mp.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label
    FROM public.merchant_products mp
    JOIN public.merchants m ON m.id = mp.merchant_id
    JOIN public.products p ON p.id = mp.product_id
    WHERE (
      (v_filter = 'PENDING' AND (mp.has_pending_price_change = TRUE OR mp.approval_status = 'PENDING'))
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
REVOKE ALL ON FUNCTION public.admin_list_pending_supply_prices(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_pending_supply_prices(TEXT, INT, INT) TO authenticated;

-- 8. Admin RPC: approve/reject supply price change WITH reason, history & merchant notification
CREATE OR REPLACE FUNCTION public.admin_review_supply_price(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_approve BOOLEAN,
  p_reason TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mp RECORD;
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_owner_uid UUID;
  v_product_name TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = p_merchant_id;
  SELECT name INTO v_product_name FROM public.products WHERE id = p_product_id;

  IF p_approve THEN
    UPDATE public.merchant_products SET
      approved_supply_standard_pkr = COALESCE(pending_supply_standard_pkr, approved_supply_standard_pkr),
      approved_supply_half_pkr = COALESCE(pending_supply_half_pkr, approved_supply_half_pkr),
      approved_supply_full_pkr = COALESCE(pending_supply_full_pkr, approved_supply_full_pkr),
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      has_pending_price_change = FALSE,
      rejection_reason = NULL,
      approval_status = 'APPROVED',
      approved_by_uid = auth.uid(),
      approved_at = NOW(),
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;

    -- Close previous supply history marker & record new immutable history snapshot
    INSERT INTO public.price_lists (
      type, merchant_id, product_id,
      standard_price_pkr, half_price_pkr, full_price_pkr,
      effective_from, is_active, created_by_uid
    )
    VALUES (
      'MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
      COALESCE(v_mp.pending_supply_standard_pkr, v_mp.approved_supply_standard_pkr),
      COALESCE(v_mp.pending_supply_half_pkr, v_mp.approved_supply_half_pkr),
      COALESCE(v_mp.pending_supply_full_pkr, v_mp.approved_supply_full_pkr),
      NOW(), TRUE, auth.uid()
    );
  ELSE
    UPDATE public.merchant_products SET
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      has_pending_price_change = FALSE,
      rejection_reason = v_reason,
      -- Keep already-approved live price active if merchant had one
      approval_status = CASE
        WHEN approval_status = 'APPROVED' THEN 'APPROVED'
        ELSE 'REJECTED'
      END,
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, role, type, title, body)
    VALUES (
      v_owner_uid, 'MERCHANT', 'SYSTEM',
      CASE WHEN p_approve THEN 'Supply Price Approved' ELSE 'Supply Price Rejected' END,
      COALESCE(v_product_name, p_product_id) ||
        CASE WHEN p_approve THEN ' updated supply price is now active.'
             ELSE ' supply price rejected: ' || v_reason END
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
    'merchant_products', p_merchant_id || ':' || p_product_id,
    jsonb_build_object(
      'approved_std', v_mp.approved_supply_standard_pkr,
      'pending_std', v_mp.pending_supply_standard_pkr
    ),
    jsonb_build_object(
      'approved', p_approve,
      'new_std', CASE WHEN p_approve THEN COALESCE(v_mp.pending_supply_standard_pkr, v_mp.approved_supply_standard_pkr) ELSE v_mp.approved_supply_standard_pkr END
    ),
    CASE WHEN v_reason <> '' THEN v_reason ELSE 'Admin supply price review' END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

-- 9. Admin RPC: inspect immutable price history for a product or merchant
CREATE OR REPLACE FUNCTION public.admin_get_price_history(
  p_product_id TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_limit INT DEFAULT 40
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB;
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 100);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      pl.id,
      pl.type,
      pl.product_id,
      COALESCE(p.name, pl.product_id) AS product_name,
      pl.merchant_id,
      m.name AS merchant_name,
      pl.area_id,
      da.name AS area_name,
      pl.standard_price_pkr,
      pl.half_price_pkr,
      pl.full_price_pkr,
      pl.is_active,
      to_char(pl.effective_from AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS effective_label
    FROM public.price_lists pl
    LEFT JOIN public.products p ON p.id = pl.product_id
    LEFT JOIN public.merchants m ON m.id = pl.merchant_id
    LEFT JOIN public.delivery_areas da ON da.id = pl.area_id
    WHERE (p_product_id IS NULL OR pl.product_id = p_product_id)
      AND (p_merchant_id IS NULL OR pl.merchant_id = p_merchant_id)
    ORDER BY pl.effective_from DESC
    LIMIT v_limit
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_price_history(TEXT, TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_price_history(TEXT, TEXT, INT) TO authenticated;
