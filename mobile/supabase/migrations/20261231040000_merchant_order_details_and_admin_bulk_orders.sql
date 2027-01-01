-- Merchant order details: return authorized customer contact for the kitchen's
-- own dispatched orders. Super Admin can cancel, reject, or delete selected orders.

CREATE OR REPLACE FUNCTION public.merchant_list_my_orders()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_merchant_id();
  v_rows JSONB;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF v_merchant IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t) ORDER BY t.created_at DESC), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      o.id,
      o.order_code,
      o.customer_name,
      COALESCE(
        NULLIF(TRIM(o.customer_phone), ''),
        NULLIF(TRIM(p.phone), ''),
        ''
      ) AS customer_phone,
      o.merchant_id,
      o.merchant_display_label,
      o.rider_id,
      o.rider_code,
      o.rider_name,
      COALESCE(r.phone, '') AS rider_phone,
      o.area_id,
      COALESCE(da.name, o.area_id) AS area_name,
      o.delivery_address_snapshot,
      COALESCE(o.delivery_address_snapshot->>'full_address', '') AS delivery_address,
      COALESCE(o.delivery_instructions, '') AS delivery_instructions,
      o.payment_method,
      o.payment_status,
      COALESCE(pay.submitted_txn_ref, pay.transaction_reference, '') AS payment_reference,
      CASE
        WHEN COALESCE(pay.payment_evidence_path, '') <> '' THEN TRUE
        ELSE FALSE
      END AS has_payment_proof,
      COALESCE(o.unpaid_risk_flag, FALSE) AS unpaid_risk_flag,
      o.unpaid_risk_label,
      o.provisional_merchant_warning,
      o.subtotal_pkr,
      o.delivery_fee_pkr,
      o.discount_pkr,
      o.total_pkr,
      o.status,
      o.item_count,
      o.status_history,
      o.created_at,
      to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'id', oi.id,
            'product_id', oi.product_id,
            'product_name_snapshot', oi.product_name_snapshot,
            'image_key_snapshot', oi.image_key_snapshot,
            'size', oi.size,
            'size_label_snapshot', oi.size_label_snapshot,
            'pricing_mode', oi.pricing_mode,
            'variant_id', oi.variant_id,
            'variant_label', oi.variant_label,
            'size_measurement', oi.size_measurement,
            'quantity', oi.quantity,
            'unit_retail_price_pkr', oi.unit_retail_price_pkr,
            'line_retail_total_pkr', oi.line_retail_total_pkr,
            'is_offer_bundle', oi.is_offer_bundle
          ) ORDER BY oi.created_at)
          FROM public.order_items oi
          WHERE oi.order_id = o.id
        ),
        '[]'::jsonb
      ) AS order_items
    FROM public.orders o
    LEFT JOIN public.profiles p ON p.id = o.customer_id
    LEFT JOIN public.riders r ON r.id = o.rider_id
    LEFT JOIN public.delivery_areas da ON da.id = o.area_id
    LEFT JOIN public.payments pay ON pay.order_id = o.id
    WHERE o.merchant_id = v_merchant
      AND o.status NOT IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL')
    ORDER BY o.created_at DESC
    LIMIT 50
  ) t;

  RETURN COALESCE(v_rows, '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_list_my_orders() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_orders() TO authenticated;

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
  v_closing BOOLEAN := FALSE;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN (
    'AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','PLACED','MERCHANT_ACCEPTED',
    'PREPARING','READY_FOR_PICKUP','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY',
    'DELIVERED','CANCELLED','REJECTED'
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

  v_closing := v_target IN ('CANCELLED', 'REJECTED');

  IF v_order.status = 'AWAITING_PAYMENT' AND NOT v_closing THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;
  IF v_order.status = 'AWAITING_ADMIN_APPROVAL' AND NOT v_closing THEN
    RAISE EXCEPTION 'ORDER_MUST_BE_APPROVED_FIRST';
  END IF;
  IF v_order.payment_method = 'PREPAID' AND NOT v_closing
     AND v_order.payment_status NOT IN ('PAYMENT_VERIFIED','SETTLED') THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;
  IF v_target IN ('RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY') AND v_order.rider_id IS NULL THEN
    RAISE EXCEPTION 'RIDER_REQUIRED_FOR_STATUS';
  END IF;

  v_needs_refund := (
    v_closing
    AND v_order.payment_method = 'PREPAID'
    AND v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED')
  );

  UPDATE public.orders
  SET status = v_target,
      payment_status = CASE
        WHEN v_needs_refund THEN 'REFUND_PENDING'
        WHEN v_closing THEN 'CANCELLED'
        ELSE payment_status
      END,
      unpaid_risk_flag = CASE WHEN v_closing THEN FALSE ELSE unpaid_risk_flag END,
      unpaid_risk_label = CASE WHEN v_closing THEN NULL ELSE unpaid_risk_label END,
      provisional_merchant_warning = CASE WHEN v_closing THEN NULL ELSE provisional_merchant_warning END,
      unpaid_risk_cleared_at = CASE WHEN v_closing AND unpaid_risk_flag THEN NOW() ELSE unpaid_risk_cleared_at END,
      delivered_at = CASE WHEN v_target = 'DELIVERED' THEN COALESCE(delivered_at, NOW()) ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object(
          'status', v_target,
          'payment_status', CASE WHEN v_needs_refund THEN 'REFUND_PENDING' WHEN v_closing THEN 'CANCELLED' ELSE v_order.payment_status END,
          'by', 'SUPER_ADMIN',
          'reason', v_reason,
          'at', NOW()
        )
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_target IN ('CANCELLED', 'REJECTED', 'DELIVERED') THEN
    IF v_order.rider_id IS NOT NULL THEN
      UPDATE public.riders
      SET active_order_id = NULL, is_available = TRUE, updated_at = NOW()
      WHERE id = v_order.rider_id AND active_order_id = p_order_id;
    END IF;
    UPDATE public.rider_offers
    SET status = 'EXPIRED', responded_at = NOW()
    WHERE order_id = p_order_id AND status = 'PENDING';
  END IF;

  IF v_closing THEN
    IF v_needs_refund THEN
      UPDATE public.payments
      SET status = 'REFUND_PENDING',
          refund_amount_pkr = v_order.total_pkr,
          refund_reason = v_reason,
          refund_requested_at = NOW(),
          verification_history_json = COALESCE(verification_history_json, '[]'::jsonb) || jsonb_build_array(
            jsonb_build_object(
              'event', 'ORDER_CLOSED_REFUND_PENDING',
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
        'Restored reserved deal stock on closed order: ' || v_reason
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
        jsonb_build_object('order_id', p_order_id, 'trigger', 'ADMIN_' || v_target),
        'Restored loyalty reward on closed order: ' || v_reason
      );
    END IF;

    PERFORM public._emit_bfc_notification(
      v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
      CASE WHEN v_target = 'REJECTED' THEN 'ORDER_REJECTED' ELSE 'ORDER_UPDATE' END,
      'HIGH',
      CASE WHEN v_target = 'REJECTED' THEN 'Order rejected: ' ELSE 'Order cancelled: ' END || v_order.order_code,
      v_reason,
      p_order_id, NULL, v_order.merchant_id,
      jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code, 'status', v_target),
      'ADMIN_CLOSE:' || p_order_id::TEXT || ':' || v_target
    );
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
    jsonb_build_object('status', v_target, 'payment_status', CASE WHEN v_needs_refund THEN 'REFUND_PENDING' WHEN v_closing THEN 'CANCELLED' ELSE v_order.payment_status END),
    v_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_orders_status(
  p_order_ids UUID[],
  p_status TEXT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id UUID;
  v_ok INT := 0;
  v_failed JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF p_order_ids IS NULL OR array_length(p_order_ids, 1) IS NULL THEN
    RAISE EXCEPTION 'ORDER_IDS_REQUIRED';
  END IF;

  FOREACH v_id IN ARRAY p_order_ids
  LOOP
    BEGIN
      PERFORM public.admin_update_order_status(v_id, p_status, p_reason);
      v_ok := v_ok + 1;
    EXCEPTION WHEN OTHERS THEN
      v_failed := v_failed || jsonb_build_array(jsonb_build_object(
        'order_id', v_id,
        'error', SQLERRM
      ));
    END;
  END LOOP;

  RETURN jsonb_build_object('updated', v_ok, 'failed', v_failed);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_orders_status(UUID[], TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_orders_status(UUID[], TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_orders(
  p_order_ids UUID[],
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_id UUID;
  v_order RECORD;
  v_ok INT := 0;
  v_failed JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;
  IF p_order_ids IS NULL OR array_length(p_order_ids, 1) IS NULL THEN
    RAISE EXCEPTION 'ORDER_IDS_REQUIRED';
  END IF;

  FOREACH v_id IN ARRAY p_order_ids
  LOOP
    BEGIN
      SELECT * INTO v_order FROM public.orders WHERE id = v_id FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND';
      END IF;
      IF v_order.status NOT IN ('CANCELLED', 'REJECTED') THEN
        RAISE EXCEPTION 'DELETE_REQUIRES_CANCELLED_OR_REJECTED';
      END IF;

      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, reason)
      VALUES (
        auth.uid(), 'SUPER_ADMIN', 'ADMIN_DELETE_ORDER', 'orders', v_id::TEXT,
        jsonb_build_object('order_code', v_order.order_code, 'status', v_order.status),
        v_reason
      );

      DELETE FROM public.orders WHERE id = v_id;
      v_ok := v_ok + 1;
    EXCEPTION WHEN OTHERS THEN
      v_failed := v_failed || jsonb_build_array(jsonb_build_object(
        'order_id', v_id,
        'error', SQLERRM
      ));
    END;
  END LOOP;

  RETURN jsonb_build_object('deleted', v_ok, 'failed', v_failed);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_orders(UUID[], TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_orders(UUID[], TEXT) TO authenticated;
