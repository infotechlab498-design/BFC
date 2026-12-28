-- ============================================================================
-- BFC (BFCpak.com) — Migration 003: Security, State-Machine Guards & Fixes
-- Run AFTER 001_bfc_schema.sql and 002_bfc_seed.sql in Supabase SQL Editor.
-- Purely additive / idempotent — preserves all existing tables and seed data.
-- ============================================================================

-- 1. Addresses integrity constraints & single-default uniqueness
ALTER TABLE public.addresses
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_addresses_lat_bounds'
  ) THEN
    ALTER TABLE public.addresses
      ADD CONSTRAINT chk_addresses_lat_bounds CHECK (lat BETWEEN -90 AND 90);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_addresses_lng_bounds'
  ) THEN
    ALTER TABLE public.addresses
      ADD CONSTRAINT chk_addresses_lng_bounds CHECK (lng BETWEEN -180 AND 180);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_addresses_lengths'
  ) THEN
    ALTER TABLE public.addresses
      ADD CONSTRAINT chk_addresses_lengths
      CHECK (char_length(label) BETWEEN 1 AND 40 AND char_length(full_address) BETWEEN 3 AND 300);
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_addresses_single_default_per_customer
  ON public.addresses (customer_id)
  WHERE is_default = TRUE;

-- Helper RPC to atomically switch default address
CREATE OR REPLACE FUNCTION public.set_default_address(p_address_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.addresses WHERE id = p_address_id AND customer_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'ADDRESS_NOT_FOUND';
  END IF;

  UPDATE public.addresses SET is_default = FALSE, updated_at = NOW()
  WHERE customer_id = auth.uid() AND is_default = TRUE;

  UPDATE public.addresses SET is_default = TRUE, updated_at = NOW()
  WHERE id = p_address_id AND customer_id = auth.uid();

  UPDATE public.customers SET default_address_id = p_address_id, updated_at = NOW()
  WHERE uid = auth.uid();
END;
$$;
GRANT EXECUTE ON FUNCTION public.set_default_address(UUID) TO authenticated;

-- 2. Notifications column immutability (users can only flip is_read)
CREATE OR REPLACE FUNCTION public.enforce_notification_read_only_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF public.is_super_admin() THEN
    RETURN NEW;
  END IF;
  IF NEW.recipient_uid IS DISTINCT FROM OLD.recipient_uid
     OR NEW.role IS DISTINCT FROM OLD.role
     OR NEW.type IS DISTINCT FROM OLD.type
     OR NEW.title IS DISTINCT FROM OLD.title
     OR NEW.body IS DISTINCT FROM OLD.body
     OR NEW.related_order_id IS DISTINCT FROM OLD.related_order_id
     OR NEW.related_offer_id IS DISTINCT FROM OLD.related_offer_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR NEW.expires_at IS DISTINCT FROM OLD.expires_at THEN
    RAISE EXCEPTION 'NOTIFICATION_IMMUTABLE_FIELDS';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notifications_lock_fields ON public.notifications;
CREATE TRIGGER trg_notifications_lock_fields
  BEFORE UPDATE ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION public.enforce_notification_read_only_update();

CREATE OR REPLACE FUNCTION public.mark_notifications_read()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count INT := 0;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  UPDATE public.notifications
  SET is_read = TRUE
  WHERE recipient_uid = auth.uid() AND is_read = FALSE;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;
GRANT EXECUTE ON FUNCTION public.mark_notifications_read() TO authenticated;

-- 3. merchant_products: split pending change status from live approved status
--    so proposing a new supply price does NOT delist an already-approved item!
ALTER TABLE public.merchant_products
  ADD COLUMN IF NOT EXISTS has_pending_price_change BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS pending_submitted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

UPDATE public.merchant_products
SET has_pending_price_change = (
  pending_supply_standard_pkr IS NOT NULL
  OR pending_supply_half_pkr IS NOT NULL
  OR pending_supply_full_pkr IS NOT NULL
);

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
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.products WHERE id = p_product_id AND is_active = TRUE) THEN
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
    is_out_of_stock_today, approval_status,
    has_pending_price_change, pending_submitted_at
  ) VALUES (
    v_merchant_id, p_product_id,
    p_standard_pkr, p_half_pkr, p_full_pkr,
    COALESCE(p_out_of_stock, FALSE),
    -- Brand-new rows stay PENDING until approved with valid supply prices
    'PENDING',
    v_has_price_proposal,
    CASE WHEN v_has_price_proposal THEN NOW() ELSE NULL END
  )
  ON CONFLICT (merchant_id, product_id) DO UPDATE SET
    pending_supply_standard_pkr = COALESCE(EXCLUDED.pending_supply_standard_pkr, public.merchant_products.pending_supply_standard_pkr),
    pending_supply_half_pkr = COALESCE(EXCLUDED.pending_supply_half_pkr, public.merchant_products.pending_supply_half_pkr),
    pending_supply_full_pkr = COALESCE(EXCLUDED.pending_supply_full_pkr, public.merchant_products.pending_supply_full_pkr),
    is_out_of_stock_today = COALESCE(p_out_of_stock, public.merchant_products.is_out_of_stock_today),
    -- Keep existing APPROVED status intact so live products are never delisted mid-review!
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
END;
$$;
GRANT EXECUTE ON FUNCTION public.submit_merchant_supply_price(TEXT, INT, INT, INT, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.approve_merchant_supply_price(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_approve BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mp RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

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

    INSERT INTO public.price_lists (type, merchant_id, product_id, standard_price_pkr, half_price_pkr, full_price_pkr, created_by_uid)
    VALUES ('MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
            COALESCE(v_mp.pending_supply_standard_pkr, v_mp.approved_supply_standard_pkr),
            COALESCE(v_mp.pending_supply_half_pkr, v_mp.approved_supply_half_pkr),
            COALESCE(v_mp.pending_supply_full_pkr, v_mp.approved_supply_full_pkr), auth.uid());
  ELSE
    UPDATE public.merchant_products SET
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      has_pending_price_change = FALSE,
      -- Keep already-approved live price active if merchant had one
      approval_status = CASE
        WHEN approval_status = 'APPROVED' THEN 'APPROVED'
        ELSE 'REJECTED'
      END,
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state)
  VALUES (auth.uid(), 'SUPER_ADMIN',
          CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
          'merchant_products', p_merchant_id || '_' || p_product_id,
          jsonb_build_object('approved', p_approve));
END;
$$;
GRANT EXECUTE ON FUNCTION public.approve_merchant_supply_price(TEXT, TEXT, BOOLEAN) TO authenticated;

-- 4. Strict state-machine guards for merchant_order_action + customer notifications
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
  v_act TEXT := UPPER(COALESCE(p_action, ''));
  v_next TEXT;
  v_allowed BOOLEAN := FALSE;
  v_dispatch_result JSONB;
BEGIN
  IF NOT public.is_super_admin() AND (public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL) THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.merchant_id <> v_merchant_id) THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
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
    WHEN v_act = 'START_PREPARING' AND v_order.status = 'MERCHANT_ACCEPTED' THEN TRUE
    WHEN v_act = 'MARK_READY' AND v_order.status = 'PREPARING' THEN TRUE
    WHEN v_act = 'REJECT' AND v_order.status IN ('PLACED', 'MERCHANT_ACCEPTED') THEN TRUE
    ELSE FALSE
  END;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'INVALID_ORDER_TRANSITION: % -> %', v_order.status, v_next;
  END IF;

  UPDATE public.orders
  SET status = v_next,
      payment_status = CASE WHEN v_next = 'REJECTED' THEN 'CANCELLED' ELSE payment_status END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object('status', v_next, 'at', NOW(), 'by_role', public.current_user_role())
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_next = 'REJECTED' THEN
    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;
    UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
    'Order ' || v_order.order_code || ': ' || REPLACE(v_next, '_', ' '),
    CASE v_next
      WHEN 'MERCHANT_ACCEPTED' THEN 'The partner kitchen accepted your order.'
      WHEN 'PREPARING' THEN 'Your food is being prepared fresh now.'
      WHEN 'READY_FOR_PICKUP' THEN 'Order is packed and we are assigning your rider.'
      WHEN 'REJECTED' THEN 'Sorry, the kitchen could not fulfill your order. No COD is due.'
      ELSE 'Your order status has been updated.'
    END,
    v_order.id
  );

  IF v_next = 'READY_FOR_PICKUP' THEN
    v_dispatch_result := public.dispatch_rider_offers(p_order_id, 1);
    IF (v_dispatch_result ->> 'status') = 'NO_RIDER_AVAILABLE' THEN
      INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
      SELECT p.id, p.role, 'SYSTEM',
             'No rider available for ' || v_order.order_code,
             'Please check online riders or assign manually.',
             v_order.id
      FROM public.profiles p
      WHERE (p.role = 'SUPER_ADMIN' OR (p.role = 'MERCHANT' AND p.merchant_id = v_order.merchant_id))
        AND p.status = 'ACTIVE';
    END IF;
    RETURN v_dispatch_result;
  END IF;

  RETURN jsonb_build_object('order_id', p_order_id, 'status', v_next);
