-- ============================================================================
-- BFC (BFCpak.com) — Migration 016: Combined Phase 15 & Private Customer
-- Reviews Security Hardening, Complete Deal Checkout, Snapshots & Refunds
--
-- Apply AFTER 001–015. Safe for clean installs (001–016) and upgrades
-- (014 -> 015 [patched] -> 016).
--
-- DO NOT deploy to production without explicit authorization.
-- ============================================================================

BEGIN;

-- ============================================================================
-- STAGE 1 — NOTIFICATION CONSTRAINTS, RESILIENT EMITTER & SCHEMA EXTENSIONS
-- ============================================================================

-- 1a. Complete merged CHECK constraints across Migrations 013, 014, 015 & ORDER_PLACED
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'notifications_type_check' AND conrelid = 'public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications DROP CONSTRAINT notifications_type_check;
  END IF;
  ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_type_check
    CHECK (type IN (
      'ORDER_UPDATE','NEW_ORDER','NEW_DISPATCHED_ORDER','ORDER_PLACED','PAYMENT_VERIFIED',
      'ADMIN_ALERT','RIDER_OFFER','OFFER_PROMO','PRICE_APPROVAL',
      'DEAL_APPROVAL','PLATFORM_PRICING','CUSTOMER_REVIEW',
      'MERCHANT_INSTRUCTION','REVIEW_STATUS_UPDATE','SYSTEM'
    ));

  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'notifications_category_check' AND conrelid = 'public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications DROP CONSTRAINT notifications_category_check;
  END IF;
  ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_category_check
    CHECK (category IN (
      'NEW_ORDER','PAYMENT_VERIFIED','ORDER_DISPATCHED','ORDER_ACCEPTED',
      'ORDER_REJECTED','UNACKNOWLEDGED_ESCALATION','AVAILABILITY_HOLD',
      'REASSIGNMENT','RIDER_OFFER','ORDER_UPDATE','PRICE_APPROVAL',
      'DEAL_APPROVAL','DEAL_STATUS','PLATFORM_PRICING',
      'CUSTOMER_REVIEW','MERCHANT_INSTRUCTION','REVIEW_STATUS_UPDATE','SYSTEM'
    ));
END $$;

