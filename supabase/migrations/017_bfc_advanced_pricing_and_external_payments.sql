-- ============================================================================
-- BFC Migration 017 — Advanced Merchant Product Pricing Models +
--                     External Payment App Integration +
--                     WhatsApp Support Contact +
--                     Temporary Order-Level Unpaid Risk Flag
--
-- Strictly additive & idempotent. Does NOT modify migrations 001–016.
-- Currency: PKR | Precision: NUMERIC(12,2) ROUND(..., 2) | TZ: Asia/Karachi
-- ============================================================================

-- ============================================================================
-- PART 1 — FLEXIBLE PRODUCT PRICING MODELS (FIXED, HALF_FULL, VARIANT)
-- ============================================================================

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS pricing_mode TEXT NOT NULL DEFAULT 'FIXED',
  ADD COLUMN IF NOT EXISTS half_label TEXT NOT NULL DEFAULT 'Half',
  ADD COLUMN IF NOT EXISTS full_label TEXT NOT NULL DEFAULT 'Full';

ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_pricing_mode_check;
ALTER TABLE public.products
  ADD CONSTRAINT products_pricing_mode_check
  CHECK (pricing_mode IN ('FIXED', 'HALF_FULL', 'VARIANT'));

UPDATE public.products
SET pricing_mode = 'HALF_FULL'
WHERE pricing_mode = 'FIXED'
  AND (half_retail_price_pkr IS NOT NULL OR full_retail_price_pkr IS NOT NULL);

ALTER TABLE public.merchant_products
  ADD COLUMN IF NOT EXISTS pricing_mode TEXT NOT NULL DEFAULT 'FIXED',
  ADD COLUMN IF NOT EXISTS pending_pricing_mode TEXT NULL,
  ADD COLUMN IF NOT EXISTS half_label TEXT NOT NULL DEFAULT 'Half',
  ADD COLUMN IF NOT EXISTS full_label TEXT NOT NULL DEFAULT 'Full',
  ADD COLUMN IF NOT EXISTS pending_half_label TEXT NULL,
  ADD COLUMN IF NOT EXISTS pending_full_label TEXT NULL,
  ADD COLUMN IF NOT EXISTS is_half_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS is_full_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS pending_is_half_active BOOLEAN NULL,
  ADD COLUMN IF NOT EXISTS pending_is_full_active BOOLEAN NULL;

ALTER TABLE public.merchant_products DROP CONSTRAINT IF EXISTS merchant_products_pricing_mode_check;
ALTER TABLE public.merchant_products
  ADD CONSTRAINT merchant_products_pricing_mode_check
  CHECK (pricing_mode IN ('FIXED', 'HALF_FULL', 'VARIANT'));

ALTER TABLE public.merchant_products DROP CONSTRAINT IF EXISTS merchant_products_pending_pricing_mode_check;
ALTER TABLE public.merchant_products
  ADD CONSTRAINT merchant_products_pending_pricing_mode_check
  CHECK (pending_pricing_mode IS NULL OR pending_pricing_mode IN ('FIXED', 'HALF_FULL', 'VARIANT'));

UPDATE public.merchant_products
SET pricing_mode = 'HALF_FULL'
WHERE pricing_mode = 'FIXED'
  AND (
    approved_supply_half_pkr IS NOT NULL
    OR approved_supply_full_pkr IS NOT NULL
    OR approved_base_half_pkr IS NOT NULL
    OR approved_base_full_pkr IS NOT NULL
  );

-- Unlimited merchant-defined size/variant options per (merchant_id, product_id)
CREATE TABLE IF NOT EXISTS public.merchant_product_variants (
  id TEXT PRIMARY KEY DEFAULT ('var_' || gen_random_uuid()::TEXT),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL,
  normalized_name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  size_measurement TEXT NOT NULL DEFAULT '',
  sort_order INT NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  merchant_base_price_pkr NUMERIC(12,2) NULL CHECK (merchant_base_price_pkr IS NULL OR merchant_base_price_pkr > 0),
  pending_base_price_pkr NUMERIC(12,2) NULL CHECK (pending_base_price_pkr IS NULL OR pending_base_price_pkr > 0),
  pending_display_name TEXT NULL,
  pending_description TEXT NULL,
  pending_size_measurement TEXT NULL,
  applied_markup_percent NUMERIC(6,2) NULL CHECK (applied_markup_percent IS NULL OR (applied_markup_percent >= 0 AND applied_markup_percent <= 200)),
  approved_markup_amount_pkr NUMERIC(12,2) NULL,
  approved_customer_price_pkr NUMERIC(12,2) NULL,
  approval_status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (approval_status IN ('DRAFT', 'PENDING', 'APPROVED', 'REJECTED')),
  has_pending_change BOOLEAN NOT NULL DEFAULT FALSE,
  rejection_reason TEXT NULL,
  variant_version INT NOT NULL DEFAULT 1,
  approved_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_at TIMESTAMPTZ NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mpv_merchant_product
  ON public.merchant_product_variants (merchant_id, product_id, sort_order, created_at);

CREATE UNIQUE INDEX IF NOT EXISTS idx_mpv_unique_active_name
  ON public.merchant_product_variants (merchant_id, product_id, normalized_name)
  WHERE is_active = TRUE;

CREATE TABLE IF NOT EXISTS public.merchant_product_variant_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  variant_id TEXT NOT NULL,
  merchant_id TEXT NOT NULL,
  product_id TEXT NOT NULL,
  display_name TEXT NOT NULL,
  size_measurement TEXT NOT NULL DEFAULT '',
  merchant_base_price_pkr NUMERIC(12,2) NOT NULL,
  applied_markup_percent NUMERIC(6,2) NOT NULL,
  markup_amount_pkr NUMERIC(12,2) NOT NULL,
  customer_price_pkr NUMERIC(12,2) NOT NULL,
  variant_version INT NOT NULL,
  action TEXT NOT NULL,
  changed_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  reason TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mpvh_merchant_product
  ON public.merchant_product_variant_history (merchant_id, product_id, created_at DESC);

DROP TRIGGER IF EXISTS trg_mpv_history_immutable ON public.merchant_product_variant_history;
CREATE TRIGGER trg_mpv_history_immutable
  BEFORE UPDATE OR DELETE ON public.merchant_product_variant_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_financial_history_mutation();

ALTER TABLE public.merchant_product_variants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_product_variant_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "mpv_merchant_read_own" ON public.merchant_product_variants;
CREATE POLICY "mpv_merchant_read_own" ON public.merchant_product_variants
  FOR SELECT TO authenticated
  USING (
    public.is_super_admin()
    OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id())
  );

DROP POLICY IF EXISTS "mpvh_admin_read" ON public.merchant_product_variant_history;
CREATE POLICY "mpvh_admin_read" ON public.merchant_product_variant_history
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

-- ============================================================================
-- PART 2 — CART & ORDER LINE VARIANT SNAPSHOTS
-- ============================================================================

ALTER TABLE public.cart_items
  ADD COLUMN IF NOT EXISTS pricing_mode TEXT NOT NULL DEFAULT 'FIXED',
  ADD COLUMN IF NOT EXISTS variant_id TEXT NULL,
  ADD COLUMN IF NOT EXISTS variant_label TEXT NULL,
  ADD COLUMN IF NOT EXISTS size_measurement TEXT NULL;

ALTER TABLE public.cart_items DROP CONSTRAINT IF EXISTS cart_items_pricing_mode_check;
ALTER TABLE public.cart_items
  ADD CONSTRAINT cart_items_pricing_mode_check
  CHECK (pricing_mode IN ('FIXED', 'HALF_FULL', 'VARIANT'));

ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS pricing_mode TEXT NOT NULL DEFAULT 'FIXED',
  ADD COLUMN IF NOT EXISTS variant_id TEXT NULL,
  ADD COLUMN IF NOT EXISTS variant_label TEXT NULL,
  ADD COLUMN IF NOT EXISTS size_measurement TEXT NULL;

ALTER TABLE public.order_items DROP CONSTRAINT IF EXISTS order_items_pricing_mode_check;
ALTER TABLE public.order_items
  ADD CONSTRAINT order_items_pricing_mode_check
  CHECK (pricing_mode IN ('FIXED', 'HALF_FULL', 'VARIANT'));

