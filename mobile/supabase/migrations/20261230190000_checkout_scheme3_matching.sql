-- Checkout matching for a nearby kitchen:
-- 1. Link an active kitchen to the nearest delivery area when the shop pin
--    sits next to that area.
-- 2. Give active kitchens a default weekly schedule so they can accept orders.
-- 3. If an approved merchant price row has no supply amount, use the catalog
--    retail price instead of rejecting the cart.

CREATE OR REPLACE FUNCTION public.merchant_link_shop_to_nearest_area(
  p_merchant_id TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant RECORD;
  v_area RECORD;
  v_radius DOUBLE PRECISION;
BEGIN
  SELECT id, lat, lng, max_delivery_radius_km, is_active, status
    INTO v_merchant
  FROM public.merchants
  WHERE id = p_merchant_id;

  IF NOT FOUND OR v_merchant.lat IS NULL OR v_merchant.lng IS NULL THEN
    RETURN NULL;
  END IF;
  IF NOT COALESCE(v_merchant.is_active, FALSE) OR v_merchant.status <> 'ACTIVE' THEN
    RETURN NULL;
  END IF;

  SELECT a.id, a.radius_km,
         public.haversine_km(v_merchant.lat, v_merchant.lng, a.center_lat, a.center_lng) AS dist_km
    INTO v_area
  FROM public.delivery_areas a
  WHERE a.is_active = TRUE
    AND a.center_lat IS NOT NULL
    AND a.center_lng IS NOT NULL
  ORDER BY public.haversine_km(v_merchant.lat, v_merchant.lng, a.center_lat, a.center_lng) ASC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  -- Only auto-link when the shop is next to that area, not merely inside a
  -- neighbouring kitchen's city-wide radius.
  IF v_area.dist_km > GREATEST(COALESCE(v_area.radius_km, 3), 2.5) THEN
    RETURN NULL;
  END IF;

  v_radius := GREATEST(
    0.5,
    LEAST(30, COALESCE(v_merchant.max_delivery_radius_km, v_area.radius_km, 7))
  );

  INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active, radius_km)
  VALUES (v_area.id, v_merchant.id, TRUE, v_radius)
  ON CONFLICT (area_id, merchant_id)
  DO UPDATE SET
    is_active = TRUE,
    radius_km = COALESCE(public.delivery_area_merchants.radius_km, EXCLUDED.radius_km);

  RETURN v_area.id;
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_link_shop_to_nearest_area(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_update_shop_coverage(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_max_radius_km DOUBLE PRECISION DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
BEGIN
  IF p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90
     OR p_lng NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'SHOP_LOCATION_REQUIRED';
  END IF;
  IF p_max_radius_km IS NOT NULL
     AND (p_max_radius_km < 0.5 OR p_max_radius_km > 30) THEN
    RAISE EXCEPTION 'AREA_RADIUS_INVALID';
  END IF;

  UPDATE public.merchants
  SET lat = p_lat,
      lng = p_lng,
      max_delivery_radius_km = COALESCE(p_max_radius_km, max_delivery_radius_km),
      updated_at = NOW()
  WHERE id = v_merchant;

  PERFORM public.merchant_link_shop_to_nearest_area(v_merchant);

  RETURN jsonb_build_object(
    'merchant_id', v_merchant,
    'lat', p_lat,
    'lng', p_lng,
    'max_delivery_radius_km', (
      SELECT max_delivery_radius_km FROM public.merchants WHERE id = v_merchant
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_update_shop_coverage(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_update_shop_coverage(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

-- Backfill nearby shop links for active kitchens.
DO $$
DECLARE
  v_id TEXT;
BEGIN
  FOR v_id IN
    SELECT id FROM public.merchants
    WHERE is_active = TRUE AND status = 'ACTIVE'
  LOOP
    PERFORM public.merchant_link_shop_to_nearest_area(v_id);
  END LOOP;
END;
$$;

-- Default weekly hours for active kitchens that never saved a schedule.
DO $$
DECLARE
  v_id TEXT;
  v_day INT;
  v_bh UUID;
BEGIN
  FOR v_id IN
    SELECT m.id
    FROM public.merchants m
    WHERE m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND NOT EXISTS (
        SELECT 1 FROM public.merchant_business_hours bh WHERE bh.merchant_id = m.id
      )
  LOOP
    FOR v_day IN 0..6 LOOP
      v_bh := NULL;
      INSERT INTO public.merchant_business_hours (merchant_id, day_of_week, is_closed, updated_at)
      VALUES (v_id, v_day, FALSE, NOW())
      ON CONFLICT (merchant_id, day_of_week) DO NOTHING
      RETURNING id INTO v_bh;

      IF v_bh IS NULL THEN
        SELECT id INTO v_bh
        FROM public.merchant_business_hours
        WHERE merchant_id = v_id AND day_of_week = v_day;
      END IF;

      IF NOT EXISTS (
        SELECT 1 FROM public.merchant_business_hour_intervals
        WHERE business_hour_id = v_bh
      ) THEN
        INSERT INTO public.merchant_business_hour_intervals (
          business_hour_id, merchant_id, day_of_week, opens_at, closes_at, is_overnight, sort_order
        ) VALUES (
          v_bh, v_id, v_day, '11:00', '23:00', FALSE, 0
        );
      END IF;
    END LOOP;

    UPDATE public.merchants
    SET schedule_configured = TRUE,
        is_open_now = COALESCE((public.is_merchant_accepting_orders(v_id, NOW()) ->> 'is_available')::BOOLEAN, FALSE),
        updated_at = NOW()
    WHERE id = v_id;
  END LOOP;
END;
$$;

DO $$
DECLARE
  v_def TEXT;
  v_old TEXT := $old$
          v_unit_supply_dec := CASE v_item ->> 'size'
            WHEN 'HALF' THEN COALESCE(v_mp.approved_base_half_pkr, v_mp.approved_supply_half_pkr::NUMERIC, v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC)
            WHEN 'FULL' THEN COALESCE(v_mp.approved_base_full_pkr, v_mp.approved_supply_full_pkr::NUMERIC, v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC)
            ELSE COALESCE(v_mp.approved_base_std_pkr, v_mp.approved_supply_standard_pkr::NUMERIC)
          END;$old$;
  v_new TEXT := $new$
          v_unit_supply_dec := CASE v_item ->> 'size'
            WHEN 'HALF' THEN COALESCE(
              v_mp.approved_base_half_pkr,
              v_mp.approved_supply_half_pkr::NUMERIC,
              v_mp.approved_base_std_pkr,
              v_mp.approved_supply_standard_pkr::NUMERIC,
              (SELECT COALESCE(p.half_retail_price_pkr, p.base_retail_price_pkr) FROM public.products p WHERE p.id = v_item ->> 'product_id')
            )
            WHEN 'FULL' THEN COALESCE(
              v_mp.approved_base_full_pkr,
              v_mp.approved_supply_full_pkr::NUMERIC,
              v_mp.approved_base_std_pkr,
              v_mp.approved_supply_standard_pkr::NUMERIC,
              (SELECT COALESCE(p.full_retail_price_pkr, p.base_retail_price_pkr) FROM public.products p WHERE p.id = v_item ->> 'product_id')
            )
            ELSE COALESCE(
              v_mp.approved_base_std_pkr,
              v_mp.approved_supply_standard_pkr::NUMERIC,
              (SELECT p.base_retail_price_pkr FROM public.products p WHERE p.id = v_item ->> 'product_id')
            )
          END;$new$;
BEGIN
  SELECT pg_get_functiondef('public._select_best_merchant(text,double precision,double precision,jsonb,text)'::regprocedure)
    INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'MATCHING_FUNCTION_MISSING';
  END IF;
  IF position('SELECT p.base_retail_price_pkr FROM public.products p WHERE p.id = v_item ->> ''product_id''' IN v_def) > 0 THEN
    NULL;
  ELSIF position(v_old IN v_def) = 0 THEN
    RAISE EXCEPTION 'MATCHING_SUPPLY_FALLBACK_MISSING';
  ELSE
    EXECUTE replace(v_def, v_old, v_new);
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