-- 1b. Make _emit_bfc_notification non-fatal to commercial transactions while
--     preserving full CHECK constraint enforcement and warning logs.
CREATE OR REPLACE FUNCTION public._emit_bfc_notification(
  p_recipient_uid UUID,
  p_role TEXT,
  p_type TEXT,
  p_category TEXT,
  p_priority TEXT,
  p_title TEXT,
  p_body TEXT,
  p_related_order_id UUID DEFAULT NULL,
  p_related_offer_id TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_action_payload JSONB DEFAULT '{}'::jsonb,
  p_event_key TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id UUID;
BEGIN
  IF p_recipient_uid IS NULL THEN
    RETURN NULL;
  END IF;

  BEGIN
    INSERT INTO public.notifications (
      recipient_uid, role, type, category, merchant_id, priority,
      title, body, related_order_id, related_offer_id, action_payload, event_key
    ) VALUES (
      p_recipient_uid,
      COALESCE(NULLIF(UPPER(TRIM(p_role)), ''), 'CUSTOMER'),
      p_type,
      p_category,
      p_merchant_id,
      COALESCE(NULLIF(UPPER(TRIM(p_priority)), ''), 'NORMAL'),
      p_title,
      p_body,
      p_related_order_id,
      p_related_offer_id,
      COALESCE(p_action_payload, '{}'::jsonb),
      NULLIF(TRIM(COALESCE(p_event_key, '')), '')
    )
    ON CONFLICT (event_key, recipient_uid) WHERE event_key IS NOT NULL DO NOTHING
    RETURNING id INTO v_id;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'BFC notification emit skipped (type=%, category=%): %', p_type, p_category, SQLERRM;
    RETURN NULL;
  END;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public._emit_bfc_notification(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, TEXT, TEXT, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

-- 1c. Extend payment & order statuses with explicit REFUND_PENDING (never auto-REFUNDED)
ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_payment_status_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_payment_status_check
  CHECK (payment_status IN (
    'PENDING','AWAITING_PAYMENT','PAYMENT_VERIFIED','PARTIAL',
    'COLLECTED','SETTLED','FAILED','DISPUTED','REFUND_PENDING','REFUNDED','CANCELLED'
  ));

ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_status_check;
ALTER TABLE public.payments
  ADD CONSTRAINT payments_status_check
  CHECK (status IN (
    'PENDING','AWAITING_PAYMENT','PENDING_VERIFICATION','VERIFICATION_REJECTED',
    'PREPAID_VERIFIED','COLLECTED_BY_RIDER','PARTIAL_COLLECTION','FAILED_COLLECTION',
    'SETTLED_WITH_MERCHANT','DISPUTED','REFUND_PENDING','REFUNDED','CANCELLED'
  ));

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS refund_amount_pkr INT NULL CHECK (refund_amount_pkr IS NULL OR refund_amount_pkr >= 0),
  ADD COLUMN IF NOT EXISTS refund_reason TEXT NULL,
  ADD COLUMN IF NOT EXISTS refund_requested_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS refunded_by_uid UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL;

-- 1d. Track atomic deal stock reservation & one-time restoration on order_items
ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS deal_stock_reserved BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS deal_stock_restored BOOLEAN NOT NULL DEFAULT FALSE;

-- 1e. Prevent duplicate transaction references across active/verified prepaid orders
CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_unique_verified_txn_ref
  ON public.payments (UPPER(TRIM(transaction_reference)))
  WHERE transaction_reference IS NOT NULL
    AND TRIM(transaction_reference) <> ''
    AND status IN ('PREPAID_VERIFIED','SETTLED_WITH_MERCHANT','REFUND_PENDING','REFUNDED');

CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_unique_active_submitted_ref
  ON public.payments (UPPER(TRIM(submitted_txn_ref)))
  WHERE submitted_txn_ref IS NOT NULL
    AND TRIM(submitted_txn_ref) <> ''
    AND status IN ('PENDING_VERIFICATION','PREPAID_VERIFIED','SETTLED_WITH_MERCHANT','REFUND_PENDING','REFUNDED');

-- ============================================================================
-- STAGE 1B — CONFIDENTIAL MERCHANT CHARGE PROTECTION & BOUNDARY FIX
-- ============================================================================

-- Internal helper for SECURITY DEFINER backend RPCs (NEVER callable by clients)
CREATE OR REPLACE FUNCTION public._get_effective_merchant_platform_charge_percent_internal(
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
    SELECT ROUND((value ->> 'markup_percent')::NUMERIC, 2) INTO v_pct
    FROM public.app_settings
    WHERE key = 'platform_markup_config';
  END IF;

  RETURN COALESCE(v_pct, 15.00);
END;
$$;
REVOKE ALL ON FUNCTION public._get_effective_merchant_platform_charge_percent_internal(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;

-- Public RPC strictly authorized to Super Admin or the owning merchant ONLY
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
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  IF NOT (
    public.is_super_admin()
    OR (
      public.current_user_role() = 'MERCHANT'
      AND public.current_merchant_id() = TRIM(COALESCE(p_merchant_id, ''))
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN_MERCHANT_CHARGE_ACCESS';
  END IF;

  RETURN public._get_effective_merchant_platform_charge_percent_internal(TRIM(p_merchant_id), p_at);
END;
$$;
REVOKE ALL ON FUNCTION public.get_effective_merchant_platform_charge_percent(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_effective_merchant_platform_charge_percent(TEXT, TIMESTAMPTZ) TO authenticated;

-- Add explicit SET search_path = public to overlap guard trigger function
CREATE OR REPLACE FUNCTION public._guard_merchant_charge_no_overlap()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF NEW.effective_to IS NOT NULL AND NEW.effective_to <= NEW.effective_from THEN
    RAISE EXCEPTION 'INVALID_EFFECTIVE_PERIOD';
  END IF;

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

-- Fix zero-length/negative effective_to CHECK violation when backdating/same-timestamp updating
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
  PERFORM 1 FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;
  IF v_new_pct IS NULL OR v_new_pct < 0 OR v_new_pct > 200 THEN RAISE EXCEPTION 'INVALID_MARKUP_PERCENT'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT COALESCE(email, '') INTO v_email FROM public.profiles WHERE id = v_uid;

  SELECT * INTO v_old FROM public.merchant_platform_charges
  WHERE merchant_id = p_merchant_id AND is_active = TRUE
  ORDER BY effective_from DESC, version DESC
  LIMIT 1 FOR UPDATE;

  IF FOUND THEN
    v_old_pct := v_old.charge_percent;
    v_old_ver := v_old.version;
    v_new_ver := v_old_ver + 1;
  END IF;

  -- Safely deactivate any active window starting at or after v_eff (avoids effective_to = effective_from CHECK error!)
  UPDATE public.merchant_platform_charges
  SET is_active = FALSE
  WHERE merchant_id = p_merchant_id
    AND is_active = TRUE
    AND effective_from >= v_eff;

  -- Safely truncate any active window that strictly precedes v_eff and overlaps v_eff
  UPDATE public.merchant_platform_charges
  SET effective_to = v_eff
  WHERE merchant_id = p_merchant_id
    AND is_active = TRUE
    AND effective_from < v_eff
    AND (effective_to IS NULL OR effective_to > v_eff);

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

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'charge_percent', v_new_pct, 'version', v_new_ver, 'effective_from', v_eff);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_merchant_platform_charge(TEXT, NUMERIC, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_merchant_platform_charge(TEXT, NUMERIC, TEXT, TIMESTAMPTZ) TO authenticated;

-- Update admin_list_merchant_platform_charges to use internal helper cleanly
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
      public._get_effective_merchant_platform_charge_percent_internal(m.id, NOW()) AS effective_charge_percent,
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

-- ============================================================================
-- STAGE 1C — PAYMENT PROOF, VERIFICATION & REJECTION SECURITY HARDENING
-- ============================================================================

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
  IF v_provider NOT IN ('JAZZCASH','EASYPAISA','NAYAPAY') THEN RAISE EXCEPTION 'INVALID_PAYMENT_PROVIDER'; END IF;
  IF char_length(v_ref) < 4 OR char_length(v_ref) > 80 THEN RAISE EXCEPTION 'TRANSACTION_REF_REQUIRED'; END IF;

  -- Strictly validate storage path ownership & existence when evidence path is provided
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

  -- Reject duplicate transaction references already used by any other order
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
  IF v_order.payment_method <> 'PREPAID' THEN RAISE EXCEPTION 'ORDER_NOT_PREPAID'; END IF;
  IF v_order.status IN ('CANCELLED','REJECTED','DELIVERED') THEN RAISE EXCEPTION 'ORDER_NOT_REJECTABLE'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED','REFUND_PENDING','REFUNDED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;
  IF v_pay.status <> 'PENDING_VERIFICATION' THEN
    RAISE EXCEPTION 'PAYMENT_NOT_PENDING_VERIFICATION';
  END IF;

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
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
    'PAY_REJECT:' || p_order_id::TEXT || ':' || gen_random_uuid()::TEXT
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
-- STAGE 2 — COMPLETE DEAL-AWARE MERCHANT SELECTION, CHECKOUT, SNAPSHOTS,
--           DELIVERY PRICING, DISPATCH REVALIDATION, CANCELLATION & FINANCE
-- ============================================================================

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
  v_size TEXT;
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

  -- Strictly validate & price every line item from DB (never trust client prices!)
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)));
    v_size := COALESCE(UPPER(v_item ->> 'size'), 'STANDARD');
    v_is_merchant_deal := COALESCE((v_item ->> 'is_merchant_deal')::BOOLEAN, FALSE);
    v_deal_id := NULLIF(TRIM(COALESCE(v_item ->> 'deal_id', '')), '');

    IF v_is_merchant_deal OR v_deal_id IS NOT NULL THEN
      IF v_deal_id IS NULL THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'DEAL_NOT_FOUND');
      END IF;

      SELECT * INTO v_deal FROM public.merchant_deals
      WHERE id = v_deal_id;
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

      -- Single order = single merchant rule: reject deals from two different merchants
      IF v_first_deal_merchant_id IS NOT NULL AND v_first_deal_merchant_id <> v_deal.merchant_id THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'MIXED_MERCHANT_DEALS_NOT_ALLOWED');
      END IF;
      v_first_deal_merchant_id := v_deal.merchant_id;

      SELECT di.product_id INTO v_first_deal_item_prod
      FROM public.merchant_deal_items di
      WHERE di.deal_id = v_deal.id
      LIMIT 1;

      -- Approved merchant deal snapshot (NO double markup!)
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

      v_subtotal := v_subtotal + (v_unit_retail * v_qty);
      v_item_lines := v_item_lines || jsonb_build_array(jsonb_build_object(
        'product_id', v_prod.id,
        'name', v_prod.name,
        'image_key', v_prod.image_key,
        'size', v_size,
        'size_label', CASE v_size WHEN 'HALF' THEN 'Half' WHEN 'FULL' THEN 'Full' ELSE 'Standard' END,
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
        ELSE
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

  -- Evaluate merchant-scoped delivery pricing rule (route distance stays NULL when unconfigured; never faked with Haversine!)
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

-- validate_checkout: preserves merchant-scoped delivery pricing rules and strips ALL internal fields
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
    IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
    v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
    v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  END IF;

  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := (v_res ->> 'delivery_fee_pkr')::INT;
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(0, v_subtotal + v_delivery - v_total_disc);
  v_prep := COALESCE((v_res -> 'winner' ->> 'avg_prep_minutes')::INT, 25);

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
    'delivery_distance_status', v_res ->> 'delivery_distance_status',
    'delivery_route_distance_km', v_res -> 'delivery_route_distance_km',
    'delivery_free_radius_km', v_res -> 'delivery_free_radius_km',
    'delivery_chargeable_km', v_res -> 'delivery_chargeable_km',
    'delivery_rate_per_km_pkr', v_res -> 'delivery_rate_per_km_pkr',
    'delivery_pricing_rule_id', v_res ->> 'delivery_pricing_rule_id',
    'delivery_pricing_rule_version', v_res -> 'delivery_pricing_rule_version',
    'delivery_pricing_message', v_res ->> 'delivery_pricing_message'
  );
END;
$$;
REVOKE ALL ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT, TEXT) TO authenticated;

-- place_prepaid_order: atomic deal stock reservation + complete immutable snapshots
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

  -- Atomically reserve deal stock BEFORE inserting order (prevents concurrent overselling!)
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
    v_subtotal, v_delivery, v_total_disc, v_final_total,
    NULLIF(TRIM(COALESCE(p_promo_code, '')), ''),
    NULLIF(v_reward_res ->> 'reward_code', ''),
    v_reward_disc,
    'AWAITING_PAYMENT',
    jsonb_build_array(jsonb_build_object('status', 'AWAITING_PAYMENT', 'at', NOW())),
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
      image_key_snapshot, size, size_label_snapshot, quantity,
      unit_retail_price_pkr, line_retail_total_pkr, is_offer_bundle, offer_id,
      merchant_base_unit_pkr, applied_markup_percent, markup_unit_pkr,
      customer_unit_decimal_pkr, deal_id, is_merchant_deal,
      deal_stock_reserved, deal_stock_restored
    ) VALUES (
      v_order_id, v_uid, v_winner ->> 'merchant_id',
      v_item ->> 'product_id', v_item ->> 'name', v_item ->> 'image_key',
      v_item ->> 'size', v_item ->> 'size_label', (v_item ->> 'quantity')::INT,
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
    'Pay Rs. ' || v_final_total || '. Your order will be sent to the partner kitchen after payment verification and approval.',
    v_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', v_order_id, 'order_code', v_order_code),
    NULL
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'NEW_ORDER', 'NEW_ORDER', 'HIGH',
      'New Prepaid Order: ' || v_order_code,
      'Rs. ' || v_final_total || ' • ' || v_profile.full_name || ' (' || (v_res ->> 'area_name') || ') • Awaiting payment',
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

-- place_cod_order: atomic deal stock reservation + complete immutable snapshots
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
      image_key_snapshot, size, size_label_snapshot, quantity,
      unit_retail_price_pkr, line_retail_total_pkr, is_offer_bundle, offer_id,
      merchant_base_unit_pkr, applied_markup_percent, markup_unit_pkr,
      customer_unit_decimal_pkr, deal_id, is_merchant_deal,
      deal_stock_reserved, deal_stock_restored
    ) VALUES (
      v_order_id, v_uid, v_winner ->> 'merchant_id',
      v_item ->> 'product_id', v_item ->> 'name', v_item ->> 'image_key',
      v_item ->> 'size', v_item ->> 'size_label', (v_item ->> 'quantity')::INT,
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

-- admin_approve_and_dispatch_order: deal-safe reassignment + immutable pricing snapshots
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
  IF v_order.payment_method = 'PREPAID' AND v_order.payment_status <> 'PAYMENT_VERIFIED' THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.order_items oi
    WHERE oi.order_id = p_order_id AND COALESCE(oi.is_merchant_deal, FALSE) = TRUE
  ) INTO v_has_deals;

  -- Verify every deal item belongs strictly to the order's owning merchant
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
      -- Deal orders are strictly bound to their owning merchant; NEVER reassign them to another kitchen.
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

      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
      VALUES (
        auth.uid(), 'SUPER_ADMIN', 'APPROVE_DISPATCH_AVAILABILITY_HOLD', 'orders', p_order_id::TEXT,
        jsonb_build_object('merchant_id', v_order.merchant_id, 'status', v_order.status),
        jsonb_build_object('availability_hold_reason', v_hold_reason, 'next_available_at', v_res -> 'next_available_at'),
        COALESCE(NULLIF(TRIM(p_notes), ''), 'No eligible open merchant at dispatch')
      );

      RETURN jsonb_build_object(
        'dispatched', FALSE,
        'reassigned', FALSE,
        'status', 'AWAITING_ADMIN_APPROVAL',
        'availability_hold_reason', v_hold_reason,
        'next_available_at', v_res -> 'next_available_at',
        'message', 'Order held: no open kitchen is currently available in this area.'
      );
    END IF;

    -- Reassign merchant ownership WITHOUT overwriting immutable customer pricing/delivery snapshots
    v_winner := v_res -> 'winner';
    v_runner := v_res -> 'runner_up';
    v_target_merchant_id := v_winner ->> 'merchant_id';
    v_target_label := v_winner ->> 'public_display_label';
    v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
    v_reassigned := TRUE;

    SELECT * INTO v_old_comm FROM public.commission_records WHERE order_id = p_order_id;

    UPDATE public.order_items
    SET merchant_id = v_target_merchant_id
    WHERE order_id = p_order_id;

    UPDATE public.payments
    SET merchant_id = v_target_merchant_id, updated_at = NOW()
    WHERE order_id = p_order_id;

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

  IF v_reassigned THEN
    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'SYSTEM', 'REASSIGNMENT', 'HIGH',
        'Order Reassigned & Dispatched: ' || v_order.order_code,
        'Reassigned from ' || v_order.merchant_id || ' to ' || v_target_merchant_id || ' because original kitchen was unavailable.',
        p_order_id, NULL, v_target_merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
        'REASSIGN:' || p_order_id::TEXT || ':' || v_target_merchant_id
      );
    END LOOP;
  END IF;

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