-- Update merge_guest_cart to preserve variant & custom sizing fields
CREATE OR REPLACE FUNCTION public.merge_guest_cart(p_items JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_item JSONB;
  v_mode TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  INSERT INTO public.carts (customer_id) VALUES (v_uid) ON CONFLICT (customer_id) DO NOTHING;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb))
  LOOP
    v_mode := UPPER(TRIM(COALESCE(v_item ->> 'pricing_mode', 'FIXED')));
    IF v_mode NOT IN ('FIXED', 'HALF_FULL', 'VARIANT') THEN
      v_mode := 'FIXED';
    END IF;

    INSERT INTO public.cart_items (
      customer_id, item_key, product_id, size, quantity,
      is_offer_bundle, offer_id, pricing_mode, variant_id, variant_label, size_measurement
    ) VALUES (
      v_uid,
      v_item ->> 'key',
      v_item ->> 'product_id',
      CASE WHEN UPPER(COALESCE(v_item ->> 'size', 'STANDARD')) IN ('HALF', 'FULL', 'STANDARD')
           THEN UPPER(COALESCE(v_item ->> 'size', 'STANDARD')) ELSE 'STANDARD' END,
      GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1))),
      COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE),
      NULLIF(v_item ->> 'offer_id', ''),
      v_mode,
      NULLIF(TRIM(COALESCE(v_item ->> 'variant_id', '')), ''),
      NULLIF(TRIM(COALESCE(v_item ->> 'variant_label', '')), ''),
      NULLIF(TRIM(COALESCE(v_item ->> 'size_measurement', '')), '')
    )
    ON CONFLICT (customer_id, item_key) DO UPDATE
      SET quantity = LEAST(50, public.cart_items.quantity + EXCLUDED.quantity),
          pricing_mode = EXCLUDED.pricing_mode,
          variant_id = EXCLUDED.variant_id,
          variant_label = EXCLUDED.variant_label,
          size_measurement = EXCLUDED.size_measurement,
          updated_at = NOW();
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION public.merge_guest_cart(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merge_guest_cart(JSONB) TO authenticated;

-- ============================================================================
-- PART 3 — MERCHANT PRICING CRUD, SUPER ADMIN APPROVAL & CUSTOMER CATALOG RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public.merchant_get_my_pricing_catalog()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      p.id AS product_id,
      p.name AS product_name,
      p.category_id,
      COALESCE(mp.pricing_mode, p.pricing_mode, 'FIXED') AS pricing_mode,
      mp.pending_pricing_mode,
      COALESCE(mp.half_label, p.half_label, 'Half') AS half_label,
      COALESCE(mp.full_label, p.full_label, 'Full') AS full_label,
      mp.pending_half_label,
      mp.pending_full_label,
      COALESCE(mp.is_half_active, TRUE) AS is_half_active,
      COALESCE(mp.is_full_active, TRUE) AS is_full_active,
      mp.pending_is_half_active,
      mp.pending_is_full_active,
      COALESCE(mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC(12,2)) AS approved_base_std_pkr,
      COALESCE(mp.approved_base_half_pkr, mp.approved_supply_half_pkr::NUMERIC(12,2)) AS approved_base_half_pkr,
      COALESCE(mp.approved_base_full_pkr, mp.approved_supply_full_pkr::NUMERIC(12,2)) AS approved_base_full_pkr,
      COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC(12,2)) AS pending_base_std_pkr,
      COALESCE(mp.pending_base_half_pkr, mp.pending_supply_half_pkr::NUMERIC(12,2)) AS pending_base_half_pkr,
      COALESCE(mp.pending_base_full_pkr, mp.pending_supply_full_pkr::NUMERIC(12,2)) AS pending_base_full_pkr,
      COALESCE(mp.approval_status, 'DRAFT') AS approval_status,
      COALESCE(mp.has_pending_price_change, FALSE) AS has_pending_price_change,
      COALESCE(mp.is_out_of_stock_today, FALSE) AS is_out_of_stock_today,
      mp.rejection_reason,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'variant_id', v.id,
            'display_name', v.display_name,
            'pending_display_name', v.pending_display_name,
            'description', v.description,
            'pending_description', v.pending_description,
            'size_measurement', v.size_measurement,
            'pending_size_measurement', v.pending_size_measurement,
            'sort_order', v.sort_order,
            'is_active', v.is_active,
            'merchant_base_price_pkr', v.merchant_base_price_pkr,
            'pending_base_price_pkr', v.pending_base_price_pkr,
            'approval_status', v.approval_status,
            'has_pending_change', v.has_pending_change,
            'rejection_reason', v.rejection_reason,
            'variant_version', v.variant_version
          ) ORDER BY v.sort_order ASC, v.created_at ASC)
          FROM public.merchant_product_variants v
          WHERE v.merchant_id = v_merchant_id AND v.product_id = p.id
        ),
        '[]'::jsonb
      ) AS variants
    FROM public.products p
    LEFT JOIN public.merchant_products mp
      ON mp.merchant_id = v_merchant_id AND mp.product_id = p.id
    WHERE p.is_active = TRUE
    ORDER BY p.sort_order ASC, p.name ASC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_get_my_pricing_catalog() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_get_my_pricing_catalog() TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_submit_product_pricing(
  p_product_id TEXT,
  p_pricing_mode TEXT,
  p_standard_pkr NUMERIC DEFAULT NULL,
  p_half_pkr NUMERIC DEFAULT NULL,
  p_full_pkr NUMERIC DEFAULT NULL,
  p_half_label TEXT DEFAULT 'Half',
  p_full_label TEXT DEFAULT 'Full',
  p_is_half_active BOOLEAN DEFAULT TRUE,
  p_is_full_active BOOLEAN DEFAULT TRUE,
  p_out_of_stock BOOLEAN DEFAULT NULL,
  p_variants JSONB DEFAULT '[]'::jsonb,
  p_submit_for_approval BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_mode TEXT := UPPER(TRIM(COALESCE(p_pricing_mode, 'FIXED')));
  v_std NUMERIC(12,2) := CASE WHEN p_standard_pkr IS NOT NULL THEN ROUND(p_standard_pkr, 2) ELSE NULL END;
  v_half NUMERIC(12,2) := CASE WHEN p_half_pkr IS NOT NULL THEN ROUND(p_half_pkr, 2) ELSE NULL END;
  v_full NUMERIC(12,2) := CASE WHEN p_full_pkr IS NOT NULL THEN ROUND(p_full_pkr, 2) ELSE NULL END;
  v_half_lbl TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_half_label, '')), ''), 'Half');
  v_full_lbl TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_full_label, '')), ''), 'Full');
  v_half_active BOOLEAN := COALESCE(p_is_half_active, TRUE);
  v_full_active BOOLEAN := COALESCE(p_is_full_active, TRUE);
  v_submit BOOLEAN := COALESCE(p_submit_for_approval, TRUE);
  v_prod RECORD;
  v_mp RECORD;
  v_item JSONB;
  v_var RECORD;
  v_var_id TEXT;
  v_var_name TEXT;
  v_var_norm TEXT;
  v_var_desc TEXT;
  v_var_meas TEXT;
  v_var_sort INT;
  v_var_active BOOLEAN;
  v_var_price NUMERIC(12,2);
  v_seen_names TEXT[] := ARRAY[]::TEXT[];
  v_active_variant_count INT := 0;
  v_merch_name TEXT;
  v_admin RECORD;
  v_has_pending BOOLEAN := FALSE;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  IF v_mode NOT IN ('FIXED', 'HALF_FULL', 'VARIANT') THEN
    RAISE EXCEPTION 'INVALID_PRICING_MODE';
  END IF;
  SELECT * INTO v_prod FROM public.products WHERE id = p_product_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;

  IF (v_std IS NOT NULL AND v_std <= 0)
     OR (v_half IS NOT NULL AND v_half <= 0)
     OR (v_full IS NOT NULL AND v_full <= 0) THEN
    RAISE EXCEPTION 'INVALID_SUPPLY_PRICE';
  END IF;

  IF v_mode = 'FIXED' AND v_submit AND v_std IS NULL THEN
    RAISE EXCEPTION 'FIXED_PRICE_REQUIRED';
  END IF;

  IF v_mode = 'HALF_FULL' AND v_submit THEN
    IF NOT v_half_active AND NOT v_full_active THEN
      RAISE EXCEPTION 'HALF_FULL_REQUIRES_ACTIVE_OPTION';
    END IF;
    IF (v_half_active AND v_half IS NULL) OR (v_full_active AND v_full IS NULL) THEN
      RAISE EXCEPTION 'HALF_FULL_ACTIVE_PRICE_REQUIRED';
    END IF;
  END IF;

  IF v_mode = 'VARIANT' THEN
    IF jsonb_typeof(COALESCE(p_variants, '[]'::jsonb)) <> 'array' THEN
      RAISE EXCEPTION 'INVALID_VARIANTS_PAYLOAD';
    END IF;
    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_variants, '[]'::jsonb))
    LOOP
      v_var_name := TRIM(COALESCE(v_item ->> 'display_name', ''));
      v_var_norm := LOWER(v_var_name);
      v_var_active := COALESCE((v_item ->> 'is_active')::BOOLEAN, TRUE);
      v_var_price := CASE
        WHEN NULLIF(TRIM(COALESCE(v_item ->> 'merchant_base_price_pkr', '')), '') IS NOT NULL
        THEN ROUND((v_item ->> 'merchant_base_price_pkr')::NUMERIC, 2)
        ELSE NULL
      END;

      IF char_length(v_var_name) < 2 OR char_length(v_var_name) > 80 THEN
        RAISE EXCEPTION 'INVALID_VARIANT_NAME';
      END IF;
      IF v_var_price IS NULL OR v_var_price <= 0 THEN
        RAISE EXCEPTION 'INVALID_VARIANT_PRICE';
      END IF;
      IF v_var_active THEN
        IF v_var_norm = ANY(v_seen_names) THEN
          RAISE EXCEPTION 'DUPLICATE_ACTIVE_VARIANT_NAME';
        END IF;
        v_seen_names := array_append(v_seen_names, v_var_norm);
        v_active_variant_count := v_active_variant_count + 1;
      END IF;
    END LOOP;

    IF v_submit AND v_active_variant_count = 0 THEN
      RAISE EXCEPTION 'ACTIVE_VARIANT_REQUIRED';
    END IF;
  END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = v_merchant_id AND product_id = p_product_id FOR UPDATE;

  IF NOT FOUND THEN
    v_has_pending := v_submit;
    INSERT INTO public.merchant_products (
      merchant_id, product_id,
      pricing_mode, pending_pricing_mode,
      half_label, full_label, pending_half_label, pending_full_label,
      is_half_active, is_full_active, pending_is_half_active, pending_is_full_active,
      pending_supply_standard_pkr, pending_supply_half_pkr, pending_supply_full_pkr,
      pending_base_std_pkr, pending_base_half_pkr, pending_base_full_pkr,
      is_out_of_stock_today, approval_status, has_pending_price_change,
      pending_submitted_at
    ) VALUES (
      v_merchant_id, p_product_id,
      v_mode, CASE WHEN v_submit THEN v_mode ELSE NULL END,
      v_half_lbl, v_full_lbl, CASE WHEN v_submit THEN v_half_lbl ELSE NULL END, CASE WHEN v_submit THEN v_full_lbl ELSE NULL END,
      v_half_active, v_full_active, CASE WHEN v_submit THEN v_half_active ELSE NULL END, CASE WHEN v_submit THEN v_full_active ELSE NULL END,
      CASE WHEN v_std IS NOT NULL THEN ROUND(v_std)::INT ELSE NULL END,
      CASE WHEN v_half IS NOT NULL THEN ROUND(v_half)::INT ELSE NULL END,
      CASE WHEN v_full IS NOT NULL THEN ROUND(v_full)::INT ELSE NULL END,
      v_std, v_half, v_full,
      COALESCE(p_out_of_stock, FALSE),
      'PENDING',
      v_submit,
      CASE WHEN v_submit THEN NOW() ELSE NULL END
    );
  ELSE
    -- Preserve already-approved live pricing/mode until Super Admin approves replacement
    v_has_pending := v_submit OR v_mp.has_pending_price_change;
    UPDATE public.merchant_products SET
      pending_pricing_mode = v_mode,
      pending_half_label = v_half_lbl,
      pending_full_label = v_full_lbl,
      pending_is_half_active = v_half_active,
      pending_is_full_active = v_full_active,
      pending_supply_standard_pkr = COALESCE(CASE WHEN v_std IS NOT NULL THEN ROUND(v_std)::INT ELSE NULL END, pending_supply_standard_pkr),
      pending_supply_half_pkr = COALESCE(CASE WHEN v_half IS NOT NULL THEN ROUND(v_half)::INT ELSE NULL END, pending_supply_half_pkr),
      pending_supply_full_pkr = COALESCE(CASE WHEN v_full IS NOT NULL THEN ROUND(v_full)::INT ELSE NULL END, pending_supply_full_pkr),
      pending_base_std_pkr = COALESCE(v_std, pending_base_std_pkr),
      pending_base_half_pkr = COALESCE(v_half, pending_base_half_pkr),
      pending_base_full_pkr = COALESCE(v_full, pending_base_full_pkr),
      is_out_of_stock_today = COALESCE(p_out_of_stock, is_out_of_stock_today),
      has_pending_price_change = CASE WHEN v_submit THEN TRUE ELSE has_pending_price_change END,
      pending_submitted_at = CASE WHEN v_submit THEN NOW() ELSE pending_submitted_at END,
      rejection_reason = CASE WHEN v_submit THEN NULL ELSE rejection_reason END,
      updated_at = NOW()
    WHERE merchant_id = v_merchant_id AND product_id = p_product_id;
  END IF;

  -- Upsert variant options cleanly when VARIANT mode is edited/submitted
  IF v_mode = 'VARIANT' THEN
    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_variants, '[]'::jsonb))
    LOOP
      v_var_id := NULLIF(TRIM(COALESCE(v_item ->> 'variant_id', v_item ->> 'id', '')), '');
      v_var_name := TRIM(COALESCE(v_item ->> 'display_name', ''));
      v_var_norm := LOWER(v_var_name);
      v_var_desc := TRIM(COALESCE(v_item ->> 'description', ''));
      v_var_meas := TRIM(COALESCE(v_item ->> 'size_measurement', ''));
      v_var_sort := COALESCE((v_item ->> 'sort_order')::INT, 0);
      v_var_active := COALESCE((v_item ->> 'is_active')::BOOLEAN, TRUE);
      v_var_price := ROUND((v_item ->> 'merchant_base_price_pkr')::NUMERIC, 2);

      IF v_var_id IS NOT NULL THEN
        SELECT * INTO v_var FROM public.merchant_product_variants
        WHERE id = v_var_id AND merchant_id = v_merchant_id AND product_id = p_product_id FOR UPDATE;
      END IF;

      IF v_var_id IS NULL OR NOT FOUND THEN
        -- Deactivate duplicate name check handled before; generate deterministic-safe ID
        INSERT INTO public.merchant_product_variants (
          id, merchant_id, product_id,
          display_name, normalized_name, description, size_measurement,
          sort_order, is_active,
          merchant_base_price_pkr, pending_base_price_pkr,
          pending_display_name, pending_description, pending_size_measurement,
          approval_status, has_pending_change
        ) VALUES (
          COALESCE(v_var_id, 'var_' || gen_random_uuid()::TEXT),
          v_merchant_id, p_product_id,
          v_var_name, v_var_norm, v_var_desc, v_var_meas,
          v_var_sort, v_var_active,
          NULL, v_var_price,
          v_var_name, v_var_desc, v_var_meas,
          CASE WHEN v_submit THEN 'PENDING' ELSE 'DRAFT' END,
          v_submit
        );
      ELSE
        IF v_var.approval_status = 'APPROVED' THEN
          -- Keep live approved fields untouched until Super Admin approves pending changes!
          IF v_var.merchant_base_price_pkr IS DISTINCT FROM v_var_price
             OR v_var.display_name IS DISTINCT FROM v_var_name
             OR v_var.description IS DISTINCT FROM v_var_desc
             OR v_var.size_measurement IS DISTINCT FROM v_var_meas THEN
            UPDATE public.merchant_product_variants SET
              sort_order = v_var_sort,
              is_active = v_var_active,
              pending_base_price_pkr = v_var_price,
              pending_display_name = v_var_name,
              pending_description = v_var_desc,
              pending_size_measurement = v_var_meas,
              has_pending_change = CASE WHEN v_submit THEN TRUE ELSE has_pending_change END,
              rejection_reason = CASE WHEN v_submit THEN NULL ELSE rejection_reason END,
              updated_at = NOW()
            WHERE id = v_var.id;
          ELSE
            UPDATE public.merchant_product_variants SET
              sort_order = v_var_sort,
              is_active = v_var_active,
              updated_at = NOW()
            WHERE id = v_var.id;
          END IF;
        ELSE
          UPDATE public.merchant_product_variants SET
            display_name = v_var_name,
            normalized_name = v_var_norm,
            description = v_var_desc,
            size_measurement = v_var_meas,
            sort_order = v_var_sort,
            is_active = v_var_active,
            pending_base_price_pkr = v_var_price,
            pending_display_name = v_var_name,
            pending_description = v_var_desc,
            pending_size_measurement = v_var_meas,
            approval_status = CASE WHEN v_submit THEN 'PENDING' ELSE 'DRAFT' END,
            has_pending_change = v_submit,
            rejection_reason = CASE WHEN v_submit THEN NULL ELSE rejection_reason END,
            updated_at = NOW()
          WHERE id = v_var.id;
        END IF;
      END IF;
    END LOOP;
  END IF;

  IF v_submit THEN
    SELECT name INTO v_merch_name FROM public.merchants WHERE id = v_merchant_id;
    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
        'Product Pricing Submitted for Review',
        COALESCE(v_merch_name, v_merchant_id) || ' submitted ' || v_mode || ' pricing for ' || v_prod.name || '.',
        NULL, NULL, v_merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_PRICE_APPROVALS', 'merchant_id', v_merchant_id, 'product_id', p_product_id, 'pricing_mode', v_mode),
        'PRICE_SUB:' || v_merchant_id || ':' || p_product_id || ':' || gen_random_uuid()::TEXT
      );
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'product_id', p_product_id,
    'pricing_mode', v_mode,
    'submitted', v_submit
  );
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_submit_product_pricing(TEXT, TEXT, NUMERIC, NUMERIC, NUMERIC, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, JSONB, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_submit_product_pricing(TEXT, TEXT, NUMERIC, NUMERIC, NUMERIC, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, JSONB, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_toggle_variant_active(
  p_variant_id TEXT,
  p_is_active BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_var RECORD;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT * INTO v_var FROM public.merchant_product_variants
  WHERE id = p_variant_id AND merchant_id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'VARIANT_NOT_FOUND';
  END IF;

  IF COALESCE(p_is_active, FALSE) THEN
    IF EXISTS (
      SELECT 1 FROM public.merchant_product_variants other
      WHERE other.merchant_id = v_merchant_id
        AND other.product_id = v_var.product_id
        AND other.normalized_name = v_var.normalized_name
        AND other.is_active = TRUE
        AND other.id <> v_var.id
    ) THEN
      RAISE EXCEPTION 'DUPLICATE_ACTIVE_VARIANT_NAME';
    END IF;
  END IF;

  UPDATE public.merchant_product_variants
  SET is_active = COALESCE(p_is_active, FALSE),
      updated_at = NOW()
  WHERE id = p_variant_id;
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_toggle_variant_active(TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_toggle_variant_active(TEXT, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_reorder_variants(
  p_product_id TEXT,
  p_variant_ids TEXT[]
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_idx INT;
  v_id TEXT;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  IF p_variant_ids IS NULL OR array_length(p_variant_ids, 1) IS NULL THEN
    RETURN;
  END IF;
  FOR v_idx IN 1..array_length(p_variant_ids, 1)
  LOOP
    v_id := p_variant_ids[v_idx];
    UPDATE public.merchant_product_variants
    SET sort_order = v_idx - 1,
        updated_at = NOW()
    WHERE id = v_id AND merchant_id = v_merchant_id AND product_id = p_product_id;
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_reorder_variants(TEXT, TEXT[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_reorder_variants(TEXT, TEXT[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_delete_draft_variant(
  p_variant_id TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_var RECORD;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT * INTO v_var FROM public.merchant_product_variants
  WHERE id = p_variant_id AND merchant_id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'VARIANT_NOT_FOUND';
  END IF;
  IF v_var.approval_status = 'APPROVED' THEN
    RAISE EXCEPTION 'APPROVED_VARIANT_CANNOT_BE_DELETED';
  END IF;
  IF EXISTS (SELECT 1 FROM public.order_items WHERE variant_id = p_variant_id) THEN
    RAISE EXCEPTION 'VARIANT_REFERENCED_IN_ORDERS';
  END IF;
  DELETE FROM public.merchant_product_variants WHERE id = p_variant_id;
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_delete_draft_variant(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_delete_draft_variant(TEXT) TO authenticated;

-- Update admin_list_pending_supply_prices to use internal per-merchant charge helper & include pricing modes + variants
CREATE OR REPLACE FUNCTION public.admin_list_pending_supply_prices(
  p_filter_status TEXT DEFAULT 'PENDING',
  p_limit INT DEFAULT 60,
  p_offset INT DEFAULT 0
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
      mp.pricing_mode,
      mp.pending_pricing_mode,
      mp.half_label,
      mp.full_label,
      mp.pending_half_label,
      mp.pending_full_label,
      mp.is_half_active,
      mp.is_full_active,
      mp.pending_is_half_active,
      mp.pending_is_full_active,
      p.base_retail_price_pkr,
      p.half_retail_price_pkr,
      p.full_retail_price_pkr,
      mp.approved_supply_standard_pkr,
      mp.approved_supply_half_pkr,
      mp.approved_supply_full_pkr,
      mp.pending_supply_standard_pkr,
      mp.pending_supply_half_pkr,
      mp.pending_supply_full_pkr,
      COALESCE(mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC(12,2)) AS approved_base_std_pkr,
      COALESCE(mp.approved_base_half_pkr, mp.approved_supply_half_pkr::NUMERIC(12,2)) AS approved_base_half_pkr,
      COALESCE(mp.approved_base_full_pkr, mp.approved_supply_full_pkr::NUMERIC(12,2)) AS approved_base_full_pkr,
      COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC(12,2)) AS pending_base_std_pkr,
      COALESCE(mp.pending_base_half_pkr, mp.pending_supply_half_pkr::NUMERIC(12,2)) AS pending_base_half_pkr,
      COALESCE(mp.pending_base_full_pkr, mp.pending_supply_full_pkr::NUMERIC(12,2)) AS pending_base_full_pkr,
      mc.pct AS current_platform_markup_percent,
      mp.applied_markup_percent,
      mp.approved_markup_std_pkr,
      mp.approved_customer_std_pkr,
      mp.approved_customer_half_pkr,
      mp.approved_customer_full_pkr,
      public.calculate_markup_amount(
        COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC, mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC),
        mc.pct
      ) AS preview_markup_amount_std_pkr,
      public.calculate_markup_price(
        COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC, mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC),
        mc.pct
      ) AS preview_customer_price_std_pkr,
      public.calculate_markup_price(COALESCE(mp.pending_base_half_pkr, mp.pending_supply_half_pkr::NUMERIC), mc.pct) AS preview_customer_price_half_pkr,
      public.calculate_markup_price(COALESCE(mp.pending_base_full_pkr, mp.pending_supply_full_pkr::NUMERIC), mc.pct) AS preview_customer_price_full_pkr,
      mp.price_version,
      mp.approval_status,
      (
        mp.has_pending_price_change
        OR EXISTS (
          SELECT 1 FROM public.merchant_product_variants vp
          WHERE vp.merchant_id = mp.merchant_id AND vp.product_id = mp.product_id
            AND (vp.has_pending_change = TRUE OR vp.approval_status = 'PENDING')
        )
      ) AS has_pending_price_change,
      mp.is_available,
      mp.is_out_of_stock_today,
      mp.rejection_reason,
      COALESCE(to_char(mp.pending_submitted_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS submitted_label,
      COALESCE(to_char(mp.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'variant_id', v.id,
            'display_name', v.display_name,
            'pending_display_name', v.pending_display_name,
            'description', v.description,
            'pending_description', v.pending_description,
            'size_measurement', v.size_measurement,
            'pending_size_measurement', v.pending_size_measurement,
            'sort_order', v.sort_order,
            'is_active', v.is_active,
            'merchant_base_price_pkr', v.merchant_base_price_pkr,
            'pending_base_price_pkr', v.pending_base_price_pkr,
            'applied_markup_percent', v.applied_markup_percent,
            'approved_markup_amount_pkr', v.approved_markup_amount_pkr,
            'approved_customer_price_pkr', v.approved_customer_price_pkr,
            'preview_markup_amount_pkr', public.calculate_markup_amount(COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr), mc.pct),
            'preview_customer_price_pkr', public.calculate_markup_price(COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr), mc.pct),
            'approval_status', v.approval_status,
            'has_pending_change', v.has_pending_change,
            'rejection_reason', v.rejection_reason,
            'variant_version', v.variant_version
          ) ORDER BY v.sort_order ASC, v.created_at ASC)
          FROM public.merchant_product_variants v
          WHERE v.merchant_id = mp.merchant_id AND v.product_id = mp.product_id
        ),
        '[]'::jsonb
      ) AS variants
    FROM public.merchant_products mp
    JOIN public.merchants m ON m.id = mp.merchant_id
    JOIN public.products p ON p.id = mp.product_id
    CROSS JOIN LATERAL (SELECT public._get_effective_merchant_platform_charge_percent_internal(mp.merchant_id, NOW()) AS pct) mc
    WHERE (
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
REVOKE ALL ON FUNCTION public.admin_list_pending_supply_prices(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_pending_supply_prices(TEXT, INT, INT) TO authenticated;

-- Unified Super Admin review RPC (whole product pricing mode OR individual variant)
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
  v_markup_pct := public._get_effective_merchant_platform_charge_percent_internal(p_merchant_id, NOW());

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
BEGIN
  PERFORM public.admin_review_product_pricing(p_merchant_id, p_product_id, p_approve, p_reason, NULL);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

-- Customer-safe catalog pricing RPC: exposes ONLY approved customer prices/variants; ZERO base price or markup %!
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
      ) AS variants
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

-- ============================================================================
-- PART 4 — TEMPORARY ORDER-LEVEL UNPAID RISK FLAG + VARIANT-AWARE CHECKOUT
-- ============================================================================

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS unpaid_risk_flag BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS unpaid_risk_label TEXT NULL,
  ADD COLUMN IF NOT EXISTS provisional_merchant_warning TEXT NULL,
  ADD COLUMN IF NOT EXISTS unpaid_risk_cleared_at TIMESTAMPTZ NULL;

-- Backfill open unpaid prepaid orders cleanly
UPDATE public.orders
SET
  unpaid_risk_flag = TRUE,
  unpaid_risk_label = COALESCE(unpaid_risk_label, 'UNPAID — PAYMENT NOT VERIFIED'),
  provisional_merchant_warning = COALESCE(provisional_merchant_warning, 'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION')
WHERE payment_method = 'PREPAID'
  AND payment_status IN ('AWAITING_PAYMENT', 'PENDING')
  AND status NOT IN ('CANCELLED', 'REJECTED', 'DELIVERED')
  AND unpaid_risk_flag = FALSE;

-- Variant-aware _select_best_merchant (preserves all 016 deal isolation & dynamic markup logic)
CREATE OR REPLACE FUNCTION public._select_best_merchant(
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_items JSONB,
  p_promo_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_area RECORD;
  v_rules JSONB;
  v_max_dist DOUBLE PRECISION;
  v_min_contribution INT;
  v_rule_version TEXT;
  v_now TIMESTAMPTZ := NOW();
  v_pkt_time TIME := (NOW() AT TIME ZONE 'Asia/Karachi')::TIME;
  v_offer RECORD;
  v_deal RECORD;
  v_bfc_funding DOUBLE PRECISION := 100.0;
  v_merchant_funding DOUBLE PRECISION := 0.0;
  v_subtotal INT := 0;
  v_delivery_fee INT := 0;
  v_discount INT := 0;
  v_item JSONB;
  v_prod RECORD;
  v_override RECORD;
  v_variant RECORD;
  v_cand_variant RECORD;
  v_size TEXT;
  v_mode TEXT;
  v_variant_id TEXT;
  v_variant_label TEXT;
  v_size_meas TEXT;
  v_qty INT;
  v_is_merchant_deal BOOLEAN;
  v_deal_id TEXT;
  v_first_deal_merchant_id TEXT := NULL;
  v_first_deal_item_prod TEXT;
  v_unit_retail_dec NUMERIC(12,2);
  v_unit_retail INT;
  v_best JSONB;
  v_runner_up JSONB;
  v_candidate RECORD;
  v_supply_total INT;
  v_merchant_base_subtotal_dec NUMERIC(12,2);
  v_bfc_markup_subtotal_dec NUMERIC(12,2);
  v_dist_km DOUBLE PRECISION;
  v_delivery_exp INT;
  v_var_cost INT;
  v_bfc_subsidy INT;
  v_merch_share INT;
  v_net_contrib INT;
  v_all_ok BOOLEAN;
  v_mp RECORD;
  v_unit_supply_dec NUMERIC(12,2);
  v_unit_supply INT;
  v_applied_pct NUMERIC(6,2);
  v_markup_unit_dec NUMERIC(12,2);
  v_cust_unit_dec NUMERIC(12,2);
  v_breakdown JSONB;
  v_ranked JSONB := '[]'::jsonb;
  v_item_lines JSONB := '[]'::jsonb;
  v_item_enriched JSONB := '[]'::jsonb;
  v_area_active_count INT := 0;
  v_area_open_count INT := 0;
  v_next_avail TIMESTAMPTZ := NULL;
  v_route_cfg JSONB;
  v_rule_quote JSONB;
  v_size_label TEXT;
BEGIN
  SELECT * INTO v_area FROM public.delivery_areas WHERE id = p_area_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'AREA_UNAVAILABLE');
  END IF;

  IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'EMPTY_CART');
  END IF;

  SELECT value INTO v_rules FROM public.app_settings WHERE key = 'selection_rules';
  v_rule_version := COALESCE(v_rules ->> 'version', 'v1.0');
  v_max_dist := COALESCE((v_rules ->> 'max_accepted_distance_km')::DOUBLE PRECISION, 12.0);
  v_min_contribution := (v_rules ->> 'min_contribution_threshold_pkr')::INT;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)));
    v_size := COALESCE(UPPER(v_item ->> 'size'), 'STANDARD');
    IF v_size NOT IN ('HALF', 'FULL', 'STANDARD') THEN v_size := 'STANDARD'; END IF;
    v_mode := COALESCE(UPPER(v_item ->> 'pricing_mode'), 'FIXED');
    IF v_mode NOT IN ('FIXED', 'HALF_FULL', 'VARIANT') THEN v_mode := 'FIXED'; END IF;
    v_variant_id := NULLIF(TRIM(COALESCE(v_item ->> 'variant_id', '')), '');
    v_variant_label := NULLIF(TRIM(COALESCE(v_item ->> 'variant_label', '')), '');
    v_size_meas := NULLIF(TRIM(COALESCE(v_item ->> 'size_measurement', '')), '');
    v_is_merchant_deal := COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE);
    v_deal_id := NULLIF(TRIM(COALESCE(v_item ->> 'deal_id', '')), '');

    IF v_is_merchant_deal OR v_deal_id IS NOT NULL THEN
      IF v_deal_id IS NULL THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_NOT_FOUND');
      END IF;

      SELECT * INTO v_deal FROM public.merchant_deals WHERE id = v_deal_id;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_NOT_FOUND');
      END IF;
      IF v_deal.approval_status <> 'APPROVED' OR v_deal.customer_deal_price_pkr IS NULL THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_NOT_APPROVED');
      END IF;
      IF v_deal.is_paused OR v_deal.is_suspended THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_UNAVAILABLE');
      END IF;
      IF NOT (v_now BETWEEN v_deal.starts_at AND v_deal.ends_at) THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_EXPIRED');
      END IF;
      IF v_deal.daily_start_time IS NOT NULL AND v_deal.daily_end_time IS NOT NULL THEN
        IF (v_deal.daily_start_time <= v_deal.daily_end_time AND NOT (v_pkt_time BETWEEN v_deal.daily_start_time AND v_deal.daily_end_time))
           OR (v_deal.daily_start_time > v_deal.daily_end_time AND NOT (v_pkt_time >= v_deal.daily_start_time OR v_pkt_time <= v_deal.daily_end_time))
        THEN
          RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_OUTSIDE_DAILY_WINDOW');
        END IF;
      END IF;
      IF v_deal.stock_limit IS NOT NULL AND (v_deal.stock_redeemed + v_qty) > v_deal.stock_limit THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_OUT_OF_STOCK');
      END IF;

      IF v_first_deal_merchant_id IS NOT NULL AND v_first_deal_merchant_id <> v_deal.merchant_id THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'MIXED_MERCHANT_DEALS_NOT_ALLOWED');
      END IF;
      v_first_deal_merchant_id := v_deal.merchant_id;

      SELECT di.product_id INTO v_first_deal_item_prod
      FROM public.merchant_deal_items di WHERE di.deal_id = v_deal.id LIMIT 1;

      v_applied_pct := COALESCE(v_deal.markup_percent, public._get_effective_merchant_platform_charge_percent_internal(v_deal.merchant_id, v_now));
      v_unit_supply_dec := ROUND(v_deal.merchant_deal_price_pkr, 2);
      v_markup_unit_dec := COALESCE(v_deal.markup_amount_pkr, public.calculate_markup_amount(v_unit_supply_dec, v_applied_pct));
      v_unit_retail_dec := ROUND(v_deal.customer_deal_price_pkr, 2);
      v_unit_retail := ROUND(v_unit_retail_dec)::INT;
      v_subtotal := v_subtotal + (v_unit_retail * v_qty);

      v_item_lines := v_item_lines || jsonb_build_array(jsonb_build_object(
        'product_id', COALESCE(v_first_deal_item_prod, v_deal.id),
        'name', v_deal.title,
        'image_key', v_deal.image_key,
        'size', 'STANDARD',
        'size_label', 'Deal',
        'pricing_mode', 'FIXED',
        'variant_id', NULL,
        'variant_label', NULL,
        'size_measurement', NULL,
        'quantity', v_qty,
        'unit_retail_pkr', v_unit_retail,
        'line_retail_pkr', v_unit_retail * v_qty,
        'is_offer_bundle', TRUE,
        'offer_id', NULL,
        'is_merchant_deal', TRUE,
        'deal_id', v_deal.id,
        'deal_merchant_id', v_deal.merchant_id,
        'merchant_base_unit_pkr', v_unit_supply_dec,
        'applied_markup_percent', v_applied_pct,
        'markup_unit_pkr', v_markup_unit_dec,
        'customer_unit_decimal_pkr', v_unit_retail_dec
      ));

    ELSIF COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE) AND NULLIF(v_item ->> 'offer_id', '') IS NOT NULL THEN
      SELECT * INTO v_offer FROM public.special_offers
      WHERE id = v_item ->> 'offer_id' AND is_active = TRUE AND v_now BETWEEN starts_at AND ends_at;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'OFFER_EXPIRED');
      END IF;
      v_unit_retail := v_offer.discounted_price_pkr;
      v_subtotal := v_subtotal + (v_unit_retail * v_qty);
      v_item_lines := v_item_lines || jsonb_build_array(jsonb_build_object(
        'product_id', COALESCE(v_offer.linked_product_id, v_offer.id),
        'name', v_offer.title,
        'image_key', v_offer.image_key,
        'size', 'STANDARD',
        'size_label', 'Deal',
        'pricing_mode', 'FIXED',
        'variant_id', NULL,
        'variant_label', NULL,
        'size_measurement', NULL,
        'quantity', v_qty,
        'unit_retail_pkr', v_unit_retail,
        'line_retail_pkr', v_unit_retail * v_qty,
        'is_offer_bundle', TRUE,
        'offer_id', v_offer.id,
        'is_merchant_deal', FALSE,
        'deal_id', NULL
      ));
    ELSE
      SELECT * INTO v_prod FROM public.products
      WHERE id = v_item ->> 'product_id' AND is_active = TRUE AND is_available = TRUE;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'PRODUCT_UNAVAILABLE', 'product_id', v_item ->> 'product_id');
      END IF;

      IF v_variant_id IS NOT NULL THEN
        SELECT * INTO v_variant
        FROM public.merchant_product_variants
        WHERE id = v_variant_id
          AND product_id = v_prod.id
          AND approval_status = 'APPROVED'
          AND is_active = TRUE
          AND approved_customer_price_pkr IS NOT NULL;
        IF NOT FOUND THEN
          RETURN jsonb_build_object('eligible', FALSE, 'reason', 'VARIANT_UNAVAILABLE', 'variant_id', v_variant_id);
        END IF;
        v_mode := 'VARIANT';
        v_unit_retail_dec := ROUND(v_variant.approved_customer_price_pkr, 2);
        v_unit_retail := ROUND(v_unit_retail_dec)::INT;
        v_variant_label := v_variant.display_name;
        v_size_meas := NULLIF(TRIM(v_variant.size_measurement), '');
        v_size_label := v_variant.display_name;
      ELSE
        SELECT * INTO v_override FROM public.price_lists
        WHERE type = 'AREA_RETAIL_OVERRIDE'
          AND area_id = p_area_id
          AND product_id = v_prod.id
          AND is_active = TRUE
          AND effective_from <= v_now
          AND (effective_to IS NULL OR effective_to >= v_now)
        ORDER BY effective_from DESC LIMIT 1;

        v_unit_retail := CASE v_size
          WHEN 'HALF' THEN COALESCE(v_override.half_price_pkr, v_prod.half_retail_price_pkr, v_override.standard_price_pkr, v_prod.base_retail_price_pkr)
          WHEN 'FULL' THEN COALESCE(v_override.full_price_pkr, v_prod.full_retail_price_pkr, v_override.standard_price_pkr, v_prod.base_retail_price_pkr)
          ELSE COALESCE(v_override.standard_price_pkr, v_prod.base_retail_price_pkr)
        END;
        v_size_label := COALESCE(
          v_variant_label,
          CASE v_size
            WHEN 'HALF' THEN COALESCE(NULLIF(TRIM(v_prod.half_label), ''), 'Half')
            WHEN 'FULL' THEN COALESCE(NULLIF(TRIM(v_prod.full_label), ''), 'Full')
            ELSE 'Standard'
          END
        );
      END IF;

      v_subtotal := v_subtotal + (v_unit_retail * v_qty);
      v_item_lines := v_item_lines || jsonb_build_array(jsonb_build_object(
        'product_id', v_prod.id,
        'name', v_prod.name,
        'image_key', v_prod.image_key,
        'size', v_size,
        'size_label', v_size_label,
        'pricing_mode', v_mode,
        'variant_id', v_variant_id,
        'variant_label', v_variant_label,
        'size_measurement', v_size_meas,
        'quantity', v_qty,
        'unit_retail_pkr', v_unit_retail,
        'line_retail_pkr', v_unit_retail * v_qty,
        'is_offer_bundle', FALSE,
        'offer_id', NULL,
        'is_merchant_deal', FALSE,
        'deal_id', NULL
      ));
    END IF;
  END LOOP;

  IF v_subtotal < v_area.min_order_pkr THEN
    RETURN jsonb_build_object(
      'eligible', FALSE,
      'reason', 'BELOW_MIN_ORDER',
      'min_order_pkr', v_area.min_order_pkr,
      'subtotal_pkr', v_subtotal
    );
  END IF;

  v_delivery_fee := CASE
    WHEN v_subtotal >= v_area.free_delivery_threshold_pkr THEN 0
    ELSE v_area.delivery_fee_pkr
  END;

  IF NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    SELECT * INTO v_offer FROM public.special_offers
    WHERE UPPER(promo_code) = UPPER(TRIM(p_promo_code))
      AND is_active = TRUE
      AND v_now BETWEEN starts_at AND ends_at
      AND (array_length(area_ids, 1) IS NULL OR p_area_id = ANY(area_ids))
    LIMIT 1;
    IF FOUND AND v_subtotal >= v_offer.min_order_pkr THEN
      v_discount := LEAST(GREATEST(0, v_offer.original_price_pkr - v_offer.discounted_price_pkr), FLOOR(v_subtotal * 0.45)::INT);
      SELECT bfc_funding_percent, merchant_funding_percent
        INTO v_bfc_funding, v_merchant_funding
      FROM public.special_offer_funding WHERE offer_id = v_offer.id;
      v_bfc_funding := COALESCE(v_bfc_funding, 100.0);
      v_merchant_funding := COALESCE(v_merchant_funding, 0.0);
    END IF;
  END IF;

  v_bfc_subsidy := ROUND(v_discount * (v_bfc_funding / 100.0))::INT;
  v_merch_share := v_discount - v_bfc_subsidy;

  SELECT
    COUNT(*)::INT,
    COUNT(*) FILTER (WHERE COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE))::INT,
    MIN((av.eval ->> 'next_open_at')::TIMESTAMPTZ) FILTER (WHERE NOT COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) AND (av.eval ->> 'next_open_at') IS NOT NULL)
  INTO v_area_active_count, v_area_open_count, v_next_avail
  FROM public.delivery_area_merchants dam
  JOIN public.merchants m ON m.id = dam.merchant_id
  CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
  WHERE dam.area_id = p_area_id
    AND dam.is_active = TRUE
    AND m.is_active = TRUE
    AND m.status = 'ACTIVE'
    AND (v_first_deal_merchant_id IS NULL OR m.id = v_first_deal_merchant_id);

  IF v_area_open_count = 0 THEN
    RETURN jsonb_build_object(
      'eligible', FALSE,
      'reason', CASE
        WHEN v_first_deal_merchant_id IS NOT NULL THEN 'DEAL_MERCHANT_UNAVAILABLE'
        WHEN v_area_active_count = 0 THEN 'NO_ELIGIBLE_MERCHANT'
        ELSE 'SERVICE_UNAVAILABLE'
      END,
      'next_available_at', v_next_avail,
      'message', CASE
        WHEN v_next_avail IS NOT NULL THEN
          'Required kitchen in this area is currently closed. Next opening: ' ||
          to_char(v_next_avail AT TIME ZONE 'Asia/Karachi', 'Dy DD Mon, HH12:MI AM') || ' PKT'
        ELSE 'Service is currently unavailable in this area.'
      END
    );
  END IF;

  FOR v_candidate IN
    SELECT
      m.id,
      m.public_display_label,
      m.lat,
      m.lng,
      m.max_delivery_radius_km,
      m.avg_prep_minutes,
      cfg.base_delivery_expense_pkr,
      cfg.extra_per_km_expense_pkr,
      cfg.variable_ops_cost_pkr,
      cfg.cod_risk_bps,
      cfg.reliability_score,
      cfg.priority_weight,
      (SELECT COUNT(*) FROM public.orders o WHERE o.merchant_id = m.id AND o.status IN ('PLACED','MERCHANT_ACCEPTED','PREPARING')) AS active_orders
    FROM public.delivery_area_merchants dam
    JOIN public.merchants m ON m.id = dam.merchant_id
    JOIN public.merchant_private_configs cfg ON cfg.merchant_id = m.id
    CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
    WHERE dam.area_id = p_area_id
      AND dam.is_active = TRUE
      AND m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND (v_first_deal_merchant_id IS NULL OR m.id = v_first_deal_merchant_id)
      AND COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) = TRUE
  LOOP
    v_dist_km := public.haversine_km(v_candidate.lat, v_candidate.lng, p_lat, p_lng);
    IF v_dist_km > LEAST(v_candidate.max_delivery_radius_km, v_area.radius_km, v_max_dist) THEN
      CONTINUE;
    END IF;

    v_all_ok := TRUE;
    v_supply_total := 0;
    v_merchant_base_subtotal_dec := 0;
    v_bfc_markup_subtotal_dec := 0;
    v_breakdown := '[]'::jsonb;
    v_item_enriched := '[]'::jsonb;

    FOR v_item IN SELECT * FROM jsonb_array_elements(v_item_lines)
    LOOP
      v_qty := (v_item ->> 'quantity')::INT;
      v_variant_id := NULLIF(TRIM(COALESCE(v_item ->> 'variant_id', '')), '');
      v_variant_label := NULLIF(TRIM(COALESCE(v_item ->> 'variant_label', '')), '');

      IF COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE) THEN
        IF (v_item ->> 'deal_merchant_id') <> v_candidate.id THEN
          v_all_ok := FALSE;
          EXIT;
        END IF;
        v_unit_supply_dec := ROUND((v_item ->> 'merchant_base_unit_pkr')::NUMERIC, 2);
        v_applied_pct := ROUND((v_item ->> 'applied_markup_percent')::NUMERIC, 2);
        v_markup_unit_dec := ROUND((v_item ->> 'markup_unit_pkr')::NUMERIC, 2);
        v_cust_unit_dec := ROUND((v_item ->> 'customer_unit_decimal_pkr')::NUMERIC, 2);
        v_unit_supply := ROUND(v_unit_supply_dec)::INT;
      ELSE
        SELECT * INTO v_mp FROM public.merchant_products
        WHERE merchant_id = v_candidate.id
          AND product_id = v_item ->> 'product_id'
          AND is_available = TRUE
          AND is_out_of_stock_today = FALSE
          AND approval_status = 'APPROVED';

        IF NOT FOUND THEN
          IF COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE) THEN
            v_unit_supply_dec := ROUND(((v_item ->> 'unit_retail_pkr')::NUMERIC) * 0.72, 2);
            v_applied_pct := public._get_effective_merchant_platform_charge_percent_internal(v_candidate.id, v_now);
            v_cust_unit_dec := ROUND((v_item ->> 'unit_retail_pkr')::NUMERIC, 2);
            v_markup_unit_dec := GREATEST(0, v_cust_unit_dec - v_unit_supply_dec);
            v_unit_supply := ROUND(v_unit_supply_dec)::INT;
          ELSE
            v_all_ok := FALSE;
            EXIT;
          END IF;
        ELSIF v_variant_id IS NOT NULL THEN
          SELECT * INTO v_cand_variant FROM public.merchant_product_variants
          WHERE merchant_id = v_candidate.id
            AND product_id = v_item ->> 'product_id'
            AND is_active = TRUE
            AND approval_status = 'APPROVED'
            AND approved_customer_price_pkr IS NOT NULL
            AND (
              id = v_variant_id
              OR (v_variant_label IS NOT NULL AND normalized_name = LOWER(TRIM(v_variant_label)))
            )
          ORDER BY CASE WHEN id = v_variant_id THEN 0 ELSE 1 END
          LIMIT 1;

          IF NOT FOUND THEN
            v_all_ok := FALSE;
            EXIT;
          END IF;

          v_unit_supply_dec := ROUND(v_cand_variant.merchant_base_price_pkr, 2);
          v_applied_pct := COALESCE(v_cand_variant.applied_markup_percent, public._get_effective_merchant_platform_charge_percent_internal(v_candidate.id, v_now));
          v_markup_unit_dec := COALESCE(v_cand_variant.approved_markup_amount_pkr, public.calculate_markup_amount(v_unit_supply_dec, v_applied_pct));
          v_cust_unit_dec := COALESCE(v_cand_variant.approved_customer_price_pkr, ROUND(v_unit_supply_dec + v_markup_unit_dec, 2));
          v_unit_supply := ROUND(v_unit_supply_dec)::INT;
        ELSE
          IF (v_item ->> 'size') = 'HALF' AND COALESCE(v_mp.is_half_active, TRUE) = FALSE THEN
            v_all_ok := FALSE; EXIT;
          END IF;
          IF (v_item ->> 'size') = 'FULL' AND COALESCE(v_mp.is_full_active, TRUE) = FALSE THEN
            v_all_ok := FALSE; EXIT;
          END IF;

          v_unit_supply_dec := CASE v_item ->> 'size'
            WHEN 'HALF' THEN COALESCE(v_mp.approved_base_half_pkr, v_mp.approved_supply_half_pkr::NUMERIC, v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC)
            WHEN 'FULL' THEN COALESCE(v_mp.approved_base_full_pkr, v_mp.approved_supply_full_pkr::NUMERIC, v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC)
            ELSE COALESCE(v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC)
          END;
          IF v_unit_supply_dec IS NULL THEN
            v_all_ok := FALSE;
            EXIT;
          END IF;
          v_unit_supply_dec := ROUND(v_unit_supply_dec, 2);
          v_applied_pct := COALESCE(v_mp.applied_markup_percent, public._get_effective_merchant_platform_charge_percent_internal(v_candidate.id, v_now));
          v_markup_unit_dec := CASE v_item ->> 'size'
            WHEN 'HALF' THEN COALESCE(v_mp.approved_markup_half_pkr, public.calculate_markup_amount(v_unit_supply_dec, v_applied_pct))
            WHEN 'FULL' THEN COALESCE(v_mp.approved_markup_full_pkr, public.calculate_markup_amount(v_unit_supply_dec, v_applied_pct))
            ELSE COALESCE(v_mp.approved_markup_std_pkr, public.calculate_markup_amount(v_unit_supply_dec, v_applied_pct))
          END;
          v_cust_unit_dec := CASE v_item ->> 'size'
            WHEN 'HALF' THEN COALESCE(v_mp.approved_customer_half_pkr, ROUND(v_unit_supply_dec + v_markup_unit_dec, 2))
            WHEN 'FULL' THEN COALESCE(v_mp.approved_customer_full_pkr, ROUND(v_unit_supply_dec + v_markup_unit_dec, 2))
            ELSE COALESCE(v_mp.approved_customer_std_pkr, ROUND(v_unit_supply_dec + v_markup_unit_dec, 2))
          END;
          v_unit_supply := ROUND(v_unit_supply_dec)::INT;
        END IF;
      END IF;

      v_supply_total := v_supply_total + (v_unit_supply * v_qty);
      v_merchant_base_subtotal_dec := v_merchant_base_subtotal_dec + (v_unit_supply_dec * v_qty);
      v_bfc_markup_subtotal_dec := v_bfc_markup_subtotal_dec + (v_markup_unit_dec * v_qty);

      v_breakdown := v_breakdown || jsonb_build_array(jsonb_build_object(
        'product_id', v_item ->> 'product_id',
        'deal_id', NULLIF(v_item ->> 'deal_id', ''),
        'is_merchant_deal', COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE),
        'pricing_mode', v_item ->> 'pricing_mode',
        'variant_id', NULLIF(v_item ->> 'variant_id', ''),
        'variant_label', NULLIF(v_item ->> 'variant_label', ''),
        'size_measurement', NULLIF(v_item ->> 'size_measurement', ''),
        'size', v_item ->> 'size',
        'quantity', v_qty,
        'unit_supply_pkr', v_unit_supply,
        'merchant_base_unit_pkr', ROUND(v_unit_supply_dec, 2),
        'applied_markup_percent', v_applied_pct,
        'markup_unit_pkr', ROUND(v_markup_unit_dec, 2),
        'customer_unit_decimal_pkr', ROUND(v_cust_unit_dec, 2),
        'line_supply_pkr', ROUND(v_unit_supply_dec * v_qty, 2)
      ));

      v_item_enriched := v_item_enriched || jsonb_build_array(
        v_item || jsonb_build_object(
          'merchant_base_unit_pkr', ROUND(v_unit_supply_dec, 2),
          'applied_markup_percent', v_applied_pct,
          'markup_unit_pkr', ROUND(v_markup_unit_dec, 2),
          'customer_unit_decimal_pkr', ROUND(v_cust_unit_dec, 2)
        )
      );
    END LOOP;

    IF NOT v_all_ok THEN
      CONTINUE;
    END IF;

    v_delivery_exp := v_candidate.base_delivery_expense_pkr + ROUND(v_dist_km * v_candidate.extra_per_km_expense_pkr)::INT;
    v_var_cost := v_candidate.variable_ops_cost_pkr + ROUND((v_subtotal + v_delivery_fee - v_discount) * (v_candidate.cod_risk_bps / 10000.0))::INT;
    v_net_contrib := (v_subtotal + v_delivery_fee) - v_supply_total - v_delivery_exp - v_bfc_subsidy - v_var_cost;

    IF v_min_contribution IS NOT NULL AND v_net_contrib < v_min_contribution THEN
      CONTINUE;
    END IF;

    v_ranked := v_ranked || jsonb_build_array(jsonb_build_object(
      'merchant_id', v_candidate.id,
      'public_display_label', v_candidate.public_display_label,
      'avg_prep_minutes', v_candidate.avg_prep_minutes,
      'distance_km', ROUND(v_dist_km::numeric, 2),
      'reliability_score', v_candidate.reliability_score,
      'priority_weight', v_candidate.priority_weight,
      'active_orders', v_candidate.active_orders,
      'supply_total_pkr', v_supply_total,
      'merchant_base_subtotal_pkr', ROUND(v_merchant_base_subtotal_dec, 2),
      'bfc_markup_revenue_pkr', ROUND(v_bfc_markup_subtotal_dec, 2),
      'delivery_expense_pkr', v_delivery_exp,
      'variable_cost_pkr', v_var_cost,
      'net_contribution_pkr', v_net_contrib,
      'breakdown', v_breakdown,
      'items_snapshot', v_item_enriched
    ));
  END LOOP;

  IF jsonb_array_length(v_ranked) = 0 THEN
    RETURN jsonb_build_object(
      'eligible', FALSE,
      'reason', CASE WHEN v_first_deal_merchant_id IS NOT NULL THEN 'DEAL_MERCHANT_UNAVAILABLE' ELSE 'SERVICE_UNAVAILABLE' END,
      'next_available_at', v_next_avail,
      'message', 'No open merchant can currently fulfill every item at your location.'
    );
  END IF;

  SELECT elem INTO v_best
  FROM jsonb_array_elements(v_ranked) AS elem
  ORDER BY
    (elem ->> 'net_contribution_pkr')::INT DESC,
    (elem ->> 'distance_km')::DOUBLE PRECISION ASC,
    (elem ->> 'reliability_score')::DOUBLE PRECISION DESC,
    (elem ->> 'priority_weight')::INT DESC,
    (elem ->> 'active_orders')::INT ASC
  LIMIT 1;

  SELECT elem INTO v_runner_up
  FROM jsonb_array_elements(v_ranked) AS elem
  ORDER BY
    (elem ->> 'net_contribution_pkr')::INT DESC,
    (elem ->> 'distance_km')::DOUBLE PRECISION ASC,
    (elem ->> 'reliability_score')::DOUBLE PRECISION DESC,
    (elem ->> 'priority_weight')::INT DESC,
    (elem ->> 'active_orders')::INT ASC
  OFFSET 1 LIMIT 1;

  SELECT value INTO v_route_cfg FROM public.app_settings WHERE key = 'route_distance_config';
  v_rule_quote := public.calculate_delivery_fee(NULL, p_area_id, v_best ->> 'merchant_id', p_promo_code, v_now);
  IF COALESCE((v_rule_quote ->> 'fee_status') = 'CALCULATED_PROMO_FREE', FALSE) THEN
    v_delivery_fee := 0;
  END IF;

  RETURN jsonb_build_object(
    'eligible', TRUE,
    'rule_version', v_rule_version,
    'area_id', v_area.id,
    'area_name', v_area.display_label,
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery_fee,
    'discount_pkr', v_discount,
    'total_pkr', GREATEST(0, v_subtotal + v_delivery_fee - v_discount),
    'free_delivery_threshold_pkr', v_area.free_delivery_threshold_pkr,
    'bfc_subsidy_pkr', v_bfc_subsidy,
    'merchant_promo_share_pkr', v_merch_share,
    'delivery_distance_status', CASE
      WHEN COALESCE((v_route_cfg ->> 'is_configured')::BOOLEAN, FALSE) THEN 'ROUTE_DISTANCE_PENDING'
      ELSE 'ROUTE_PROVIDER_UNCONFIGURED'
    END,
    'delivery_distance_source', CASE
      WHEN COALESCE((v_route_cfg ->> 'is_configured')::BOOLEAN, FALSE) THEN COALESCE(v_route_cfg ->> 'provider', 'ROUTE_PROVIDER')
      ELSE 'AREA_BASELINE'
    END,
    'delivery_route_distance_km', NULL,
    'delivery_free_radius_km', v_rule_quote -> 'free_radius_km',
    'delivery_chargeable_km', v_rule_quote -> 'chargeable_km',
    'delivery_rate_per_km_pkr', v_rule_quote -> 'rate_per_extra_km_pkr',
    'delivery_pricing_rule_id', v_rule_quote ->> 'rule_id',
    'delivery_pricing_rule_version', v_rule_quote -> 'rule_version',
    'delivery_pricing_message', CASE
      WHEN COALESCE((v_route_cfg ->> 'is_configured')::BOOLEAN, FALSE) THEN 'Final route-distance fee calculated upon verified route quote.'
      ELSE 'Road-route distance provider is not configured yet; area baseline delivery policy shown.'
    END,
    'items', COALESCE(v_best -> 'items_snapshot', v_item_lines),
    'winner', v_best - 'items_snapshot',
    'runner_up', CASE WHEN v_runner_up IS NOT NULL THEN v_runner_up - 'items_snapshot' ELSE NULL END
  );
