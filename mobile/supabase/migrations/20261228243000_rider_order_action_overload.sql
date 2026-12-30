-- Flutter calls rider_order_action with order id and action only.
-- Keep one signature so PostgREST does not reject the call as ambiguous.

DROP FUNCTION IF EXISTS public.rider_order_action(UUID, TEXT);

CREATE OR REPLACE FUNCTION public.rider_order_action(
  p_order_id UUID,
  p_action TEXT,
  p_cod_collected_pkr INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider public.riders := public.require_allocated_rider();
  v_order RECORD;
  v_act TEXT := UPPER(COALESCE(p_action, ''));
  v_next TEXT;
  v_allowed BOOLEAN := FALSE;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS DISTINCT FROM v_rider.id THEN
    RAISE EXCEPTION 'FORBIDDEN_ORDER';
  END IF;

  v_next := CASE v_act
    WHEN 'PICKED_UP' THEN 'PICKED_UP'
    WHEN 'ON_THE_WAY' THEN 'ON_THE_WAY'
    WHEN 'DELIVERED' THEN 'DELIVERED'
    ELSE NULL
  END;
  IF v_next IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;

  v_allowed := CASE
    WHEN v_act = 'PICKED_UP' AND v_order.status = 'RIDER_ASSIGNED' THEN TRUE
    WHEN v_act = 'ON_THE_WAY' AND v_order.status = 'PICKED_UP' THEN TRUE
    WHEN v_act = 'DELIVERED' AND v_order.status = 'ON_THE_WAY' THEN TRUE
    ELSE FALSE
  END;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'INVALID_ORDER_TRANSITION: % -> %', v_order.status, v_next;
  END IF;

  UPDATE public.orders
  SET status = v_next,
      delivered_at = CASE WHEN v_next = 'DELIVERED' THEN NOW() ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object('status', v_next, 'at', NOW(), 'by_role', public.current_user_role())
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_next = 'DELIVERED' THEN
    UPDATE public.riders
      SET is_available = TRUE, active_order_id = NULL, last_seen_at = NOW(), updated_at = NOW()
      WHERE id = v_order.rider_id;
    UPDATE public.commission_records
      SET status = 'FINALIZED', finalized_at = NOW()
      WHERE order_id = p_order_id;
    UPDATE public.loyalty_rewards
      SET status = 'REDEEMED', redeemed_at = COALESCE(redeemed_at, NOW())
      WHERE redeemed_order_id = p_order_id AND status = 'RESERVED';
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
    'Order ' || v_order.order_code || ': ' || REPLACE(v_next, '_', ' '),
    CASE v_next
      WHEN 'PICKED_UP' THEN 'Your rider picked up your sealed order.'
      WHEN 'ON_THE_WAY' THEN 'Your rider is on the way! Rider chat is now open.'
      WHEN 'DELIVERED' THEN 'Delivered safely. Rider chat is now closed. Enjoy your BFC meal!'
      ELSE 'Your order status has been updated.'
    END,
    v_order.id
  );

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'status', v_next,
    'payment_status', v_order.payment_status,
    'cod_collection_required', (v_next = 'DELIVERED' AND v_order.payment_method = 'COD' AND v_order.payment_status = 'PENDING')
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.rider_order_action(UUID, TEXT, INT) TO authenticated;
NOTIFY pgrst, 'reload schema';