-- admin_update_order_status: one-time deal stock restoration + REFUND_PENDING for cancelled verified prepaid orders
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
      -- Preserve verification history & mark REFUND_PENDING (never auto-mark REFUNDED!)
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

    -- Restore reserved merchant deal stock EXACTLY ONCE per order line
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

    -- Intentionally DO NOT auto-mark COD payments as COLLECTED_BY_RIDER!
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

-- admin_get_financial_breakdown: exclude CANCELLED commission records & report refund_pending honestly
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
  v_refund_pending NUMERIC(12,2) := 0;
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
    AND c.status NOT IN ('CANCELLED','REVERSED');

  SELECT COALESCE(SUM(p.amount_collected_pkr), 0)
  INTO v_cod_collected
  FROM public.payments p
  WHERE p.method = 'COD'
    AND p.status IN ('COLLECTED_BY_RIDER','RECONCILED','SETTLED_WITH_MERCHANT')
    AND p.created_at BETWEEN p_start AND p_end;

  SELECT COALESCE(SUM(COALESCE(p.refund_amount_pkr, p.amount_expected_pkr)), 0)
  INTO v_refunds
  FROM public.payments p
  WHERE p.status = 'REFUNDED'
    AND p.created_at BETWEEN p_start AND p_end;

  SELECT COALESCE(SUM(COALESCE(p.refund_amount_pkr, p.amount_expected_pkr)), 0)
  INTO v_refund_pending
  FROM public.payments p
  WHERE p.status = 'REFUND_PENDING'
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
    'refund_pending_pkr', ROUND(v_refund_pending, 2),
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