END;
$$;
REVOKE ALL ON FUNCTION public._select_best_merchant(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

-- place_prepaid_order: sets temporary order-level unpaid risk flag + persists variant snapshots
CREATE OR REPLACE FUNCTION public.place_prepaid_order(
  p_idempotency_key TEXT,
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_full_address TEXT,
  p_contact_phone TEXT,
  p_instructions TEXT,
  p_items JSONB,
  p_promo_code TEXT DEFAULT NULL,
  p_reward_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_existing RECORD;
  v_profile RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_reward_res JSONB;
  v_reward_disc INT := 0;
  v_promo_disc INT := 0;
  v_total_disc INT := 0;
  v_subtotal INT := 0;
  v_delivery INT := 0;
  v_final_total INT := 0;
  v_order_id UUID;
  v_order_code TEXT;
  v_seq BIGINT;
  v_prep INT;
  v_item JSONB;
  v_item_count INT := 0;
  v_admin RECORD;
  v_deal_id TEXT;
  v_qty INT;
  v_reserved_deal TEXT;
  v_now TIMESTAMPTZ := NOW();
  v_pkt_time TIME := (NOW() AT TIME ZONE 'Asia/Karachi')::TIME;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NULLIF(TRIM(COALESCE(p_idempotency_key, '')), '') IS NULL THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED'; END IF;

  SELECT * INTO v_existing FROM public.orders
  WHERE idempotency_key = p_idempotency_key AND customer_id = v_uid;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'order_id', v_existing.id,
      'order_code', v_existing.order_code,
      'status', v_existing.status,
      'payment_method', v_existing.payment_method,
      'payment_status', v_existing.payment_status,
      'unpaid_risk_flag', v_existing.unpaid_risk_flag,
      'unpaid_risk_label', v_existing.unpaid_risk_label,
      'subtotal_pkr', v_existing.subtotal_pkr,
      'delivery_fee_pkr', v_existing.delivery_fee_pkr,
      'discount_pkr', v_existing.discount_pkr,
      'total_pkr', v_existing.total_pkr,
      'merchant_display_label', v_existing.merchant_display_label,
      'estimated_delivery_label', v_existing.estimated_delivery_label,
      'duplicate', TRUE
    );
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'ACCOUNT_INACTIVE'; END IF;

  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RAISE EXCEPTION 'CANNOT_COMBINE_REWARD_AND_PROMO';
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'SERVICE_UNAVAILABLE');
  END IF;

  v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
  v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := (v_res ->> 'delivery_fee_pkr')::INT;
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(v_subtotal + v_delivery - v_total_disc, 0);

  v_winner := v_res -> 'winner';
  v_runner := v_res -> 'runner_up';
  v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
  v_seq := nextval('public.bfc_order_code_seq');
  v_order_code := 'BFC-' || v_seq;

  SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) INTO v_item_count
  FROM jsonb_array_elements(v_res -> 'items') e;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_res -> 'items')
  LOOP
    IF COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE) THEN
      v_deal_id := v_item ->> 'deal_id';
      v_qty := (v_item ->> 'quantity')::INT;
      UPDATE public.merchant_deals d
      SET stock_redeemed = d.stock_redeemed + v_qty,
          updated_at = NOW()
      WHERE d.id = v_deal_id
        AND d.merchant_id = (v_winner ->> 'merchant_id')
        AND d.approval_status = 'APPROVED'
        AND d.is_paused = FALSE
        AND d.is_suspended = FALSE
        AND v_now BETWEEN d.starts_at AND d.ends_at
        AND (
          d.daily_start_time IS NULL OR d.daily_end_time IS NULL
          OR (d.daily_start_time <= d.daily_end_time AND v_pkt_time BETWEEN d.daily_start_time AND d.daily_end_time)
          OR (d.daily_start_time > d.daily_end_time AND (v_pkt_time >= d.daily_start_time OR v_pkt_time <= d.daily_end_time))
        )
        AND (d.stock_limit IS NULL OR (d.stock_redeemed + v_qty) <= d.stock_limit)
      RETURNING d.id INTO v_reserved_deal;

      IF v_reserved_deal IS NULL THEN
        RAISE EXCEPTION 'DEAL_OUT_OF_STOCK';
      END IF;
    END IF;
  END LOOP;

  INSERT INTO public.orders (
    order_code, idempotency_key, customer_id, customer_name, customer_phone,
    merchant_id, merchant_display_label, area_id, delivery_address_snapshot,
    delivery_instructions, payment_method, payment_status,
    unpaid_risk_flag, unpaid_risk_label, provisional_merchant_warning,
    subtotal_pkr, delivery_fee_pkr, discount_pkr, total_pkr,
    applied_promo_code, loyalty_reward_code, loyalty_discount_pkr,
    status, status_history, estimated_delivery_label, item_count,
    delivery_route_distance_km, delivery_distance_source, delivery_distance_status,
    delivery_free_radius_km, delivery_chargeable_km, delivery_rate_per_km_pkr,
    delivery_pricing_rule_id, delivery_pricing_rule_version,
    merchant_base_subtotal_pkr, bfc_markup_revenue_pkr
  ) VALUES (
    v_order_code, p_idempotency_key, v_uid, v_profile.full_name,
    COALESCE(NULLIF(TRIM(p_contact_phone), ''), COALESCE(v_profile.phone, '')),
    v_winner ->> 'merchant_id', v_winner ->> 'public_display_label',
    v_res ->> 'area_id',
    jsonb_build_object('full_address', p_full_address, 'area_name', v_res ->> 'area_name', 'lat', p_lat, 'lng', p_lng),
    COALESCE(p_instructions, ''), 'PREPAID', 'AWAITING_PAYMENT',
    TRUE, 'UNPAID — PAYMENT NOT VERIFIED', 'DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION',
    v_subtotal, v_delivery, v_total_disc, v_final_total,
    NULLIF(TRIM(COALESCE(p_promo_code, '')), ''),
    NULLIF(v_reward_res ->> 'reward_code', ''),
    v_reward_disc,
    'AWAITING_PAYMENT',
    jsonb_build_array(jsonb_build_object('status', 'AWAITING_PAYMENT', 'unpaid_risk_flag', TRUE, 'at', NOW())),
    v_prep || '-' || (v_prep + 10) || ' min',
    v_item_count,
    NULLIF(v_res ->> 'delivery_route_distance_km', '')::NUMERIC(8,2),
    v_res ->> 'delivery_distance_source',
    v_res ->> 'delivery_distance_status',
    NULLIF(v_res ->> 'delivery_free_radius_km', '')::NUMERIC(6,2),
    NULLIF(v_res ->> 'delivery_chargeable_km', '')::NUMERIC(8,2),
    NULLIF(v_res ->> 'delivery_rate_per_km_pkr', '')::NUMERIC(12,2),
    NULLIF(v_res ->> 'delivery_pricing_rule_id', ''),
    NULLIF(v_res ->> 'delivery_pricing_rule_version', '')::INT,
    NULLIF(v_winner ->> 'merchant_base_subtotal_pkr', '')::NUMERIC(12,2),
    NULLIF(v_winner ->> 'bfc_markup_revenue_pkr', '')::NUMERIC(12,2)
  ) RETURNING id INTO v_order_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_res -> 'items')
  LOOP
    INSERT INTO public.order_items (
      order_id, customer_id, merchant_id, product_id, product_name_snapshot,
      image_key_snapshot, size, size_label_snapshot,
      pricing_mode, variant_id, variant_label, size_measurement,
      quantity, unit_retail_price_pkr, line_retail_total_pkr, is_offer_bundle, offer_id,
      merchant_base_unit_pkr, applied_markup_percent, markup_unit_pkr,
      customer_unit_decimal_pkr, deal_id, is_merchant_deal,
      deal_stock_reserved, deal_stock_restored
    ) VALUES (
      v_order_id, v_uid, v_winner ->> 'merchant_id',
      v_item ->> 'product_id', v_item ->> 'name', v_item ->> 'image_key',
      v_item ->> 'size', v_item ->> 'size_label',
      COALESCE(v_item ->> 'pricing_mode', 'FIXED'),
      NULLIF(v_item ->> 'variant_id', ''),
      NULLIF(v_item ->> 'variant_label', ''),
      NULLIF(v_item ->> 'size_measurement', ''),
      (v_item ->> 'quantity')::INT,
      (v_item ->> 'unit_retail_pkr')::INT, (v_item ->> 'line_retail_pkr')::INT,
      COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE),
      NULLIF(v_item ->> 'offer_id', ''),
      NULLIF(v_item ->> 'merchant_base_unit_pkr', '')::NUMERIC(12,2),
      NULLIF(v_item ->> 'applied_markup_percent', '')::NUMERIC(6,2),
      NULLIF(v_item ->> 'markup_unit_pkr', '')::NUMERIC(12,2),
      NULLIF(v_item ->> 'customer_unit_decimal_pkr', '')::NUMERIC(12,2),
      NULLIF(v_item ->> 'deal_id', ''),
      COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE),
      COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE),
      FALSE
    );
  END LOOP;

  INSERT INTO public.payments (
    order_id, order_code, customer_id, merchant_id, method, amount_expected_pkr, status
  ) VALUES (
    v_order_id, v_order_code, v_uid, v_winner ->> 'merchant_id', 'PREPAID',
    v_final_total, 'AWAITING_PAYMENT'
  );

  INSERT INTO public.commission_records (
    order_id, order_code, merchant_id, area_id,
    retail_subtotal_pkr, total_supply_cost_pkr, gross_product_contribution_pkr,
    delivery_fee_collected_pkr, merchant_delivery_expense_pkr,
    promo_discount_pkr, bfc_promo_subsidy_pkr, merchant_promo_share_pkr,
    other_variable_cost_pkr, net_expected_contribution_pkr,
    selection_rule_version, runner_up_merchant_id, runner_up_contribution_pkr,
    status, item_cost_breakdown
  ) VALUES (
    v_order_id, v_order_code, v_winner ->> 'merchant_id', v_res ->> 'area_id',
    v_subtotal, (v_winner ->> 'supply_total_pkr')::INT,
    v_subtotal - (v_winner ->> 'supply_total_pkr')::INT,
    v_delivery, (v_winner ->> 'delivery_expense_pkr')::INT,
    v_total_disc, (v_res ->> 'bfc_subsidy_pkr')::INT + v_reward_disc,
    (v_res ->> 'merchant_promo_share_pkr')::INT,
    (v_winner ->> 'variable_cost_pkr')::INT,
    (v_winner ->> 'net_contribution_pkr')::INT - v_reward_disc,
    v_res ->> 'rule_version',
    CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
    CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
    'PROVISIONAL',
    v_winner -> 'breakdown'
  );

  IF COALESCE((v_reward_res ->> 'applied')::BOOLEAN, FALSE) THEN
    UPDATE public.loyalty_rewards
    SET status = 'RESERVED', redeemed_order_id = v_order_id, redeemed_at = NULL
    WHERE id = (v_reward_res ->> 'reward_id')::UUID;
  END IF;

  DELETE FROM public.cart_items WHERE customer_id = v_uid;

  PERFORM public._emit_bfc_notification(
    v_uid, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_UPDATE', 'NORMAL',
    'Order ' || v_order_code || ' Created — Awaiting Payment',
    'Pay Rs. ' || v_final_total || '. Your order will be dispatched only after BFC verifies your payment.',
    v_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', v_order_id, 'order_code', v_order_code),
    NULL
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'NEW_ORDER', 'NEW_ORDER', 'HIGH',
      'New Unpaid Prepaid Order: ' || v_order_code,
      'Rs. ' || v_final_total || ' • ' || v_profile.full_name || ' (' || (v_res ->> 'area_name') || ') • UNPAID — PAYMENT NOT VERIFIED',
      v_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', v_order_id, 'order_code', v_order_code, 'payment_method', 'PREPAID'),
      'NEW_ORDER:' || v_order_id::TEXT
    );
  END LOOP;

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_code', v_order_code,
    'status', 'AWAITING_PAYMENT',
    'payment_method', 'PREPAID',
    'payment_status', 'AWAITING_PAYMENT',
    'unpaid_risk_flag', TRUE,
    'unpaid_risk_label', 'UNPAID — PAYMENT NOT VERIFIED',
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery,
    'discount_pkr', v_total_disc,
    'total_pkr', v_final_total,
    'merchant_display_label', 'Pending Approval',
    'estimated_delivery_label', v_prep || '-' || (v_prep + 10) || ' min',
    'duplicate', FALSE
  );