END;
$$;
GRANT EXECUTE ON FUNCTION public.merchant_order_action(UUID, TEXT) TO authenticated;

-- 5. Strict state-machine guards & COD validation for rider_order_action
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
  v_rider_id TEXT := public.current_rider_id();
  v_order RECORD;
  v_act TEXT := UPPER(COALESCE(p_action, ''));
  v_next TEXT;
  v_allowed BOOLEAN := FALSE;
  v_collected INT;
  v_payment_status TEXT;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.rider_id IS DISTINCT FROM v_rider_id) THEN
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

  IF v_next = 'DELIVERED' THEN
    v_collected := COALESCE(p_cod_collected_pkr, v_order.total_pkr);
    IF v_collected < 0 THEN
      RAISE EXCEPTION 'INVALID_COD_AMOUNT';
    END IF;
    v_payment_status := CASE
      WHEN v_collected = v_order.total_pkr THEN 'COLLECTED_BY_RIDER'
      ELSE 'DISPUTED'
    END;
  END IF;

  UPDATE public.orders
  SET status = v_next,
      payment_status = CASE WHEN v_next = 'DELIVERED' THEN 'COLLECTED' ELSE payment_status END,
      delivered_at = CASE WHEN v_next = 'DELIVERED' THEN NOW() ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object('status', v_next, 'at', NOW(), 'by_role', public.current_user_role())
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_next = 'DELIVERED' THEN
    UPDATE public.payments
      SET status = v_payment_status,
          amount_collected_pkr = v_collected,
          collected_at = NOW(),
          updated_at = NOW()
      WHERE order_id = p_order_id;
    UPDATE public.riders
      SET is_available = TRUE, active_order_id = NULL, last_seen_at = NOW(), updated_at = NOW()
      WHERE id = v_order.rider_id;
    UPDATE public.commission_records
      SET status = 'FINALIZED', finalized_at = NOW()
      WHERE order_id = p_order_id;

    IF v_payment_status = 'DISPUTED' THEN
      INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
      SELECT p.id, p.role, 'SYSTEM',
             'COD mismatch on ' || v_order.order_code,
             'Expected Rs. ' || v_order.total_pkr || ', rider entered Rs. ' || v_collected || '.',
             v_order.id
      FROM public.profiles p
      WHERE (p.role = 'SUPER_ADMIN' OR (p.role = 'MERCHANT' AND p.merchant_id = v_order.merchant_id))
        AND p.status = 'ACTIVE';
    END IF;
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
    'Order ' || v_order.order_code || ': ' || REPLACE(v_next, '_', ' '),
    CASE v_next
      WHEN 'PICKED_UP' THEN 'Your rider picked up your sealed order.'
      WHEN 'ON_THE_WAY' THEN 'Your rider is on the way to your location.'
      WHEN 'DELIVERED' THEN 'Delivered safely. Enjoy your BFC meal!'
      ELSE 'Your order status has been updated.'
    END,
    v_order.id
  );

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'status', v_next,
    'payment_status', COALESCE(v_payment_status, v_order.payment_status)
  );
