-- Approve & dispatch treats payment as received for now.
-- Extra prepaid verification stays in place for manual admin review.
-- Wallet icons only open JazzCash, Easypaisa, and NayaPay.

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
      o.id AS id,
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
  IF v_order.status NOT IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL') THEN
    RAISE EXCEPTION 'ORDER_NOT_AWAITING_APPROVAL';
  END IF;
  -- Additional prepaid verification remains available for manual admin review.
  -- IF COALESCE(v_order.unpaid_risk_flag, FALSE)
  --    OR (v_order.payment_method = 'PREPAID' AND v_order.payment_status <> 'PAYMENT_VERIFIED') THEN
  --   RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  -- END IF;

  -- Approve & dispatch currently means the payment was received.
  IF v_order.payment_method = 'PREPAID'
     AND COALESCE(v_order.payment_status, '') NOT IN ('PAYMENT_VERIFIED', 'SETTLED') THEN
    UPDATE public.payments SET
      status = 'PREPAID_VERIFIED',
      amount_collected_pkr = COALESCE(amount_collected_pkr, v_order.total_pkr),
      collection_outcome = 'PREPAID_VERIFIED',
      collection_notes = COALESCE(NULLIF(TRIM(p_notes), ''), 'Admin approved dispatch; payment received'),
      verified_by_uid = auth.uid(),
      verified_at = NOW(),
      collected_at = NOW(),
      updated_at = NOW()
    WHERE order_id = p_order_id;

    UPDATE public.orders SET
      payment_status = 'PAYMENT_VERIFIED',
      payment_verified_at = NOW(),
      payment_verified_by_uid = auth.uid(),
      unpaid_risk_flag = FALSE,
      unpaid_risk_label = NULL,
      provisional_merchant_warning = NULL,
      unpaid_risk_cleared_at = NOW(),
      updated_at = NOW()
    WHERE id = p_order_id;

    v_order.payment_status := 'PAYMENT_VERIFIED';
    v_order.unpaid_risk_flag := FALSE;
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

  -- JazzCash, Easypaisa, and NayaPay icons only open the customer apps.
  -- SELECT * INTO v_acc FROM public.platform_payment_accounts WHERE id = v_provider AND is_enabled = TRUE;
  -- IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_METHOD_DISABLED'; END IF;
  SELECT * INTO v_acc FROM public.platform_payment_accounts WHERE id = v_provider;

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
    'provider', COALESCE(v_acc.id, v_provider),
    'display_name', COALESCE(v_acc.display_name, v_provider),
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