END;
$$;
REVOKE ALL ON FUNCTION public.place_prepaid_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_prepaid_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) TO authenticated;

-- place_cod_order: persists variant snapshots (unpaid_risk_flag stays FALSE)
CREATE OR REPLACE FUNCTION public.place_cod_order(
  p_idempotency_key TEXT,
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_full_address TEXT,
  p_contact_phone TEXT,
  p_instructions TEXT,
  p_items JSONB,
  p_promo_code TEXT DEFAULT NULL,
  p_reward_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_existing RECORD;
  v_profile RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_reward_res JSONB;
  v_reward_disc INT := 0;
  v_promo_disc INT := 0;
  v_total_disc INT := 0;
  v_subtotal INT := 0;
  v_delivery INT := 0;
  v_final_total INT := 0;
  v_order_id UUID;
  v_order_code TEXT;
  v_seq BIGINT;
  v_prep INT;
  v_item JSONB;
  v_item_count INT := 0;
  v_admin RECORD;
  v_deal_id TEXT;
  v_qty INT;
  v_reserved_deal TEXT;
  v_now TIMESTAMPTZ := NOW();
  v_pkt_time TIME := (NOW() AT TIME ZONE 'Asia/Karachi')::TIME;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NULLIF(TRIM(COALESCE(p_idempotency_key, '')), '') IS NULL THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED'; END IF;

  SELECT * INTO v_existing FROM public.orders
  WHERE idempotency_key = p_idempotency_key AND customer_id = v_uid;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'order_id', v_existing.id,
      'order_code', v_existing.order_code,
      'status', v_existing.status,
      'total_pkr', v_existing.total_pkr,
      'subtotal_pkr', v_existing.subtotal_pkr,
      'delivery_fee_pkr', v_existing.delivery_fee_pkr,
      'discount_pkr', v_existing.discount_pkr,
      'merchant_display_label', v_existing.merchant_display_label,
      'estimated_delivery_label', v_existing.estimated_delivery_label,
      'duplicate', TRUE
    );
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'ACCOUNT_INACTIVE'; END IF;

  IF NOT public._is_customer_cod_eligible(v_uid) THEN
    RAISE EXCEPTION 'COD_REQUIRES_VERIFIED_CUSTOMER';
  END IF;

  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RAISE EXCEPTION 'CANNOT_COMBINE_REWARD_AND_PROMO';
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'SERVICE_UNAVAILABLE');
  END IF;

  v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
  v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := (v_res ->> 'delivery_fee_pkr')::INT;
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(v_subtotal + v_delivery - v_total_disc, 0);

  v_winner := v_res -> 'winner';
  v_runner := v_res -> 'runner_up';
  v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
  v_seq := nextval('public.bfc_order_code_seq');
  v_order_code := 'BFC-' || v_seq;

  SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) INTO v_item_count
  FROM jsonb_array_elements(v_res -> 'items') e;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_res -> 'items')
  LOOP
    IF COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE) THEN
      v_deal_id := v_item ->> 'deal_id';
      v_qty := (v_item ->> 'quantity')::INT;
      UPDATE public.merchant_deals d
      SET stock_redeemed = d.stock_redeemed + v_qty,
          updated_at = NOW()
      WHERE d.id = v_deal_id
        AND d.merchant_id = (v_winner ->> 'merchant_id')
        AND d.approval_status = 'APPROVED'
        AND d.is_paused = FALSE
        AND d.is_suspended = FALSE
        AND v_now BETWEEN d.starts_at AND d.ends_at
        AND (
          d.daily_start_time IS NULL OR d.daily_end_time IS NULL
          OR (d.daily_start_time <= d.daily_end_time AND v_pkt_time BETWEEN d.daily_start_time AND d.daily_end_time)
          OR (d.daily_start_time > d.daily_end_time AND (v_pkt_time >= d.daily_start_time OR v_pkt_time <= d.daily_end_time))
        )
        AND (d.stock_limit IS NULL OR (d.stock_redeemed + v_qty) <= d.stock_limit)
      RETURNING d.id INTO v_reserved_deal;

      IF v_reserved_deal IS NULL THEN
        RAISE EXCEPTION 'DEAL_OUT_OF_STOCK';
      END IF;
    END IF;
  END LOOP;

  INSERT INTO public.orders (
    order_code, idempotency_key, customer_id, customer_name, customer_phone,
    merchant_id, merchant_display_label, area_id, delivery_address_snapshot,
    delivery_instructions, payment_method, payment_status,
    unpaid_risk_flag,
    subtotal_pkr, delivery_fee_pkr, discount_pkr, total_pkr,
    applied_promo_code, loyalty_reward_code, loyalty_discount_pkr,
    status, status_history, estimated_delivery_label, item_count,
    delivery_route_distance_km, delivery_distance_source, delivery_distance_status,
    delivery_free_radius_km, delivery_chargeable_km, delivery_rate_per_km_pkr,
    delivery_pricing_rule_id, delivery_pricing_rule_version,
    merchant_base_subtotal_pkr, bfc_markup_revenue_pkr
  ) VALUES (
    v_order_code, p_idempotency_key, v_uid, v_profile.full_name,
    COALESCE(NULLIF(TRIM(p_contact_phone), ''), COALESCE(v_profile.phone, '')),
    v_winner ->> 'merchant_id', v_winner ->> 'public_display_label',
    v_res ->> 'area_id',
    jsonb_build_object('full_address', p_full_address, 'area_name', v_res ->> 'area_name', 'lat', p_lat, 'lng', p_lng),
    COALESCE(p_instructions, ''), 'COD', 'PENDING',
    FALSE,
    v_subtotal, v_delivery, v_total_disc, v_final_total,
    NULLIF(TRIM(COALESCE(p_promo_code, '')), ''),
    NULLIF(v_reward_res ->> 'reward_code', ''),
    v_reward_disc,
    'AWAITING_ADMIN_APPROVAL',
    jsonb_build_array(jsonb_build_object('status', 'AWAITING_ADMIN_APPROVAL', 'at', NOW())),
    v_prep || '-' || (v_prep + 10) || ' min',
    v_item_count,
    NULLIF(v_res ->> 'delivery_route_distance_km', '')::NUMERIC(8,2),
    v_res ->> 'delivery_distance_source',
    v_res ->> 'delivery_distance_status',
    NULLIF(v_res ->> 'delivery_free_radius_km', '')::NUMERIC(6,2),
    NULLIF(v_res ->> 'delivery_chargeable_km', '')::NUMERIC(8,2),
    NULLIF(v_res ->> 'delivery_rate_per_km_pkr', '')::NUMERIC(12,2),
    NULLIF(v_res ->> 'delivery_pricing_rule_id', ''),
    NULLIF(v_res ->> 'delivery_pricing_rule_version', '')::INT,
    NULLIF(v_winner ->> 'merchant_base_subtotal_pkr', '')::NUMERIC(12,2),
    NULLIF(v_winner ->> 'bfc_markup_revenue_pkr', '')::NUMERIC(12,2)
  ) RETURNING id INTO v_order_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_res -> 'items')
  LOOP
    INSERT INTO public.order_items (
      order_id, customer_id, merchant_id, product_id, product_name_snapshot,
      image_key_snapshot, size, size_label_snapshot,
      pricing_mode, variant_id, variant_label, size_measurement,
      quantity, unit_retail_price_pkr, line_retail_total_pkr, is_offer_bundle, offer_id,
      merchant_base_unit_pkr, applied_markup_percent, markup_unit_pkr,
      customer_unit_decimal_pkr, deal_id, is_merchant_deal,
      deal_stock_reserved, deal_stock_restored
    ) VALUES (
      v_order_id, v_uid, v_winner ->> 'merchant_id',
      v_item ->> 'product_id', v_item ->> 'name', v_item ->> 'image_key',
      v_item ->> 'size', v_item ->> 'size_label',
      COALESCE(v_item ->> 'pricing_mode', 'FIXED'),
      NULLIF(v_item ->> 'variant_id', ''),
      NULLIF(v_item ->> 'variant_label', ''),
      NULLIF(v_item ->> 'size_measurement', ''),
      (v_item ->> 'quantity')::INT,
      (v_item ->> 'unit_retail_pkr')::INT, (v_item ->> 'line_retail_pkr')::INT,
      COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE),
      NULLIF(v_item ->> 'offer_id', ''),
      NULLIF(v_item ->> 'merchant_base_unit_pkr', '')::NUMERIC(12,2),
      NULLIF(v_item ->> 'applied_markup_percent', '')::NUMERIC(6,2),
      NULLIF(v_item ->> 'markup_unit_pkr', '')::NUMERIC(12,2),
      NULLIF(v_item ->> 'customer_unit_decimal_pkr', '')::NUMERIC(12,2),
      NULLIF(v_item ->> 'deal_id', ''),
      COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE),
      COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE),
      FALSE
    );
  END LOOP;

  INSERT INTO public.payments (
    order_id, order_code, customer_id, merchant_id, method, amount_expected_pkr, status
  ) VALUES (
    v_order_id, v_order_code, v_uid, v_winner ->> 'merchant_id', 'COD',
    v_final_total, 'PENDING'
  );

  INSERT INTO public.commission_records (
    order_id, order_code, merchant_id, area_id,
    retail_subtotal_pkr, total_supply_cost_pkr, gross_product_contribution_pkr,
    delivery_fee_collected_pkr, merchant_delivery_expense_pkr,
    promo_discount_pkr, bfc_promo_subsidy_pkr, merchant_promo_share_pkr,
    other_variable_cost_pkr, net_expected_contribution_pkr,
    selection_rule_version, runner_up_merchant_id, runner_up_contribution_pkr,
    status, item_cost_breakdown
  ) VALUES (
    v_order_id, v_order_code, v_winner ->> 'merchant_id', v_res ->> 'area_id',
    v_subtotal, (v_winner ->> 'supply_total_pkr')::INT,
    v_subtotal - (v_winner ->> 'supply_total_pkr')::INT,
    v_delivery, (v_winner ->> 'delivery_expense_pkr')::INT,
    v_total_disc, (v_res ->> 'bfc_subsidy_pkr')::INT + v_reward_disc,
    (v_res ->> 'merchant_promo_share_pkr')::INT,
    (v_winner ->> 'variable_cost_pkr')::INT,
    (v_winner ->> 'net_contribution_pkr')::INT - v_reward_disc,
    v_res ->> 'rule_version',
    CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
    CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
    'PROVISIONAL',
    v_winner -> 'breakdown'
  );

  IF COALESCE((v_reward_res ->> 'applied')::BOOLEAN, FALSE) THEN
    UPDATE public.loyalty_rewards
    SET status = 'RESERVED', redeemed_order_id = v_order_id, redeemed_at = NULL
    WHERE id = (v_reward_res ->> 'reward_id')::UUID;
  END IF;

  DELETE FROM public.cart_items WHERE customer_id = v_uid;

  PERFORM public._emit_bfc_notification(
    v_uid, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_UPDATE', 'NORMAL',
    'COD Order ' || v_order_code || ' Placed — Pending Approval',
    'Your verified COD order is awaiting Super Admin approval before kitchen dispatch.',
    v_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', v_order_id, 'order_code', v_order_code),
    NULL
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'NEW_ORDER', 'NEW_ORDER', 'HIGH',
      'New COD Order Awaiting Approval: ' || v_order_code,
      'Rs. ' || v_final_total || ' • ' || v_profile.full_name || ' (' || (v_res ->> 'area_name') || ')',
      v_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', v_order_id, 'order_code', v_order_code, 'payment_method', 'COD'),
      'NEW_ORDER:' || v_order_id::TEXT
    );
  END LOOP;

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_code', v_order_code,
    'status', 'AWAITING_ADMIN_APPROVAL',
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery,
    'discount_pkr', v_total_disc,
    'total_pkr', v_final_total,
    'merchant_display_label', 'Pending Approval',
    'estimated_delivery_label', v_prep || '-' || (v_prep + 10) || ' min',
    'duplicate', FALSE
  );
