-- ============================================================================
-- BFC (BFCpak.com) — Migration 010: Orders & Riders Management (Phase D)
-- Run AFTER 009_bfc_products_pricing.sql in Supabase SQL Editor.
-- Purely additive / idempotent.
-- ============================================================================

-- 1. Admin RPC: paginated all-merchant order list with items, rider & payment info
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
      o.payment_status,
      o.status,
      o.item_count,
      to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'name', oi.product_name_snapshot,
            'size', oi.size_label_snapshot,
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

-- 2. Admin RPC: reassign rider for an active order (audit logged + notifications)
CREATE OR REPLACE FUNCTION public.admin_reassign_order_rider(
  p_order_id UUID,
  p_rider_id TEXT,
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
  v_rider RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status IN ('DELIVERED','CANCELLED','REJECTED') THEN
    RAISE EXCEPTION 'ORDER_NOT_REASSIGNABLE';
  END IF;

  SELECT * INTO v_rider FROM public.riders WHERE id = p_rider_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RIDER_NOT_FOUND'; END IF;
  IF v_rider.status <> 'ACTIVE' THEN
    RAISE EXCEPTION 'RIDER_SUSPENDED';
  END IF;

  -- Free previous rider if they still reference this order
  IF v_order.rider_id IS NOT NULL AND v_order.rider_id <> p_rider_id THEN
    UPDATE public.riders
    SET active_order_id = NULL, is_available = TRUE, updated_at = NOW()
    WHERE id = v_order.rider_id AND active_order_id = p_order_id;
  END IF;

  UPDATE public.riders
  SET active_order_id = p_order_id, is_available = FALSE, updated_at = NOW()
  WHERE id = p_rider_id;

  UPDATE public.orders
  SET
    rider_id = v_rider.id,
    rider_code = v_rider.rider_code,
    rider_name = v_rider.full_name,
    status = CASE WHEN status IN ('READY_FOR_PICKUP','RIDER_OFFERED','NO_RIDER_AVAILABLE') THEN 'RIDER_ASSIGNED' ELSE status END,
    status_history = status_history || jsonb_build_array(
      jsonb_build_object('status', 'RIDER_REASSIGNED', 'rider_code', v_rider.rider_code, 'reason', v_reason, 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  UPDATE public.payments SET rider_id = v_rider.id, updated_at = NOW() WHERE order_id = p_order_id;

  IF v_rider.uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
    VALUES (v_rider.uid, 'RIDER', 'RIDER_OFFER', 'Order Assigned: #' || v_order.order_code, 'Assigned by Super Admin. Reason: ' || v_reason, p_order_id);
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Rider Updated for #' || v_order.order_code, 'Rider ' || v_rider.full_name || ' (' || v_rider.rider_code || ') is assigned to your order.', p_order_id);

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'REASSIGN_ORDER_RIDER', 'orders', p_order_id::TEXT,
    jsonb_build_object('rider_id', v_order.rider_id, 'order_code', v_order.order_code),
    jsonb_build_object('rider_id', v_rider.id, 'rider_code', v_rider.rider_code),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reassign_order_rider(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reassign_order_rider(UUID, TEXT, TEXT) TO authenticated;

-- 3. Admin RPC: override order status / force cancel with mandatory audit reason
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
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_target NOT IN ('PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY','DELIVERED','CANCELLED') THEN
    RAISE EXCEPTION 'INVALID_ORDER_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;

  UPDATE public.orders
  SET
    status = v_target,
    payment_status = CASE
      WHEN v_target = 'CANCELLED' THEN 'CANCELLED'
      WHEN v_target = 'DELIVERED' AND payment_status = 'PENDING' THEN 'COLLECTED'
      ELSE payment_status
    END,
    delivered_at = CASE WHEN v_target = 'DELIVERED' THEN COALESCE(delivered_at, NOW()) ELSE delivered_at END,
    status_history = status_history || jsonb_build_array(
      jsonb_build_object('status', v_target, 'by', 'SUPER_ADMIN', 'reason', v_reason, 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  IF v_target IN ('CANCELLED', 'DELIVERED') THEN
    IF v_order.rider_id IS NOT NULL THEN
      UPDATE public.riders
      SET active_order_id = NULL, is_available = TRUE, updated_at = NOW()
      WHERE id = v_order.rider_id AND active_order_id = p_order_id;
    END IF;
  END IF;

  IF v_target = 'CANCELLED' THEN
    UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;
    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;
  ELSIF v_target = 'DELIVERED' THEN
    UPDATE public.commission_records SET status = 'FINALIZED', finalized_at = COALESCE(finalized_at, NOW()) WHERE order_id = p_order_id AND status = 'PROVISIONAL';
    UPDATE public.payments SET status = 'COLLECTED_BY_RIDER', amount_collected_pkr = CASE WHEN amount_collected_pkr = 0 THEN amount_expected_pkr ELSE amount_collected_pkr END, collected_at = COALESCE(collected_at, NOW()), updated_at = NOW() WHERE order_id = p_order_id AND status = 'PENDING';
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Order #' || v_order.order_code || ' — ' || REPLACE(v_target, '_', ' '), v_reason, p_order_id);

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'ADMIN_ORDER_STATUS_' || v_target, 'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'order_code', v_order.order_code),
    jsonb_build_object('status', v_target),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) TO authenticated;

-- 4. Admin RPC: paginated rider fleet with live performance & COD custody stats
CREATE OR REPLACE FUNCTION public.admin_list_riders(
  p_search TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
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
  v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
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
      r.id,
      r.merchant_id,
      COALESCE(m.name, r.merchant_id) AS merchant_name,
      r.rider_code,
      r.full_name,
      r.phone,
      r.vehicle_type,
      r.status,
      r.is_online,
      r.is_available,
      r.active_order_id::TEXT AS active_order_id,
      (SELECT p.email FROM public.profiles p WHERE p.rider_id = r.id AND p.role = 'RIDER' LIMIT 1) AS email,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.rider_id = r.id AND o.status = 'DELIVERED') AS delivered_count,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.rider_id = r.id AND o.status IN ('RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY')) AS active_orders_count,
      (SELECT COALESCE(SUM(pm.amount_collected_pkr), 0)::BIGINT FROM public.payments pm WHERE pm.rider_id = r.id AND pm.status = 'COLLECTED_BY_RIDER') AS cod_held_pkr,
      (SELECT COALESCE(SUM(pm.amount_collected_pkr), 0)::BIGINT FROM public.payments pm WHERE pm.rider_id = r.id AND pm.status IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT')) AS cod_total_collected_pkr
    FROM public.riders r
    LEFT JOIN public.merchants m ON m.id = r.merchant_id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR r.status = v_status)
      AND (v_merchant IS NULL OR v_merchant = 'ALL' OR r.merchant_id = v_merchant)
      AND (
        v_search IS NULL
        OR r.full_name ILIKE '%' || v_search || '%'
        OR r.rider_code ILIKE '%' || v_search || '%'
        OR r.phone ILIKE '%' || v_search || '%'
      )
    ORDER BY r.is_online DESC, r.full_name ASC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_riders(TEXT, TEXT, TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_riders(TEXT, TEXT, TEXT, INT, INT) TO authenticated;

-- 5. Admin RPC: activate / suspend rider account (syncs linked profile)
CREATE OR REPLACE FUNCTION public.admin_set_rider_status(
  p_rider_id TEXT,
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
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_target NOT IN ('ACTIVE','SUSPENDED') THEN
    RAISE EXCEPTION 'INVALID_RIDER_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT status INTO v_old_status FROM public.riders WHERE id = p_rider_id FOR UPDATE;
  IF v_old_status IS NULL THEN RAISE EXCEPTION 'RIDER_NOT_FOUND'; END IF;

  UPDATE public.riders
  SET
    status = v_target,
    is_online = CASE WHEN v_target = 'SUSPENDED' THEN FALSE ELSE is_online END,
    is_available = CASE WHEN v_target = 'SUSPENDED' THEN FALSE ELSE is_available END,
    updated_at = NOW()
  WHERE id = p_rider_id;

  UPDATE public.profiles
  SET status = v_target, updated_at = NOW()
  WHERE rider_id = p_rider_id AND role = 'RIDER';

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'SET_RIDER_STATUS_' || v_target, 'riders', p_rider_id,
    jsonb_build_object('status', v_old_status),
    jsonb_build_object('status', v_target),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_rider_status(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_rider_status(TEXT, TEXT, TEXT) TO authenticated;
