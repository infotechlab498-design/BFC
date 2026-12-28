-- ============================================================================
-- BFC (BFCpak.com) — Migration 008: Merchant Management & Onboarding (Phase B)
-- Run AFTER 007_bfc_super_admin_foundation.sql in Supabase SQL Editor.
-- Purely additive / idempotent — preserves all existing tables and seed data.
-- ============================================================================

-- 1. Extend public.merchants with commercial & profile fields (no passwords!)
ALTER TABLE public.merchants
  ADD COLUMN IF NOT EXISTS owner_name TEXT,
  ADD COLUMN IF NOT EXISTS description TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS logo_url TEXT,
  ADD COLUMN IF NOT EXISTS cover_image_url TEXT,
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'ACTIVE',
  ADD COLUMN IF NOT EXISTS default_delivery_fee_pkr INT NOT NULL DEFAULT 100,
  ADD COLUMN IF NOT EXISTS commission_rate_bps INT NOT NULL DEFAULT 1500,
  ADD COLUMN IF NOT EXISTS commission_notes TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS opening_time_label TEXT NOT NULL DEFAULT '11:00 AM',
  ADD COLUMN IF NOT EXISTS closing_time_label TEXT NOT NULL DEFAULT '01:00 AM',
  ADD COLUMN IF NOT EXISTS deactivated_reason TEXT,
  ADD COLUMN IF NOT EXISTS deactivated_at TIMESTAMPTZ;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_merchants_status') THEN
    ALTER TABLE public.merchants
      ADD CONSTRAINT chk_merchants_status
      CHECK (status IN ('ACTIVE','SUSPENDED','DEACTIVATED'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_merchants_commission_bps') THEN
    ALTER TABLE public.merchants
      ADD CONSTRAINT chk_merchants_commission_bps
      CHECK (commission_rate_bps BETWEEN 0 AND 10000);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_merchants_delivery_fee') THEN
    ALTER TABLE public.merchants
      ADD CONSTRAINT chk_merchants_delivery_fee
      CHECK (default_delivery_fee_pkr >= 0);
  END IF;
END $$;

UPDATE public.merchants
SET status = CASE WHEN is_active THEN 'ACTIVE' ELSE 'SUSPENDED' END
WHERE status IS NULL OR (status = 'ACTIVE' AND is_active = FALSE);

-- 2. Extend merchant_onboarding_requests for INFO_REQUESTED + approval history
ALTER TABLE public.merchant_onboarding_requests
  ADD COLUMN IF NOT EXISTS approval_history JSONB NOT NULL DEFAULT '[]'::jsonb;

DO $$
DECLARE
  v_con TEXT;
BEGIN
  SELECT conname INTO v_con
  FROM pg_constraint
  WHERE conrelid = 'public.merchant_onboarding_requests'::regclass
    AND contype = 'c'
    AND pg_get_constraintdef(oid) LIKE '%UNDER_REVIEW%';
  IF v_con IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.merchant_onboarding_requests DROP CONSTRAINT %I', v_con);
  END IF;
END $$;

ALTER TABLE public.merchant_onboarding_requests
  ADD CONSTRAINT chk_onboarding_status
  CHECK (status IN ('PENDING','UNDER_REVIEW','INFO_REQUESTED','APPROVED','REJECTED'));

-- 3. Admin RPC: paginated merchant list with financial & ops aggregates
CREATE OR REPLACE FUNCTION public.admin_list_merchants(
  p_search TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_area_id TEXT DEFAULT NULL,
  p_limit INT DEFAULT 25,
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
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      m.id,
      m.name,
      m.public_display_label,
      COALESCE(m.owner_name, '') AS owner_name,
      m.description,
      m.address,
      m.lat,
      m.lng,
      m.max_delivery_radius_km,
      m.avg_prep_minutes,
      m.is_active,
      m.is_open_now,
      m.status,
      m.default_delivery_fee_pkr,
      m.commission_rate_bps,
      m.commission_notes,
      m.opening_time_label,
      m.closing_time_label,
      m.logo_url,
      m.cover_image_url,
      COALESCE(cfg.contact_phone, '') AS contact_phone,
      COALESCE(cfg.base_delivery_expense_pkr, 60) AS base_delivery_expense_pkr,
      COALESCE(cfg.extra_per_km_expense_pkr, 15) AS extra_per_km_expense_pkr,
      COALESCE(cfg.variable_ops_cost_pkr, 10) AS variable_ops_cost_pkr,
      COALESCE(
        (SELECT jsonb_agg(dam.area_id) FROM public.delivery_area_merchants dam WHERE dam.merchant_id = m.id AND dam.is_active = TRUE),
        '[]'::jsonb
      ) AS area_ids,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.merchant_id = m.id AND o.status IN ('PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY')) AS active_orders_count,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.merchant_id = m.id AND o.status = 'DELIVERED') AS delivered_orders_count,
      (SELECT COALESCE(SUM(o.subtotal_pkr), 0)::BIGINT FROM public.orders o WHERE o.merchant_id = m.id AND o.status = 'DELIVERED') AS total_gmv_pkr,
      (SELECT COALESCE(SUM(c.gross_product_contribution_pkr - c.bfc_promo_subsidy_pkr), 0)::BIGINT FROM public.commission_records c WHERE c.merchant_id = m.id AND c.status = 'FINALIZED') AS total_commission_pkr,
      (SELECT COALESCE(SUM(c.total_supply_cost_pkr - c.merchant_promo_share_pkr), 0)::BIGINT FROM public.commission_records c LEFT JOIN public.payments p ON p.order_id = c.order_id WHERE c.merchant_id = m.id AND c.status = 'FINALIZED' AND COALESCE(p.status, 'PENDING') <> 'SETTLED_WITH_MERCHANT') AS outstanding_settlement_pkr,
      (SELECT COUNT(*)::INT FROM public.complaints cp WHERE cp.merchant_id = m.id AND cp.status IN ('OPEN','IN_REVIEW','ESCALATED')) AS open_complaints_count,
      (SELECT p.email FROM public.profiles p WHERE p.merchant_id = m.id AND p.role = 'MERCHANT' LIMIT 1) AS owner_email
    FROM public.merchants m
    LEFT JOIN public.merchant_private_configs cfg ON cfg.merchant_id = m.id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR m.status = v_status)
      AND (
        v_search IS NULL
        OR m.name ILIKE '%' || v_search || '%'
        OR m.public_display_label ILIKE '%' || v_search || '%'
        OR COALESCE(m.owner_name, '') ILIKE '%' || v_search || '%'
        OR COALESCE(cfg.contact_phone, '') ILIKE '%' || v_search || '%'
      )
      AND (
        v_area IS NULL OR v_area = 'ALL'
        OR EXISTS (
          SELECT 1 FROM public.delivery_area_merchants dam
          WHERE dam.merchant_id = m.id AND dam.area_id = v_area AND dam.is_active = TRUE
        )
      )
    ORDER BY m.created_at DESC, m.name ASC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_merchants(TEXT, TEXT, TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchants(TEXT, TEXT, TEXT, INT, INT) TO authenticated;

-- 4. Admin RPC: edit merchant profile, location, hours, commission & coverage
CREATE OR REPLACE FUNCTION public.admin_update_merchant(
  p_merchant_id TEXT,
  p_name TEXT,
  p_public_display_label TEXT,
  p_owner_name TEXT,
  p_description TEXT,
  p_address TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_max_radius_km DOUBLE PRECISION,
  p_avg_prep_minutes INT,
  p_contact_phone TEXT,
  p_default_delivery_fee_pkr INT,
  p_commission_rate_bps INT,
  p_commission_notes TEXT,
  p_opening_time_label TEXT,
  p_closing_time_label TEXT,
  p_area_ids TEXT[],
  p_reason TEXT DEFAULT 'Admin merchant profile update'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_before JSONB;
  v_area_id TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'INVALID_COORDINATES';
  END IF;
  IF p_commission_rate_bps NOT BETWEEN 0 AND 10000 THEN
    RAISE EXCEPTION 'INVALID_COMMISSION_RATE';
  END IF;

  SELECT to_jsonb(m) INTO v_before FROM public.merchants m WHERE id = p_merchant_id FOR UPDATE;
  IF v_before IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  UPDATE public.merchants SET
    name = TRIM(p_name),
    public_display_label = TRIM(p_public_display_label),
    owner_name = NULLIF(TRIM(COALESCE(p_owner_name, '')), ''),
    description = COALESCE(TRIM(p_description), ''),
    address = TRIM(p_address),
    lat = p_lat,
    lng = p_lng,
    max_delivery_radius_km = GREATEST(p_max_radius_km, 0.5),
    avg_prep_minutes = GREATEST(p_avg_prep_minutes, 5),
    default_delivery_fee_pkr = GREATEST(p_default_delivery_fee_pkr, 0),
    commission_rate_bps = p_commission_rate_bps,
    commission_notes = COALESCE(TRIM(p_commission_notes), ''),
    opening_time_label = COALESCE(NULLIF(TRIM(p_opening_time_label), ''), opening_time_label),
    closing_time_label = COALESCE(NULLIF(TRIM(p_closing_time_label), ''), closing_time_label),
    updated_at = NOW()
  WHERE id = p_merchant_id;

  INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
  VALUES (p_merchant_id, TRIM(COALESCE(p_contact_phone, '')))
  ON CONFLICT (merchant_id) DO UPDATE SET
    contact_phone = EXCLUDED.contact_phone,
    updated_at = NOW();

  -- Sync delivery area coverage
  IF p_area_ids IS NOT NULL THEN
    UPDATE public.delivery_area_merchants
    SET is_active = FALSE
    WHERE merchant_id = p_merchant_id;

    FOREACH v_area_id IN ARRAY p_area_ids
    LOOP
      IF EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = v_area_id) THEN
        INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active)
        VALUES (v_area_id, p_merchant_id, TRUE)
        ON CONFLICT (area_id, merchant_id) DO UPDATE SET is_active = TRUE;
      END IF;
    END LOOP;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'UPDATE_MERCHANT', 'merchants', p_merchant_id,
    v_before,
    jsonb_build_object(
      'name', p_name, 'commission_rate_bps', p_commission_rate_bps,
      'default_delivery_fee_pkr', p_default_delivery_fee_pkr, 'areas', p_area_ids
    ),
    p_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_merchant(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT, TEXT, INT, INT, TEXT, TEXT, TEXT, TEXT[], TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_merchant(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT, TEXT, INT, INT, TEXT, TEXT, TEXT, TEXT[], TEXT) TO authenticated;

-- 5. Admin RPC: activate / suspend / deactivate (archive) merchant safely
CREATE OR REPLACE FUNCTION public.admin_set_merchant_status(
  p_merchant_id TEXT,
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
  v_old_status TEXT;
  v_active_orders INT;
  v_unsettled_pkr BIGINT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_target NOT IN ('ACTIVE','SUSPENDED','DEACTIVATED') THEN
    RAISE EXCEPTION 'INVALID_MERCHANT_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT status INTO v_old_status FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_old_status IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  -- Safety check before archival/deactivation: never destroy/abandon active ops or balances
  IF v_target = 'DEACTIVATED' THEN
    SELECT COUNT(*)::INT INTO v_active_orders
    FROM public.orders
    WHERE merchant_id = p_merchant_id
      AND status IN ('PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY');

    SELECT COALESCE(SUM(c.total_supply_cost_pkr - c.merchant_promo_share_pkr), 0)::BIGINT INTO v_unsettled_pkr
    FROM public.commission_records c
    LEFT JOIN public.payments p ON p.order_id = c.order_id
    WHERE c.merchant_id = p_merchant_id
      AND c.status = 'FINALIZED'
      AND COALESCE(p.status, 'PENDING') <> 'SETTLED_WITH_MERCHANT';

    IF v_active_orders > 0 THEN
      RAISE EXCEPTION 'MERCHANT_HAS_ACTIVE_ORDERS: % active order(s) must finish first', v_active_orders;
    END IF;
    IF v_unsettled_pkr > 0 THEN
      RAISE EXCEPTION 'MERCHANT_HAS_OUTSTANDING_SETTLEMENT: Rs. % unsettled', v_unsettled_pkr;
    END IF;
  END IF;

  UPDATE public.merchants SET
    status = v_target,
    is_active = (v_target = 'ACTIVE'),
    is_open_now = CASE WHEN v_target = 'ACTIVE' THEN is_open_now ELSE FALSE END,
    deactivated_reason = CASE WHEN v_target = 'ACTIVE' THEN NULL ELSE v_reason END,
    deactivated_at = CASE WHEN v_target = 'DEACTIVATED' THEN NOW() ELSE NULL END,
    updated_at = NOW()
  WHERE id = p_merchant_id;

  -- Sync linked merchant profile status so suspended/archived kitchens cannot act
  UPDATE public.profiles SET
    status = CASE WHEN v_target = 'ACTIVE' THEN 'ACTIVE' ELSE 'SUSPENDED' END,
    updated_at = NOW()
  WHERE merchant_id = p_merchant_id AND role = 'MERCHANT';

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    'SET_MERCHANT_STATUS_' || v_target,
    'merchants', p_merchant_id,
    jsonb_build_object('status', v_old_status),
    jsonb_build_object('status', v_target),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_merchant_status(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_status(TEXT, TEXT, TEXT) TO authenticated;

-- 6. Admin RPC: merchant detail stats & recent order history
CREATE OR REPLACE FUNCTION public.admin_get_merchant_detail_stats(p_merchant_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_recent_orders JSONB;
  v_complaints JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_recent_orders
  FROM (
    SELECT
      o.id AS order_uuid, o.order_code, o.customer_name, o.merchant_display_label,
      o.status, o.payment_status, o.total_pkr,
      to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.orders o
    WHERE o.merchant_id = p_merchant_id
    ORDER BY o.created_at DESC
    LIMIT 15
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_complaints
  FROM (
    SELECT
      c.id, COALESCE(c.order_code, 'General') AS order_code,
      c.subject, c.severity, c.status,
      to_char(c.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.complaints c
    WHERE c.merchant_id = p_merchant_id
    ORDER BY c.created_at DESC
    LIMIT 10
  ) t;

  RETURN jsonb_build_object(
    'recent_orders', v_recent_orders,
    'complaints', v_complaints
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_merchant_detail_stats(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_merchant_detail_stats(TEXT) TO authenticated;

-- 7. Admin RPC: review merchant onboarding applications (with history + audit)
CREATE OR REPLACE FUNCTION public.admin_review_onboarding_request(
  p_request_id UUID,
  p_decision TEXT,
  p_admin_notes TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_req RECORD;
  v_dec TEXT := UPPER(TRIM(COALESCE(p_decision, '')));
  v_notes TEXT := TRIM(COALESCE(p_admin_notes, ''));
  v_next_status TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  v_next_status := CASE v_dec
    WHEN 'APPROVE' THEN 'APPROVED'
    WHEN 'REJECT' THEN 'REJECTED'
    WHEN 'REQUEST_INFO' THEN 'INFO_REQUESTED'
    ELSE NULL
  END;
  IF v_next_status IS NULL THEN RAISE EXCEPTION 'INVALID_DECISION'; END IF;
  IF v_next_status IN ('REJECTED','INFO_REQUESTED') AND char_length(v_notes) < 3 THEN
    RAISE EXCEPTION 'NOTES_REQUIRED';
  END IF;

  SELECT * INTO v_req FROM public.merchant_onboarding_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'REQUEST_NOT_FOUND'; END IF;

  UPDATE public.merchant_onboarding_requests SET
    status = v_next_status,
    admin_notes = NULLIF(v_notes, ''),
    reviewed_by_uid = auth.uid(),
    reviewed_at = NOW(),
    approval_history = approval_history || jsonb_build_array(
      jsonb_build_object('decision', v_next_status, 'notes', v_notes, 'by_uid', auth.uid(), 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_request_id;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body)
  VALUES (
    v_req.applicant_uid, 'CUSTOMER', 'SYSTEM',
    'Partner Application: ' || REPLACE(v_next_status, '_', ' '),
    COALESCE(NULLIF(v_notes, ''), 'Your application for ' || v_req.kitchen_name || ' has been updated.')
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    'REVIEW_ONBOARDING_' || v_next_status,
    'merchant_onboarding_requests', p_request_id::TEXT,
    jsonb_build_object('status', v_req.status),
    jsonb_build_object('status', v_next_status, 'kitchen_name', v_req.kitchen_name),
    v_notes
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_onboarding_request(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_onboarding_request(UUID, TEXT, TEXT) TO authenticated;