END;
$$;
REVOKE ALL ON FUNCTION public.place_cod_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_cod_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) TO authenticated;

-- Update admin_verify_prepaid_payment to clear temporary order-level unpaid risk flag
CREATE OR REPLACE FUNCTION public.admin_verify_prepaid_payment(
  p_order_id UUID,
  p_transaction_reference TEXT,
  p_amount_paid_pkr INT,
  p_notes TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ref TEXT := TRIM(COALESCE(p_transaction_reference, ''));
  v_order RECORD;
  v_pay RECORD;
  v_admin RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_ref) < 4 OR char_length(v_ref) > 80 THEN RAISE EXCEPTION 'TRANSACTION_REF_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.payment_method <> 'PREPAID' THEN RAISE EXCEPTION 'ORDER_NOT_PREPAID'; END IF;
  IF v_order.status IN ('CANCELLED','REJECTED') THEN RAISE EXCEPTION 'ORDER_CANCELLED'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED','REFUND_PENDING','REFUNDED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;
  IF p_amount_paid_pkr IS NULL OR p_amount_paid_pkr <> v_order.total_pkr THEN
    RAISE EXCEPTION 'PAYMENT_AMOUNT_MISMATCH';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;
  IF v_pay.status IN ('PREPAID_VERIFIED','SETTLED_WITH_MERCHANT','REFUND_PENDING','REFUNDED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;
  IF v_pay.status <> 'PENDING_VERIFICATION' THEN
    RAISE EXCEPTION 'PAYMENT_PROOF_REQUIRED';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.payments p2
    WHERE p2.order_id <> p_order_id
      AND p2.status IN ('PREPAID_VERIFIED','SETTLED_WITH_MERCHANT','REFUND_PENDING','REFUNDED')
      AND UPPER(TRIM(COALESCE(p2.transaction_reference, ''))) = UPPER(v_ref)
  ) THEN
    RAISE EXCEPTION 'TRANSACTION_REF_ALREADY_USED';
  END IF;

  BEGIN
    UPDATE public.payments SET
      status = 'PREPAID_VERIFIED',
      amount_collected_pkr = p_amount_paid_pkr,
      transaction_reference = v_ref,
      collection_outcome = 'PREPAID_VERIFIED',
      collection_notes = COALESCE(TRIM(p_notes), ''),
      rejection_reason = NULL,
      verified_by_uid = auth.uid(),
      verified_at = NOW(),
      collected_at = NOW(),
      verification_history_json = COALESCE(verification_history_json, '[]'::jsonb) || jsonb_build_array(
        jsonb_build_object(
          'event', 'VERIFIED_BY_SUPER_ADMIN',
          'txn_ref', v_ref,
          'amount_pkr', p_amount_paid_pkr,
          'notes', COALESCE(TRIM(p_notes), ''),
          'by_uid', auth.uid(),
          'at', NOW()
        )
      ),
      updated_at = NOW()
    WHERE order_id = p_order_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'TRANSACTION_REF_ALREADY_USED';
  END;

  UPDATE public.orders SET
    payment_status = 'PAYMENT_VERIFIED',
    payment_reference = v_ref,
    payment_verified_at = NOW(),
    payment_verified_by_uid = auth.uid(),
    unpaid_risk_flag = FALSE,
    unpaid_risk_label = NULL,
    provisional_merchant_warning = NULL,
    unpaid_risk_cleared_at = NOW(),
    status = CASE WHEN status = 'AWAITING_PAYMENT' THEN 'AWAITING_ADMIN_APPROVAL' ELSE status END,
    status_history = status_history || jsonb_build_array(
      jsonb_build_object('status', 'PAYMENT_VERIFIED', 'unpaid_risk_cleared', TRUE, 'ref', v_ref, 'by', 'SUPER_ADMIN', 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  PERFORM public._emit_bfc_notification(
    v_order.customer_id, 'CUSTOMER', 'PAYMENT_VERIFIED', 'PAYMENT_VERIFIED', 'NORMAL',
    'Payment Verified: #' || v_order.order_code,
    'Your payment (Ref: ' || v_ref || ') is confirmed. Order is now queued for admin approval.',
    p_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
    'CUST_PAY_VERIFIED:' || p_order_id::TEXT
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'PAYMENT_VERIFIED', 'PAYMENT_VERIFIED', 'HIGH',
      'Ready to Dispatch: ' || v_order.order_code,
      'Prepaid payment Rs. ' || p_amount_paid_pkr || ' verified (Ref: ' || v_ref || '). Approve to dispatch to kitchen.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
      'PAY_VERIFIED:' || p_order_id::TEXT
    );
  END LOOP;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'VERIFY_PREPAID_PAYMENT', 'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'payment_status', v_order.payment_status, 'unpaid_risk_flag', v_order.unpaid_risk_flag),
    jsonb_build_object('payment_status', 'PAYMENT_VERIFIED', 'unpaid_risk_flag', FALSE, 'tx_ref', v_ref, 'amount_pkr', p_amount_paid_pkr),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Prepaid payment verified')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_verify_prepaid_payment(UUID, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_verify_prepaid_payment(UUID, TEXT, INT, TEXT) TO authenticated;

-- Update admin_approve_and_dispatch_order to pass variant fields on reassignment and enforce unpaid_risk_flag guard
CREATE OR REPLACE FUNCTION public.admin_approve_and_dispatch_order(
  p_order_id UUID,
  p_notes TEXT DEFAULT 'Approved for merchant dispatch'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order RECORD;
  v_avail JSONB;
  v_target_merchant_id TEXT;
  v_target_label TEXT;
  v_prep INT := 25;
  v_reassigned BOOLEAN := FALSE;
  v_has_deals BOOLEAN := FALSE;
  v_items JSONB;
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_area RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_old_comm RECORD;
  v_admin RECORD;
  v_owner_uid UUID;
  v_hold_reason TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status <> 'AWAITING_ADMIN_APPROVAL' THEN
    RAISE EXCEPTION 'ORDER_NOT_AWAITING_APPROVAL';
  END IF;
  IF COALESCE(v_order.unpaid_risk_flag, FALSE)
     OR (v_order.payment_method = 'PREPAID' AND v_order.payment_status <> 'PAYMENT_VERIFIED') THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.order_items oi
    WHERE oi.order_id = p_order_id AND COALESCE(oi.is_merchant_deal, FALSE) = TRUE
  ) INTO v_has_deals;

  IF v_has_deals AND EXISTS (
    SELECT 1 FROM public.order_items oi
    JOIN public.merchant_deals d ON d.id = oi.deal_id
    WHERE oi.order_id = p_order_id
      AND oi.is_merchant_deal = TRUE
      AND d.merchant_id <> v_order.merchant_id
  ) THEN
    RAISE EXCEPTION 'DEAL_MERCHANT_MISMATCH';
  END IF;

  v_target_merchant_id := v_order.merchant_id;
  v_target_label := v_order.merchant_display_label;
  v_avail := public.is_merchant_accepting_orders(v_target_merchant_id, NOW());

  IF NOT COALESCE((v_avail ->> 'is_available')::BOOLEAN, FALSE) THEN
    IF v_has_deals THEN
      v_hold_reason := 'DEAL_MERCHANT_UNAVAILABLE';
      UPDATE public.orders
      SET availability_hold_reason = v_hold_reason,
          availability_hold_at = NOW(),
          status_history = status_history || jsonb_build_array(
            jsonb_build_object('status', 'AVAILABILITY_HOLD', 'reason', v_hold_reason, 'at', NOW())
          ),
          updated_at = NOW()
      WHERE id = p_order_id;

      FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
      LOOP
        PERFORM public._emit_bfc_notification(
          v_admin.id, 'SUPER_ADMIN', 'ADMIN_ALERT', 'AVAILABILITY_HOLD', 'URGENT',
          'Dispatch Held — Deal Kitchen Unavailable: ' || v_order.order_code,
          'This order contains merchant-owned deal items and cannot be reassigned to another kitchen.',
          p_order_id, NULL, v_order.merchant_id,
          jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code, 'hold_reason', v_hold_reason),
          'HOLD_DEAL:' || p_order_id::TEXT
        );
      END LOOP;

      RETURN jsonb_build_object(
        'dispatched', FALSE,
        'reassigned', FALSE,
        'status', 'AWAITING_ADMIN_APPROVAL',
        'availability_hold_reason', v_hold_reason,
        'message', 'Order held: merchant-owned deal cannot be reassigned while kitchen is unavailable.'
      );
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'product_id', oi.product_id,
      'size', oi.size,
      'pricing_mode', oi.pricing_mode,
      'variant_id', oi.variant_id,
      'variant_label', oi.variant_label,
      'size_measurement', oi.size_measurement,
      'quantity', oi.quantity,
      'is_offer_bundle', oi.is_offer_bundle,
      'offer_id', oi.offer_id,
      'is_merchant_deal', oi.is_merchant_deal,
      'deal_id', oi.deal_id
    )), '[]'::jsonb) INTO v_items
    FROM public.order_items oi
    WHERE oi.order_id = p_order_id;

    SELECT * INTO v_area FROM public.delivery_areas WHERE id = v_order.area_id;
    v_lat := COALESCE((v_order.delivery_address_snapshot ->> 'lat')::DOUBLE PRECISION, v_area.center_lat, 33.6261);
    v_lng := COALESCE((v_order.delivery_address_snapshot ->> 'lng')::DOUBLE PRECISION, v_area.center_lng, 73.0714);

    v_res := public._select_best_merchant(v_order.area_id, v_lat, v_lng, v_items, v_order.applied_promo_code);

    IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
      v_hold_reason := COALESCE(v_avail ->> 'availability_reason', v_res ->> 'reason', 'NO_MERCHANT_AVAILABLE');
      UPDATE public.orders
      SET availability_hold_reason = v_hold_reason,
          availability_hold_at = NOW(),
          status_history = status_history || jsonb_build_array(
            jsonb_build_object('status', 'AVAILABILITY_HOLD', 'reason', v_hold_reason, 'at', NOW())
          ),
          updated_at = NOW()
      WHERE id = p_order_id;

      FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
      LOOP
        PERFORM public._emit_bfc_notification(
          v_admin.id, 'SUPER_ADMIN', 'ADMIN_ALERT', 'AVAILABILITY_HOLD', 'URGENT',
          'Dispatch Held — No Open Kitchen: ' || v_order.order_code,
          'Assigned kitchen is ' || REPLACE(v_hold_reason, '_', ' ') || ' and no alternate kitchen in ' || COALESCE(v_area.display_label, v_order.area_id) || ' is currently open.',
          p_order_id, NULL, v_order.merchant_id,
          jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code, 'hold_reason', v_hold_reason),
          'HOLD:' || p_order_id::TEXT
        );
      END LOOP;

      RETURN jsonb_build_object(
        'dispatched', FALSE,
        'reassigned', FALSE,
        'status', 'AWAITING_ADMIN_APPROVAL',
        'availability_hold_reason', v_hold_reason,
        'next_available_at', v_res -> 'next_available_at',
        'message', 'Order held: no open kitchen is currently available in this area.'
      );
    END IF;

    v_winner := v_res -> 'winner';
    v_runner := v_res -> 'runner_up';
    v_target_merchant_id := v_winner ->> 'merchant_id';
    v_target_label := v_winner ->> 'public_display_label';
    v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
    v_reassigned := TRUE;

    SELECT * INTO v_old_comm FROM public.commission_records WHERE order_id = p_order_id;

    UPDATE public.order_items SET merchant_id = v_target_merchant_id WHERE order_id = p_order_id;
    UPDATE public.payments SET merchant_id = v_target_merchant_id, updated_at = NOW() WHERE order_id = p_order_id;

    IF v_old_comm.order_id IS NOT NULL THEN
      UPDATE public.commission_records SET
        merchant_id = v_target_merchant_id,
        total_supply_cost_pkr = (v_winner ->> 'supply_total_pkr')::INT,
        gross_product_contribution_pkr = v_old_comm.retail_subtotal_pkr - (v_winner ->> 'supply_total_pkr')::INT,
        merchant_delivery_expense_pkr = (v_winner ->> 'delivery_expense_pkr')::INT,
        other_variable_cost_pkr = (v_winner ->> 'variable_cost_pkr')::INT,
        net_expected_contribution_pkr = (v_winner ->> 'net_contribution_pkr')::INT - COALESCE(v_order.loyalty_discount_pkr, 0),
        runner_up_merchant_id = CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
        runner_up_contribution_pkr = CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
        item_cost_breakdown = v_winner -> 'breakdown'
      WHERE order_id = p_order_id;
    END IF;
  END IF;

  UPDATE public.orders SET
    merchant_id = v_target_merchant_id,
    merchant_display_label = v_target_label,
    estimated_delivery_label = CASE WHEN v_reassigned THEN v_prep || '-' || (v_prep + 10) || ' min' ELSE estimated_delivery_label END,
    reassigned_from_merchant_id = CASE WHEN v_reassigned THEN v_order.merchant_id ELSE reassigned_from_merchant_id END,
    reassignment_reason = CASE WHEN v_reassigned THEN 'Previous kitchen unavailable (' || COALESCE(v_avail ->> 'availability_reason', 'CLOSED') || ')' ELSE reassignment_reason END,
    availability_hold_reason = NULL,
    availability_hold_at = NULL,
    status = 'PLACED',
    admin_approved_at = NOW(),
    admin_approved_by_uid = auth.uid(),
    status_history = status_history || jsonb_build_array(
      jsonb_build_object(
        'status', 'ADMIN_APPROVED_DISPATCHED',
        'merchant_id', v_target_merchant_id,
        'reassigned', v_reassigned,
        'by', 'SUPER_ADMIN',
        'at', NOW()
      )
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = v_target_merchant_id;
  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'NEW_DISPATCHED_ORDER', 'ORDER_DISPATCHED', 'URGENT',
      'New Approved Order: ' || v_order.order_code,
      v_order.item_count || ' items • Total Rs. ' || v_order.total_pkr || ' • ' || v_order.payment_method || ' • Tap to Accept',
      p_order_id, NULL, v_target_merchant_id,
      jsonb_build_object(
        'screen', 'MERCHANT_DASHBOARD',
        'order_id', p_order_id,
        'order_code', v_order.order_code,
        'merchant_id', v_target_merchant_id,
        'total_pkr', v_order.total_pkr
      ),
      'DISPATCH:' || p_order_id::TEXT || ':' || v_target_merchant_id
    );
  END IF;

  PERFORM public._emit_bfc_notification(
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_UPDATE', 'NORMAL',
    'Order Approved: #' || v_order.order_code,
    'Your order has been approved and sent to our partner kitchen.',
    p_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
    NULL
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN v_reassigned THEN 'REASSIGN_AND_DISPATCH_ORDER' ELSE 'APPROVE_DISPATCH_ORDER' END,
    'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'merchant_id', v_order.merchant_id, 'payment_status', v_order.payment_status),
    jsonb_build_object('status', 'PLACED', 'merchant_id', v_target_merchant_id, 'reassigned', v_reassigned),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Approved for dispatch')
  );

  RETURN jsonb_build_object(
    'dispatched', TRUE,
    'reassigned', v_reassigned,
    'status', 'PLACED',
    'merchant_id', v_target_merchant_id,
    'merchant_label', v_target_label,
    'old_merchant_id', CASE WHEN v_reassigned THEN v_order.merchant_id ELSE NULL END,
    'message', CASE
      WHEN v_reassigned THEN 'Original kitchen was closed. Order automatically reassigned and dispatched!'
      ELSE 'Order approved and dispatched to kitchen.'
    END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_approve_and_dispatch_order(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_approve_and_dispatch_order(UUID, TEXT) TO authenticated;

-- Guard merchant_order_action against unpaid/unverified orders
CREATE OR REPLACE FUNCTION public.merchant_order_action(
  p_order_id UUID,
  p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_order RECORD;
  v_act TEXT := UPPER(TRIM(COALESCE(p_action, '')));
  v_next TEXT;
  v_allowed BOOLEAN := FALSE;
  v_restored_id UUID;
  v_admin RECORD;
  v_merchant_name TEXT;
BEGIN
  IF NOT public.is_super_admin() AND (public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL) THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.merchant_id <> v_merchant_id) THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.status IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL') THEN
    RAISE EXCEPTION 'ORDER_NOT_DISPATCHED_TO_MERCHANT';
  END IF;

  IF v_act IN ('ACCEPT', 'START_PREPARING', 'MARK_READY')
     AND (
       COALESCE(v_order.unpaid_risk_flag, FALSE)
       OR (v_order.payment_method = 'PREPAID' AND v_order.payment_status NOT IN ('PAYMENT_VERIFIED', 'SETTLED'))
     ) THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;

  v_next := CASE v_act
    WHEN 'ACCEPT' THEN 'MERCHANT_ACCEPTED'
    WHEN 'START_PREPARING' THEN 'PREPARING'
    WHEN 'MARK_READY' THEN 'READY_FOR_PICKUP'
    WHEN 'REJECT' THEN 'REJECTED'
    ELSE NULL
  END;
  IF v_next IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;

  v_allowed := CASE
    WHEN v_act = 'ACCEPT' AND v_order.status = 'PLACED' THEN TRUE
    WHEN v_act = 'START_PREPARING' AND v_order.status IN ('PLACED', 'MERCHANT_ACCEPTED') THEN TRUE
    WHEN v_act = 'MARK_READY' AND v_order.status IN ('MERCHANT_ACCEPTED', 'PREPARING') THEN TRUE
    WHEN v_act = 'REJECT' AND v_order.status IN ('PLACED', 'MERCHANT_ACCEPTED', 'PREPARING') THEN TRUE
    ELSE FALSE
  END;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'INVALID_ORDER_TRANSITION: % -> %', v_order.status, v_next;
  END IF;

  UPDATE public.orders
  SET status = v_next,
      payment_status = CASE WHEN v_next = 'REJECTED' THEN 'CANCELLED' ELSE payment_status END,
      unpaid_risk_flag = CASE WHEN v_next = 'REJECTED' THEN FALSE ELSE unpaid_risk_flag END,
      unpaid_risk_label = CASE WHEN v_next = 'REJECTED' THEN NULL ELSE unpaid_risk_label END,
      provisional_merchant_warning = CASE WHEN v_next = 'REJECTED' THEN NULL ELSE provisional_merchant_warning END,
      unpaid_risk_cleared_at = CASE WHEN v_next = 'REJECTED' AND unpaid_risk_flag THEN NOW() ELSE unpaid_risk_cleared_at END,
      merchant_acknowledged_at = CASE
        WHEN v_act IN ('ACCEPT','START_PREPARING','REJECT') THEN COALESCE(merchant_acknowledged_at, NOW())
        ELSE merchant_acknowledged_at
      END,
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', v_next, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

  SELECT COALESCE(name, v_order.merchant_display_label) INTO v_merchant_name
  FROM public.merchants WHERE id = v_order.merchant_id;

  IF v_next = 'REJECTED' THEN
    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;
    UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;

    UPDATE public.loyalty_rewards
    SET status = CASE WHEN expires_at IS NOT NULL AND expires_at < NOW() THEN 'EXPIRED' ELSE 'AVAILABLE' END,
        redeemed_order_id = NULL,
        redeemed_at = NULL
    WHERE redeemed_order_id = p_order_id AND status IN ('RESERVED', 'REDEEMED')
    RETURNING id INTO v_restored_id;

    IF v_restored_id IS NOT NULL THEN
      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
      VALUES (
        auth.uid(), public.current_user_role(), 'RESTORE_LOYALTY_REWARD', 'loyalty_rewards', v_restored_id::TEXT,
        jsonb_build_object('order_id', p_order_id, 'trigger', 'MERCHANT_REJECTED'),
        'Restored reserved loyalty reward after merchant rejection'
      );
    END IF;

    PERFORM public._emit_bfc_notification(
      v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_REJECTED', 'HIGH',
      'Order Cancelled: #' || v_order.order_code,
      'Sorry, the assigned kitchen could not fulfill this order. Any reserved loyalty reward has been restored.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
      NULL
    );

    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'ADMIN_ALERT', 'ORDER_REJECTED', 'URGENT',
        'Merchant Rejected Order: ' || v_order.order_code,
        v_merchant_name || ' rejected ' || v_order.order_code || ' (Rs. ' || v_order.total_pkr || ', ' || v_order.payment_method || ').',
        p_order_id, NULL, v_order.merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
        'MERCH_REJECT:' || p_order_id::TEXT
      );
    END LOOP;
  ELSIF v_next = 'MERCHANT_ACCEPTED' THEN
    PERFORM public._emit_bfc_notification(
      v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_ACCEPTED', 'NORMAL',
      'Kitchen Accepted #' || v_order.order_code,
      'Your meal is being prepared now.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
      NULL
    );

    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'ORDER_UPDATE', 'ORDER_ACCEPTED', 'NORMAL',
        'Merchant Accepted: ' || v_order.order_code,
        v_merchant_name || ' accepted ' || v_order.order_code || '.',
        p_order_id, NULL, v_order.merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
        'MERCH_ACCEPT:' || p_order_id::TEXT
      );
    END LOOP;
  END IF;

  IF v_next = 'READY_FOR_PICKUP' THEN
    RETURN public.dispatch_rider_offers(p_order_id, 1);
  END IF;

  RETURN jsonb_build_object('order_id', p_order_id, 'status', v_next);
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_order_action(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_order_action(UUID, TEXT) TO authenticated;

-- Update admin_update_order_status to clear unpaid_risk_flag on CANCELLED orders cleanly
CREATE OR REPLACE FUNCTION public.admin_update_order_status(
  p_order_id UUID,
  p_status TEXT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT := UPPER(TRIM(COALESCE(p_status, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_order RECORD;
  v_restored_id UUID;
  v_deal_item RECORD;
  v_needs_refund BOOLEAN := FALSE;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN (
    'AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','PLACED','MERCHANT_ACCEPTED',
    'PREPARING','READY_FOR_PICKUP','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY',
    'DELIVERED','CANCELLED'
  ) THEN
    RAISE EXCEPTION 'INVALID_ORDER_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;

  IF v_order.status IN ('DELIVERED','CANCELLED','REJECTED') THEN
    RAISE EXCEPTION 'ORDER_ALREADY_FINAL';
  END IF;
  IF v_target IN ('AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL') THEN
    RAISE EXCEPTION 'INVALID_STATUS_TRANSITION';
  END IF;
  IF v_order.status = 'AWAITING_PAYMENT' AND v_target <> 'CANCELLED' THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;
  IF v_order.status = 'AWAITING_ADMIN_APPROVAL' AND v_target <> 'CANCELLED' THEN
    RAISE EXCEPTION 'ORDER_MUST_BE_APPROVED_FIRST';
  END IF;
  IF v_order.payment_method = 'PREPAID' AND v_target <> 'CANCELLED'
     AND v_order.payment_status NOT IN ('PAYMENT_VERIFIED','SETTLED') THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;
  IF v_target IN ('RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY') AND v_order.rider_id IS NULL THEN
    RAISE EXCEPTION 'RIDER_REQUIRED_FOR_STATUS';
  END IF;

  v_needs_refund := (
    v_target = 'CANCELLED'
    AND v_order.payment_method = 'PREPAID'
    AND v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED')
  );

  UPDATE public.orders
  SET status = v_target,
      payment_status = CASE
        WHEN v_needs_refund THEN 'REFUND_PENDING'
        WHEN v_target = 'CANCELLED' THEN 'CANCELLED'
        ELSE payment_status
      END,
      unpaid_risk_flag = CASE WHEN v_target = 'CANCELLED' THEN FALSE ELSE unpaid_risk_flag END,
      unpaid_risk_label = CASE WHEN v_target = 'CANCELLED' THEN NULL ELSE unpaid_risk_label END,
      provisional_merchant_warning = CASE WHEN v_target = 'CANCELLED' THEN NULL ELSE provisional_merchant_warning END,
      unpaid_risk_cleared_at = CASE WHEN v_target = 'CANCELLED' AND unpaid_risk_flag THEN NOW() ELSE unpaid_risk_cleared_at END,
      delivered_at = CASE WHEN v_target = 'DELIVERED' THEN COALESCE(delivered_at, NOW()) ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object(
          'status', v_target,
          'payment_status', CASE WHEN v_needs_refund THEN 'REFUND_PENDING' WHEN v_target = 'CANCELLED' THEN 'CANCELLED' ELSE v_order.payment_status END,
          'by', 'SUPER_ADMIN',
          'reason', v_reason,
          'at', NOW()
        )
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_target IN ('CANCELLED', 'DELIVERED') THEN
    IF v_order.rider_id IS NOT NULL THEN
      UPDATE public.riders
      SET active_order_id = NULL, is_available = TRUE, updated_at = NOW()
      WHERE id = v_order.rider_id AND active_order_id = p_order_id;
    END IF;
    UPDATE public.rider_offers
    SET status = 'EXPIRED', responded_at = NOW()
    WHERE order_id = p_order_id AND status = 'PENDING';
  END IF;

  IF v_target = 'CANCELLED' THEN
    IF v_needs_refund THEN
      UPDATE public.payments
      SET status = 'REFUND_PENDING',
          refund_amount_pkr = v_order.total_pkr,
          refund_reason = v_reason,
          refund_requested_at = NOW(),
          verification_history_json = COALESCE(verification_history_json, '[]'::jsonb) || jsonb_build_array(
            jsonb_build_object(
              'event', 'ORDER_CANCELLED_REFUND_PENDING',
              'refund_amount_pkr', v_order.total_pkr,
              'reason', v_reason,
              'by_uid', auth.uid(),
              'at', NOW()
            )
          ),
          updated_at = NOW()
      WHERE order_id = p_order_id;
    ELSE
      UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;
    END IF;

    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;

    FOR v_deal_item IN
      SELECT id, deal_id, quantity
      FROM public.order_items
      WHERE order_id = p_order_id
        AND is_merchant_deal = TRUE
        AND deal_id IS NOT NULL
        AND deal_stock_reserved = TRUE
        AND deal_stock_restored = FALSE
      FOR UPDATE
    LOOP
      UPDATE public.merchant_deals
      SET stock_redeemed = GREATEST(0, stock_redeemed - v_deal_item.quantity),
          updated_at = NOW()
      WHERE id = v_deal_item.deal_id;

      UPDATE public.order_items
      SET deal_stock_restored = TRUE
      WHERE id = v_deal_item.id;

      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
      VALUES (
        auth.uid(), 'SUPER_ADMIN', 'RESTORE_DEAL_STOCK', 'merchant_deals', v_deal_item.deal_id,
        jsonb_build_object('order_id', p_order_id, 'order_item_id', v_deal_item.id, 'quantity_restored', v_deal_item.quantity),
        'Restored reserved deal stock on cancelled order: ' || v_reason
      );
    END LOOP;

    UPDATE public.loyalty_rewards
    SET status = CASE WHEN expires_at IS NOT NULL AND expires_at < NOW() THEN 'EXPIRED' ELSE 'AVAILABLE' END,
        redeemed_order_id = NULL,
        redeemed_at = NULL
    WHERE redeemed_order_id = p_order_id AND status IN ('RESERVED', 'REDEEMED')
    RETURNING id INTO v_restored_id;

    IF v_restored_id IS NOT NULL THEN
      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
      VALUES (
        auth.uid(), 'SUPER_ADMIN', 'RESTORE_LOYALTY_REWARD', 'loyalty_rewards', v_restored_id::TEXT,
        jsonb_build_object('order_id', p_order_id, 'trigger', 'ADMIN_CANCELLED'),
        'Restored loyalty reward on cancelled order: ' || v_reason
      );
    END IF;
  ELSIF v_target = 'DELIVERED' THEN
    UPDATE public.commission_records SET status = 'FINALIZED', finalized_at = COALESCE(finalized_at, NOW())
    WHERE order_id = p_order_id AND status = 'PROVISIONAL';

    UPDATE public.loyalty_rewards
    SET status = 'REDEEMED', redeemed_at = COALESCE(redeemed_at, NOW())
    WHERE redeemed_order_id = p_order_id AND status = 'RESERVED';

    IF v_order.payment_method = 'PREPAID' AND v_order.payment_status = 'PAYMENT_VERIFIED' THEN
      PERFORM public.evaluate_customer_monthly_qualification(
        v_order.customer_id,
        to_char(COALESCE(v_order.delivered_at, NOW()) AT TIME ZONE 'Asia/Karachi', 'YYYY-MM')
      );
    END IF;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'ADMIN_UPDATE_ORDER_STATUS', 'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'payment_status', v_order.payment_status),
    jsonb_build_object('status', v_target, 'payment_status', CASE WHEN v_needs_refund THEN 'REFUND_PENDING' WHEN v_target = 'CANCELLED' THEN 'CANCELLED' ELSE v_order.payment_status END),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) TO authenticated;

-- Update admin_list_orders to expose unpaid_risk_flag + variant labels cleanly
CREATE OR REPLACE FUNCTION public.admin_list_orders(
  p_search TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_area_id TEXT DEFAULT NULL,
  p_limit INT DEFAULT 30,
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
  v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 30), 1), 100);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      o.id AS order_uuid,
      o.order_code,
      o.customer_name,
      o.customer_phone,
      o.merchant_id,
      COALESCE(m.name, o.merchant_display_label) AS merchant_name,
      o.merchant_display_label,
      o.rider_id,
      o.rider_code,
      o.rider_name,
      o.area_id,
      COALESCE(da.name, o.area_id) AS area_name,
      COALESCE(o.delivery_address_snapshot->>'full_address', '') AS delivery_address,
      o.subtotal_pkr,
      o.delivery_fee_pkr,
      o.discount_pkr,
      o.total_pkr,
      o.payment_method,
      o.payment_status,
      COALESCE(o.unpaid_risk_flag, FALSE) AS unpaid_risk_flag,
      o.unpaid_risk_label,
      o.provisional_merchant_warning,
      o.unpaid_risk_cleared_at,
      o.status,
      o.item_count,
      to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'name', oi.product_name_snapshot,
            'size', COALESCE(NULLIF(oi.variant_label, ''), oi.size_label_snapshot),
            'pricing_mode', oi.pricing_mode,
            'variant_id', oi.variant_id,
            'variant_label', oi.variant_label,
            'size_measurement', oi.size_measurement,
            'qty', oi.quantity,
            'total_pkr', oi.line_retail_total_pkr
          ))
          FROM public.order_items oi
          WHERE oi.order_id = o.id
        ),
        '[]'::jsonb
      ) AS items
    FROM public.orders o
    LEFT JOIN public.merchants m ON m.id = o.merchant_id
    LEFT JOIN public.delivery_areas da ON da.id = o.area_id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR o.status = v_status)
      AND (v_merchant IS NULL OR v_merchant = 'ALL' OR o.merchant_id = v_merchant)
      AND (v_area IS NULL OR v_area = 'ALL' OR o.area_id = v_area)
      AND (
        v_search IS NULL
        OR o.order_code ILIKE '%' || v_search || '%'
        OR o.customer_name ILIKE '%' || v_search || '%'
        OR o.customer_phone ILIKE '%' || v_search || '%'
        OR COALESCE(o.rider_name, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY o.created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_orders(TEXT, TEXT, TEXT, TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_orders(TEXT, TEXT, TEXT, TEXT, INT, INT) TO authenticated;

-- ============================================================================
-- PART 5 — EXTERNAL PAYMENT PROVIDERS (JAZZCASH, EASYPAISA, NAYAPAY, UBL,
--          MEEZAN_BANK) + IBAN + DYNAMIC WHATSAPP SUPPORT CONTACT
-- ============================================================================

DO $$
DECLARE
  v_rec RECORD;
BEGIN
  FOR v_rec IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.platform_payment_accounts'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) ILIKE '%id%'
  LOOP
    EXECUTE 'ALTER TABLE public.platform_payment_accounts DROP CONSTRAINT IF EXISTS ' || quote_ident(v_rec.conname);
  END LOOP;

  FOR v_rec IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.payments'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) ILIKE '%provider%'
  LOOP
    EXECUTE 'ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS ' || quote_ident(v_rec.conname);
  END LOOP;
END;
$$;

ALTER TABLE public.platform_payment_accounts
  ADD COLUMN IF NOT EXISTS iban TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS provider_type TEXT NOT NULL DEFAULT 'WALLET';

ALTER TABLE public.platform_payment_accounts
  ADD CONSTRAINT platform_payment_accounts_id_check
  CHECK (id IN ('JAZZCASH', 'EASYPAISA', 'NAYAPAY', 'UBL', 'MEEZAN_BANK'));

ALTER TABLE public.platform_payment_accounts
  DROP CONSTRAINT IF EXISTS platform_payment_accounts_provider_type_check;
ALTER TABLE public.platform_payment_accounts
  ADD CONSTRAINT platform_payment_accounts_provider_type_check
  CHECK (provider_type IN ('WALLET', 'BANK'));

ALTER TABLE public.payments
  ADD CONSTRAINT payments_provider_check
  CHECK (provider IS NULL OR provider IN ('JAZZCASH', 'EASYPAISA', 'NAYAPAY', 'UBL', 'MEEZAN_BANK'));

UPDATE public.platform_payment_accounts
SET provider_type = 'WALLET'
WHERE id IN ('JAZZCASH', 'EASYPAISA', 'NAYAPAY');

-- Disabled empty-number seeds for UBL & Meezan Bank (NO fabricated bank account numbers!)
INSERT INTO public.platform_payment_accounts (
  id, display_name, account_title, account_number, iban, provider_type, instructions, is_enabled
) VALUES
  ('UBL', 'UBL Bank', '', '', '', 'BANK', 'Send exact payable amount to BFC UBL Bank account / IBAN and upload screenshot with reference.', FALSE),
  ('MEEZAN_BANK', 'Meezan Bank', '', '', '', 'BANK', 'Send exact payable amount to BFC Meezan Bank account / IBAN and upload screenshot with reference.', FALSE)
ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.get_enabled_payment_accounts()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB := '[]'::jsonb;
BEGIN
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      id AS provider,
      display_name,
      account_title,
      account_number,
      iban,
      provider_type,
      qr_image_url,
      instructions
    FROM public.platform_payment_accounts
    WHERE is_enabled = TRUE
      AND char_length(TRIM(account_title)) > 0
      AND char_length(TRIM(account_number)) > 0
    ORDER BY CASE id
      WHEN 'JAZZCASH' THEN 1
      WHEN 'EASYPAISA' THEN 2
      WHEN 'NAYAPAY' THEN 3
      WHEN 'UBL' THEN 4
      WHEN 'MEEZAN_BANK' THEN 5
      ELSE 9
    END
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.get_enabled_payment_accounts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_enabled_payment_accounts() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_payment_accounts()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      id, display_name, account_title, account_number, iban, provider_type,
      qr_image_url, instructions, is_enabled, account_version, updated_by_email,
      COALESCE(to_char(updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label
    FROM public.platform_payment_accounts
    ORDER BY CASE id
      WHEN 'JAZZCASH' THEN 1
      WHEN 'EASYPAISA' THEN 2
      WHEN 'NAYAPAY' THEN 3
      WHEN 'UBL' THEN 4
      WHEN 'MEEZAN_BANK' THEN 5
      ELSE 9
    END
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_payment_accounts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_payment_accounts() TO authenticated;

-- Drop old 7-param signature to prevent PostgREST overload ambiguity
DROP FUNCTION IF EXISTS public.admin_upsert_payment_account(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT);

CREATE OR REPLACE FUNCTION public.admin_upsert_payment_account(
  p_id TEXT,
  p_account_title TEXT,
  p_account_number TEXT,
  p_qr_image_url TEXT DEFAULT NULL,
  p_instructions TEXT DEFAULT '',
  p_is_enabled BOOLEAN DEFAULT FALSE,
  p_reason TEXT DEFAULT '',
  p_iban TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_id TEXT := UPPER(TRIM(COALESCE(p_id, '')));
  v_title TEXT := TRIM(COALESCE(p_account_title, ''));
  v_number TEXT := TRIM(COALESCE(p_account_number, ''));
  v_iban TEXT := UPPER(TRIM(COALESCE(p_iban, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_email TEXT := '';
  v_old RECORD;
  v_new_ver INT := 1;
  v_new_json JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_id NOT IN ('JAZZCASH','EASYPAISA','NAYAPAY','UBL','MEEZAN_BANK') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_PROVIDER';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;
  IF COALESCE(p_is_enabled, FALSE) THEN
    IF char_length(v_title) < 2 THEN RAISE EXCEPTION 'ACCOUNT_TITLE_REQUIRED'; END IF;
    IF char_length(v_number) < 5 THEN RAISE EXCEPTION 'ACCOUNT_NUMBER_REQUIRED'; END IF;
  END IF;

  SELECT COALESCE(email, '') INTO v_email FROM public.profiles WHERE id = v_uid;
  SELECT * INTO v_old FROM public.platform_payment_accounts WHERE id = v_id FOR UPDATE;
  IF FOUND THEN v_new_ver := COALESCE(v_old.account_version, 0) + 1; END IF;

  UPDATE public.platform_payment_accounts SET
    account_title = v_title,
    account_number = v_number,
    iban = v_iban,
    provider_type = CASE WHEN v_id IN ('UBL', 'MEEZAN_BANK') THEN 'BANK' ELSE 'WALLET' END,
    qr_image_url = NULLIF(TRIM(COALESCE(p_qr_image_url, '')), ''),
    instructions = TRIM(COALESCE(p_instructions, '')),
    is_enabled = COALESCE(p_is_enabled, FALSE),
    account_version = v_new_ver,
    updated_by_uid = v_uid,
    updated_by_email = v_email,
    updated_at = NOW()
  WHERE id = v_id;

  v_new_json := jsonb_build_object(
    'id', v_id,
    'account_title', v_title,
    'account_number', v_number,
    'iban', v_iban,
    'provider_type', CASE WHEN v_id IN ('UBL', 'MEEZAN_BANK') THEN 'BANK' ELSE 'WALLET' END,
    'qr_image_url', NULLIF(TRIM(COALESCE(p_qr_image_url, '')), ''),
    'instructions', TRIM(COALESCE(p_instructions, '')),
    'is_enabled', COALESCE(p_is_enabled, FALSE)
  );

  INSERT INTO public.platform_payment_account_history (
    account_id, old_values_json, new_values_json, account_version,
    changed_by_uid, changed_by_email, reason
  ) VALUES (
    v_id,
    CASE WHEN v_old.id IS NOT NULL THEN to_jsonb(v_old) ELSE NULL END,
    v_new_json, v_new_ver, v_uid, v_email, v_reason
  );

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  ) VALUES (
    v_uid, 'SUPER_ADMIN', 'UPSERT_PAYMENT_ACCOUNT', 'platform_payment_accounts', v_id,
    CASE WHEN v_old.id IS NOT NULL THEN to_jsonb(v_old) ELSE NULL END,
    v_new_json, v_reason
  );

  RETURN jsonb_build_object('id', v_id, 'account_version', v_new_ver);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_payment_account(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_payment_account(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT) TO authenticated;

-- Update submit_customer_payment_proof to accept UBL + Meezan Bank & preserve all 016 security hardening
CREATE OR REPLACE FUNCTION public.submit_customer_payment_proof(
  p_order_id UUID,
  p_provider TEXT,
  p_transaction_reference TEXT,
  p_evidence_path TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_role TEXT;
  v_provider TEXT := UPPER(TRIM(COALESCE(p_provider, '')));
  v_ref TEXT := TRIM(COALESCE(p_transaction_reference, ''));
  v_evidence TEXT := NULLIF(TRIM(COALESCE(p_evidence_path, '')), '');
  v_order RECORD;
  v_acc RECORD;
  v_pay RECORD;
  v_snap JSONB;
  v_admin RECORD;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  SELECT role INTO v_role FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND OR v_role <> 'CUSTOMER' THEN RAISE EXCEPTION 'CUSTOMER_ONLY'; END IF;
  IF v_provider NOT IN ('JAZZCASH','EASYPAISA','NAYAPAY','UBL','MEEZAN_BANK') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_PROVIDER';
  END IF;
  IF char_length(v_ref) < 4 OR char_length(v_ref) > 80 THEN RAISE EXCEPTION 'TRANSACTION_REF_REQUIRED'; END IF;

  IF v_evidence IS NOT NULL THEN
    IF char_length(v_evidence) > 300
       OR v_evidence LIKE '/%'
       OR v_evidence LIKE '%..%'
       OR v_evidence LIKE '%\%'
       OR v_evidence ~* '^https?://'
       OR v_evidence NOT LIKE (v_uid::TEXT || '/%')
    THEN
      RAISE EXCEPTION 'INVALID_EVIDENCE_PATH';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM storage.objects
      WHERE bucket_id = 'payment-evidence'
        AND name = v_evidence
    ) THEN
      RAISE EXCEPTION 'EVIDENCE_OBJECT_NOT_FOUND';
    END IF;
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.customer_id <> v_uid THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.payment_method <> 'PREPAID' THEN RAISE EXCEPTION 'ORDER_NOT_PREPAID'; END IF;
  IF v_order.status IN ('CANCELLED','REJECTED','DELIVERED') THEN RAISE EXCEPTION 'ORDER_NOT_PAYABLE'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED','REFUND_PENDING','REFUNDED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;

  SELECT * INTO v_acc FROM public.platform_payment_accounts WHERE id = v_provider AND is_enabled = TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_METHOD_DISABLED'; END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;
  IF v_pay.status = 'PENDING_VERIFICATION' THEN
    RAISE EXCEPTION 'PAYMENT_PROOF_ALREADY_PENDING';
  END IF;
  IF v_pay.status IN ('PREPAID_VERIFIED','SETTLED_WITH_MERCHANT','REFUND_PENDING','REFUNDED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;
  IF v_pay.amount_expected_pkr <> v_order.total_pkr THEN
    RAISE EXCEPTION 'PAYMENT_AMOUNT_MISMATCH';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.payments p2
    WHERE p2.order_id <> p_order_id
      AND p2.status IN ('PENDING_VERIFICATION','PREPAID_VERIFIED','SETTLED_WITH_MERCHANT','REFUND_PENDING','REFUNDED')
      AND (
        UPPER(TRIM(COALESCE(p2.submitted_txn_ref, ''))) = UPPER(v_ref)
        OR UPPER(TRIM(COALESCE(p2.transaction_reference, ''))) = UPPER(v_ref)
      )
  ) THEN
    RAISE EXCEPTION 'TRANSACTION_REF_ALREADY_USED';
  END IF;

  v_snap := jsonb_build_object(
    'provider', v_acc.id,
    'display_name', v_acc.display_name,
    'account_title', v_acc.account_title,
    'account_number', v_acc.account_number,
    'iban', v_acc.iban,
    'provider_type', v_acc.provider_type,
    'account_version', v_acc.account_version
  );

  BEGIN
    UPDATE public.payments SET
      provider = v_provider,
      receiving_account_id = v_acc.id,
      receiving_account_snapshot = v_snap,
      submitted_txn_ref = v_ref,
      transaction_reference = v_ref,
      payment_evidence_path = v_evidence,
      status = 'PENDING_VERIFICATION',
      rejection_reason = NULL,
      submitted_at = NOW(),
      verification_history_json = COALESCE(verification_history_json, '[]'::jsonb) || jsonb_build_array(
        jsonb_build_object(
          'event', 'CUSTOMER_SUBMITTED_PROOF',
          'provider', v_provider,
          'txn_ref', v_ref,
          'evidence_path', v_evidence,
          'by_uid', v_uid,
          'at', NOW()
        )
      ),
      updated_at = NOW()
    WHERE order_id = p_order_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'TRANSACTION_REF_ALREADY_USED';
  END;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    v_uid, 'CUSTOMER', 'SUBMIT_PAYMENT_PROOF', 'payments', p_order_id::TEXT,
    jsonb_build_object('provider', v_provider, 'txn_ref', v_ref, 'has_evidence', v_evidence IS NOT NULL, 'status', 'PENDING_VERIFICATION'),
    'Customer submitted manual payment proof'
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'ORDER_PLACED', 'PAYMENT_VERIFIED', 'HIGH',
      'Payment Proof Submitted: ' || v_order.order_code,
      v_provider || ' Ref: ' || v_ref || ' for Rs. ' || v_order.total_pkr || '. Manual verification required.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_PAYMENT_MANAGEMENT', 'order_id', p_order_id, 'order_code', v_order.order_code),
      'PAY_PROOF:' || p_order_id::TEXT || ':' || UPPER(v_ref)
    );
  END LOOP;

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'status', 'PENDING_VERIFICATION',
    'provider', v_provider,
    'evidence_path', v_evidence
  );
END;
$$;
REVOKE ALL ON FUNCTION public.submit_customer_payment_proof(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_payment_proof(UUID, TEXT, TEXT, TEXT) TO authenticated;

-- Super Admin-configured public WhatsApp support contact (NO hardcoded phone numbers!)
INSERT INTO public.app_settings (key, value, is_public, updated_at)
VALUES (
  'support_whatsapp',
  jsonb_build_object(
    'whatsapp_number', '',
    'display_label', 'BFC Payment Support',
    'is_enabled', FALSE,
    'updated_at', NOW()
  ),
  TRUE,
  NOW()
)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.get_public_support_contact()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_val JSONB;
  v_num TEXT;
  v_enabled BOOLEAN;
BEGIN
  SELECT value INTO v_val FROM public.app_settings WHERE key = 'support_whatsapp';
  v_num := TRIM(COALESCE(v_val ->> 'whatsapp_number', ''));
  v_enabled := COALESCE((v_val ->> 'is_enabled')::BOOLEAN, FALSE) AND char_length(v_num) >= 7;

  RETURN jsonb_build_object(
    'whatsapp_number', CASE WHEN v_enabled THEN v_num ELSE '' END,
    'display_label', COALESCE(NULLIF(TRIM(COALESCE(v_val ->> 'display_label', '')), ''), 'BFC Payment Support'),
    'is_enabled', v_enabled
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_public_support_contact() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_support_contact() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_support_contact(
  p_whatsapp_number TEXT,
  p_display_label TEXT DEFAULT 'BFC Payment Support',
  p_is_enabled BOOLEAN DEFAULT FALSE,
  p_reason TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_num TEXT := TRIM(COALESCE(p_whatsapp_number, ''));
  v_digits TEXT := regexp_replace(TRIM(COALESCE(p_whatsapp_number, '')), '[^0-9]', '', 'g');
  v_label TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_display_label, '')), ''), 'BFC Payment Support');
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_enabled BOOLEAN := COALESCE(p_is_enabled, FALSE);
  v_old JSONB;
  v_new JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;
  IF v_enabled AND char_length(v_digits) < 10 THEN
    RAISE EXCEPTION 'INVALID_WHATSAPP_NUMBER';
  END IF;

  SELECT value INTO v_old FROM public.app_settings WHERE key = 'support_whatsapp' FOR UPDATE;

  v_new := jsonb_build_object(
    'whatsapp_number', v_num,
    'whatsapp_digits', v_digits,
    'display_label', v_label,
    'is_enabled', v_enabled,
    'updated_by_uid', v_uid,
    'updated_at', NOW()
  );

  INSERT INTO public.app_settings (key, value, is_public, updated_at)
  VALUES ('support_whatsapp', v_new, TRUE, NOW())
  ON CONFLICT (key) DO UPDATE SET
    value = EXCLUDED.value,
    is_public = TRUE,
    updated_at = NOW();

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  ) VALUES (
    v_uid, 'SUPER_ADMIN', 'UPSERT_WHATSAPP_SUPPORT', 'app_settings', 'support_whatsapp',
    v_old, v_new, v_reason
  );

  RETURN public.get_public_support_contact();
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_support_contact(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_support_contact(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;
