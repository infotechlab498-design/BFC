-- ============================================================================
-- BFC Migration 014 — Phase 15:
--   1. Dynamic Platform Markup Settings & Immutable Pricing History
--   2. Merchant Product Base Pricing, Markup Snapshots & Approval Workflow
--   3. Merchant Deals Marketplace ("My Deals"), Draft Revisions & Approval
--   4. Location-Aware Customer Promotions Slider & Deal Detail RPCs
--   5. Configurable Dynamic Delivery Pricing Engine (Precedence + History)
--   6. Order / Checkout Pricing Snapshots & Route-Distance Provider Contract
--   7. Extended Notifications & Financial Breakdown Reporting
--
-- IMPORTANT:
--   - Additive & idempotent. Does NOT alter or overwrite historical orders.
--   - 15.00% markup and 2.00 km / Rs. 15.00/km delivery defaults exist ONLY as
--     initial database seed data in config tables; all functions read live
--     values dynamically from the database.
--   - Uses NUMERIC/DECIMAL with ROUND(..., 2) for all monetary calculations.
--   - Never silently substitutes straight-line Haversine distance as final
--     route distance.
-- ============================================================================

-- ============================================================================
-- 1. EXTEND NOTIFICATIONS CHECK CONSTRAINTS FOR PRICING & DEALS EVENTS
-- ============================================================================

ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_type_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_type_check
  CHECK (type IN (
    'ORDER_UPDATE','NEW_ORDER','NEW_DISPATCHED_ORDER','PAYMENT_VERIFIED',
    'ADMIN_ALERT','RIDER_OFFER','OFFER_PROMO','PRICE_APPROVAL',
    'DEAL_APPROVAL','PLATFORM_PRICING','SYSTEM'
  ));

ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_category_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_category_check
  CHECK (category IN (
    'NEW_ORDER','PAYMENT_VERIFIED','ORDER_DISPATCHED','ORDER_ACCEPTED',
    'ORDER_REJECTED','UNACKNOWLEDGED_ESCALATION','AVAILABILITY_HOLD',
    'REASSIGNMENT','RIDER_OFFER','ORDER_UPDATE','PRICE_APPROVAL',
    'DEAL_APPROVAL','DEAL_STATUS','PLATFORM_PRICING','SYSTEM'
  ));

-- ============================================================================
-- 2. DYNAMIC PLATFORM MARKUP CONFIGURATION & HISTORY
-- ============================================================================

-- Initial seed ONLY (Super Admin can update anytime via RPC; never hardcoded in app logic)
INSERT INTO public.app_settings (key, value, is_public, updated_at)
VALUES (
  'platform_markup_config',
  jsonb_build_object(
    'markup_percent', 15.00,
    'version', 1,
    'effective_from', NOW(),
    'updated_by_uid', NULL,
    'updated_by_email', 'system-seed',
    'reason', 'Initial platform markup seed'
  ),
  FALSE,
  NOW()
)
ON CONFLICT (key) DO NOTHING;

-- Routing provider status config (no fabricated endpoints or API keys!)
INSERT INTO public.app_settings (key, value, is_public, updated_at)
VALUES (
  'route_distance_config',
  jsonb_build_object(
    'provider', 'UNCONFIGURED',
    'is_configured', FALSE,
    'edge_function', 'calculate-route-distance',
    'note', 'Set ROUTE_DISTANCE_PROVIDER and ROUTE_DISTANCE_API_KEY in Supabase Edge Function secrets to enable verified road-route distance pricing.'
  ),
  FALSE,
  NOW()
)
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.platform_pricing_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  setting_key TEXT NOT NULL,
  old_markup_percent NUMERIC(6,2) NULL,
  new_markup_percent NUMERIC(6,2) NOT NULL CHECK (new_markup_percent >= 0 AND new_markup_percent <= 200),
  old_version INT NULL,
  new_version INT NOT NULL,
  changed_by_uid UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  changed_by_email TEXT NOT NULL DEFAULT '',
  reason TEXT NOT NULL DEFAULT '',
  effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_platform_pricing_history_created
  ON public.platform_pricing_history (created_at DESC);

ALTER TABLE public.platform_pricing_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS platform_pricing_history_admin_read ON public.platform_pricing_history;
CREATE POLICY platform_pricing_history_admin_read
  ON public.platform_pricing_history
  FOR SELECT
  TO authenticated
  USING (public.is_super_admin());

-- Read current platform markup percent dynamically from DB config
CREATE OR REPLACE FUNCTION public.get_current_platform_markup_percent()
RETURNS NUMERIC(6,2)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_val JSONB;
  v_pct NUMERIC(6,2);
BEGIN
  SELECT value INTO v_val
  FROM public.app_settings
  WHERE key = 'platform_markup_config';

  IF v_val IS NULL OR NULLIF(TRIM(COALESCE(v_val ->> 'markup_percent', '')), '') IS NULL THEN
    RAISE EXCEPTION 'PLATFORM_MARKUP_NOT_CONFIGURED';
  END IF;

  v_pct := ROUND((v_val ->> 'markup_percent')::NUMERIC, 2);
  IF v_pct < 0 OR v_pct > 200 THEN
    RAISE EXCEPTION 'INVALID_PLATFORM_MARKUP_CONFIG';
  END IF;
  RETURN v_pct;
END;
$$;
REVOKE ALL ON FUNCTION public.get_current_platform_markup_percent() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_current_platform_markup_percent() TO authenticated;

-- Exact DECIMAL markup calculation helpers (single source of truth; zero double markup)
CREATE OR REPLACE FUNCTION public.calculate_markup_amount(
  p_base_price NUMERIC,
  p_markup_percent NUMERIC
)
RETURNS NUMERIC(12,2)
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_base_price IS NULL OR p_base_price < 0 OR p_markup_percent IS NULL OR p_markup_percent < 0 THEN NULL
    ELSE ROUND(p_base_price * (p_markup_percent / 100.0), 2)::NUMERIC(12,2)
  END;
$$;

