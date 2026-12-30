-- Super Admin diagnostics and repair for merchant checkout coverage.
-- This migration publishes approved kitchen pins, creates missing private
-- configuration, and exposes an explicit repair RPC. It deliberately does not
-- invent an operating schedule unless the repair caller opts in.

CREATE OR REPLACE FUNCTION public.admin_diagnose_merchant_service(
  p_merchant_id TEXT,
  p_lat DOUBLE PRECISION DEFAULT NULL,
  p_lng DOUBLE PRECISION DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant RECORD;
  v_availability JSONB;
  v_area_count INT := 0;
  v_private_config_exists BOOLEAN := FALSE;
  v_schedule_count INT := 0;
  v_covers_pin BOOLEAN := FALSE;
  v_blockers TEXT[] := '{}';
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT id, name, is_active, status, accepting_orders, schedule_configured,
         lat, lng, max_delivery_radius_km
    INTO v_merchant
  FROM public.merchants
  WHERE id = p_merchant_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', FALSE, 'blockers', jsonb_build_array('MERCHANT_NOT_FOUND'));
  END IF;

  v_availability := public.is_merchant_accepting_orders(p_merchant_id, NOW());
  SELECT COUNT(*) INTO v_area_count
  FROM public.delivery_area_merchants dam
  JOIN public.delivery_areas a ON a.id = dam.area_id
  WHERE dam.merchant_id = p_merchant_id
    AND dam.is_active = TRUE
    AND a.is_active = TRUE;
  SELECT EXISTS(
    SELECT 1 FROM public.merchant_private_configs
    WHERE merchant_id = p_merchant_id
  ) INTO v_private_config_exists;
  SELECT COUNT(*) INTO v_schedule_count
  FROM public.merchant_business_hours
  WHERE merchant_id = p_merchant_id;

  IF NOT COALESCE(v_merchant.is_active, FALSE) THEN
    v_blockers := array_append(v_blockers, 'MERCHANT_INACTIVE');
  END IF;
  IF v_merchant.status <> 'ACTIVE' THEN
    v_blockers := array_append(v_blockers, 'MERCHANT_STATUS_NOT_ACTIVE');
  END IF;
  IF NOT COALESCE(v_merchant.accepting_orders, FALSE) THEN
    v_blockers := array_append(v_blockers, 'NOT_ACCEPTING_ORDERS');
  END IF;
  IF NOT COALESCE(v_availability ->> 'is_available', 'false')::BOOLEAN THEN
    v_blockers := array_append(v_blockers, 'MERCHANT_UNAVAILABLE');
  END IF;
  IF v_merchant.lat IS NULL OR v_merchant.lng IS NULL THEN
    v_blockers := array_append(v_blockers, 'SHOP_PIN_MISSING');
  END IF;
  IF v_area_count = 0 THEN
    v_blockers := array_append(v_blockers, 'NO_ACTIVE_DELIVERY_AREA');
  END IF;
  IF NOT v_private_config_exists THEN
    v_blockers := array_append(v_blockers, 'PRIVATE_CONFIG_MISSING');
  END IF;
  IF v_schedule_count = 0 THEN
    v_blockers := array_append(v_blockers, 'SCHEDULE_NOT_CONFIGURED');
  END IF;

  IF p_lat IS NOT NULL AND p_lng IS NOT NULL
     AND v_merchant.lat IS NOT NULL AND v_merchant.lng IS NOT NULL THEN
    v_covers_pin := public.merchant_covers_pin(p_merchant_id, p_lat, p_lng);
    IF NOT v_covers_pin THEN
      v_blockers := array_append(v_blockers, 'CUSTOMER_PIN_OUTSIDE_COVERAGE');
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'found', TRUE,
    'merchant', jsonb_build_object(
      'id', v_merchant.id,
      'name', v_merchant.name,
      'is_active', v_merchant.is_active,
      'status', v_merchant.status,
      'accepting_orders', v_merchant.accepting_orders,
      'schedule_configured', v_merchant.schedule_configured,
      'lat', v_merchant.lat,
      'lng', v_merchant.lng,
      'max_delivery_radius_km', v_merchant.max_delivery_radius_km
    ),
    'availability', v_availability,
    'active_area_count', v_area_count,
    'private_config_exists', v_private_config_exists,
    'schedule_count', v_schedule_count,
    'customer_pin_covers', v_covers_pin,
    'blockers', to_jsonb(v_blockers)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_repair_merchant_service(
  p_merchant_id TEXT,
  p_apply_default_schedule BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant RECORD;
  v_schedule_count INT := 0;
  v_area_id TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT id, lat, lng, status, is_active
    INTO v_merchant
  FROM public.merchants
  WHERE id = p_merchant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  IF v_merchant.lat IS NULL OR v_merchant.lng IS NULL THEN
    RAISE EXCEPTION 'SHOP_PIN_MISSING';
  END IF;

  INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
  SELECT p_merchant_id, COALESCE(
    (SELECT phone FROM public.profiles WHERE merchant_id = p_merchant_id ORDER BY updated_at DESC LIMIT 1),
    '03053346690'
  )
  ON CONFLICT (merchant_id) DO NOTHING;

  UPDATE public.merchants
  SET accepting_orders = TRUE,
      updated_at = NOW()
  WHERE id = p_merchant_id;

  v_area_id := public.merchant_publish_shop_coverage(p_merchant_id);

  SELECT COUNT(*) INTO v_schedule_count
  FROM public.merchant_business_hours
  WHERE merchant_id = p_merchant_id;

  IF v_schedule_count = 0 AND p_apply_default_schedule THEN
    INSERT INTO public.merchant_business_hours (
      merchant_id, day_of_week, is_closed, updated_at
    )
    SELECT p_merchant_id, day_of_week, FALSE, NOW()
    FROM generate_series(0, 6) AS day_of_week
    ON CONFLICT (merchant_id, day_of_week) DO NOTHING;

    INSERT INTO public.merchant_business_hour_intervals (
      business_hour_id, merchant_id, day_of_week, opens_at, closes_at,
      is_overnight, sort_order
    )
    SELECT bh.id, p_merchant_id, bh.day_of_week, '09:00'::TIME, '23:59'::TIME,
           FALSE, 0
    FROM public.merchant_business_hours bh
    WHERE bh.merchant_id = p_merchant_id
    ON CONFLICT DO NOTHING;

    SELECT COUNT(*) INTO v_schedule_count
    FROM public.merchant_business_hours
    WHERE merchant_id = p_merchant_id;
  END IF;

  UPDATE public.merchants
  SET schedule_configured = v_schedule_count > 0,
      is_open_now = COALESCE(
        (public.is_merchant_accepting_orders(p_merchant_id, NOW()) ->> 'is_available')::BOOLEAN,
        FALSE
      ),
      updated_at = NOW()
  WHERE id = p_merchant_id;

  PERFORM public.invalidate_delivery_coverage_cache();

  RETURN jsonb_build_object(
    'merchant_id', p_merchant_id,
    'published_area_id', v_area_id,
    'schedule_configured', v_schedule_count > 0,
    'default_schedule_applied', v_schedule_count > 0 AND p_apply_default_schedule,
    'diagnosis', public.admin_diagnose_merchant_service(p_merchant_id)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_diagnose_merchant_service(TEXT, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_diagnose_merchant_service(TEXT, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_repair_merchant_service(TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_repair_merchant_service(TEXT, BOOLEAN) TO authenticated;

-- Repair approved kitchens that already have a shop pin.
DO $$
DECLARE
  v_id TEXT;
BEGIN
  FOR v_id IN
    SELECT id
    FROM public.merchants
    WHERE is_active = TRUE
      AND status = 'ACTIVE'
      AND lat IS NOT NULL
      AND lng IS NOT NULL
  LOOP
    INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
    SELECT v_id, COALESCE(
      (SELECT phone FROM public.profiles WHERE merchant_id = v_id ORDER BY updated_at DESC LIMIT 1),
      '03053346690'
    )
    ON CONFLICT (merchant_id) DO NOTHING;

    PERFORM public.merchant_publish_shop_coverage(v_id);
  END LOOP;
  PERFORM public.invalidate_delivery_coverage_cache();
END;
$$;

NOTIFY pgrst, 'reload schema';
