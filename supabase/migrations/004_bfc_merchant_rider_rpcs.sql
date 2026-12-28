-- ============================================================================
-- BFC (BFCpak.com) — Migration 004: Merchant & Rider RPCs, Payout View,
-- Onboarding Requests & Offer Bundle Item Mapping
-- Run AFTER 003_bfc_security_and_state_guards.sql.
-- ============================================================================

-- 1. Rider decline offer RPC (atomic + triggers next dispatch wave if needed)
CREATE OR REPLACE FUNCTION public.decline_rider_offer(p_offer_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider_id TEXT := public.current_rider_id();
  v_offer RECORD;
BEGIN
  IF public.current_user_role() <> 'RIDER' OR v_rider_id IS NULL THEN
    RAISE EXCEPTION 'RIDER_ONLY';
  END IF;

  SELECT * INTO v_offer
  FROM public.rider_offers
  WHERE id = p_offer_id
    AND rider_id = v_rider_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'OFFER_NOT_FOUND'; END IF;
  IF v_offer.status <> 'PENDING' THEN
    RAISE EXCEPTION 'OFFER_NO_LONGER_PENDING';
  END IF;

  UPDATE public.rider_offers
  SET status = 'DECLINED', responded_at = NOW()
  WHERE id = p_offer_id;

  IF NOT EXISTS (
    SELECT 1 FROM public.rider_offers
    WHERE order_id = v_offer.order_id AND status = 'PENDING' AND expires_at > NOW()
  ) THEN
    PERFORM public.dispatch_rider_offers(v_offer.order_id, v_offer.wave_number + 1);
  END IF;

  RETURN jsonb_build_object('offer_id', p_offer_id, 'status', 'DECLINED');
END;
$$;
GRANT EXECUTE ON FUNCTION public.decline_rider_offer(TEXT) TO authenticated;

-- 2. Rider online/offline toggle (cannot go offline mid-delivery)
CREATE OR REPLACE FUNCTION public.toggle_rider_online_status(p_is_online BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider_id TEXT := public.current_rider_id();
  v_rider RECORD;
BEGIN
  IF public.current_user_role() <> 'RIDER' OR v_rider_id IS NULL THEN
    RAISE EXCEPTION 'RIDER_ONLY';
  END IF;

  SELECT * INTO v_rider FROM public.riders WHERE id = v_rider_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RIDER_NOT_FOUND'; END IF;
  IF v_rider.status <> 'ACTIVE' THEN RAISE EXCEPTION 'RIDER_SUSPENDED'; END IF;
  IF p_is_online = FALSE AND v_rider.active_order_id IS NOT NULL THEN
    RAISE EXCEPTION 'ACTIVE_DELIVERY_IN_PROGRESS';
  END IF;

  UPDATE public.riders
  SET is_online = p_is_online,
      last_seen_at = NOW(),
      updated_at = NOW()
  WHERE id = v_rider_id;

  RETURN jsonb_build_object(
    'rider_id', v_rider_id,
    'is_online', p_is_online,
    'is_available', v_rider.is_available
  );
END;
$$;
GRANT EXECUTE ON FUNCTION public.toggle_rider_online_status(BOOLEAN) TO authenticated;

-- 3. Merchant open/closed toggle
CREATE OR REPLACE FUNCTION public.toggle_merchant_open_status(p_is_open BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_merchant RECORD;
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;
  IF NOT v_merchant.is_active THEN RAISE EXCEPTION 'MERCHANT_INACTIVE'; END IF;

  UPDATE public.merchants
  SET is_open_now = p_is_open,
      updated_at = NOW()
  WHERE id = v_merchant_id;

  RETURN jsonb_build_object('merchant_id', v_merchant_id, 'is_open_now', p_is_open);
END;
$$;
GRANT EXECUTE ON FUNCTION public.toggle_merchant_open_status(BOOLEAN) TO authenticated;

-- 4. Merchant-scoped payout view (EXPLICITLY omits runner_up_* and BFC scoring!)
CREATE OR REPLACE VIEW public.merchant_payouts
WITH (security_invoker = false)
AS
SELECT
  c.order_id,
  c.order_code,
  c.merchant_id,
  c.area_id,
  c.total_supply_cost_pkr,
  c.merchant_promo_share_pkr,
  c.delivery_fee_collected_pkr,
  (c.total_supply_cost_pkr - c.merchant_promo_share_pkr) AS net_merchant_payout_pkr,
  c.status AS commission_status,
  p.status AS payment_status,
  p.amount_collected_pkr,
  c.created_at,
  c.finalized_at
FROM public.commission_records c
LEFT JOIN public.payments p ON p.order_id = c.order_id
WHERE (
  public.is_super_admin()
  OR (public.current_user_role() = 'MERCHANT' AND c.merchant_id = public.current_merchant_id())
);

REVOKE ALL ON public.merchant_payouts FROM PUBLIC, anon;
GRANT SELECT ON public.merchant_payouts TO authenticated;

-- 5. Merchant onboarding requests (partner application workflow)
CREATE TABLE IF NOT EXISTS public.merchant_onboarding_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  applicant_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kitchen_name TEXT NOT NULL CHECK (char_length(kitchen_name) BETWEEN 3 AND 120),
  city TEXT NOT NULL,
  area_name TEXT NOT NULL,
  address TEXT NOT NULL,
  contact_phone TEXT NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'PENDING'
    CHECK (status IN ('PENDING','UNDER_REVIEW','APPROVED','REJECTED')),
  admin_notes TEXT,
  reviewed_by_uid UUID REFERENCES auth.users(id),
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.merchant_onboarding_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "onboarding_select_own_or_admin" ON public.merchant_onboarding_requests;
CREATE POLICY "onboarding_select_own_or_admin" ON public.merchant_onboarding_requests
  FOR SELECT USING (applicant_uid = auth.uid() OR public.is_super_admin());

DROP POLICY IF EXISTS "onboarding_insert_own" ON public.merchant_onboarding_requests;
CREATE POLICY "onboarding_insert_own" ON public.merchant_onboarding_requests
  FOR INSERT WITH CHECK (applicant_uid = auth.uid() AND status = 'PENDING');

DROP POLICY IF EXISTS "onboarding_admin_update" ON public.merchant_onboarding_requests;
CREATE POLICY "onboarding_admin_update" ON public.merchant_onboarding_requests
  FOR UPDATE USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- 6. Special offer constituent items (fixes bundle routing fallback for multi-SKU combos)
CREATE TABLE IF NOT EXISTS public.special_offer_items (
  offer_id TEXT NOT NULL REFERENCES public.special_offers(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  size TEXT NOT NULL DEFAULT 'STANDARD' CHECK (size IN ('HALF','FULL','STANDARD')),
  quantity INT NOT NULL DEFAULT 1 CHECK (quantity BETWEEN 1 AND 20),
  PRIMARY KEY (offer_id, product_id, size)
);

ALTER TABLE public.special_offer_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "offer_items_public_read" ON public.special_offer_items;
CREATE POLICY "offer_items_public_read" ON public.special_offer_items
  FOR SELECT USING (TRUE);

DROP POLICY IF EXISTS "offer_items_admin_write" ON public.special_offer_items;
CREATE POLICY "offer_items_admin_write" ON public.special_offer_items
  FOR ALL USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- Seed constituent items for existing offers (idempotent)
INSERT INTO public.special_offer_items (offer_id, product_id, size, quantity) VALUES
  ('offer_pizza_50', 'p_chicken_tikka', 'HALF', 1),
  ('offer_bogo_zinger', 'p_zinger_burger', 'STANDARD', 2),
  ('offer_late_night', 'p_loaded_fries', 'STANDARD', 1),
  ('offer_late_night', 'p_shawarma', 'STANDARD', 1),
  ('offer_late_night', 'p_fried_wings', 'HALF', 1),
  ('offer_family_200', 'p_m24_special', 'FULL', 1)
ON CONFLICT DO NOTHING;