CREATE OR REPLACE FUNCTION public.calculate_markup_price(
  p_base_price NUMERIC,
  p_markup_percent NUMERIC
)
RETURNS NUMERIC(12,2)
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_base_price IS NULL OR p_base_price < 0 OR p_markup_percent IS NULL OR p_markup_percent < 0 THEN NULL
    ELSE ROUND(p_base_price * (1.0 + (p_markup_percent / 100.0)), 2)::NUMERIC(12,2)
  END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_platform_pricing_settings()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cfg JSONB;
  v_route JSONB;
  v_history JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'platform_markup_config';
  SELECT value INTO v_route FROM public.app_settings WHERE key = 'route_distance_config';

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_history
  FROM (
    SELECT
      id,
      old_markup_percent,
      new_markup_percent,
      old_version,
      new_version,
      changed_by_email,
      reason,
      effective_from,
      COALESCE(to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS created_label
    FROM public.platform_pricing_history
    ORDER BY created_at DESC
    LIMIT 30
  ) t;

  RETURN jsonb_build_object(
    'markup_percent', ROUND((v_cfg ->> 'markup_percent')::NUMERIC, 2),
    'version', COALESCE((v_cfg ->> 'version')::INT, 1),
    'effective_from', COALESCE(v_cfg ->> 'effective_from', ''),
    'updated_by_email', COALESCE(v_cfg ->> 'updated_by_email', 'system-seed'),
    'reason', COALESCE(v_cfg ->> 'reason', ''),
    'route_distance_provider', COALESCE(v_route ->> 'provider', 'UNCONFIGURED'),
    'route_distance_configured', COALESCE((v_route ->> 'is_configured')::BOOLEAN, FALSE),
    'history', v_history
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_platform_pricing_settings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_platform_pricing_settings() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_platform_markup(
  p_markup_percent NUMERIC,
  p_reason TEXT,
  p_effective_from TIMESTAMPTZ DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_email TEXT := '';
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_new_pct NUMERIC(6,2) := ROUND(p_markup_percent, 2);
  v_old_cfg JSONB;
  v_old_pct NUMERIC(6,2);
  v_old_ver INT := 1;
  v_new_ver INT := 2;
  v_eff TIMESTAMPTZ := COALESCE(p_effective_from, NOW());
  v_new_cfg JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_new_pct IS NULL OR v_new_pct < 0 OR v_new_pct > 200 THEN
    RAISE EXCEPTION 'INVALID_MARKUP_PERCENT';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT COALESCE(email, '') INTO v_email FROM public.profiles WHERE id = v_uid;
  SELECT value INTO v_old_cfg FROM public.app_settings WHERE key = 'platform_markup_config' FOR UPDATE;

  IF v_old_cfg IS NOT NULL THEN
    v_old_pct := ROUND((v_old_cfg ->> 'markup_percent')::NUMERIC, 2);
    v_old_ver := COALESCE((v_old_cfg ->> 'version')::INT, 1);
    v_new_ver := v_old_ver + 1;
  END IF;

  v_new_cfg := jsonb_build_object(
    'markup_percent', v_new_pct,
    'version', v_new_ver,
    'effective_from', v_eff,
    'updated_by_uid', v_uid,
    'updated_by_email', v_email,
    'reason', v_reason
  );

  INSERT INTO public.app_settings (key, value, is_public, updated_at)
  VALUES ('platform_markup_config', v_new_cfg, FALSE, NOW())
  ON CONFLICT (key) DO UPDATE SET
    value = EXCLUDED.value,
    updated_at = NOW();

  INSERT INTO public.platform_pricing_history (
    setting_key, old_markup_percent, new_markup_percent,
    old_version, new_version, changed_by_uid, changed_by_email,
    reason, effective_from
  ) VALUES (
    'platform_markup_config', v_old_pct, v_new_pct,
    v_old_ver, v_new_ver, v_uid, v_email, v_reason, v_eff
  );

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id,
    before_state, after_state, reason
  ) VALUES (
    v_uid, 'SUPER_ADMIN', 'UPDATE_PLATFORM_MARKUP', 'app_settings', 'platform_markup_config',
    jsonb_build_object('markup_percent', v_old_pct, 'version', v_old_ver),
    jsonb_build_object('markup_percent', v_new_pct, 'version', v_new_ver, 'effective_from', v_eff),
    v_reason
  );

  RETURN public.admin_get_platform_pricing_settings();
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_platform_markup(NUMERIC, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_platform_markup(NUMERIC, TEXT, TIMESTAMPTZ) TO authenticated;

-- ============================================================================
-- 3. EXTEND merchant_products & price_lists WITH DECIMAL MARKUP SNAPSHOTS
-- ============================================================================

ALTER TABLE public.merchant_products
  ADD COLUMN IF NOT EXISTS approved_base_std_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_base_half_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_base_full_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS pending_base_std_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS pending_base_half_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS pending_base_full_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS applied_markup_percent NUMERIC(6,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_markup_std_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_markup_half_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_markup_full_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_customer_std_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_customer_half_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS approved_customer_full_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS price_version INT NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS effective_from TIMESTAMPTZ NULL;

-- Backfill decimal mirror columns from existing integer supply prices (additive, idempotent)
UPDATE public.merchant_products
SET
  approved_base_std_pkr = COALESCE(approved_base_std_pkr, approved_supply_standard_pkr::NUMERIC(12,2)),
  approved_base_half_pkr = COALESCE(approved_base_half_pkr, approved_supply_half_pkr::NUMERIC(12,2)),
  approved_base_full_pkr = COALESCE(approved_base_full_pkr, approved_supply_full_pkr::NUMERIC(12,2)),
  pending_base_std_pkr = COALESCE(pending_base_std_pkr, pending_supply_standard_pkr::NUMERIC(12,2)),
  pending_base_half_pkr = COALESCE(pending_base_half_pkr, pending_supply_half_pkr::NUMERIC(12,2)),
  pending_base_full_pkr = COALESCE(pending_base_full_pkr, pending_supply_full_pkr::NUMERIC(12,2))
WHERE approved_base_std_pkr IS NULL
   OR approved_base_half_pkr IS NULL
   OR approved_base_full_pkr IS NULL
   OR pending_base_std_pkr IS NULL
   OR pending_base_half_pkr IS NULL
   OR pending_base_full_pkr IS NULL;

ALTER TABLE public.price_lists
  ADD COLUMN IF NOT EXISTS merchant_base_price_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS markup_percent NUMERIC(6,2) NULL,
  ADD COLUMN IF NOT EXISTS markup_amount_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS customer_price_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS price_version INT NULL;

-- Extend submit_merchant_supply_price (preserving exact legacy signature) to mirror decimals & notify Super Admin
CREATE OR REPLACE FUNCTION public.submit_merchant_supply_price(
  p_product_id TEXT,
  p_standard_pkr INT DEFAULT NULL,
  p_half_pkr INT DEFAULT NULL,
  p_full_pkr INT DEFAULT NULL,
  p_out_of_stock BOOLEAN DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_has_price_proposal BOOLEAN := (p_standard_pkr IS NOT NULL OR p_half_pkr IS NOT NULL OR p_full_pkr IS NOT NULL);
  v_prod_name TEXT;
  v_merch_name TEXT;
  v_admin RECORD;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT name INTO v_prod_name FROM public.products WHERE id = p_product_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF (p_standard_pkr IS NOT NULL AND p_standard_pkr <= 0)
     OR (p_half_pkr IS NOT NULL AND p_half_pkr <= 0)
     OR (p_full_pkr IS NOT NULL AND p_full_pkr <= 0) THEN
    RAISE EXCEPTION 'INVALID_SUPPLY_PRICE';
  END IF;

  INSERT INTO public.merchant_products (
    merchant_id, product_id,
    pending_supply_standard_pkr, pending_supply_half_pkr, pending_supply_full_pkr,
    pending_base_std_pkr, pending_base_half_pkr, pending_base_full_pkr,
    is_out_of_stock_today, approval_status,
    has_pending_price_change, pending_submitted_at
  ) VALUES (
    v_merchant_id, p_product_id,
    p_standard_pkr, p_half_pkr, p_full_pkr,
    p_standard_pkr::NUMERIC(12,2), p_half_pkr::NUMERIC(12,2), p_full_pkr::NUMERIC(12,2),
    COALESCE(p_out_of_stock, FALSE),
    'PENDING',
    v_has_price_proposal,
    CASE WHEN v_has_price_proposal THEN NOW() ELSE NULL END
  )
  ON CONFLICT (merchant_id, product_id) DO UPDATE SET
    pending_supply_standard_pkr = COALESCE(EXCLUDED.pending_supply_standard_pkr, public.merchant_products.pending_supply_standard_pkr),
    pending_supply_half_pkr = COALESCE(EXCLUDED.pending_supply_half_pkr, public.merchant_products.pending_supply_half_pkr),
    pending_supply_full_pkr = COALESCE(EXCLUDED.pending_supply_full_pkr, public.merchant_products.pending_supply_full_pkr),
    pending_base_std_pkr = COALESCE(EXCLUDED.pending_base_std_pkr, public.merchant_products.pending_base_std_pkr),
    pending_base_half_pkr = COALESCE(EXCLUDED.pending_base_half_pkr, public.merchant_products.pending_base_half_pkr),
    pending_base_full_pkr = COALESCE(EXCLUDED.pending_base_full_pkr, public.merchant_products.pending_base_full_pkr),
    is_out_of_stock_today = COALESCE(p_out_of_stock, public.merchant_products.is_out_of_stock_today),
    -- Existing APPROVED price remains live until replacement is approved
    has_pending_price_change = CASE
      WHEN v_has_price_proposal THEN TRUE
      ELSE public.merchant_products.has_pending_price_change
    END,
    pending_submitted_at = CASE
      WHEN v_has_price_proposal THEN NOW()
      ELSE public.merchant_products.pending_submitted_at
    END,
    rejection_reason = CASE
      WHEN v_has_price_proposal THEN NULL
      ELSE public.merchant_products.rejection_reason
    END,
    updated_at = NOW();

  IF v_has_price_proposal THEN
    SELECT name INTO v_merch_name FROM public.merchants WHERE id = v_merchant_id;
    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
        'Price Submitted for Review',
        COALESCE(v_merch_name, v_merchant_id) || ' submitted a new base price for ' || COALESCE(v_prod_name, p_product_id) || '.',
        NULL, NULL, v_merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_PRICE_APPROVALS', 'merchant_id', v_merchant_id, 'product_id', p_product_id),
        'PRICE_SUB:' || v_merchant_id || ':' || p_product_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MI')
      );
    END LOOP;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_merchant_supply_price(TEXT, INT, INT, INT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_merchant_supply_price(TEXT, INT, INT, INT, BOOLEAN) TO authenticated;

-- Decimal-precision submission RPC (prevents integer truncation of merchant base prices)
CREATE OR REPLACE FUNCTION public.submit_merchant_base_price_decimal(
  p_product_id TEXT,
  p_standard_pkr NUMERIC DEFAULT NULL,
  p_half_pkr NUMERIC DEFAULT NULL,
  p_full_pkr NUMERIC DEFAULT NULL,
  p_out_of_stock BOOLEAN DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_std NUMERIC(12,2) := CASE WHEN p_standard_pkr IS NOT NULL THEN ROUND(p_standard_pkr, 2) ELSE NULL END;
  v_half NUMERIC(12,2) := CASE WHEN p_half_pkr IS NOT NULL THEN ROUND(p_half_pkr, 2) ELSE NULL END;
  v_full NUMERIC(12,2) := CASE WHEN p_full_pkr IS NOT NULL THEN ROUND(p_full_pkr, 2) ELSE NULL END;
  v_has_price_proposal BOOLEAN := (v_std IS NOT NULL OR v_half IS NOT NULL OR v_full IS NOT NULL);
  v_prod_name TEXT;
  v_merch_name TEXT;
  v_admin RECORD;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT name INTO v_prod_name FROM public.products WHERE id = p_product_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF (v_std IS NOT NULL AND v_std <= 0)
     OR (v_half IS NOT NULL AND v_half <= 0)
     OR (v_full IS NOT NULL AND v_full <= 0) THEN
    RAISE EXCEPTION 'INVALID_SUPPLY_PRICE';
  END IF;

  INSERT INTO public.merchant_products (
    merchant_id, product_id,
    pending_supply_standard_pkr, pending_supply_half_pkr, pending_supply_full_pkr,
    pending_base_std_pkr, pending_base_half_pkr, pending_base_full_pkr,
    is_out_of_stock_today, approval_status,
    has_pending_price_change, pending_submitted_at
  ) VALUES (
    v_merchant_id, p_product_id,
    CASE WHEN v_std IS NOT NULL THEN ROUND(v_std)::INT ELSE NULL END,
    CASE WHEN v_half IS NOT NULL THEN ROUND(v_half)::INT ELSE NULL END,
    CASE WHEN v_full IS NOT NULL THEN ROUND(v_full)::INT ELSE NULL END,
    v_std, v_half, v_full,
    COALESCE(p_out_of_stock, FALSE),
    'PENDING',
    v_has_price_proposal,
    CASE WHEN v_has_price_proposal THEN NOW() ELSE NULL END
  )
  ON CONFLICT (merchant_id, product_id) DO UPDATE SET
    pending_supply_standard_pkr = COALESCE(EXCLUDED.pending_supply_standard_pkr, public.merchant_products.pending_supply_standard_pkr),
    pending_supply_half_pkr = COALESCE(EXCLUDED.pending_supply_half_pkr, public.merchant_products.pending_supply_half_pkr),
    pending_supply_full_pkr = COALESCE(EXCLUDED.pending_supply_full_pkr, public.merchant_products.pending_supply_full_pkr),
    pending_base_std_pkr = COALESCE(EXCLUDED.pending_base_std_pkr, public.merchant_products.pending_base_std_pkr),
    pending_base_half_pkr = COALESCE(EXCLUDED.pending_base_half_pkr, public.merchant_products.pending_base_half_pkr),
    pending_base_full_pkr = COALESCE(EXCLUDED.pending_base_full_pkr, public.merchant_products.pending_base_full_pkr),
    is_out_of_stock_today = COALESCE(p_out_of_stock, public.merchant_products.is_out_of_stock_today),
    has_pending_price_change = CASE
      WHEN v_has_price_proposal THEN TRUE
      ELSE public.merchant_products.has_pending_price_change
    END,
    pending_submitted_at = CASE
      WHEN v_has_price_proposal THEN NOW()
      ELSE public.merchant_products.pending_submitted_at
    END,
    rejection_reason = CASE
      WHEN v_has_price_proposal THEN NULL
      ELSE public.merchant_products.rejection_reason
    END,
    updated_at = NOW();

  IF v_has_price_proposal THEN
    SELECT name INTO v_merch_name FROM public.merchants WHERE id = v_merchant_id;
    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
        'Base Price Submitted for Approval',
        COALESCE(v_merch_name, v_merchant_id) || ' submitted pricing for ' || COALESCE(v_prod_name, p_product_id) || '.',
        NULL, NULL, v_merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_PRICE_APPROVALS', 'merchant_id', v_merchant_id, 'product_id', p_product_id),
        'PRICE_SUB:' || v_merchant_id || ':' || p_product_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MI')
      );
    END LOOP;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_merchant_base_price_decimal(TEXT, NUMERIC, NUMERIC, NUMERIC, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_merchant_base_price_decimal(TEXT, NUMERIC, NUMERIC, NUMERIC, BOOLEAN) TO authenticated;

-- Update admin_list_pending_supply_prices to expose dynamic markup preview & immutable approved snapshots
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
  v_active_markup NUMERIC(6,2) := public.get_current_platform_markup_percent();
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
      v_active_markup AS current_platform_markup_percent,
      mp.applied_markup_percent,
      mp.approved_markup_std_pkr,
      mp.approved_customer_std_pkr,
      mp.approved_customer_half_pkr,
      mp.approved_customer_full_pkr,
      public.calculate_markup_amount(
        COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC, mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC),
        v_active_markup
      ) AS preview_markup_amount_std_pkr,
      public.calculate_markup_price(
        COALESCE(mp.pending_base_std_pkr, mp.pending_supply_standard_pkr::NUMERIC, mp.approved_base_std_pkr, mp.approved_supply_standard_pkr::NUMERIC),
        v_active_markup
      ) AS preview_customer_price_std_pkr,
      public.calculate_markup_price(
        COALESCE(mp.pending_base_half_pkr, mp.pending_supply_half_pkr::NUMERIC),
        v_active_markup
      ) AS preview_customer_price_half_pkr,
      public.calculate_markup_price(
        COALESCE(mp.pending_base_full_pkr, mp.pending_supply_full_pkr::NUMERIC),
        v_active_markup
      ) AS preview_customer_price_full_pkr,
      mp.price_version,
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

-- Update admin_review_supply_price: snapshot dynamic markup from DB, compute NUMERIC(12,2), preserve history, emit idempotent notification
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
  v_markup_pct NUMERIC(6,2);
  v_new_std NUMERIC(12,2);
  v_new_half NUMERIC(12,2);
  v_new_full NUMERIC(12,2);
  v_new_ver INT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = p_merchant_id;
  SELECT name INTO v_product_name FROM public.products WHERE id = p_product_id;

  IF p_approve THEN
    v_markup_pct := public.get_current_platform_markup_percent();
    v_new_std := COALESCE(v_mp.pending_base_std_pkr, v_mp.pending_supply_standard_pkr::NUMERIC(12,2), v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC(12,2));
    v_new_half := COALESCE(v_mp.pending_base_half_pkr, v_mp.pending_supply_half_pkr::NUMERIC(12,2), v_mp.approved_base_half_pkr, v_mp.approved_supply_half_pkr::NUMERIC(12,2));
    v_new_full := COALESCE(v_mp.pending_base_full_pkr, v_mp.pending_supply_full_pkr::NUMERIC(12,2), v_mp.approved_base_full_pkr, v_mp.approved_supply_full_pkr::NUMERIC(12,2));
    v_new_ver := COALESCE(v_mp.price_version, 0) + 1;

    UPDATE public.merchant_products SET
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
    )
    VALUES (
      'MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
      CASE WHEN v_new_std IS NOT NULL THEN ROUND(v_new_std)::INT ELSE NULL END,
      CASE WHEN v_new_half IS NOT NULL THEN ROUND(v_new_half)::INT ELSE NULL END,
      CASE WHEN v_new_full IS NOT NULL THEN ROUND(v_new_full)::INT ELSE NULL END,
      v_new_std,
      v_markup_pct,
      public.calculate_markup_amount(v_new_std, v_markup_pct),
      public.calculate_markup_price(v_new_std, v_markup_pct),
      v_new_ver,
      NOW(), TRUE, auth.uid()
    );
  ELSE
    UPDATE public.merchant_products SET
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      pending_base_std_pkr = NULL,
      pending_base_half_pkr = NULL,
      pending_base_full_pkr = NULL,
      has_pending_price_change = FALSE,
      rejection_reason = v_reason,
      -- Keep prior approved price live if one already existed
      approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
      CASE WHEN p_approve THEN 'Price Approved' ELSE 'Price Rejected' END,
      COALESCE(v_product_name, p_product_id) ||
        CASE WHEN p_approve THEN ' base price approved (v' || COALESCE(v_new_ver, v_mp.price_version) || ').'
             ELSE ' price update rejected: ' || v_reason END,
      NULL, NULL, p_merchant_id,
      jsonb_build_object('screen', 'MERCHANT_DASHBOARD', 'product_id', p_product_id, 'approved', p_approve),
      'PRICE_REV:' || p_merchant_id || ':' || p_product_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MISS')
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
    'merchant_products', p_merchant_id || ':' || p_product_id,
    jsonb_build_object(
      'old_base_std', v_mp.approved_base_std_pkr,
      'pending_base_std', COALESCE(v_mp.pending_base_std_pkr, v_mp.pending_supply_standard_pkr::NUMERIC)
    ),
    jsonb_build_object(
      'approved', p_approve,
      'markup_percent', v_markup_pct,
      'customer_price_std', CASE WHEN p_approve THEN public.calculate_markup_price(v_new_std, v_markup_pct) ELSE NULL END,
      'price_version', v_new_ver
    ),
    COALESCE(NULLIF(v_reason, ''), 'Reviewed by Super Admin')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

-- ============================================================================
-- 4. MERCHANT DEALS MARKETPLACE ("My Deals"), REVISIONS & HISTORY
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.merchant_deals (
  id TEXT PRIMARY KEY,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  cover_image_url TEXT NULL,
  image_key TEXT NOT NULL DEFAULT 'DEAL_COMBO',
  category_id TEXT NOT NULL DEFAULT 'DEALS',
  terms_and_conditions TEXT NOT NULL DEFAULT '',
  merchant_deal_price_pkr NUMERIC(12,2) NOT NULL CHECK (merchant_deal_price_pkr > 0),
  markup_percent NUMERIC(6,2) NULL CHECK (markup_percent IS NULL OR (markup_percent >= 0 AND markup_percent <= 200)),
  markup_amount_pkr NUMERIC(12,2) NULL CHECK (markup_amount_pkr IS NULL OR markup_amount_pkr >= 0),
  customer_deal_price_pkr NUMERIC(12,2) NULL CHECK (customer_deal_price_pkr IS NULL OR customer_deal_price_pkr > 0),
  reference_items_total_pkr NUMERIC(12,2) NULL CHECK (reference_items_total_pkr IS NULL OR reference_items_total_pkr >= 0),
  starts_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ends_at TIMESTAMPTZ NOT NULL,
  daily_start_time TIME NULL,
  daily_end_time TIME NULL,
  stock_limit INT NULL CHECK (stock_limit IS NULL OR stock_limit > 0),
  stock_redeemed INT NOT NULL DEFAULT 0 CHECK (stock_redeemed >= 0),
  is_paused BOOLEAN NOT NULL DEFAULT FALSE,
  is_suspended BOOLEAN NOT NULL DEFAULT FALSE,
  is_featured BOOLEAN NOT NULL DEFAULT FALSE,
  promo_priority INT NOT NULL DEFAULT 0,
  approval_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (approval_status IN ('DRAFT','PENDING','APPROVED','REJECTED')),
  has_pending_revision BOOLEAN NOT NULL DEFAULT FALSE,
  pending_revision_json JSONB NULL,
  pending_submitted_at TIMESTAMPTZ NULL,
  rejection_reason TEXT NULL,
  approved_by_uid UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  approved_at TIMESTAMPTZ NULL,
  deal_version INT NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (ends_at > starts_at)
);

CREATE INDEX IF NOT EXISTS idx_merchant_deals_merchant
  ON public.merchant_deals (merchant_id, approval_status);
CREATE INDEX IF NOT EXISTS idx_merchant_deals_active_promo
  ON public.merchant_deals (approval_status, is_paused, is_suspended, is_featured DESC, promo_priority DESC);

CREATE TABLE IF NOT EXISTS public.merchant_deal_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  deal_id TEXT NOT NULL REFERENCES public.merchant_deals(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  size TEXT NOT NULL DEFAULT 'STANDARD' CHECK (size IN ('STANDARD','HALF','FULL')),
  quantity INT NOT NULL DEFAULT 1 CHECK (quantity BETWEEN 1 AND 50),
  UNIQUE (deal_id, product_id, size)
);

CREATE TABLE IF NOT EXISTS public.merchant_deal_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  deal_id TEXT NOT NULL REFERENCES public.merchant_deals(id) ON DELETE CASCADE,
  merchant_id TEXT NOT NULL,
  action TEXT NOT NULL,
  actor_uid UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  actor_role TEXT NOT NULL,
  deal_version INT NOT NULL DEFAULT 1,
  merchant_deal_price_pkr NUMERIC(12,2) NULL,
  markup_percent NUMERIC(6,2) NULL,
  markup_amount_pkr NUMERIC(12,2) NULL,
  customer_deal_price_pkr NUMERIC(12,2) NULL,
  reason TEXT NOT NULL DEFAULT '',
  snapshot_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.merchant_deals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_deal_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_deal_history ENABLE ROW LEVEL SECURITY;

-- Strict isolation: customers NEVER query merchant_deals directly (prevents base price leak)
DROP POLICY IF EXISTS merchant_deals_owner_or_admin_read ON public.merchant_deals;
CREATE POLICY merchant_deals_owner_or_admin_read
  ON public.merchant_deals
  FOR SELECT
  TO authenticated
  USING (public.is_super_admin() OR merchant_id = public.current_merchant_id());

DROP POLICY IF EXISTS merchant_deal_items_owner_or_admin_read ON public.merchant_deal_items;
CREATE POLICY merchant_deal_items_owner_or_admin_read
  ON public.merchant_deal_items
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_admin() OR EXISTS (
      SELECT 1 FROM public.merchant_deals d
      WHERE d.id = deal_id AND d.merchant_id = public.current_merchant_id()
    )
  );

DROP POLICY IF EXISTS merchant_deal_history_owner_or_admin_read ON public.merchant_deal_history;
CREATE POLICY merchant_deal_history_owner_or_admin_read
  ON public.merchant_deal_history
  FOR SELECT
  TO authenticated
  USING (public.is_super_admin() OR merchant_id = public.current_merchant_id());

-- Helper: Merchant lists ONLY their own deals with included items
CREATE OR REPLACE FUNCTION public.merchant_list_my_deals()
RETURNS JSONB
LANGUAGE plpgsql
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
      d.id,
      d.merchant_id,
      d.title,
      d.description,
      d.cover_image_url,
      d.image_key,
      d.category_id,
      d.terms_and_conditions,
      d.merchant_deal_price_pkr,
      d.markup_percent,
      d.markup_amount_pkr,
      d.customer_deal_price_pkr,
      d.reference_items_total_pkr,
      d.starts_at,
      d.ends_at,
      d.daily_start_time::TEXT AS daily_start_time,
      d.daily_end_time::TEXT AS daily_end_time,
      d.stock_limit,
      d.stock_redeemed,
      d.is_paused,
      d.is_suspended,
      d.is_featured,
      d.promo_priority,
      d.approval_status,
      d.has_pending_revision,
      d.pending_revision_json,
      d.rejection_reason,
      d.deal_version,
      COALESCE(to_char(d.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label,
      (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'product_id', di.product_id,
          'product_name', p.name,
          'size', di.size,
          'quantity', di.quantity
        )), '[]'::jsonb)
        FROM public.merchant_deal_items di
        JOIN public.products p ON p.id = di.product_id
        WHERE di.deal_id = d.id
      ) AS items
    FROM public.merchant_deals d
    WHERE d.merchant_id = v_merchant_id
    ORDER BY d.updated_at DESC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_list_my_deals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_deals() TO authenticated;

-- Merchant creates or edits a deal. Material edits on an APPROVED deal store in pending_revision_json
-- so the live approved deal stays active until Super Admin approves the revision!
CREATE OR REPLACE FUNCTION public.merchant_upsert_deal(
  p_deal_id TEXT,
  p_title TEXT,
  p_description TEXT,
  p_cover_image_url TEXT,
  p_image_key TEXT,
  p_category_id TEXT,
  p_merchant_deal_price_pkr NUMERIC,
  p_starts_at TIMESTAMPTZ,
  p_ends_at TIMESTAMPTZ,
  p_daily_start_time TIME DEFAULT NULL,
  p_daily_end_time TIME DEFAULT NULL,
  p_stock_limit INT DEFAULT NULL,
  p_terms TEXT DEFAULT '',
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_uid UUID := auth.uid();
  v_deal_id TEXT := LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_deal_id, '')), '[^a-zA-Z0-9_-]', '-', 'g'));
  v_price NUMERIC(12,2) := ROUND(p_merchant_deal_price_pkr, 2);
  v_existing RECORD;
  v_item JSONB;
  v_prod_id TEXT;
  v_size TEXT;
  v_qty INT;
  v_ref_total NUMERIC(12,2) := 0;
  v_unit_retail NUMERIC(12,2);
  v_prod RECORD;
  v_merch_name TEXT;
  v_admin RECORD;
  v_rev JSONB;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  IF char_length(TRIM(COALESCE(p_title, ''))) < 3 THEN
    RAISE EXCEPTION 'DEAL_TITLE_REQUIRED';
  END IF;
  IF v_price IS NULL OR v_price <= 0 THEN
    RAISE EXCEPTION 'INVALID_DEAL_PRICE';
  END IF;
  IF p_ends_at IS NULL OR p_starts_at IS NULL OR p_ends_at <= p_starts_at THEN
    RAISE EXCEPTION 'INVALID_DEAL_DATES';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'DEAL_ITEMS_REQUIRED';
  END IF;

  IF v_deal_id = '' THEN
    v_deal_id := 'deal-' || SUBSTRING(v_merchant_id, 1, 8) || '-' || EXTRACT(EPOCH FROM NOW())::BIGINT;
  END IF;

  -- Validate every constituent product exists and compute reference retail sum (for savings display)
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_prod_id := TRIM(COALESCE(v_item ->> 'product_id', ''));
    v_size := UPPER(COALESCE(v_item ->> 'size', 'STANDARD'));
    v_qty := GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)));
    IF v_size NOT IN ('STANDARD','HALF','FULL') THEN RAISE EXCEPTION 'INVALID_ITEM_SIZE'; END IF;

    SELECT * INTO v_prod FROM public.products WHERE id = v_prod_id AND is_active = TRUE;
    IF NOT FOUND THEN RAISE EXCEPTION 'DEAL_PRODUCT_NOT_FOUND'; END IF;

    v_unit_retail := CASE v_size
      WHEN 'HALF' THEN COALESCE(v_prod.half_retail_price_pkr, v_prod.base_retail_price_pkr)::NUMERIC(12,2)
      WHEN 'FULL' THEN COALESCE(v_prod.full_retail_price_pkr, v_prod.base_retail_price_pkr)::NUMERIC(12,2)
      ELSE v_prod.base_retail_price_pkr::NUMERIC(12,2)
    END;
    v_ref_total := v_ref_total + (v_unit_retail * v_qty);
  END LOOP;

  SELECT * INTO v_existing FROM public.merchant_deals WHERE id = v_deal_id FOR UPDATE;
  IF FOUND AND v_existing.merchant_id <> v_merchant_id THEN
    RAISE EXCEPTION 'FORBIDDEN_OTHER_MERCHANT_DEAL';
  END IF;

  IF FOUND AND v_existing.approval_status = 'APPROVED' THEN
    -- Preserve live approved deal intact; queue replacement for Super Admin review!
    v_rev := jsonb_build_object(
      'title', TRIM(p_title),
      'description', TRIM(COALESCE(p_description, '')),
      'cover_image_url', NULLIF(TRIM(COALESCE(p_cover_image_url, '')), ''),
      'image_key', COALESCE(NULLIF(TRIM(p_image_key), ''), 'DEAL_COMBO'),
      'category_id', COALESCE(NULLIF(UPPER(TRIM(p_category_id)), ''), 'DEALS'),
      'merchant_deal_price_pkr', v_price,
      'reference_items_total_pkr', v_ref_total,
      'starts_at', p_starts_at,
      'ends_at', p_ends_at,
      'daily_start_time', p_daily_start_time::TEXT,
      'daily_end_time', p_daily_end_time::TEXT,
      'stock_limit', p_stock_limit,
      'terms_and_conditions', TRIM(COALESCE(p_terms, '')),
      'items', p_items
    );

    UPDATE public.merchant_deals SET
      has_pending_revision = TRUE,
      pending_revision_json = v_rev,
      pending_submitted_at = NOW(),
      rejection_reason = NULL,
      updated_at = NOW()
    WHERE id = v_deal_id;

    INSERT INTO public.merchant_deal_history (
      deal_id, merchant_id, action, actor_uid, actor_role, deal_version,
      merchant_deal_price_pkr, reason, snapshot_json
    ) VALUES (
      v_deal_id, v_merchant_id, 'REVISION_SUBMITTED', v_uid, 'MERCHANT',
      v_existing.deal_version, v_price, 'Updated approved deal queued for review', v_rev
    );
  ELSE
    INSERT INTO public.merchant_deals (
      id, merchant_id, title, description, cover_image_url, image_key, category_id,
      terms_and_conditions, merchant_deal_price_pkr, reference_items_total_pkr,
      starts_at, ends_at, daily_start_time, daily_end_time, stock_limit,
      approval_status, has_pending_revision, pending_revision_json, pending_submitted_at, rejection_reason
    ) VALUES (
      v_deal_id, v_merchant_id, TRIM(p_title), TRIM(COALESCE(p_description, '')),
      NULLIF(TRIM(COALESCE(p_cover_image_url, '')), ''),
      COALESCE(NULLIF(TRIM(p_image_key), ''), 'DEAL_COMBO'),
      COALESCE(NULLIF(UPPER(TRIM(p_category_id)), ''), 'DEALS'),
      TRIM(COALESCE(p_terms, '')), v_price, v_ref_total,
      p_starts_at, p_ends_at, p_daily_start_time, p_daily_end_time, p_stock_limit,
      'PENDING', FALSE, NULL, NOW(), NULL
    )
    ON CONFLICT (id) DO UPDATE SET
      title = EXCLUDED.title,
      description = EXCLUDED.description,
      cover_image_url = EXCLUDED.cover_image_url,
      image_key = EXCLUDED.image_key,
      category_id = EXCLUDED.category_id,
      terms_and_conditions = EXCLUDED.terms_and_conditions,
      merchant_deal_price_pkr = EXCLUDED.merchant_deal_price_pkr,
      reference_items_total_pkr = EXCLUDED.reference_items_total_pkr,
      starts_at = EXCLUDED.starts_at,
      ends_at = EXCLUDED.ends_at,
      daily_start_time = EXCLUDED.daily_start_time,
      daily_end_time = EXCLUDED.daily_end_time,
      stock_limit = EXCLUDED.stock_limit,
      approval_status = 'PENDING',
      has_pending_revision = FALSE,
      pending_revision_json = NULL,
      pending_submitted_at = NOW(),
      rejection_reason = NULL,
      updated_at = NOW();

    DELETE FROM public.merchant_deal_items WHERE deal_id = v_deal_id;
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
      INSERT INTO public.merchant_deal_items (deal_id, product_id, size, quantity)
      VALUES (
        v_deal_id,
        TRIM(v_item ->> 'product_id'),
        UPPER(COALESCE(v_item ->> 'size', 'STANDARD')),
        GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)))
      )
      ON CONFLICT (deal_id, product_id, size) DO UPDATE SET
        quantity = EXCLUDED.quantity;
    END LOOP;

    INSERT INTO public.merchant_deal_history (
      deal_id, merchant_id, action, actor_uid, actor_role, deal_version,
      merchant_deal_price_pkr, reason, snapshot_json
    ) VALUES (
      v_deal_id, v_merchant_id, 'DEAL_SUBMITTED', v_uid, 'MERCHANT',
      COALESCE(v_existing.deal_version, 1), v_price, 'Submitted for Super Admin review',
      jsonb_build_object('title', TRIM(p_title), 'items', p_items)
    );
  END IF;

  SELECT name INTO v_merch_name FROM public.merchants WHERE id = v_merchant_id;
  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'DEAL_APPROVAL', 'DEAL_APPROVAL', 'NORMAL',
      'New Deal Awaiting Approval',
      COALESCE(v_merch_name, v_merchant_id) || ' submitted deal "' || TRIM(p_title) || '".',
      NULL, NULL, v_merchant_id,
      jsonb_build_object('screen', 'SUPER_ADMIN_DEALS', 'deal_id', v_deal_id, 'merchant_id', v_merchant_id),
      'DEAL_SUB:' || v_deal_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MI')
    );
  END LOOP;

  RETURN jsonb_build_object('deal_id', v_deal_id, 'status', 'PENDING_REVIEW');
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_upsert_deal(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, TIMESTAMPTZ, TIMESTAMPTZ, TIME, TIME, INT, TEXT, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_deal(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, TIMESTAMPTZ, TIMESTAMPTZ, TIME, TIME, INT, TEXT, JSONB) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_toggle_deal_pause(
  p_deal_id TEXT,
  p_paused BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_deal RECORD;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT * INTO v_deal FROM public.merchant_deals WHERE id = p_deal_id AND merchant_id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'DEAL_NOT_FOUND'; END IF;

  UPDATE public.merchant_deals
  SET is_paused = COALESCE(p_paused, FALSE), updated_at = NOW()
  WHERE id = p_deal_id;

  INSERT INTO public.merchant_deal_history (
    deal_id, merchant_id, action, actor_uid, actor_role, deal_version, reason
  ) VALUES (
    p_deal_id, v_merchant_id,
    CASE WHEN COALESCE(p_paused, FALSE) THEN 'MERCHANT_PAUSED' ELSE 'MERCHANT_RESUMED' END,
    auth.uid(), 'MERCHANT', v_deal.deal_version, 'Availability toggled by merchant'
  );
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_toggle_deal_pause(TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_toggle_deal_pause(TEXT, BOOLEAN) TO authenticated;

-- Super Admin lists all merchant deals with live markup preview (never exposing to customers)
CREATE OR REPLACE FUNCTION public.admin_list_deals(
  p_status TEXT DEFAULT 'PENDING',
  p_limit INT DEFAULT 60,
  p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_filter TEXT := UPPER(TRIM(COALESCE(p_status, 'PENDING')));
  v_limit INT := GREATEST(1, LEAST(200, COALESCE(p_limit, 60)));
  v_offset INT := GREATEST(0, COALESCE(p_offset, 0));
  v_active_markup NUMERIC(6,2) := public.get_current_platform_markup_percent();
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      d.id,
      d.merchant_id,
      m.name AS merchant_name,
      m.public_display_label,
      d.title,
      d.description,
      d.cover_image_url,
      d.image_key,
      d.category_id,
      d.terms_and_conditions,
      d.merchant_deal_price_pkr,
      d.markup_percent,
      d.markup_amount_pkr,
      d.customer_deal_price_pkr,
      v_active_markup AS current_platform_markup_percent,
      public.calculate_markup_amount(
        COALESCE((d.pending_revision_json ->> 'merchant_deal_price_pkr')::NUMERIC, d.merchant_deal_price_pkr),
        v_active_markup
      ) AS preview_markup_amount_pkr,
      public.calculate_markup_price(
        COALESCE((d.pending_revision_json ->> 'merchant_deal_price_pkr')::NUMERIC, d.merchant_deal_price_pkr),
        v_active_markup
      ) AS preview_customer_price_pkr,
      d.reference_items_total_pkr,
      d.starts_at,
      d.ends_at,
      d.daily_start_time::TEXT AS daily_start_time,
      d.daily_end_time::TEXT AS daily_end_time,
      d.stock_limit,
      d.stock_redeemed,
      d.is_paused,
      d.is_suspended,
      d.is_featured,
      d.promo_priority,
      d.approval_status,
      d.has_pending_revision,
      d.pending_revision_json,
      d.rejection_reason,
      d.deal_version,
      COALESCE(to_char(d.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label,
      (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'product_id', di.product_id,
          'product_name', p.name,
          'size', di.size,
          'quantity', di.quantity
        )), '[]'::jsonb)
        FROM public.merchant_deal_items di
        JOIN public.products p ON p.id = di.product_id
        WHERE di.deal_id = d.id
      ) AS items
    FROM public.merchant_deals d
    JOIN public.merchants m ON m.id = d.merchant_id
    WHERE (
      (v_filter = 'PENDING' AND (d.approval_status = 'PENDING' OR d.has_pending_revision = TRUE))
      OR (v_filter = 'APPROVED' AND d.approval_status = 'APPROVED' AND d.is_suspended = FALSE)
      OR (v_filter = 'SUSPENDED' AND d.is_suspended = TRUE)
      OR (v_filter = 'REJECTED' AND d.approval_status = 'REJECTED')
      OR (v_filter = 'ALL')
    )
    ORDER BY
      CASE WHEN d.approval_status = 'PENDING' OR d.has_pending_revision = TRUE THEN 0 ELSE 1 END,
      d.is_featured DESC,
      d.promo_priority DESC,
      d.updated_at DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_deals(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_deals(TEXT, INT, INT) TO authenticated;

-- Super Admin approves/rejects a deal (applies dynamic platform markup snapshot; NEVER alters merchant base price!)
CREATE OR REPLACE FUNCTION public.admin_review_deal(
  p_deal_id TEXT,
  p_approve BOOLEAN,
  p_reason TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deal RECORD;
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_markup_pct NUMERIC(6,2);
  v_base_price NUMERIC(12,2);
  v_markup_amt NUMERIC(12,2);
  v_cust_price NUMERIC(12,2);
  v_new_ver INT;
  v_rev JSONB;
  v_item JSONB;
  v_owner_uid UUID;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_deal FROM public.merchant_deals WHERE id = p_deal_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'DEAL_NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = v_deal.merchant_id;

  IF p_approve THEN
    v_markup_pct := public.get_current_platform_markup_percent();
    v_new_ver := COALESCE(v_deal.deal_version, 0) + 1;

    IF v_deal.has_pending_revision AND v_deal.pending_revision_json IS NOT NULL THEN
      v_rev := v_deal.pending_revision_json;
      v_base_price := ROUND((v_rev ->> 'merchant_deal_price_pkr')::NUMERIC, 2);
      v_markup_amt := public.calculate_markup_amount(v_base_price, v_markup_pct);
      v_cust_price := public.calculate_markup_price(v_base_price, v_markup_pct);

      UPDATE public.merchant_deals SET
        title = COALESCE(NULLIF(v_rev ->> 'title', ''), title),
        description = COALESCE(v_rev ->> 'description', description),
        cover_image_url = v_rev ->> 'cover_image_url',
        image_key = COALESCE(NULLIF(v_rev ->> 'image_key', ''), image_key),
        category_id = COALESCE(NULLIF(v_rev ->> 'category_id', ''), category_id),
        terms_and_conditions = COALESCE(v_rev ->> 'terms_and_conditions', terms_and_conditions),
        merchant_deal_price_pkr = v_base_price,
        reference_items_total_pkr = COALESCE((v_rev ->> 'reference_items_total_pkr')::NUMERIC(12,2), reference_items_total_pkr),
        starts_at = COALESCE((v_rev ->> 'starts_at')::TIMESTAMPTZ, starts_at),
        ends_at = COALESCE((v_rev ->> 'ends_at')::TIMESTAMPTZ, ends_at),
        daily_start_time = NULLIF(v_rev ->> 'daily_start_time', '')::TIME,
        daily_end_time = NULLIF(v_rev ->> 'daily_end_time', '')::TIME,
        stock_limit = (v_rev ->> 'stock_limit')::INT,
        markup_percent = v_markup_pct,
        markup_amount_pkr = v_markup_amt,
        customer_deal_price_pkr = v_cust_price,
        approval_status = 'APPROVED',
        has_pending_revision = FALSE,
        pending_revision_json = NULL,
        rejection_reason = NULL,
        deal_version = v_new_ver,
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE id = p_deal_id;

      IF jsonb_typeof(v_rev -> 'items') = 'array' AND jsonb_array_length(v_rev -> 'items') > 0 THEN
        DELETE FROM public.merchant_deal_items WHERE deal_id = p_deal_id;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_rev -> 'items')
        LOOP
          INSERT INTO public.merchant_deal_items (deal_id, product_id, size, quantity)
          VALUES (
            p_deal_id,
            TRIM(v_item ->> 'product_id'),
            UPPER(COALESCE(v_item ->> 'size', 'STANDARD')),
            GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)))
          )
          ON CONFLICT (deal_id, product_id, size) DO UPDATE SET quantity = EXCLUDED.quantity;
        END LOOP;
      END IF;
    ELSE
      v_base_price := v_deal.merchant_deal_price_pkr;
      v_markup_amt := public.calculate_markup_amount(v_base_price, v_markup_pct);
      v_cust_price := public.calculate_markup_price(v_base_price, v_markup_pct);

      UPDATE public.merchant_deals SET
        markup_percent = v_markup_pct,
        markup_amount_pkr = v_markup_amt,
        customer_deal_price_pkr = v_cust_price,
        approval_status = 'APPROVED',
        rejection_reason = NULL,
        deal_version = v_new_ver,
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE id = p_deal_id;
    END IF;

    INSERT INTO public.merchant_deal_history (
      deal_id, merchant_id, action, actor_uid, actor_role, deal_version,
      merchant_deal_price_pkr, markup_percent, markup_amount_pkr, customer_deal_price_pkr, reason
    ) VALUES (
      p_deal_id, v_deal.merchant_id, 'APPROVED', auth.uid(), 'SUPER_ADMIN', v_new_ver,
      v_base_price, v_markup_pct, v_markup_amt, v_cust_price,
      COALESCE(NULLIF(v_reason, ''), 'Approved by Super Admin')
    );
  ELSE
    UPDATE public.merchant_deals SET
      has_pending_revision = FALSE,
      pending_revision_json = NULL,
      rejection_reason = v_reason,
      -- Preserve live approved deal if rejection was only for a pending revision
      approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
      updated_at = NOW()
    WHERE id = p_deal_id;

    INSERT INTO public.merchant_deal_history (
      deal_id, merchant_id, action, actor_uid, actor_role, deal_version,
      merchant_deal_price_pkr, reason
    ) VALUES (
      p_deal_id, v_deal.merchant_id, 'REJECTED', auth.uid(), 'SUPER_ADMIN',
      v_deal.deal_version, v_deal.merchant_deal_price_pkr, v_reason
    );
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'DEAL_APPROVAL', 'DEAL_STATUS', 'NORMAL',
      CASE WHEN p_approve THEN 'Deal Approved' ELSE 'Deal Rejected' END,
      '"' || v_deal.title || '"' ||
        CASE WHEN p_approve THEN ' is now approved and eligible for area promotions.'
             ELSE ' was rejected: ' || v_reason END,
      NULL, NULL, v_deal.merchant_id,
      jsonb_build_object('screen', 'MERCHANT_DEALS', 'deal_id', p_deal_id, 'approved', p_approve),
      'DEAL_REV:' || p_deal_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MISS')
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_MERCHANT_DEAL' ELSE 'REJECT_MERCHANT_DEAL' END,
    'merchant_deals', p_deal_id,
    jsonb_build_object('approval_status', v_deal.approval_status, 'has_pending_revision', v_deal.has_pending_revision),
    jsonb_build_object('approved', p_approve, 'markup_percent', v_markup_pct, 'customer_deal_price_pkr', v_cust_price),
    COALESCE(NULLIF(v_reason, ''), 'Reviewed by Super Admin')
  );

  RETURN jsonb_build_object('deal_id', p_deal_id, 'approved', p_approve, 'customer_deal_price_pkr', v_cust_price, 'markup_percent', v_markup_pct);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_deal(TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_deal(TEXT, BOOLEAN, TEXT) TO authenticated;

-- Super Admin promotion controls (feature / priority / suspend / reactivate — NEVER modifies price!)
CREATE OR REPLACE FUNCTION public.admin_set_deal_promotion(
  p_deal_id TEXT,
  p_is_featured BOOLEAN DEFAULT NULL,
  p_promo_priority INT DEFAULT NULL,
  p_is_suspended BOOLEAN DEFAULT NULL,
  p_reason TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deal RECORD;
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT * INTO v_deal FROM public.merchant_deals WHERE id = p_deal_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'DEAL_NOT_FOUND'; END IF;

  UPDATE public.merchant_deals SET
    is_featured = COALESCE(p_is_featured, is_featured),
    promo_priority = COALESCE(p_promo_priority, promo_priority),
    is_suspended = COALESCE(p_is_suspended, is_suspended),
    updated_at = NOW()
  WHERE id = p_deal_id;

  INSERT INTO public.merchant_deal_history (
    deal_id, merchant_id, action, actor_uid, actor_role, deal_version, reason, snapshot_json
  ) VALUES (
    p_deal_id, v_deal.merchant_id, 'PROMOTION_UPDATED', auth.uid(), 'SUPER_ADMIN', v_deal.deal_version,
    COALESCE(NULLIF(v_reason, ''), 'Updated promotion settings'),
    jsonb_build_object(
      'is_featured', COALESCE(p_is_featured, v_deal.is_featured),
      'promo_priority', COALESCE(p_promo_priority, v_deal.promo_priority),
      'is_suspended', COALESCE(p_is_suspended, v_deal.is_suspended)
    )
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_deal_promotion(TEXT, BOOLEAN, INT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_deal_promotion(TEXT, BOOLEAN, INT, BOOLEAN, TEXT) TO authenticated;

-- ============================================================================
-- 5. LOCATION-AWARE CUSTOMER PROMOTIONS & DEAL DETAIL RPCs
--    (Strictly excludes merchant_deal_price_pkr, markup_percent, markup_amount)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_location_promotions(
  p_area_id TEXT,
  p_category_id TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_limit INT DEFAULT 20
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_limit INT := GREATEST(1, LEAST(50, COALESCE(p_limit, 20)));
  v_now TIMESTAMPTZ := NOW();
  v_pkt_time TIME := (NOW() AT TIME ZONE 'Asia/Karachi')::TIME;
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NULLIF(TRIM(COALESCE(p_area_id, '')), '') IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      d.id AS deal_id,
      d.title,
      d.description,
      d.cover_image_url,
      d.image_key,
      d.category_id,
      m.public_display_label AS merchant_display_label,
      d.merchant_id,
      d.customer_deal_price_pkr,
      COALESCE(d.reference_items_total_pkr, d.customer_deal_price_pkr) AS reference_original_price_pkr,
      GREATEST(0, COALESCE(d.reference_items_total_pkr, d.customer_deal_price_pkr) - d.customer_deal_price_pkr)::NUMERIC(12,2) AS savings_pkr,
      d.is_featured,
      d.promo_priority,
      COALESCE(to_char(d.ends_at AT TIME ZONE 'Asia/Karachi', 'DD Mon YYYY, HH12:MI AM'), '') || ' PKT' AS valid_until_label,
      d.ends_at,
      d.terms_and_conditions,
      CASE
        WHEN d.is_featured THEN 'FEATURED'
        WHEN COALESCE(d.reference_items_total_pkr, 0) > d.customer_deal_price_pkr THEN
          ROUND(((d.reference_items_total_pkr - d.customer_deal_price_pkr) * 100.0) / d.reference_items_total_pkr)::INT || '% OFF'
        ELSE 'DEAL'
      END AS badge_label,
      (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'product_id', di.product_id,
          'product_name', p.name,
          'size', di.size,
          'quantity', di.quantity
        )), '[]'::jsonb)
        FROM public.merchant_deal_items di
        JOIN public.products p ON p.id = di.product_id
        WHERE di.deal_id = d.id
      ) AS items
    FROM public.merchant_deals d
    JOIN public.merchants m ON m.id = d.merchant_id
    JOIN public.delivery_area_merchants dam ON dam.merchant_id = m.id
    CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
    WHERE dam.area_id = p_area_id
      AND dam.is_active = TRUE
      AND m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) = TRUE
      AND d.approval_status = 'APPROVED'
      AND d.customer_deal_price_pkr IS NOT NULL
      AND d.is_paused = FALSE
      AND d.is_suspended = FALSE
      AND v_now BETWEEN d.starts_at AND d.ends_at
      AND (d.stock_limit IS NULL OR d.stock_redeemed < d.stock_limit)
      AND (
        d.daily_start_time IS NULL OR d.daily_end_time IS NULL
        OR (d.daily_start_time <= d.daily_end_time AND v_pkt_time BETWEEN d.daily_start_time AND d.daily_end_time)
        OR (d.daily_start_time > d.daily_end_time AND (v_pkt_time >= d.daily_start_time OR v_pkt_time <= d.daily_end_time))
      )
      AND (NULLIF(TRIM(COALESCE(p_category_id, '')), '') IS NULL OR UPPER(d.category_id) = UPPER(TRIM(p_category_id)))
      AND (NULLIF(TRIM(COALESCE(p_merchant_id, '')), '') IS NULL OR d.merchant_id = TRIM(p_merchant_id))
    ORDER BY
      d.is_featured DESC,
      d.promo_priority DESC,
      GREATEST(0, COALESCE(d.reference_items_total_pkr, d.customer_deal_price_pkr) - d.customer_deal_price_pkr) DESC,
      d.updated_at DESC
    LIMIT v_limit
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.get_location_promotions(TEXT, TEXT, TEXT, INT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_location_promotions(TEXT, TEXT, TEXT, INT) TO anon, authenticated;

-- Public deal detail (zero merchant base price or markup exposed)
CREATE OR REPLACE FUNCTION public.get_public_deal_detail(
  p_deal_id TEXT,
  p_area_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_now TIMESTAMPTZ := NOW();
  v_row JSONB;
BEGIN
  SELECT row_to_json(t)::jsonb INTO v_row
  FROM (
    SELECT
      d.id AS deal_id,
      d.title,
      d.description,
      d.cover_image_url,
      d.image_key,
      d.category_id,
      d.merchant_id,
      m.public_display_label AS merchant_display_label,
      d.customer_deal_price_pkr,
      COALESCE(d.reference_items_total_pkr, d.customer_deal_price_pkr) AS reference_original_price_pkr,
      GREATEST(0, COALESCE(d.reference_items_total_pkr, d.customer_deal_price_pkr) - d.customer_deal_price_pkr)::NUMERIC(12,2) AS savings_pkr,
      d.is_featured,
      d.promo_priority,
      d.terms_and_conditions,
      COALESCE(to_char(d.ends_at AT TIME ZONE 'Asia/Karachi', 'DD Mon YYYY, HH12:MI AM'), '') || ' PKT' AS valid_until_label,
      COALESCE((public.is_merchant_accepting_orders(m.id, v_now) ->> 'is_available')::BOOLEAN, FALSE) AS is_merchant_open,
      CASE
        WHEN NULLIF(TRIM(COALESCE(p_area_id, '')), '') IS NULL THEN TRUE
        ELSE EXISTS (
          SELECT 1 FROM public.delivery_area_merchants dam
          WHERE dam.area_id = p_area_id AND dam.merchant_id = m.id AND dam.is_active = TRUE
        )
      END AS serves_selected_area,
      (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'product_id', di.product_id,
          'product_name', p.name,
          'size', di.size,
          'quantity', di.quantity
        )), '[]'::jsonb)
        FROM public.merchant_deal_items di
        JOIN public.products p ON p.id = di.product_id
        WHERE di.deal_id = d.id
      ) AS items
    FROM public.merchant_deals d
    JOIN public.merchants m ON m.id = d.merchant_id
    WHERE d.id = p_deal_id
      AND d.approval_status = 'APPROVED'
      AND d.customer_deal_price_pkr IS NOT NULL
      AND d.is_paused = FALSE
      AND d.is_suspended = FALSE
      AND v_now BETWEEN d.starts_at AND d.ends_at
      AND m.is_active = TRUE
      AND m.status = 'ACTIVE'
  ) t;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('found', FALSE);
  END IF;
  RETURN v_row || jsonb_build_object('found', TRUE);