-- Update admin_review_supply_price, admin_list_deals & admin_review_deal:
-- use internal merchant charge lookup + UUID event keys (no same-second collision!)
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
    v_markup_pct := public._get_effective_merchant_platform_charge_percent_internal(p_merchant_id, NOW());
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
    ) VALUES (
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
      'PRICE_REV:' || p_merchant_id || ':' || p_product_id || ':' || gen_random_uuid()::TEXT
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
    v_markup_pct := public._get_effective_merchant_platform_charge_percent_internal(v_deal.merchant_id, NOW());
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
      jsonb_build_object('screen', 'MERCHANT_DASHBOARD', 'deal_id', p_deal_id, 'approved', p_approve),
      'DEAL_REV:' || p_deal_id || ':' || gen_random_uuid()::TEXT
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

-- ============================================================================
-- STAGE 3 — IMMUTABLE FINANCIAL HISTORY & REMOVE DIRECT WRITE BYPASSES
-- ============================================================================

CREATE OR REPLACE FUNCTION public._prevent_financial_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'FINANCIAL_HISTORY_IMMUTABLE';
END;
$$;

DROP TRIGGER IF EXISTS trg_platform_pricing_history_immutable ON public.platform_pricing_history;
CREATE TRIGGER trg_platform_pricing_history_immutable
  BEFORE UPDATE OR DELETE ON public.platform_pricing_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_financial_history_mutation();

DROP TRIGGER IF EXISTS trg_merchant_deal_history_immutable ON public.merchant_deal_history;
CREATE TRIGGER trg_merchant_deal_history_immutable
  BEFORE UPDATE OR DELETE ON public.merchant_deal_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_financial_history_mutation();

DROP TRIGGER IF EXISTS trg_delivery_pricing_history_immutable ON public.delivery_pricing_history;
CREATE TRIGGER trg_delivery_pricing_history_immutable
  BEFORE UPDATE OR DELETE ON public.delivery_pricing_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_financial_history_mutation();

DROP TRIGGER IF EXISTS trg_platform_payment_account_history_immutable ON public.platform_payment_account_history;
CREATE TRIGGER trg_platform_payment_account_history_immutable
  BEFORE UPDATE OR DELETE ON public.platform_payment_account_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_financial_history_mutation();

DROP TRIGGER IF EXISTS trg_merchant_platform_charge_history_immutable ON public.merchant_platform_charge_history;
CREATE TRIGGER trg_merchant_platform_charge_history_immutable
  BEFORE UPDATE OR DELETE ON public.merchant_platform_charge_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_financial_history_mutation();

REVOKE UPDATE, DELETE, TRUNCATE ON
  public.platform_pricing_history,
  public.merchant_deal_history,
  public.delivery_pricing_history,
  public.platform_payment_account_history,
  public.merchant_platform_charge_history,
  public.customer_review_status_history,
  public.customer_review_internal_notes,
  public.merchant_improvement_responses
FROM anon, authenticated;

-- Remove direct Super Admin table write policies that bypass audited RPCs
DROP POLICY IF EXISTS "ppa_admin_only_all" ON public.platform_payment_accounts;
DROP POLICY IF EXISTS "ppa_admin_select_only" ON public.platform_payment_accounts;
CREATE POLICY "ppa_admin_select_only" ON public.platform_payment_accounts
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

DROP POLICY IF EXISTS "mpc_admin_all" ON public.merchant_platform_charges;
DROP POLICY IF EXISTS "mpc_admin_select_only" ON public.merchant_platform_charges;
CREATE POLICY "mpc_admin_select_only" ON public.merchant_platform_charges
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

DROP POLICY IF EXISTS "reviews_admin_update" ON public.customer_reviews;
DROP POLICY IF EXISTS "review_internal_notes_admin_insert" ON public.customer_review_internal_notes;
DROP POLICY IF EXISTS "merchant_instructions_admin_write" ON public.merchant_improvement_instructions;
DROP POLICY IF EXISTS "merchant_instructions_admin_update" ON public.merchant_improvement_instructions;

-- ============================================================================
-- STAGE 4 — PUBLIC DEAL PRIVACY & PRIVATE CUSTOMER REVIEW HARDENING
-- ============================================================================

-- get_location_promotions: remove raw merchant_id from public response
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

-- get_public_deal_detail: enforce daily window, stock & merchant availability; omit raw merchant_id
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
  v_pkt_time TIME := (NOW() AT TIME ZONE 'Asia/Karachi')::TIME;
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
      AND (d.stock_limit IS NULL OR d.stock_redeemed < d.stock_limit)
      AND (
        d.daily_start_time IS NULL OR d.daily_end_time IS NULL
        OR (d.daily_start_time <= d.daily_end_time AND v_pkt_time BETWEEN d.daily_start_time AND d.daily_end_time)
        OR (d.daily_start_time > d.daily_end_time AND (v_pkt_time >= d.daily_start_time OR v_pkt_time <= d.daily_end_time))
      )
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

-- submit_customer_review: CUSTOMER role only, rate limiting, order state validation
CREATE OR REPLACE FUNCTION public.submit_customer_review(
  p_merchant_id TEXT,
  p_category TEXT,
  p_description TEXT,
  p_order_id UUID DEFAULT NULL,
  p_internal_score INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat TEXT := UPPER(TRIM(COALESCE(p_category, '')));
  v_desc TEXT := TRIM(COALESCE(p_description, ''));
  v_merchant RECORD;
  v_order RECORD;
  v_order_code TEXT := NULL;
  v_review_id UUID;
  v_admin RECORD;
  v_role TEXT;
  v_recent_count INT := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  SELECT role INTO v_role FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND OR v_role <> 'CUSTOMER' THEN
    RAISE EXCEPTION 'CUSTOMER_ONLY';
  END IF;

  IF v_cat NOT IN (
    'FOOD_QUALITY','SERVICE_BEHAVIOUR','PACKAGING',
    'DELIVERY_EXPERIENCE','OVERALL_EXPERIENCE','GENERAL_SUGGESTION'
  ) THEN
    RAISE EXCEPTION 'INVALID_REVIEW_CATEGORY';
  END IF;
  IF char_length(v_desc) < 5 OR char_length(v_desc) > 3000 THEN
    RAISE EXCEPTION 'REVIEW_DESCRIPTION_REQUIRED';
  END IF;
  IF p_internal_score IS NOT NULL AND (p_internal_score < 1 OR p_internal_score > 5) THEN
    RAISE EXCEPTION 'INVALID_EXPERIENCE_SCORE';
  END IF;

  SELECT id, name, public_display_label INTO v_merchant
  FROM public.merchants
  WHERE id = TRIM(COALESCE(p_merchant_id, '')) AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;

  -- Server-side rate limiting & anti-spam guard
  SELECT COUNT(*)::INT INTO v_recent_count
  FROM public.customer_reviews
  WHERE customer_id = v_uid
    AND created_at >= NOW() - INTERVAL '1 hour';
  IF v_recent_count >= 5 THEN
    RAISE EXCEPTION 'REVIEW_RATE_LIMIT_EXCEEDED';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.customer_reviews
    WHERE customer_id = v_uid
      AND merchant_id = v_merchant.id
      AND category = v_cat
      AND LOWER(TRIM(description)) = LOWER(v_desc)
      AND created_at >= NOW() - INTERVAL '10 minutes'
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_REVIEW_SUBMISSION';
  END IF;

  IF p_order_id IS NOT NULL THEN
    SELECT id, order_code, customer_id, merchant_id, status INTO v_order
    FROM public.orders
    WHERE id = p_order_id;
    IF NOT FOUND OR v_order.customer_id <> v_uid THEN
      RAISE EXCEPTION 'ORDER_NOT_OWNED_BY_CUSTOMER';
    END IF;
    IF v_order.merchant_id <> v_merchant.id THEN
      RAISE EXCEPTION 'ORDER_MERCHANT_MISMATCH';
    END IF;
    IF v_order.status IN ('CANCELLED','REJECTED','AWAITING_PAYMENT') THEN
      RAISE EXCEPTION 'ORDER_NOT_ELIGIBLE_FOR_REVIEW';
    END IF;
    v_order_code := v_order.order_code;
  END IF;

  INSERT INTO public.customer_reviews (
    customer_id, merchant_id, order_id, order_code,
    category, description, internal_experience_score, status
  ) VALUES (
    v_uid, v_merchant.id, p_order_id, v_order_code,
    v_cat, v_desc, p_internal_score, 'NEW'
  )
  RETURNING id INTO v_review_id;

  INSERT INTO public.customer_review_status_history (
    review_id, old_status, new_status, changed_by_uid, changed_by_role, reason
  ) VALUES (
    v_review_id, NULL, 'NEW', v_uid, 'CUSTOMER', 'Submitted by customer'
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    v_uid, 'CUSTOMER', 'CUSTOMER_REVIEW_SUBMITTED',
    'customer_reviews', v_review_id::TEXT,
    jsonb_build_object('merchant_id', v_merchant.id, 'category', v_cat, 'order_code', v_order_code, 'status', 'NEW'),
    'Private customer review submitted'
  );

  FOR v_admin IN
    SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      p_recipient_uid := v_admin.id,
      p_role := 'SUPER_ADMIN',
      p_type := 'CUSTOMER_REVIEW',
      p_category := 'CUSTOMER_REVIEW',
      p_priority := 'HIGH',
      p_title := 'New Private Customer Review',
      p_body := format('New feedback submitted for %s (%s). Open Customer Reviews to inspect.', v_merchant.name, v_cat),
      p_related_order_id := p_order_id,
      p_merchant_id := v_merchant.id,
      p_action_payload := jsonb_build_object('screen', 'ADMIN_CUSTOMER_REVIEWS', 'review_id', v_review_id),
      p_event_key := format('review_new_%s', v_review_id)
    );
  END LOOP;

  RETURN jsonb_build_object(
    'id', v_review_id,
    'status', 'NEW',
    'merchant_id', v_merchant.id,
    'order_code', v_order_code
  );
END;
$$;
REVOKE ALL ON FUNCTION public.submit_customer_review(TEXT, TEXT, TEXT, UUID, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_review(TEXT, TEXT, TEXT, UUID, INT) TO authenticated;

-- admin_update_customer_review_status: enforce strict valid state transitions + collision-resistant event key
CREATE OR REPLACE FUNCTION public.admin_update_customer_review_status(
  p_review_id UUID,
  p_new_status TEXT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_status TEXT := UPPER(TRIM(COALESCE(p_new_status, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_review RECORD;
  v_valid BOOLEAN := FALSE;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_status NOT IN ('NEW','UNDER_REVIEW','INSTRUCTION_ISSUED','MERCHANT_RESPONDED','RESOLVED','CLOSED') THEN
    RAISE EXCEPTION 'INVALID_REVIEW_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_review FROM public.customer_reviews WHERE id = p_review_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'REVIEW_NOT_FOUND';
  END IF;

  v_valid := CASE v_review.status
    WHEN 'NEW' THEN v_status IN ('UNDER_REVIEW','INSTRUCTION_ISSUED','RESOLVED','CLOSED')
    WHEN 'UNDER_REVIEW' THEN v_status IN ('INSTRUCTION_ISSUED','RESOLVED','CLOSED')
    WHEN 'INSTRUCTION_ISSUED' THEN v_status IN ('MERCHANT_RESPONDED','RESOLVED','CLOSED')
    WHEN 'MERCHANT_RESPONDED' THEN v_status IN ('RESOLVED','CLOSED')
    WHEN 'RESOLVED' THEN v_status IN ('CLOSED')
    WHEN 'CLOSED' THEN FALSE
    ELSE FALSE
  END;

  IF NOT v_valid THEN
    RAISE EXCEPTION 'INVALID_REVIEW_STATUS_TRANSITION';
  END IF;

  UPDATE public.customer_reviews
  SET status = v_status
  WHERE id = p_review_id;

  INSERT INTO public.customer_review_status_history (
    review_id, old_status, new_status, changed_by_uid, changed_by_role, reason
  ) VALUES (
    p_review_id, v_review.status, v_status, v_uid, 'SUPER_ADMIN', v_reason
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    v_uid, 'SUPER_ADMIN', 'CUSTOMER_REVIEW_STATUS_CHANGED',
    'customer_reviews', p_review_id::TEXT,
    jsonb_build_object('status', v_review.status),
    jsonb_build_object('status', v_status),
    v_reason
  );

  PERFORM public._emit_bfc_notification(
    p_recipient_uid := v_review.customer_id,
    p_role := 'CUSTOMER',
    p_type := 'REVIEW_STATUS_UPDATE',
    p_category := 'REVIEW_STATUS_UPDATE',
    p_priority := 'NORMAL',
    p_title := 'Feedback Status Updated',
    p_body := format('Your private feedback status is now %s.', replace(v_status, '_', ' ')),
    p_related_order_id := v_review.order_id,
    p_action_payload := jsonb_build_object('screen', 'CUSTOMER_REVIEWS', 'review_id', p_review_id),
    p_event_key := format('review_status_%s_%s_%s', p_review_id, v_status, gen_random_uuid())
  );

  RETURN jsonb_build_object('id', p_review_id, 'status', v_status);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_customer_review_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_customer_review_status(UUID, TEXT, TEXT) TO authenticated;

-- merchant_list_my_improvement_instructions: strip order_code so merchants cannot identify submitting customers
CREATE OR REPLACE FUNCTION public.merchant_list_my_improvement_instructions()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_role TEXT := public.current_user_role();
BEGIN
  IF v_role <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(
      jsonb_build_object(
        'id', i.id,
        'instruction_title', i.instruction_title,
        'instruction_body', i.instruction_body,
        'shared_feedback_excerpt', i.shared_feedback_excerpt,
        'category', r.category,
        'status', i.status,
        'issued_label', to_char(i.issued_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
        'updated_label', to_char(i.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
        'responses', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', mr.id,
              'response_status', mr.response_status,
              'corrective_action', mr.corrective_action,
              'responded_by_name', COALESCE(mp.full_name, 'Merchant'),
              'created_label', to_char(mr.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
            ) ORDER BY mr.created_at DESC
          )
          FROM public.merchant_improvement_responses mr
          LEFT JOIN public.profiles mp ON mp.id = mr.responded_by_uid
          WHERE mr.instruction_id = i.id AND mr.merchant_id = v_merchant_id
        ), '[]'::jsonb)
      ) ORDER BY i.issued_at DESC
    )
    FROM public.merchant_improvement_instructions i
    JOIN public.customer_reviews r ON r.id = i.review_id
    WHERE i.merchant_id = v_merchant_id
  ), '[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_list_my_improvement_instructions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_improvement_instructions() TO authenticated;

COMMIT;