END;
$$;
GRANT EXECUTE ON FUNCTION public.rider_order_action(UUID, TEXT, INT) TO authenticated;

-- 6. Fix expire_rider_offers() counter accumulation bug
CREATE OR REPLACE FUNCTION public.expire_rider_offers()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rec RECORD;
  v_expired INT := 0;
  v_row_count INT := 0;
BEGIN
  FOR v_rec IN
    SELECT DISTINCT order_id, wave_number
    FROM public.rider_offers
    WHERE status = 'PENDING' AND expires_at <= NOW()
  LOOP
    UPDATE public.rider_offers
    SET status = 'EXPIRED', responded_at = NOW()
    WHERE order_id = v_rec.order_id
      AND wave_number = v_rec.wave_number
      AND status = 'PENDING'
      AND expires_at <= NOW();
    GET DIAGNOSTICS v_row_count = ROW_COUNT;
    v_expired := v_expired + v_row_count;

    IF NOT EXISTS (
      SELECT 1 FROM public.rider_offers WHERE order_id = v_rec.order_id AND status = 'PENDING'
    ) THEN
      PERFORM public.dispatch_rider_offers(v_rec.order_id, v_rec.wave_number + 1);
    END IF;
  END LOOP;
  RETURN v_expired;
END;
$$;
REVOKE ALL ON FUNCTION public.expire_rider_offers() FROM PUBLIC, anon, authenticated;
