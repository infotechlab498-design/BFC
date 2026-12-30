-- Rider IDs allocated by a merchant, plus the rider order RPCs missing on live.
-- A rider cannot receive or accept that merchant's orders until a rider ID exists.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS cnic TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS bike_number TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS area_id TEXT REFERENCES public.delivery_areas(id);
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS is_removed BOOLEAN NOT NULL DEFAULT FALSE;

CREATE OR REPLACE FUNCTION public.current_active_merchant_id()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT;
  v_status TEXT;
  v_active BOOLEAN;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  SELECT p.merchant_id INTO v_id
  FROM public.profiles p
  WHERE p.id = auth.uid()
    AND p.role = 'MERCHANT'
    AND p.status = 'ACTIVE';
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT status, is_active INTO v_status, v_active
  FROM public.merchants WHERE id = v_id;
  IF v_status IS DISTINCT FROM 'ACTIVE' OR NOT COALESCE(v_active, FALSE) THEN
    RAISE EXCEPTION 'This kitchen is not active.';
  END IF;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.rider_id_allocated(p_code TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT NULLIF(btrim(COALESCE(p_code, '')), '') IS NOT NULL
     AND upper(btrim(p_code)) <> 'PENDING';
$$;

CREATE OR REPLACE FUNCTION public.require_allocated_rider()
RETURNS public.riders
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider public.riders%ROWTYPE;
BEGIN
  IF public.current_user_role() <> 'RIDER' OR public.current_rider_id() IS NULL THEN
    RAISE EXCEPTION 'RIDER_ONLY';
  END IF;
  SELECT * INTO v_rider FROM public.riders WHERE id = public.current_rider_id();
  IF NOT FOUND OR COALESCE(v_rider.is_removed, FALSE) THEN
    RAISE EXCEPTION 'RIDER_NOT_FOUND';
  END IF;
  IF v_rider.status <> 'ACTIVE' THEN
    RAISE EXCEPTION 'RIDER_SUSPENDED';
  END IF;
  IF NOT public.rider_id_allocated(v_rider.rider_code) OR v_rider.merchant_id IS NULL THEN
    RAISE EXCEPTION 'RIDER_ID_NOT_ALLOCATED';
  END IF;
  RETURN v_rider;
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_provision_auth_user(
  p_email TEXT,
  p_password TEXT,
  p_full_name TEXT,
  p_phone TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_uid UUID := gen_random_uuid();
  v_email TEXT := lower(trim(p_email));
  v_identity_id UUID := gen_random_uuid();
  v_has_provider_id BOOLEAN;
BEGIN
  PERFORM public.current_active_merchant_id();
  IF v_email IS NULL OR position('@' IN v_email) = 0 THEN
    RAISE EXCEPTION 'Valid email is required';
  END IF;
  IF p_password IS NULL
     OR length(p_password) < 8
     OR p_password !~ '[A-Za-z]'
     OR p_password !~ '[0-9]' THEN
    RAISE EXCEPTION 'Password must be at least 8 characters and include a letter and a number.';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users WHERE lower(email) = v_email) THEN
    RAISE EXCEPTION 'An account already exists for that email.';
  END IF;

  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change
  ) VALUES (
    '00000000-0000-0000-0000-000000000000',
    v_uid,
    'authenticated',
    'authenticated',
    v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    NOW(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object(
      'full_name', COALESCE(NULLIF(trim(p_full_name), ''), split_part(v_email, '@', 1)),
      'phone', NULLIF(trim(COALESCE(p_phone, '')), ''),
      'must_change_password', TRUE
    ),
    NOW(), NOW(), '', '', '', ''
  );

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'auth' AND table_name = 'identities' AND column_name = 'provider_id'
  ) INTO v_has_provider_id;

  IF v_has_provider_id THEN
    INSERT INTO auth.identities (
      id, user_id, identity_data, provider, provider_id,
      last_sign_in_at, created_at, updated_at
    ) VALUES (
      v_identity_id, v_uid,
      jsonb_build_object(
        'sub', v_uid::text, 'email', v_email,
        'email_verified', TRUE, 'phone_verified', FALSE
      ),
      'email', v_uid::text, NOW(), NOW(), NOW()
    );
  ELSE
    INSERT INTO auth.identities (
      id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at
    ) VALUES (
      v_uid, v_uid,
      jsonb_build_object('sub', v_uid::text, 'email', v_email, 'email_verified', TRUE),
      'email', NOW(), NOW(), NOW()
    );
  END IF;

  RETURN v_uid;
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_provision_auth_user(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_list_my_riders()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_name TEXT;
BEGIN
  SELECT name INTO v_name FROM public.merchants WHERE id = v_merchant;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', r.id,
      'rider_code', r.rider_code,
      'full_name', r.full_name,
      'phone', r.phone,
      'email', COALESCE(r.email, p.email, ''),
      'area_id', r.area_id,
      'area_label', a.display_label,
      'bike_number', COALESCE(r.bike_number, ''),
      'cnic', COALESCE(r.cnic, ''),
      'vehicle_type', r.vehicle_type,
      'status', r.status,
      'merchant_id', v_merchant,
      'merchant_name', v_name,
      'is_online', r.is_online
    ) ORDER BY r.created_at DESC)
    FROM public.riders r
    LEFT JOIN public.profiles p ON p.id = r.uid
    LEFT JOIN public.delivery_areas a ON a.id = r.area_id
    WHERE r.merchant_id = v_merchant
      AND COALESCE(r.is_removed, FALSE) = FALSE
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_create_rider(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_name TEXT := trim(COALESCE(p_payload->>'full_name', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_area TEXT := trim(COALESCE(p_payload->>'area_id', ''));
  v_bike TEXT := upper(trim(COALESCE(p_payload->>'bike_number', '')));
  v_cnic TEXT := regexp_replace(COALESCE(p_payload->>'cnic', ''), '[^0-9]', '', 'g');
  v_requested TEXT := upper(trim(COALESCE(p_payload->>'rider_code', '')));
  v_uid UUID;
  v_rider_id TEXT;
  v_code TEXT;
  v_suffix TEXT;
  v_merchant_name TEXT;
  v_try INT := 0;
BEGIN
  SELECT name INTO v_merchant_name FROM public.merchants WHERE id = v_merchant;
  IF length(v_name) < 2 OR length(v_phone) < 7 OR v_bike = '' OR length(v_cnic) <> 13 THEN
    RAISE EXCEPTION 'Provide rider name, phone, bike number, and a 13-digit CNIC.';
  END IF;
  IF v_area = '' OR NOT EXISTS (
    SELECT 1 FROM public.delivery_areas WHERE id = v_area AND is_active
  ) THEN
    RAISE EXCEPTION 'Select a delivery area for this rider.';
  END IF;

  IF v_requested <> '' THEN
    IF NOT public.rider_id_allocated(v_requested) THEN
      RAISE EXCEPTION 'Allocate a rider ID before this rider can receive orders.';
    END IF;
    IF EXISTS (SELECT 1 FROM public.riders WHERE upper(rider_code) = v_requested) THEN
      RAISE EXCEPTION 'That rider ID is already allocated.';
    END IF;
    v_code := v_requested;
  ELSE
    LOOP
      v_try := v_try + 1;
      v_suffix := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 4));
      v_code := upper(regexp_replace(v_merchant, '[^A-Za-z0-9]+', '', 'g')) || '-R-' || v_suffix;
      EXIT WHEN NOT EXISTS (SELECT 1 FROM public.riders WHERE upper(rider_code) = v_code);
      IF v_try > 12 THEN
        RAISE EXCEPTION 'Could not allocate a unique rider ID.';
      END IF;
    END LOOP;
  END IF;

  v_uid := public.merchant_provision_auth_user(v_email, v_password, v_name, v_phone);
  v_rider_id := 'r_' || left(regexp_replace(lower(v_name), '[^a-z0-9]+', '_', 'g'), 16) || '_' || lower(right(v_code, 4));

  INSERT INTO public.riders (
    id, uid, merchant_id, rider_code, full_name, phone, email, vehicle_type,
    bike_number, cnic, area_id, status, is_online, is_available, is_removed
  ) VALUES (
    v_rider_id, v_uid, v_merchant, v_code, v_name, v_phone, v_email, 'BIKE',
    v_bike, v_cnic, v_area, 'ACTIVE', FALSE, TRUE, FALSE
  );

  UPDATE public.profiles
  SET role = 'RIDER',
      rider_id = v_rider_id,
      merchant_id = v_merchant,
      full_name = v_name,
      phone = v_phone,
      email = v_email,
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  RETURN jsonb_build_object(
    'rider_id', v_rider_id,
    'rider_code', v_code,
    'merchant_id', v_merchant,
    'email', v_email,
    'merchant_name', v_merchant_name,
    'status', 'ACTIVE',
    'message', 'Rider created. Share the merchant ID, rider ID, email, and temporary password. Orders stay locked until the rider enters those IDs.'
  );
EXCEPTION
  WHEN OTHERS THEN
    IF v_rider_id IS NOT NULL THEN
      DELETE FROM public.riders WHERE id = v_rider_id;
    END IF;
    IF v_uid IS NOT NULL THEN
      DELETE FROM auth.users WHERE id = v_uid;
    END IF;
    RAISE;
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_update_rider(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_id TEXT := trim(COALESCE(p_payload->>'rider_id', ''));
  v_name TEXT := trim(COALESCE(p_payload->>'full_name', ''));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_area TEXT := trim(COALESCE(p_payload->>'area_id', ''));
  v_bike TEXT := upper(trim(COALESCE(p_payload->>'bike_number', '')));
  v_cnic TEXT := regexp_replace(COALESCE(p_payload->>'cnic', ''), '[^0-9]', '', 'g');
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_rider public.riders%ROWTYPE;
BEGIN
  SELECT * INTO v_rider FROM public.riders
  WHERE id = v_id AND merchant_id = v_merchant AND COALESCE(is_removed, FALSE) = FALSE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider not found for this kitchen.';
  END IF;
  IF length(v_name) < 2 OR length(v_phone) < 7 OR v_bike = '' OR length(v_cnic) <> 13 THEN
    RAISE EXCEPTION 'Provide rider name, phone, bike number, and a 13-digit CNIC.';
  END IF;
  IF v_area <> '' AND NOT EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = v_area) THEN
    RAISE EXCEPTION 'Select a valid delivery area.';
  END IF;

  UPDATE public.riders SET
    full_name = v_name,
    phone = v_phone,
    email = COALESCE(NULLIF(v_email, ''), email),
    bike_number = v_bike,
    cnic = v_cnic,
    area_id = COALESCE(NULLIF(v_area, ''), area_id),
    updated_at = NOW()
  WHERE id = v_id;

  IF v_rider.uid IS NOT NULL THEN
    UPDATE public.profiles SET
      full_name = v_name,
      phone = v_phone,
      email = COALESCE(NULLIF(v_email, ''), email),
      updated_at = NOW()
    WHERE id = v_rider.uid;

    IF v_email <> '' AND v_email IS DISTINCT FROM lower(COALESCE(v_rider.email, '')) THEN
      IF EXISTS (SELECT 1 FROM auth.users WHERE lower(email) = v_email AND id <> v_rider.uid) THEN
        RAISE EXCEPTION 'An account already exists for that email.';
      END IF;
      UPDATE auth.users SET email = v_email, updated_at = NOW() WHERE id = v_rider.uid;
    END IF;

    IF v_password <> '' THEN
      IF length(v_password) < 8 OR v_password !~ '[A-Za-z]' OR v_password !~ '[0-9]' THEN
        RAISE EXCEPTION 'Password must be at least 8 characters and include a letter and a number.';
      END IF;
      UPDATE auth.users
      SET encrypted_password = extensions.crypt(v_password, extensions.gen_salt('bf')),
          updated_at = NOW()
      WHERE id = v_rider.uid;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'rider_id', v_id,
    'rider_code', v_rider.rider_code,
    'status', v_rider.status,
    'password_updated', v_password <> ''
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_set_rider_status(p_rider_id TEXT, p_status TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_status TEXT := upper(trim(COALESCE(p_status, '')));
  v_uid UUID;
BEGIN
  IF v_status NOT IN ('ACTIVE', 'SUSPENDED') THEN
    RAISE EXCEPTION 'Rider status must be ACTIVE or SUSPENDED.';
  END IF;
  UPDATE public.riders
  SET status = v_status, is_online = FALSE, updated_at = NOW()
  WHERE id = p_rider_id AND merchant_id = v_merchant AND COALESCE(is_removed, FALSE) = FALSE
  RETURNING uid INTO v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider not found for this kitchen.';
  END IF;
  IF v_uid IS NOT NULL THEN
    UPDATE public.profiles
    SET status = v_status, updated_at = NOW()
    WHERE id = v_uid;
  END IF;
  RETURN jsonb_build_object('rider_id', p_rider_id, 'status', v_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_remove_rider(p_rider_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_uid UUID;
BEGIN
  UPDATE public.riders
  SET is_removed = TRUE, status = 'SUSPENDED', is_online = FALSE, is_available = FALSE, updated_at = NOW()
  WHERE id = p_rider_id AND merchant_id = v_merchant
  RETURNING uid INTO v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider not found for this kitchen.';
  END IF;
  IF v_uid IS NOT NULL THEN
    UPDATE public.profiles
    SET status = 'SUSPENDED', updated_at = NOW()
    WHERE id = v_uid;
  END IF;
  RETURN jsonb_build_object('rider_id', p_rider_id, 'removed', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.rider_confirm_access(
  p_merchant_id TEXT,
  p_rider_code TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider public.riders := public.require_allocated_rider();
BEGIN
  IF lower(btrim(COALESCE(p_merchant_id, ''))) IS DISTINCT FROM lower(v_rider.merchant_id)
     OR upper(btrim(COALESCE(p_rider_code, ''))) IS DISTINCT FROM upper(v_rider.rider_code) THEN
    RAISE EXCEPTION 'Those IDs do not match this rider account.';
  END IF;
  RETURN jsonb_build_object(
    'ok', TRUE,
    'merchant_id', v_rider.merchant_id,
    'rider_code', v_rider.rider_code
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.dispatch_rider_offers(
  p_order_id UUID,
  p_wave_number INT DEFAULT 1
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order RECORD;
  v_cfg JSONB;
  v_ttl_sec INT;
  v_max_waves INT;
  v_rider RECORD;
  v_count INT := 0;
  v_offer_id TEXT;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS NOT NULL THEN
    RETURN jsonb_build_object('dispatched', 0, 'reason', 'ORDER_NOT_ELIGIBLE');
  END IF;

  SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'rider_dispatch';
  v_ttl_sec := COALESCE((v_cfg ->> 'offer_ttl_seconds')::INT, 45);
  v_max_waves := COALESCE((v_cfg ->> 'max_waves')::INT, 3);

  IF p_wave_number > v_max_waves THEN
    UPDATE public.orders SET status = 'NO_RIDER_AVAILABLE', updated_at = NOW() WHERE id = p_order_id;
    RETURN jsonb_build_object('dispatched', 0, 'status', 'NO_RIDER_AVAILABLE');
  END IF;

  FOR v_rider IN
    SELECT r.* FROM public.riders r
    WHERE r.merchant_id = v_order.merchant_id
      AND r.status = 'ACTIVE'
      AND COALESCE(r.is_removed, FALSE) = FALSE
      AND r.is_online = TRUE
      AND r.is_available = TRUE
      AND r.active_order_id IS NULL
      AND public.rider_id_allocated(r.rider_code)
      AND (
        p_wave_number = v_max_waves OR NOT EXISTS (
          SELECT 1 FROM public.rider_offers ro
          WHERE ro.order_id = p_order_id AND ro.rider_id = r.id
            AND ro.status IN ('DECLINED','EXPIRED')
        )
      )
  LOOP
    v_offer_id := p_order_id::TEXT || '_' || p_wave_number || '_' || v_rider.id;
    INSERT INTO public.rider_offers (
      id, order_id, order_code, merchant_id, rider_id, rider_uid, wave_number,
      pickup_label, dropoff_area, dropoff_short_address, cod_amount_pkr,
      status, expires_at
    ) VALUES (
      v_offer_id, p_order_id, v_order.order_code, v_order.merchant_id,
      v_rider.id, v_rider.uid, p_wave_number,
      v_order.merchant_display_label,
      COALESCE(v_order.delivery_address_snapshot ->> 'area_name', ''),
      COALESCE(v_order.delivery_address_snapshot ->> 'full_address', ''),
      v_order.total_pkr, 'PENDING', NOW() + make_interval(secs => v_ttl_sec)
    )
    ON CONFLICT (id) DO NOTHING;

    IF v_rider.uid IS NOT NULL THEN
      INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id, related_offer_id)
      VALUES (v_rider.uid, 'RIDER', 'RIDER_OFFER', 'New Delivery: ' || v_order.order_code,
              'COD Rs. ' || v_order.total_pkr || ' • Accept within ' || v_ttl_sec || 's', p_order_id, v_offer_id);
    END IF;
    v_count := v_count + 1;
  END LOOP;

  IF v_count = 0 THEN
    UPDATE public.orders SET status = 'NO_RIDER_AVAILABLE', updated_at = NOW() WHERE id = p_order_id;
    RETURN jsonb_build_object('dispatched', 0, 'status', 'NO_RIDER_AVAILABLE');
  END IF;

  UPDATE public.orders
  SET status = 'RIDER_OFFERED',
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', 'RIDER_OFFERED', 'wave', p_wave_number, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

  RETURN jsonb_build_object('dispatched', v_count, 'wave', p_wave_number, 'ttl_seconds', v_ttl_sec);
END;
$$;
REVOKE ALL ON FUNCTION public.dispatch_rider_offers(UUID, INT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.accept_rider_offer(p_offer_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_offer RECORD;
  v_order RECORD;
  v_rider public.riders := public.require_allocated_rider();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_offer FROM public.rider_offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFFER_NOT_FOUND';
  END IF;
  IF v_offer.rider_uid IS DISTINCT FROM v_uid OR v_offer.rider_id IS DISTINCT FROM v_rider.id THEN
    RAISE EXCEPTION 'FORBIDDEN_OFFER';
  END IF;
  IF v_offer.status <> 'PENDING' OR v_offer.expires_at <= NOW() THEN
    RAISE EXCEPTION 'OFFER_EXPIRED_OR_CLOSED';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_offer.order_id FOR UPDATE;
  IF v_order.rider_id IS NOT NULL OR v_order.status NOT IN ('RIDER_OFFERED','READY_FOR_PICKUP') THEN
    RAISE EXCEPTION 'ALREADY_ASSIGNED';
  END IF;
  IF v_rider.merchant_id <> v_order.merchant_id THEN
    RAISE EXCEPTION 'CROSS_MERCHANT_DENIED';
  END IF;
  IF NOT v_rider.is_online OR NOT v_rider.is_available OR v_rider.active_order_id IS NOT NULL THEN
    RAISE EXCEPTION 'RIDER_UNAVAILABLE';
  END IF;

  UPDATE public.rider_offers SET status = 'ACCEPTED', responded_at = NOW() WHERE id = p_offer_id;
  UPDATE public.rider_offers SET status = 'SUPERSEDED', responded_at = NOW()
    WHERE order_id = v_order.id AND id <> p_offer_id AND status = 'PENDING';

  UPDATE public.riders
    SET is_available = FALSE, active_order_id = v_order.id, updated_at = NOW()
    WHERE id = v_rider.id;

  UPDATE public.orders
    SET rider_id = v_rider.id, rider_code = v_rider.rider_code, rider_name = v_rider.full_name,
        status = 'RIDER_ASSIGNED',
        status_history = status_history || jsonb_build_array(jsonb_build_object('status', 'RIDER_ASSIGNED', 'rider', v_rider.rider_code, 'at', NOW())),
        updated_at = NOW()
    WHERE id = v_order.id;

  UPDATE public.order_items SET rider_id = v_rider.id WHERE order_id = v_order.id;
  UPDATE public.payments SET rider_id = v_rider.id, updated_at = NOW() WHERE order_id = v_order.id;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Rider Assigned!',
          v_rider.full_name || ' (' || v_rider.rider_code || ') will deliver order ' || v_order.order_code, v_order.id);

  RETURN jsonb_build_object('accepted', TRUE, 'order_id', v_order.id, 'order_code', v_order.order_code);
END;
$$;

CREATE OR REPLACE FUNCTION public.decline_rider_offer(p_offer_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider public.riders := public.require_allocated_rider();
  v_offer RECORD;
BEGIN
  SELECT * INTO v_offer
  FROM public.rider_offers
  WHERE id = p_offer_id
    AND rider_id = v_rider.id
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

CREATE OR REPLACE FUNCTION public.toggle_rider_online_status(p_is_online BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider public.riders := public.require_allocated_rider();
BEGIN
  IF p_is_online = FALSE AND v_rider.active_order_id IS NOT NULL THEN
    RAISE EXCEPTION 'ACTIVE_DELIVERY_IN_PROGRESS';
  END IF;

  UPDATE public.riders
  SET is_online = p_is_online,
      last_seen_at = NOW(),
      updated_at = NOW()
  WHERE id = v_rider.id;

  RETURN jsonb_build_object(
    'rider_id', v_rider.id,
    'is_online', p_is_online,
    'is_available', v_rider.is_available
  );
END;
$$;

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

CREATE OR REPLACE FUNCTION public.rider_record_cod_collection(
  p_order_id UUID,
  p_amount_collected_pkr INT,
  p_outcome TEXT,
  p_notes TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider public.riders := public.require_allocated_rider();
  v_order RECORD;
  v_pay RECORD;
  v_out TEXT := UPPER(TRIM(COALESCE(p_outcome, '')));
  v_new_pay_status TEXT;
  v_new_order_pay_status TEXT;
BEGIN
  IF v_out NOT IN ('FULL','PARTIAL','NONE','DISPUTED') THEN
    RAISE EXCEPTION 'INVALID_COLLECTION_OUTCOME';
  END IF;
  IF p_amount_collected_pkr < 0 THEN
    RAISE EXCEPTION 'INVALID_COD_AMOUNT';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS DISTINCT FROM v_rider.id THEN
    RAISE EXCEPTION 'FORBIDDEN_ORDER';
  END IF;
  IF v_order.payment_method <> 'COD' THEN
    RAISE EXCEPTION 'NOT_A_COD_ORDER';
  END IF;
  IF v_order.status <> 'DELIVERED' THEN
    RAISE EXCEPTION 'ORDER_NOT_DELIVERED_YET';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;
  IF v_pay.status IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT') THEN
    RAISE EXCEPTION 'COD_ALREADY_COLLECTED';
  END IF;
  IF v_out = 'FULL' AND p_amount_collected_pkr <> v_pay.amount_expected_pkr THEN
    RAISE EXCEPTION 'FULL_AMOUNT_MISMATCH';
  END IF;
  IF v_out = 'PARTIAL' AND (p_amount_collected_pkr <= 0 OR p_amount_collected_pkr >= v_pay.amount_expected_pkr) THEN
    RAISE EXCEPTION 'INVALID_PARTIAL_AMOUNT';
  END IF;
  IF v_out = 'NONE' AND p_amount_collected_pkr <> 0 THEN
    RAISE EXCEPTION 'NONE_REQUIRES_ZERO_AMOUNT';
  END IF;

  v_new_pay_status := CASE v_out
    WHEN 'FULL' THEN 'COLLECTED_BY_RIDER'
    WHEN 'PARTIAL' THEN 'PARTIAL_COLLECTION'
    WHEN 'NONE' THEN 'FAILED_COLLECTION'
    ELSE 'DISPUTED'
  END;
  v_new_order_pay_status := CASE v_out
    WHEN 'FULL' THEN 'COLLECTED'
    WHEN 'PARTIAL' THEN 'PARTIAL'
    WHEN 'NONE' THEN 'FAILED'
    ELSE 'DISPUTED'
  END;

  UPDATE public.payments SET
    status = v_new_pay_status,
    amount_collected_pkr = p_amount_collected_pkr,
    collection_outcome = v_out,
    collection_notes = COALESCE(TRIM(p_notes), ''),
    collected_at = CASE WHEN v_out IN ('FULL','PARTIAL') THEN NOW() ELSE collected_at END,
    updated_at = NOW()
  WHERE id = v_pay.id;

  UPDATE public.orders SET
    payment_status = v_new_order_pay_status,
    updated_at = NOW()
  WHERE id = p_order_id;

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'payment_status', v_new_order_pay_status,
    'collection_outcome', v_out
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.merchant_list_my_riders() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_create_rider(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_update_rider(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_rider_status(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_remove_rider(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rider_confirm_access(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_rider_offer(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.decline_rider_offer(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.toggle_rider_online_status(BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rider_order_action(UUID, TEXT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rider_record_cod_collection(UUID, INT, TEXT, TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