END;
$$;
REVOKE ALL ON FUNCTION public.get_public_deal_detail(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_deal_detail(TEXT, TEXT) TO anon, authenticated;

-- ============================================================================
-- 6. CONFIGURABLE DYNAMIC DELIVERY PRICING ENGINE
--    Precedence: PROMO_OVERRIDE -> MERCHANT -> AREA -> GLOBAL_DEFAULT
--    Formula: chargeable_km = CEIL(GREATEST(0, route_distance_km - free_radius_km))
--             delivery_fee  = chargeable_km * rate_per_extra_km_pkr (NUMERIC(12,2))
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.delivery_pricing_rules (
  id TEXT PRIMARY KEY,
  scope_type TEXT NOT NULL CHECK (scope_type IN ('GLOBAL_DEFAULT','AREA','MERCHANT','PROMO_OVERRIDE')),
  title TEXT NOT NULL,
  area_id TEXT NULL REFERENCES public.delivery_areas(id) ON DELETE CASCADE,
  merchant_id TEXT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  promo_code TEXT NULL,
  free_radius_km NUMERIC(6,2) NOT NULL DEFAULT 2.00 CHECK (free_radius_km >= 0),
  rate_per_extra_km_pkr NUMERIC(12,2) NOT NULL DEFAULT 15.00 CHECK (rate_per_extra_km_pkr >= 0),
  min_delivery_fee_pkr NUMERIC(12,2) NULL CHECK (min_delivery_fee_pkr IS NULL OR min_delivery_fee_pkr >= 0),
  max_delivery_fee_pkr NUMERIC(12,2) NULL CHECK (max_delivery_fee_pkr IS NULL OR max_delivery_fee_pkr >= 0),
  is_free_delivery_override BOOLEAN NOT NULL DEFAULT FALSE,
  rule_version INT NOT NULL DEFAULT 1,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  effective_to TIMESTAMPTZ NULL,
  created_by_uid UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (max_delivery_fee_pkr IS NULL OR min_delivery_fee_pkr IS NULL OR max_delivery_fee_pkr >= min_delivery_fee_pkr),
  CHECK (effective_to IS NULL OR effective_to > effective_from)
);

-- Initial global default rule seed ONLY (2.00 km free, Rs. 15.00 per chargeable extra km)
INSERT INTO public.delivery_pricing_rules (
  id, scope_type, title, free_radius_km, rate_per_extra_km_pkr, rule_version, is_active
)
VALUES (
  'global-default-v1', 'GLOBAL_DEFAULT', 'Global Default Distance Pricing', 2.00, 15.00, 1, TRUE
)
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.delivery_pricing_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  rule_id TEXT NOT NULL,
  scope_type TEXT NOT NULL,
  old_values_json JSONB NULL,
  new_values_json JSONB NOT NULL,
  rule_version INT NOT NULL,
  changed_by_uid UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  changed_by_email TEXT NOT NULL DEFAULT '',
  reason TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.delivery_pricing_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_pricing_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS delivery_pricing_rules_admin_read ON public.delivery_pricing_rules;
CREATE POLICY delivery_pricing_rules_admin_read
  ON public.delivery_pricing_rules
  FOR SELECT
  TO authenticated
  USING (public.is_super_admin());

DROP POLICY IF EXISTS delivery_pricing_history_admin_read ON public.delivery_pricing_history;
CREATE POLICY delivery_pricing_history_admin_read
  ON public.delivery_pricing_history
  FOR SELECT
  TO authenticated
  USING (public.is_super_admin());

-- Core dynamic delivery fee calculator (pure DB lookup; zero hardcoded rates/radii)
CREATE OR REPLACE FUNCTION public.calculate_delivery_fee(
  p_route_distance_km NUMERIC,
  p_area_id TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_promo_code TEXT DEFAULT NULL,
  p_at TIMESTAMPTZ DEFAULT NOW()
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rule RECORD;
  v_promo TEXT := UPPER(TRIM(COALESCE(p_promo_code, '')));
  v_dist NUMERIC(8,2);
  v_chargeable_km NUMERIC(8,2);
  v_fee NUMERIC(12,2);
BEGIN
  -- Deterministic precedence: PROMO_OVERRIDE -> MERCHANT -> AREA -> GLOBAL_DEFAULT
  SELECT * INTO v_rule
  FROM public.delivery_pricing_rules r
  WHERE r.is_active = TRUE
    AND r.effective_from <= p_at
    AND (r.effective_to IS NULL OR r.effective_to >= p_at)
    AND (
      (r.scope_type = 'PROMO_OVERRIDE' AND v_promo <> '' AND UPPER(COALESCE(r.promo_code, '')) = v_promo
        AND (r.area_id IS NULL OR r.area_id = p_area_id))
      OR (r.scope_type = 'MERCHANT' AND p_merchant_id IS NOT NULL AND r.merchant_id = p_merchant_id)
      OR (r.scope_type = 'AREA' AND p_area_id IS NOT NULL AND r.area_id = p_area_id)
      OR (r.scope_type = 'GLOBAL_DEFAULT')
    )
  ORDER BY
    CASE r.scope_type
      WHEN 'PROMO_OVERRIDE' THEN 1
      WHEN 'MERCHANT' THEN 2
      WHEN 'AREA' THEN 3
      WHEN 'GLOBAL_DEFAULT' THEN 4
      ELSE 99
    END ASC,
    r.effective_from DESC,
    r.rule_version DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'fee_status', 'PRICING_RULE_NOT_CONFIGURED',
      'delivery_fee_pkr', NULL,
      'message', 'No active delivery pricing rule is configured.'
    );
  END IF;

  IF v_rule.is_free_delivery_override THEN
    RETURN jsonb_build_object(
      'fee_status', 'CALCULATED_PROMO_FREE',
      'rule_id', v_rule.id,
      'rule_version', v_rule.rule_version,
      'scope_type', v_rule.scope_type,
      'route_distance_km', CASE WHEN p_route_distance_km IS NOT NULL THEN ROUND(p_route_distance_km, 2) ELSE NULL END,
      'free_radius_km', v_rule.free_radius_km,
      'chargeable_km', 0.00,
      'rate_per_extra_km_pkr', v_rule.rate_per_extra_km_pkr,
      'delivery_fee_pkr', 0.00
    );
  END IF;

  IF p_route_distance_km IS NULL OR p_route_distance_km < 0 THEN
    RETURN jsonb_build_object(
      'fee_status', 'ROUTE_DISTANCE_REQUIRED',
      'rule_id', v_rule.id,
      'rule_version', v_rule.rule_version,
      'scope_type', v_rule.scope_type,
      'route_distance_km', NULL,
      'free_radius_km', v_rule.free_radius_km,
      'chargeable_km', NULL,
      'rate_per_extra_km_pkr', v_rule.rate_per_extra_km_pkr,
      'delivery_fee_pkr', NULL,
      'message', 'Verified road-route distance is required to compute distance-based delivery fee.'
    );
  END IF;

  v_dist := ROUND(p_route_distance_km, 2);
  v_chargeable_km := CEIL(GREATEST(0::NUMERIC, v_dist - v_rule.free_radius_km))::NUMERIC(8,2);
  v_fee := ROUND(v_chargeable_km * v_rule.rate_per_extra_km_pkr, 2)::NUMERIC(12,2);

  IF v_rule.min_delivery_fee_pkr IS NOT NULL AND v_fee > 0 AND v_fee < v_rule.min_delivery_fee_pkr THEN
    v_fee := v_rule.min_delivery_fee_pkr;
  END IF;
  IF v_rule.max_delivery_fee_pkr IS NOT NULL AND v_fee > v_rule.max_delivery_fee_pkr THEN
    v_fee := v_rule.max_delivery_fee_pkr;
  END IF;

  RETURN jsonb_build_object(
    'fee_status', 'CALCULATED',
    'rule_id', v_rule.id,
    'rule_version', v_rule.rule_version,
    'scope_type', v_rule.scope_type,
    'route_distance_km', v_dist,
    'free_radius_km', v_rule.free_radius_km,
    'chargeable_km', v_chargeable_km,
    'rate_per_extra_km_pkr', v_rule.rate_per_extra_km_pkr,
    'min_delivery_fee_pkr', v_rule.min_delivery_fee_pkr,
    'max_delivery_fee_pkr', v_rule.max_delivery_fee_pkr,
    'delivery_fee_pkr', v_fee
  );
END;
$$;
REVOKE ALL ON FUNCTION public.calculate_delivery_fee(NUMERIC, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.calculate_delivery_fee(NUMERIC, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION public.quote_delivery_fee(
  p_area_id TEXT,
  p_route_distance_km NUMERIC DEFAULT NULL,
  p_promo_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_route_cfg JSONB;
BEGIN
  SELECT value INTO v_route_cfg FROM public.app_settings WHERE key = 'route_distance_config';
  RETURN public.calculate_delivery_fee(p_route_distance_km, p_area_id, NULL, p_promo_code, NOW())
    || jsonb_build_object(
      'route_provider_configured', COALESCE((v_route_cfg ->> 'is_configured')::BOOLEAN, FALSE),
      'route_provider', COALESCE(v_route_cfg ->> 'provider', 'UNCONFIGURED')
    );
END;
$$;
REVOKE ALL ON FUNCTION public.quote_delivery_fee(TEXT, NUMERIC, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.quote_delivery_fee(TEXT, NUMERIC, TEXT) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_delivery_pricing_rules()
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
      r.id, r.scope_type, r.title, r.area_id, r.merchant_id, r.promo_code,
      r.free_radius_km, r.rate_per_extra_km_pkr,
      r.min_delivery_fee_pkr, r.max_delivery_fee_pkr,
      r.is_free_delivery_override, r.rule_version, r.is_active,
      r.effective_from, r.effective_to,
      COALESCE(to_char(r.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label
    FROM public.delivery_pricing_rules r
    ORDER BY
      CASE r.scope_type
        WHEN 'PROMO_OVERRIDE' THEN 1
        WHEN 'MERCHANT' THEN 2
        WHEN 'AREA' THEN 3
        WHEN 'GLOBAL_DEFAULT' THEN 4
        ELSE 99
      END,
      r.updated_at DESC
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_delivery_pricing_rules() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_delivery_pricing_rules() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_delivery_pricing_rule(
  p_id TEXT,
  p_scope_type TEXT,
  p_title TEXT,
  p_area_id TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_promo_code TEXT DEFAULT NULL,
  p_free_radius_km NUMERIC DEFAULT 2.00,
  p_rate_per_extra_km_pkr NUMERIC DEFAULT 15.00,
  p_min_fee_pkr NUMERIC DEFAULT NULL,
  p_max_fee_pkr NUMERIC DEFAULT NULL,
  p_is_free_override BOOLEAN DEFAULT FALSE,
  p_is_active BOOLEAN DEFAULT TRUE,
  p_effective_from TIMESTAMPTZ DEFAULT NOW(),
  p_effective_to TIMESTAMPTZ DEFAULT NULL,
  p_reason TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_email TEXT := '';
  v_id TEXT := LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_id, '')), '[^a-zA-Z0-9_-]', '-', 'g'));
  v_scope TEXT := UPPER(TRIM(COALESCE(p_scope_type, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_old RECORD;
  v_new_ver INT := 1;
  v_new_json JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_scope NOT IN ('GLOBAL_DEFAULT','AREA','MERCHANT','PROMO_OVERRIDE') THEN
    RAISE EXCEPTION 'INVALID_SCOPE_TYPE';
  END IF;
  IF p_free_radius_km < 0 OR p_rate_per_extra_km_pkr < 0 THEN
    RAISE EXCEPTION 'INVALID_PRICING_VALUES';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;
  IF v_id = '' THEN
    v_id := LOWER(v_scope) || '-' || EXTRACT(EPOCH FROM NOW())::BIGINT;
  END IF;

  SELECT COALESCE(email, '') INTO v_email FROM public.profiles WHERE id = v_uid;
  SELECT * INTO v_old FROM public.delivery_pricing_rules WHERE id = v_id FOR UPDATE;
  IF FOUND THEN
    v_new_ver := COALESCE(v_old.rule_version, 0) + 1;
  END IF;

  INSERT INTO public.delivery_pricing_rules (
    id, scope_type, title, area_id, merchant_id, promo_code,
    free_radius_km, rate_per_extra_km_pkr,
    min_delivery_fee_pkr, max_delivery_fee_pkr,
    is_free_delivery_override, rule_version, is_active,
    effective_from, effective_to, created_by_uid, updated_at
  ) VALUES (
    v_id, v_scope, TRIM(COALESCE(p_title, v_scope)),
    NULLIF(TRIM(COALESCE(p_area_id, '')), ''),
    NULLIF(TRIM(COALESCE(p_merchant_id, '')), ''),
    NULLIF(UPPER(TRIM(COALESCE(p_promo_code, ''))), ''),
    ROUND(p_free_radius_km, 2),
    ROUND(p_rate_per_extra_km_pkr, 2),
    CASE WHEN p_min_fee_pkr IS NOT NULL THEN ROUND(p_min_fee_pkr, 2) ELSE NULL END,
    CASE WHEN p_max_fee_pkr IS NOT NULL THEN ROUND(p_max_fee_pkr, 2) ELSE NULL END,
    COALESCE(p_is_free_override, FALSE),
    v_new_ver,
    COALESCE(p_is_active, TRUE),
    COALESCE(p_effective_from, NOW()),
    p_effective_to,
    v_uid,
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    scope_type = EXCLUDED.scope_type,
    title = EXCLUDED.title,
    area_id = EXCLUDED.area_id,
    merchant_id = EXCLUDED.merchant_id,
    promo_code = EXCLUDED.promo_code,
    free_radius_km = EXCLUDED.free_radius_km,
    rate_per_extra_km_pkr = EXCLUDED.rate_per_extra_km_pkr,
    min_delivery_fee_pkr = EXCLUDED.min_delivery_fee_pkr,
    max_delivery_fee_pkr = EXCLUDED.max_delivery_fee_pkr,
    is_free_delivery_override = EXCLUDED.is_free_delivery_override,
    rule_version = v_new_ver,
    is_active = EXCLUDED.is_active,
    effective_from = EXCLUDED.effective_from,
    effective_to = EXCLUDED.effective_to,
    updated_at = NOW();

  v_new_json := jsonb_build_object(
    'scope_type', v_scope,
    'free_radius_km', ROUND(p_free_radius_km, 2),
    'rate_per_extra_km_pkr', ROUND(p_rate_per_extra_km_pkr, 2),
    'min_delivery_fee_pkr', CASE WHEN p_min_fee_pkr IS NOT NULL THEN ROUND(p_min_fee_pkr, 2) ELSE NULL END,
    'max_delivery_fee_pkr', CASE WHEN p_max_fee_pkr IS NOT NULL THEN ROUND(p_max_fee_pkr, 2) ELSE NULL END,
    'is_free_delivery_override', COALESCE(p_is_free_override, FALSE),
    'is_active', COALESCE(p_is_active, TRUE)
  );

  INSERT INTO public.delivery_pricing_history (
    rule_id, scope_type, old_values_json, new_values_json, rule_version,
    changed_by_uid, changed_by_email, reason
  ) VALUES (
    v_id, v_scope,
    CASE WHEN v_old.id IS NOT NULL THEN to_jsonb(v_old) ELSE NULL END,
    v_new_json, v_new_ver, v_uid, v_email, v_reason
  );

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id,
    before_state, after_state, reason
  ) VALUES (
    v_uid, 'SUPER_ADMIN', 'UPSERT_DELIVERY_PRICING_RULE', 'delivery_pricing_rules', v_id,
    CASE WHEN v_old.id IS NOT NULL THEN to_jsonb(v_old) ELSE NULL END,
    v_new_json, v_reason
  );

  RETURN jsonb_build_object('rule_id', v_id, 'rule_version', v_new_ver);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_delivery_pricing_rule(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, NUMERIC, NUMERIC, NUMERIC, BOOLEAN, BOOLEAN, TIMESTAMPTZ, TIMESTAMPTZ, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_delivery_pricing_rule(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, NUMERIC, NUMERIC, NUMERIC, BOOLEAN, BOOLEAN, TIMESTAMPTZ, TIMESTAMPTZ, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_delivery_pricing_history(p_limit INT DEFAULT 30)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_limit INT := GREATEST(1, LEAST(100, COALESCE(p_limit, 30)));
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      id, rule_id, scope_type, rule_version, changed_by_email, reason, new_values_json,
      COALESCE(to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS created_label
    FROM public.delivery_pricing_history
    ORDER BY created_at DESC
    LIMIT v_limit
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_delivery_pricing_history(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_delivery_pricing_history(INT) TO authenticated;

-- ============================================================================
-- 7. ORDER & ORDER_ITEMS IMMUTABLE PRICING SNAPSHOT COLUMNS
-- ============================================================================

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivery_route_distance_km NUMERIC(8,2) NULL,
  ADD COLUMN IF NOT EXISTS delivery_distance_source TEXT NULL,
  ADD COLUMN IF NOT EXISTS delivery_distance_status TEXT NULL,
  ADD COLUMN IF NOT EXISTS delivery_free_radius_km NUMERIC(6,2) NULL,
  ADD COLUMN IF NOT EXISTS delivery_chargeable_km NUMERIC(8,2) NULL,
  ADD COLUMN IF NOT EXISTS delivery_rate_per_km_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS delivery_pricing_rule_id TEXT NULL,
  ADD COLUMN IF NOT EXISTS delivery_pricing_rule_version INT NULL,
  ADD COLUMN IF NOT EXISTS merchant_base_subtotal_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS bfc_markup_revenue_pkr NUMERIC(12,2) NULL;

ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS merchant_base_unit_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS applied_markup_percent NUMERIC(6,2) NULL,
  ADD COLUMN IF NOT EXISTS markup_unit_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS customer_unit_decimal_pkr NUMERIC(12,2) NULL,
  ADD COLUMN IF NOT EXISTS deal_id TEXT NULL,
  ADD COLUMN IF NOT EXISTS is_merchant_deal BOOLEAN NOT NULL DEFAULT FALSE;

-- Extended validate_checkout preserving Prompt 11/12 contract & exposing honest delivery breakdown
CREATE OR REPLACE FUNCTION public.validate_checkout(
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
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
  v_res JSONB;
  v_prep INT;
  v_reward_res JSONB;
  v_subtotal INT := 0;
  v_delivery INT := 0;
  v_promo_disc INT := 0;
  v_reward_disc INT := 0;
  v_total_disc INT := 0;
  v_final_total INT := 0;
  v_route_cfg JSONB;
  v_rule_quote JSONB;
BEGIN
  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'CANNOT_COMBINE_REWARD_AND_PROMO');
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RETURN v_res;
  END IF;

  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL THEN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION 'AUTH_REQUIRED';
    END IF;
    v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
    v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  END IF;

  SELECT value INTO v_route_cfg FROM public.app_settings WHERE key = 'route_distance_config';
  -- Note: Without a configured road-route provider, distance is explicitly NULL (never faked with Haversine).
  v_rule_quote := public.calculate_delivery_fee(NULL, p_area_id, NULL, p_promo_code, NOW());

  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := CASE
    WHEN COALESCE((v_rule_quote ->> 'fee_status') = 'CALCULATED_PROMO_FREE', FALSE) THEN 0
    ELSE (v_res ->> 'delivery_fee_pkr')::INT
  END;
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(0, v_subtotal + v_delivery - v_total_disc);
  v_prep := COALESCE((v_res -> 'winner' ->> 'avg_prep_minutes')::INT, 25);

  -- Strip ALL merchant identity, base/supply cost, markup & margin fields!
  RETURN jsonb_build_object(
    'eligible', TRUE,
    'area_id', v_res ->> 'area_id',
    'area_name', v_res ->> 'area_name',
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery,
    'discount_pkr', v_total_disc,
    'total_pkr', v_final_total,
    'estimated_delivery_label', v_prep || '-' || (v_prep + 10) || ' min',
    'item_count', (SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) FROM jsonb_array_elements(v_res -> 'items') e),
    'delivery_distance_status', CASE
      WHEN COALESCE((v_route_cfg ->> 'is_configured')::BOOLEAN, FALSE) THEN 'ROUTE_DISTANCE_PENDING'
      ELSE 'ROUTE_PROVIDER_UNCONFIGURED'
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
    END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT, TEXT) TO authenticated;

-- ============================================================================
-- 8. FINANCIAL BREAKDOWN REPORTING (Distinguishes Base, Markup, Delivery, Promos)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.admin_get_financial_breakdown(
  p_start TIMESTAMPTZ,
  p_end TIMESTAMPTZ
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_prod_base NUMERIC(12,2) := 0;
  v_deal_base NUMERIC(12,2) := 0;
  v_markup NUMERIC(12,2) := 0;
  v_delivery_collected NUMERIC(12,2) := 0;
  v_delivery_costs NUMERIC(12,2) := 0;
  v_merchant_payable NUMERIC(12,2) := 0;
  v_cod_collected NUMERIC(12,2) := 0;
  v_refunds NUMERIC(12,2) := 0;
  v_discounts NUMERIC(12,2) := 0;
  v_bfc_promo NUMERIC(12,2) := 0;
  v_merch_promo NUMERIC(12,2) := 0;
  v_net_bfc NUMERIC(12,2) := 0;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT
    COALESCE(SUM(CASE WHEN NOT COALESCE(oi.is_merchant_deal, FALSE) THEN COALESCE(oi.merchant_base_unit_pkr, 0) * oi.quantity ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN COALESCE(oi.is_merchant_deal, FALSE) THEN COALESCE(oi.merchant_base_unit_pkr, 0) * oi.quantity ELSE 0 END), 0),
    COALESCE(SUM(COALESCE(oi.markup_unit_pkr, 0) * oi.quantity), 0)
  INTO v_prod_base, v_deal_base, v_markup
  FROM public.order_items oi
  JOIN public.orders o ON o.id = oi.order_id
  WHERE o.created_at BETWEEN p_start AND p_end
    AND o.status NOT IN ('CANCELLED','REJECTED');

  SELECT
    COALESCE(SUM(c.delivery_fee_collected_pkr), 0),
    COALESCE(SUM(c.merchant_delivery_expense_pkr), 0),
    COALESCE(SUM(c.total_supply_cost_pkr - c.merchant_promo_share_pkr), 0),
    COALESCE(SUM(c.promo_discount_pkr), 0),
    COALESCE(SUM(c.bfc_promo_subsidy_pkr), 0),
    COALESCE(SUM(c.merchant_promo_share_pkr), 0),
    COALESCE(SUM(c.net_expected_contribution_pkr), 0)
  INTO
    v_delivery_collected, v_delivery_costs, v_merchant_payable,
    v_discounts, v_bfc_promo, v_merch_promo, v_net_bfc
  FROM public.commission_records c
  WHERE c.created_at BETWEEN p_start AND p_end
    AND c.status <> 'REVERSED';

  SELECT COALESCE(SUM(p.amount_collected_pkr), 0)
  INTO v_cod_collected
  FROM public.payments p
  WHERE p.method = 'COD'
    AND p.status IN ('COLLECTED_BY_RIDER','RECONCILED','SETTLED_WITH_MERCHANT')
    AND p.created_at BETWEEN p_start AND p_end;

  SELECT COALESCE(SUM(p.amount_expected_pkr), 0)
  INTO v_refunds
  FROM public.payments p
  WHERE p.status = 'REFUNDED'
    AND p.created_at BETWEEN p_start AND p_end;

  RETURN jsonb_build_object(
    'merchant_base_product_revenue_pkr', ROUND(v_prod_base, 2),
    'merchant_base_deal_revenue_pkr', ROUND(v_deal_base, 2),
    'bfc_markup_revenue_pkr', ROUND(v_markup, 2),
    'delivery_fees_collected_pkr', ROUND(v_delivery_collected, 2),
    'delivery_costs_pkr', ROUND(v_delivery_costs, 2),
    'merchant_payable_pkr', ROUND(v_merchant_payable, 2),
    'cod_collected_pkr', ROUND(v_cod_collected, 2),
    'refunds_pkr', ROUND(v_refunds, 2),
    'discounts_pkr', ROUND(v_discounts, 2),
    'bfc_promo_funding_pkr', ROUND(v_bfc_promo, 2),
    'merchant_promo_funding_pkr', ROUND(v_merch_promo, 2),
    'net_bfc_contribution_pkr', ROUND(v_net_bfc, 2),
    'active_platform_markup_percent', public.get_current_platform_markup_percent()
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_financial_breakdown(TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_financial_breakdown(TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;

-- ============================================================================
-- 9. SUPER ADMIN PLATFORM PAYMENT RECEIVING ACCOUNTS (JazzCash, Easypaisa, NayaPay)
--    Manual verification only — NO auto-verification, NO credentials/PINs/OTPs!
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.platform_payment_accounts (
  id TEXT PRIMARY KEY CHECK (id IN ('JAZZCASH','EASYPAISA','NAYAPAY')),
  display_name TEXT NOT NULL,
  account_title TEXT NOT NULL DEFAULT '',
  account_number TEXT NOT NULL DEFAULT '',
  qr_image_url TEXT NULL,
  instructions TEXT NOT NULL DEFAULT '',
  is_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  account_version INT NOT NULL DEFAULT 1,
  updated_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by_email TEXT NOT NULL DEFAULT '',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.platform_payment_account_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id TEXT NOT NULL REFERENCES public.platform_payment_accounts(id) ON DELETE CASCADE,
  old_values_json JSONB NULL,
  new_values_json JSONB NOT NULL,
  account_version INT NOT NULL,
  changed_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  changed_by_email TEXT NOT NULL DEFAULT '',
  reason TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.platform_payment_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_payment_account_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ppa_admin_only_all" ON public.platform_payment_accounts;
CREATE POLICY "ppa_admin_only_all" ON public.platform_payment_accounts
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

DROP POLICY IF EXISTS "ppah_admin_only_select" ON public.platform_payment_account_history;
CREATE POLICY "ppah_admin_only_select" ON public.platform_payment_account_history
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

-- Seed disabled placeholders (no fabricated account numbers!)
INSERT INTO public.platform_payment_accounts (id, display_name, account_title, account_number, instructions, is_enabled)
VALUES
  ('JAZZCASH',  'JazzCash',  '', '', 'Send exact payable amount to BFC JazzCash account and enter your TID.', FALSE),
  ('EASYPAISA', 'Easypaisa', '', '', 'Send exact payable amount to BFC Easypaisa account and enter your TID.', FALSE),
  ('NAYAPAY',   'NayaPay',   '', '', 'Send exact payable amount to BFC NayaPay account and enter your reference ID.', FALSE)
ON CONFLICT (id) DO NOTHING;

-- Protected storage bucket for customer payment evidence screenshots
INSERT INTO storage.buckets (id, name, public)
VALUES ('payment-evidence', 'payment-evidence', FALSE)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "bfc_payment_evidence_own_insert" ON storage.objects;
CREATE POLICY "bfc_payment_evidence_own_insert" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'payment-evidence'
    AND (storage.foldername(name))[1] = auth.uid()::TEXT
  );

DROP POLICY IF EXISTS "bfc_payment_evidence_read_own_or_admin" ON storage.objects;
CREATE POLICY "bfc_payment_evidence_read_own_or_admin" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'payment-evidence'
    AND (
      public.is_super_admin()
      OR (storage.foldername(name))[1] = auth.uid()::TEXT
    )
  );

-- Extend payments status check & add manual receiving metadata (additive only)
ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_status_check;
ALTER TABLE public.payments
  ADD CONSTRAINT payments_status_check
  CHECK (status IN (
    'PENDING','AWAITING_PAYMENT','PENDING_VERIFICATION','VERIFICATION_REJECTED',
    'PREPAID_VERIFIED','COLLECTED_BY_RIDER','PARTIAL_COLLECTION','FAILED_COLLECTION',
    'SETTLED_WITH_MERCHANT','DISPUTED','REFUNDED','CANCELLED'
  ));

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS provider TEXT NULL CHECK (provider IS NULL OR provider IN ('JAZZCASH','EASYPAISA','NAYAPAY')),
  ADD COLUMN IF NOT EXISTS receiving_account_id TEXT NULL REFERENCES public.platform_payment_accounts(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS receiving_account_snapshot JSONB NULL,
  ADD COLUMN IF NOT EXISTS submitted_txn_ref TEXT NULL,
  ADD COLUMN IF NOT EXISTS payment_evidence_path TEXT NULL,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT NULL,
  ADD COLUMN IF NOT EXISTS submitted_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS verification_history_json JSONB NOT NULL DEFAULT '[]'::jsonb;

-- Customer-safe RPC: returns ONLY enabled BFC receiving accounts (zero admin history or disabled accounts)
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
      qr_image_url,
      instructions
    FROM public.platform_payment_accounts
    WHERE is_enabled = TRUE
      AND char_length(TRIM(account_title)) > 0
      AND char_length(TRIM(account_number)) > 0
    ORDER BY CASE id WHEN 'JAZZCASH' THEN 1 WHEN 'EASYPAISA' THEN 2 WHEN 'NAYAPAY' THEN 3 ELSE 9 END
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.get_enabled_payment_accounts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_enabled_payment_accounts() TO anon, authenticated;

-- Admin RPC: list all receiving accounts (including disabled) + history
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
      id, display_name, account_title, account_number, qr_image_url,
      instructions, is_enabled, account_version, updated_by_email,
      COALESCE(to_char(updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label
    FROM public.platform_payment_accounts
    ORDER BY CASE id WHEN 'JAZZCASH' THEN 1 WHEN 'EASYPAISA' THEN 2 WHEN 'NAYAPAY' THEN 3 ELSE 9 END
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_payment_accounts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_payment_accounts() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_payment_account(
  p_id TEXT,
  p_account_title TEXT,
  p_account_number TEXT,
  p_qr_image_url TEXT DEFAULT NULL,
  p_instructions TEXT DEFAULT '',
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
  v_id TEXT := UPPER(TRIM(COALESCE(p_id, '')));
  v_title TEXT := TRIM(COALESCE(p_account_title, ''));
  v_number TEXT := TRIM(COALESCE(p_account_number, ''));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_email TEXT := '';
  v_old RECORD;
  v_new_ver INT := 1;
  v_new_json JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_id NOT IN ('JAZZCASH','EASYPAISA','NAYAPAY') THEN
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
REVOKE ALL ON FUNCTION public.admin_upsert_payment_account(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_payment_account(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_payment_account_history(p_limit INT DEFAULT 30)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_limit INT := GREATEST(1, LEAST(100, COALESCE(p_limit, 30)));
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      id, account_id, account_version, changed_by_email, reason, new_values_json,
      COALESCE(to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS created_label
    FROM public.platform_payment_account_history
    ORDER BY created_at DESC
    LIMIT v_limit
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_payment_account_history(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_payment_account_history(INT) TO authenticated;

-- Customer RPC: submit manual payment reference/proof (strictly stays PENDING_VERIFICATION!)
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
  v_provider TEXT := UPPER(TRIM(COALESCE(p_provider, '')));
  v_ref TEXT := TRIM(COALESCE(p_transaction_reference, ''));
  v_order RECORD;
  v_acc RECORD;
  v_pay RECORD;
  v_snap JSONB;
  v_admin RECORD;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF v_provider NOT IN ('JAZZCASH','EASYPAISA','NAYAPAY') THEN RAISE EXCEPTION 'INVALID_PAYMENT_PROVIDER'; END IF;
  IF char_length(v_ref) < 3 THEN RAISE EXCEPTION 'TRANSACTION_REF_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.customer_id <> v_uid THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.payment_method <> 'PREPAID' THEN RAISE EXCEPTION 'ORDER_NOT_PREPAID'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED') THEN RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED'; END IF;
  IF v_order.status IN ('CANCELLED','REJECTED') THEN RAISE EXCEPTION 'ORDER_CANCELLED'; END IF;

  SELECT * INTO v_acc FROM public.platform_payment_accounts WHERE id = v_provider AND is_enabled = TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_METHOD_DISABLED'; END IF;

  v_snap := jsonb_build_object(
    'provider', v_acc.id,
    'display_name', v_acc.display_name,
    'account_title', v_acc.account_title,
    'account_number', v_acc.account_number,
    'account_version', v_acc.account_version
  );

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;

  UPDATE public.payments SET
    provider = v_provider,
    receiving_account_id = v_acc.id,
    receiving_account_snapshot = v_snap,
    submitted_txn_ref = v_ref,
    transaction_reference = v_ref,
    payment_evidence_path = NULLIF(TRIM(COALESCE(p_evidence_path, '')), ''),
    status = 'PENDING_VERIFICATION',
    rejection_reason = NULL,
    submitted_at = NOW(),
    verification_history_json = COALESCE(verification_history_json, '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object(
        'event', 'CUSTOMER_SUBMITTED_PROOF',
        'provider', v_provider,
        'txn_ref', v_ref,
        'by_uid', v_uid,
        'at', NOW()
      )
    ),
    updated_at = NOW()
  WHERE order_id = p_order_id;

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'ORDER_PLACED', 'PAYMENT_VERIFIED', 'HIGH',
      'Payment Proof Submitted: ' || v_order.order_code,
      v_provider || ' Ref: ' || v_ref || ' for Rs. ' || v_order.total_pkr || '. Manual verification required.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_PAYMENT_MANAGEMENT', 'order_id', p_order_id),
      'PAY_PROOF:' || p_order_id::TEXT || ':' || v_ref
    );
  END LOOP;

  RETURN jsonb_build_object('order_id', p_order_id, 'status', 'PENDING_VERIFICATION', 'provider', v_provider);
END;
$$;
REVOKE ALL ON FUNCTION public.submit_customer_payment_proof(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_payment_proof(UUID, TEXT, TEXT, TEXT) TO authenticated;

-- Admin RPC: list prepaid payment submissions awaiting review (and recent history)
CREATE OR REPLACE FUNCTION public.admin_list_pending_prepaid_submissions(
  p_status TEXT DEFAULT 'PENDING_VERIFICATION',
  p_limit INT DEFAULT 50
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_filter TEXT := UPPER(TRIM(COALESCE(p_status, 'PENDING_VERIFICATION')));
  v_limit INT := GREATEST(1, LEAST(100, COALESCE(p_limit, 50)));
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      p.id AS payment_id,
      p.order_id,
      p.order_code,
      p.customer_id,
      COALESCE(pr.full_name, 'Customer') AS customer_name,
      COALESCE(pr.phone, '') AS customer_phone,
      p.provider,
      p.receiving_account_snapshot,
      p.amount_expected_pkr,
      p.amount_collected_pkr,
      COALESCE(p.submitted_txn_ref, p.transaction_reference, '') AS transaction_reference,
      p.payment_evidence_path,
      p.status,
      p.rejection_reason,
      COALESCE(p.verification_history_json, '[]'::jsonb) AS verification_history_json,
      COALESCE(to_char(COALESCE(p.submitted_at, p.created_at) AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS submitted_label
    FROM public.payments p
    JOIN public.orders o ON o.id = p.order_id
    LEFT JOIN public.profiles pr ON pr.id = p.customer_id
    WHERE o.payment_method = 'PREPAID'
      AND (
        (v_filter = 'ALL')
        OR (p.status = v_filter)
      )
    ORDER BY
      CASE WHEN p.status = 'PENDING_VERIFICATION' THEN 0 ELSE 1 END,
      COALESCE(p.submitted_at, p.updated_at) DESC
    LIMIT v_limit
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_pending_prepaid_submissions(TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_pending_prepaid_submissions(TEXT, INT) TO authenticated;

-- Extend existing admin_verify_prepaid_payment (preserving exact signature & guards!)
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
  IF char_length(v_ref) < 3 THEN RAISE EXCEPTION 'TRANSACTION_REF_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.payment_method <> 'PREPAID' THEN RAISE EXCEPTION 'ORDER_NOT_PREPAID'; END IF;
  IF v_order.status IN ('CANCELLED','REJECTED') THEN RAISE EXCEPTION 'ORDER_CANCELLED'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;
  IF p_amount_paid_pkr IS NULL OR p_amount_paid_pkr <> v_order.total_pkr THEN
    RAISE EXCEPTION 'PAYMENT_AMOUNT_MISMATCH';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;
  IF v_pay.status IN ('PREPAID_VERIFIED','SETTLED_WITH_MERCHANT') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;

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

  UPDATE public.orders SET
    payment_status = 'PAYMENT_VERIFIED',
    payment_reference = v_ref,
    payment_verified_at = NOW(),
    payment_verified_by_uid = auth.uid(),
    status = CASE WHEN status = 'AWAITING_PAYMENT' THEN 'AWAITING_ADMIN_APPROVAL' ELSE status END,
    status_history = status_history || jsonb_build_array(
      jsonb_build_object('status', 'PAYMENT_VERIFIED', 'ref', v_ref, 'by', 'SUPER_ADMIN', 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  PERFORM public._emit_bfc_notification(
    v_order.customer_id, 'CUSTOMER', 'PAYMENT_VERIFIED', 'PAYMENT_VERIFIED', 'NORMAL',
    'Payment Verified: #' || v_order.order_code,
    'Your payment (Ref: ' || v_ref || ') is confirmed. Order is now queued for admin approval.',
    p_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
    NULL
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
    jsonb_build_object('status', v_order.status, 'payment_status', v_order.payment_status),
    jsonb_build_object('payment_status', 'PAYMENT_VERIFIED', 'tx_ref', v_ref, 'amount_pkr', p_amount_paid_pkr),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Prepaid payment verified')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_verify_prepaid_payment(UUID, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_verify_prepaid_payment(UUID, TEXT, INT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_reject_prepaid_payment(
  p_order_id UUID,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_order RECORD;
  v_pay RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED') THEN RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED'; END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;

  UPDATE public.payments SET
    status = 'VERIFICATION_REJECTED',
    rejection_reason = v_reason,
    verification_history_json = COALESCE(verification_history_json, '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object('event', 'REJECTED_BY_SUPER_ADMIN', 'reason', v_reason, 'by_uid', auth.uid(), 'at', NOW())
    ),
    updated_at = NOW()
  WHERE order_id = p_order_id;

  PERFORM public._emit_bfc_notification(
    v_order.customer_id, 'CUSTOMER', 'PAYMENT_VERIFIED', 'PAYMENT_VERIFIED', 'HIGH',
    'Payment Verification Failed: #' || v_order.order_code,
    'Reason: ' || v_reason || '. Please resubmit a valid transaction reference.',
    p_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id),
    NULL
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'REJECT_PREPAID_PAYMENT', 'payments', p_order_id::TEXT,
    jsonb_build_object('status', v_pay.status),
    jsonb_build_object('status', 'VERIFICATION_REJECTED'),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reject_prepaid_payment(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reject_prepaid_payment(UUID, TEXT) TO authenticated;

-- ============================================================================
-- 10. MERCHANT-SPECIFIC PLATFORM CHARGES (SUPERSEDES Global 15% Markup!)
--     Each merchant has its own effective percentage & immutable history.
--     Default for newly created merchants = 15.00% (seed in app_settings).
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.merchant_platform_charges (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  charge_percent NUMERIC(6,2) NOT NULL CHECK (charge_percent >= 0 AND charge_percent <= 200),
  effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  effective_to TIMESTAMPTZ NULL,
  version INT NOT NULL DEFAULT 1,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  created_by_email TEXT NOT NULL DEFAULT 'system-seed',
  reason TEXT NOT NULL DEFAULT 'Initial default rate',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (effective_to IS NULL OR effective_to > effective_from)
);

CREATE INDEX IF NOT EXISTS idx_merchant_platform_charges_lookup
  ON public.merchant_platform_charges (merchant_id, is_active, effective_from DESC);

CREATE TABLE IF NOT EXISTS public.merchant_platform_charge_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  old_charge_percent NUMERIC(6,2) NULL,
  new_charge_percent NUMERIC(6,2) NOT NULL,
  old_version INT NULL,
  new_version INT NOT NULL,
  effective_from TIMESTAMPTZ NOT NULL,
  changed_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  changed_by_email TEXT NOT NULL DEFAULT '',
  reason TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Prevent overlapping active effective windows for the same merchant
CREATE OR REPLACE FUNCTION public._guard_merchant_charge_no_overlap()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.is_active AND EXISTS (
    SELECT 1 FROM public.merchant_platform_charges c
    WHERE c.merchant_id = NEW.merchant_id
      AND c.is_active = TRUE
      AND c.id <> NEW.id
      AND tstzrange(c.effective_from, COALESCE(c.effective_to, 'infinity'::timestamptz), '[)')
          && tstzrange(NEW.effective_from, COALESCE(NEW.effective_to, 'infinity'::timestamptz), '[)')
  ) THEN
    RAISE EXCEPTION 'OVERLAPPING_EFFECTIVE_PERIOD';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_merchant_charge_no_overlap ON public.merchant_platform_charges;
CREATE TRIGGER trg_guard_merchant_charge_no_overlap
  BEFORE INSERT OR UPDATE ON public.merchant_platform_charges
  FOR EACH ROW EXECUTE FUNCTION public._guard_merchant_charge_no_overlap();

ALTER TABLE public.merchant_platform_charges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_platform_charge_history ENABLE ROW LEVEL SECURITY;

-- Strict RLS: Super Admin full access; Merchants may ONLY read their own row (cannot modify or see others); Customers have zero access
DROP POLICY IF EXISTS "mpc_admin_all" ON public.merchant_platform_charges;
CREATE POLICY "mpc_admin_all" ON public.merchant_platform_charges
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

DROP POLICY IF EXISTS "mpc_merchant_read_own" ON public.merchant_platform_charges;
CREATE POLICY "mpc_merchant_read_own" ON public.merchant_platform_charges
  FOR SELECT TO authenticated
  USING (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id());

DROP POLICY IF EXISTS "mpch_admin_only_select" ON public.merchant_platform_charge_history;
CREATE POLICY "mpch_admin_only_select" ON public.merchant_platform_charge_history
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

-- Seed default row (from app_settings default seed, initially 15.00%) for existing merchants without one
INSERT INTO public.merchant_platform_charges (merchant_id, charge_percent, effective_from, version, reason, created_by_email)
SELECT
  m.id,
  COALESCE(public.get_current_platform_markup_percent(), 15.00),
  NOW(),
  1,
  'Initial merchant default rate seeded by Phase 15',
  'system-seed'
FROM public.merchants m
WHERE NOT EXISTS (
  SELECT 1 FROM public.merchant_platform_charges c WHERE c.merchant_id = m.id AND c.is_active = TRUE
);

-- Core lookup function: ALWAYS resolves the owning merchant's effective percentage!
CREATE OR REPLACE FUNCTION public.get_effective_merchant_platform_charge_percent(
  p_merchant_id TEXT,
  p_at TIMESTAMPTZ DEFAULT NOW()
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
  SELECT ROUND(c.charge_percent, 2) INTO v_pct
  FROM public.merchant_platform_charges c
  WHERE c.merchant_id = p_merchant_id
    AND c.is_active = TRUE
    AND c.effective_from <= COALESCE(p_at, NOW())
    AND (c.effective_to IS NULL OR c.effective_to > COALESCE(p_at, NOW()))
  ORDER BY c.effective_from DESC, c.version DESC
  LIMIT 1;

  IF v_pct IS NULL THEN
    -- Default ONLY for newly onboarded merchants with no explicit row yet
    SELECT ROUND((value ->> 'markup_percent')::NUMERIC, 2) INTO v_pct
    FROM public.app_settings
    WHERE key = 'platform_markup_config';
  END IF;

  RETURN COALESCE(v_pct, 15.00);
END;
$$;
REVOKE ALL ON FUNCTION public.get_effective_merchant_platform_charge_percent(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_effective_merchant_platform_charge_percent(TEXT, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_merchant_platform_charges()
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
      m.id AS merchant_id,
      m.name AS merchant_name,
      m.status AS merchant_status,
      public.get_effective_merchant_platform_charge_percent(m.id, NOW()) AS effective_charge_percent,
      COALESCE(c.version, 0) AS version,
      COALESCE(to_char(c.effective_from AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), 'Default') AS effective_from_label,
      COALESCE(c.created_by_email, 'default-seed') AS updated_by_email,
      COALESCE(c.reason, 'Default for new merchant') AS reason,
      (SELECT COUNT(*)::INT FROM public.merchant_products mp WHERE mp.merchant_id = m.id) AS products_count,
      (SELECT COUNT(*)::INT FROM public.merchant_deals d WHERE d.merchant_id = m.id) AS deals_count,
      (SELECT COUNT(*)::INT FROM public.merchant_products mp WHERE mp.merchant_id = m.id AND (mp.has_pending_price_change OR mp.approval_status = 'PENDING')) AS pending_products_count,
      (SELECT COUNT(*)::INT FROM public.merchant_deals d WHERE d.merchant_id = m.id AND (d.approval_status = 'PENDING' OR d.has_pending_revision)) AS pending_deals_count
    FROM public.merchants m
    LEFT JOIN LATERAL (
      SELECT * FROM public.merchant_platform_charges c2
      WHERE c2.merchant_id = m.id AND c2.is_active = TRUE
        AND c2.effective_from <= NOW()
        AND (c2.effective_to IS NULL OR c2.effective_to > NOW())
      ORDER BY c2.effective_from DESC, c2.version DESC
      LIMIT 1
    ) c ON TRUE
    ORDER BY m.name ASC
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_merchant_platform_charges() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_platform_charges() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_merchant_platform_charge(
  p_merchant_id TEXT,
  p_charge_percent NUMERIC,
  p_reason TEXT,
  p_effective_from TIMESTAMPTZ DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_email TEXT := '';
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_new_pct NUMERIC(6,2) := ROUND(p_charge_percent, 2);
  v_eff TIMESTAMPTZ := COALESCE(p_effective_from, NOW());
  v_old RECORD;
  v_old_pct NUMERIC(6,2);
  v_old_ver INT := 0;
  v_new_ver INT := 1;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;
  IF v_new_pct IS NULL OR v_new_pct < 0 OR v_new_pct > 200 THEN RAISE EXCEPTION 'INVALID_MARKUP_PERCENT'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT COALESCE(email, '') INTO v_email FROM public.profiles WHERE id = v_uid;
  SELECT * INTO v_old FROM public.merchant_platform_charges
  WHERE merchant_id = p_merchant_id AND is_active = TRUE AND effective_to IS NULL
  ORDER BY effective_from DESC LIMIT 1 FOR UPDATE;

  IF FOUND THEN
    v_old_pct := v_old.charge_percent;
    v_old_ver := v_old.version;
    v_new_ver := v_old_ver + 1;
    IF v_eff <= v_old.effective_from THEN
      UPDATE public.merchant_platform_charges SET is_active = FALSE, effective_to = v_old.effective_from WHERE id = v_old.id;
    ELSE
      UPDATE public.merchant_platform_charges SET effective_to = v_eff WHERE id = v_old.id;
    END IF;
  END IF;

  INSERT INTO public.merchant_platform_charges (
    merchant_id, charge_percent, effective_from, effective_to, version,
    is_active, created_by_uid, created_by_email, reason
  ) VALUES (
    p_merchant_id, v_new_pct, v_eff, NULL, v_new_ver,
    TRUE, v_uid, v_email, v_reason
  );

  INSERT INTO public.merchant_platform_charge_history (
    merchant_id, old_charge_percent, new_charge_percent,
    old_version, new_version, effective_from,
    changed_by_uid, changed_by_email, reason
  ) VALUES (
    p_merchant_id, v_old_pct, v_new_pct,
    v_old_ver, v_new_ver, v_eff,
    v_uid, v_email, v_reason
  );

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  ) VALUES (
    v_uid, 'SUPER_ADMIN', 'UPDATE_MERCHANT_PLATFORM_CHARGE', 'merchant_platform_charges', p_merchant_id,
    jsonb_build_object('charge_percent', v_old_pct, 'version', v_old_ver),
    jsonb_build_object('charge_percent', v_new_pct, 'version', v_new_ver, 'effective_from', v_eff),
    v_reason
  );

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'charge_percent', v_new_pct, 'version', v_new_ver);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_merchant_platform_charge(TEXT, NUMERIC, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_merchant_platform_charge(TEXT, NUMERIC, TEXT, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_merchant_platform_charge_history(
  p_merchant_id TEXT,
  p_limit INT DEFAULT 30
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_limit INT := GREATEST(1, LEAST(100, COALESCE(p_limit, 30)));
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      id, merchant_id, old_charge_percent, new_charge_percent,
      old_version, new_version, changed_by_email, reason,
      COALESCE(to_char(effective_from AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS effective_from_label,
      COALESCE(to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS created_label
    FROM public.merchant_platform_charge_history
    WHERE merchant_id = p_merchant_id
    ORDER BY created_at DESC
    LIMIT v_limit
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_merchant_platform_charge_history(TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_merchant_platform_charge_history(TEXT, INT) TO authenticated;

-- Override pricing approval & listing RPCs to use OWNING MERCHANT's effective charge percentage!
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
      mp.has_pending_price_change,
      mp.is_available,
      mp.is_out_of_stock_today,
      mp.rejection_reason,
      COALESCE(to_char(mp.pending_submitted_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS submitted_label,
      COALESCE(to_char(mp.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label
    FROM public.merchant_products mp
    JOIN public.merchants m ON m.id = mp.merchant_id
    JOIN public.products p ON p.id = mp.product_id
    CROSS JOIN LATERAL (SELECT public.get_effective_merchant_platform_charge_percent(mp.merchant_id, NOW()) AS pct) mc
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
  v_markup_pct NUMERIC(6,2);
  v_new_std NUMERIC(12,2);
  v_new_half NUMERIC(12,2);
  v_new_full NUMERIC(12,2);
  v_new_ver INT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = p_merchant_id;
  SELECT name INTO v_product_name FROM public.products WHERE id = p_product_id;

  IF p_approve THEN
    v_markup_pct := public.get_effective_merchant_platform_charge_percent(p_merchant_id, NOW());
    v_new_std := COALESCE(v_mp.pending_base_std_pkr, v_mp.pending_supply_standard_pkr::NUMERIC(12,2), v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC(12,2));
    v_new_half := COALESCE(v_mp.pending_base_half_pkr, v_mp.pending_supply_half_pkr::NUMERIC(12,2), v_mp.approved_base_half_pkr, v_mp.approved_supply_half_pkr::NUMERIC(12,2));
    v_new_full := COALESCE(v_mp.pending_base_full_pkr, v_mp.pending_supply_full_pkr::NUMERIC(12,2), v_mp.approved_base_full_pkr, v_mp.approved_supply_full_pkr::NUMERIC(12,2));
    v_new_ver := COALESCE(v_mp.price_version, 0) + 1;

    UPDATE public.merchant_products SET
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
    )
    VALUES (
      'MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
      CASE WHEN v_new_std IS NOT NULL THEN ROUND(v_new_std)::INT ELSE NULL END,
      CASE WHEN v_new_half IS NOT NULL THEN ROUND(v_new_half)::INT ELSE NULL END,
      CASE WHEN v_new_full IS NOT NULL THEN ROUND(v_new_full)::INT ELSE NULL END,
      v_new_std,
      v_markup_pct,
      public.calculate_markup_amount(v_new_std, v_markup_pct),
      public.calculate_markup_price(v_new_std, v_markup_pct),
      v_new_ver,
      NOW(), TRUE, auth.uid()
    );
  ELSE
    UPDATE public.merchant_products SET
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
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'PRICE_APPROVAL', 'PRICE_APPROVAL', 'NORMAL',
      CASE WHEN p_approve THEN 'Price Approved' ELSE 'Price Rejected' END,
      COALESCE(v_product_name, p_product_id) ||
        CASE WHEN p_approve THEN ' base price approved (v' || COALESCE(v_new_ver, v_mp.price_version) || ').'
             ELSE ' price update rejected: ' || v_reason END,
      NULL, NULL, p_merchant_id,
      jsonb_build_object('screen', 'MERCHANT_DASHBOARD', 'product_id', p_product_id, 'approved', p_approve),
      'PRICE_REV:' || p_merchant_id || ':' || p_product_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MISS')
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
    'merchant_products', p_merchant_id || ':' || p_product_id,
    jsonb_build_object('old_base_std', v_mp.approved_base_std_pkr, 'pending_base_std', COALESCE(v_mp.pending_base_std_pkr, v_mp.pending_supply_standard_pkr::NUMERIC)),
    jsonb_build_object('approved', p_approve, 'merchant_charge_percent', v_markup_pct, 'customer_price_std', CASE WHEN p_approve THEN public.calculate_markup_price(v_new_std, v_markup_pct) ELSE NULL END, 'price_version', v_new_ver),
    COALESCE(NULLIF(v_reason, ''), 'Reviewed by Super Admin')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_deals(
  p_status TEXT DEFAULT 'PENDING',
  p_limit INT DEFAULT 60,
  p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_filter TEXT := UPPER(TRIM(COALESCE(p_status, 'PENDING')));
  v_limit INT := GREATEST(1, LEAST(200, COALESCE(p_limit, 60)));
  v_offset INT := GREATEST(0, COALESCE(p_offset, 0));
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      d.id,
      d.merchant_id,
      m.name AS merchant_name,
      m.public_display_label,
      d.title,
      d.description,
      d.cover_image_url,
      d.image_key,
      d.category_id,
      d.terms_and_conditions,
      d.merchant_deal_price_pkr,
      d.markup_percent,
      d.markup_amount_pkr,
      d.customer_deal_price_pkr,
      mc.pct AS current_platform_markup_percent,
      public.calculate_markup_amount(
        COALESCE((d.pending_revision_json ->> 'merchant_deal_price_pkr')::NUMERIC, d.merchant_deal_price_pkr),
        mc.pct
      ) AS preview_markup_amount_pkr,
      public.calculate_markup_price(
        COALESCE((d.pending_revision_json ->> 'merchant_deal_price_pkr')::NUMERIC, d.merchant_deal_price_pkr),
        mc.pct
      ) AS preview_customer_price_pkr,
      d.reference_items_total_pkr,
      d.starts_at,
      d.ends_at,
      d.daily_start_time::TEXT AS daily_start_time,
      d.daily_end_time::TEXT AS daily_end_time,
      d.stock_limit,
      d.stock_redeemed,
      d.is_paused,
      d.is_suspended,
      d.is_featured,
      d.promo_priority,
      d.approval_status,
      d.has_pending_revision,
      d.pending_revision_json,
      d.rejection_reason,
      d.deal_version,
      COALESCE(to_char(d.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS updated_label,
      (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'product_id', di.product_id,
          'product_name', p.name,
          'size', di.size,
          'quantity', di.quantity
        )), '[]'::jsonb)
        FROM public.merchant_deal_items di
        JOIN public.products p ON p.id = di.product_id
        WHERE di.deal_id = d.id
      ) AS items
    FROM public.merchant_deals d
    JOIN public.merchants m ON m.id = d.merchant_id
    CROSS JOIN LATERAL (SELECT public.get_effective_merchant_platform_charge_percent(d.merchant_id, NOW()) AS pct) mc
    WHERE (
      (v_filter = 'PENDING' AND (d.approval_status = 'PENDING' OR d.has_pending_revision = TRUE))
      OR (v_filter = 'APPROVED' AND d.approval_status = 'APPROVED' AND d.is_suspended = FALSE)
      OR (v_filter = 'SUSPENDED' AND d.is_suspended = TRUE)
      OR (v_filter = 'REJECTED' AND d.approval_status = 'REJECTED')
      OR (v_filter = 'ALL')
    )
    ORDER BY
      CASE WHEN d.approval_status = 'PENDING' OR d.has_pending_revision = TRUE THEN 0 ELSE 1 END,
      d.is_featured DESC,
      d.promo_priority DESC,
      d.updated_at DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_deals(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_deals(TEXT, INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_review_deal(
  p_deal_id TEXT,
  p_approve BOOLEAN,
  p_reason TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deal RECORD;
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_markup_pct NUMERIC(6,2);
  v_base_price NUMERIC(12,2);
  v_markup_amt NUMERIC(12,2);
  v_cust_price NUMERIC(12,2);
  v_new_ver INT;
  v_rev JSONB;
  v_item JSONB;
  v_owner_uid UUID;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_deal FROM public.merchant_deals WHERE id = p_deal_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'DEAL_NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = v_deal.merchant_id;

  IF p_approve THEN
    v_markup_pct := public.get_effective_merchant_platform_charge_percent(v_deal.merchant_id, NOW());
    v_new_ver := COALESCE(v_deal.deal_version, 0) + 1;

    IF v_deal.has_pending_revision AND v_deal.pending_revision_json IS NOT NULL THEN
      v_rev := v_deal.pending_revision_json;
      v_base_price := ROUND((v_rev ->> 'merchant_deal_price_pkr')::NUMERIC, 2);
      v_markup_amt := public.calculate_markup_amount(v_base_price, v_markup_pct);
      v_cust_price := public.calculate_markup_price(v_base_price, v_markup_pct);

      UPDATE public.merchant_deals SET
        title = COALESCE(NULLIF(v_rev ->> 'title', ''), title),
        description = COALESCE(v_rev ->> 'description', description),
        cover_image_url = v_rev ->> 'cover_image_url',
        image_key = COALESCE(NULLIF(v_rev ->> 'image_key', ''), image_key),
        category_id = COALESCE(NULLIF(v_rev ->> 'category_id', ''), category_id),
        terms_and_conditions = COALESCE(v_rev ->> 'terms_and_conditions', terms_and_conditions),
        merchant_deal_price_pkr = v_base_price,
        reference_items_total_pkr = COALESCE((v_rev ->> 'reference_items_total_pkr')::NUMERIC(12,2), reference_items_total_pkr),
        starts_at = COALESCE((v_rev ->> 'starts_at')::TIMESTAMPTZ, starts_at),
        ends_at = COALESCE((v_rev ->> 'ends_at')::TIMESTAMPTZ, ends_at),
        daily_start_time = NULLIF(v_rev ->> 'daily_start_time', '')::TIME,
        daily_end_time = NULLIF(v_rev ->> 'daily_end_time', '')::TIME,
        stock_limit = (v_rev ->> 'stock_limit')::INT,
        markup_percent = v_markup_pct,
        markup_amount_pkr = v_markup_amt,
        customer_deal_price_pkr = v_cust_price,
        approval_status = 'APPROVED',
        has_pending_revision = FALSE,
        pending_revision_json = NULL,
        rejection_reason = NULL,
        deal_version = v_new_ver,
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE id = p_deal_id;

      IF jsonb_typeof(v_rev -> 'items') = 'array' AND jsonb_array_length(v_rev -> 'items') > 0 THEN
        DELETE FROM public.merchant_deal_items WHERE deal_id = p_deal_id;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_rev -> 'items')
        LOOP
          INSERT INTO public.merchant_deal_items (deal_id, product_id, size, quantity)
          VALUES (
            p_deal_id,
            TRIM(v_item ->> 'product_id'),
            UPPER(COALESCE(v_item ->> 'size', 'STANDARD')),
            GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)))
          )
          ON CONFLICT (deal_id, product_id, size) DO UPDATE SET quantity = EXCLUDED.quantity;
        END LOOP;
      END IF;
    ELSE
      v_base_price := v_deal.merchant_deal_price_pkr;
      v_markup_amt := public.calculate_markup_amount(v_base_price, v_markup_pct);
      v_cust_price := public.calculate_markup_price(v_base_price, v_markup_pct);

      UPDATE public.merchant_deals SET
        markup_percent = v_markup_pct,
        markup_amount_pkr = v_markup_amt,
        customer_deal_price_pkr = v_cust_price,
        approval_status = 'APPROVED',
        rejection_reason = NULL,
        deal_version = v_new_ver,
        approved_by_uid = auth.uid(),
        approved_at = NOW(),
        updated_at = NOW()
      WHERE id = p_deal_id;
    END IF;

    INSERT INTO public.merchant_deal_history (
      deal_id, merchant_id, action, actor_uid, actor_role, deal_version,
      merchant_deal_price_pkr, markup_percent, markup_amount_pkr, customer_deal_price_pkr, reason
    ) VALUES (
      p_deal_id, v_deal.merchant_id, 'APPROVED', auth.uid(), 'SUPER_ADMIN', v_new_ver,
      v_base_price, v_markup_pct, v_markup_amt, v_cust_price,
      COALESCE(NULLIF(v_reason, ''), 'Approved with merchant platform charge snapshot')
    );
  ELSE
    UPDATE public.merchant_deals SET
      has_pending_revision = FALSE,
      pending_revision_json = NULL,
      rejection_reason = v_reason,
      approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
      updated_at = NOW()
    WHERE id = p_deal_id;

    INSERT INTO public.merchant_deal_history (
      deal_id, merchant_id, action, actor_uid, actor_role, deal_version,
      merchant_deal_price_pkr, reason
    ) VALUES (
      p_deal_id, v_deal.merchant_id, 'REJECTED', auth.uid(), 'SUPER_ADMIN',
      v_deal.deal_version, v_deal.merchant_deal_price_pkr, v_reason
    );
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'DEAL_APPROVAL', 'DEAL_STATUS', 'NORMAL',
      CASE WHEN p_approve THEN 'Deal Approved' ELSE 'Deal Rejected' END,
      '"' || v_deal.title || '"' ||
        CASE WHEN p_approve THEN ' is now approved and eligible for area promotions.'
             ELSE ' was rejected: ' || v_reason END,
      NULL, NULL, v_deal.merchant_id,
      jsonb_build_object('screen', 'MERCHANT_DEALS', 'deal_id', p_deal_id, 'approved', p_approve),
      'DEAL_REV:' || p_deal_id || ':' || to_char(NOW(), 'YYYYMMDDHH24MISS')
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_MERCHANT_DEAL' ELSE 'REJECT_MERCHANT_DEAL' END,
    'merchant_deals', p_deal_id,
    jsonb_build_object('approval_status', v_deal.approval_status, 'has_pending_revision', v_deal.has_pending_revision),
    jsonb_build_object('approved', p_approve, 'merchant_charge_percent', v_markup_pct, 'customer_deal_price_pkr', v_cust_price),
    COALESCE(NULLIF(v_reason, ''), 'Reviewed by Super Admin')
  );

  RETURN jsonb_build_object('deal_id', p_deal_id, 'approved', p_approve, 'customer_deal_price_pkr', v_cust_price, 'markup_percent', v_markup_pct);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_deal(TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_deal(TEXT, BOOLEAN, TEXT) TO authenticated;
