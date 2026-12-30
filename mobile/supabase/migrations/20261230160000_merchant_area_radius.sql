-- Each kitchen keeps its own delivery radius for a shared area.
-- Merchant A can cover F-10 within 3 km while merchant B covers the same
-- area with a larger radius. Matching uses the kitchen coverage radius,
-- not the shared delivery_areas.radius_km value.

ALTER TABLE public.delivery_area_merchants
  ADD COLUMN IF NOT EXISTS radius_km DOUBLE PRECISION;

UPDATE public.delivery_area_merchants dam
SET radius_km = COALESCE(m.max_delivery_radius_km, a.radius_km, 8)
FROM public.merchants m, public.delivery_areas a
WHERE dam.merchant_id = m.id
  AND dam.area_id = a.id
  AND dam.radius_km IS NULL;

ALTER TABLE public.delivery_area_merchants
  DROP CONSTRAINT IF EXISTS delivery_area_merchants_radius_km_check;

ALTER TABLE public.delivery_area_merchants
  ADD CONSTRAINT delivery_area_merchants_radius_km_check
  CHECK (radius_km IS NULL OR (radius_km >= 0.5 AND radius_km <= 30));

CREATE OR REPLACE FUNCTION public.merchant_area_radius_km(
  p_merchant_id TEXT,
  p_area_id TEXT
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    dam.radius_km,
    m.max_delivery_radius_km,
    a.radius_km,
    8
  )
  FROM public.merchants m
  JOIN public.delivery_areas a ON a.id = p_area_id
  LEFT JOIN public.delivery_area_merchants dam
    ON dam.merchant_id = m.id
   AND dam.area_id = a.id
  WHERE m.id = p_merchant_id;
$$;

CREATE OR REPLACE FUNCTION public.merchant_default_area_radius_km(
  p_merchant_id TEXT,
  p_area_id TEXT
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT GREATEST(
    0.5,
    LEAST(
      30,
      COALESCE(
        (SELECT radius_km FROM public.delivery_area_merchants
          WHERE merchant_id = p_merchant_id AND area_id = p_area_id),
        (SELECT max_delivery_radius_km FROM public.merchants WHERE id = p_merchant_id),
        (SELECT radius_km FROM public.delivery_areas WHERE id = p_area_id),
        8
      )
    )
  );
$$;

CREATE OR REPLACE FUNCTION public.merchant_list_delivery_areas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
BEGIN
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id,
      'label', a.display_label,
      'city', a.city,
      'selected', COALESCE(m.is_active, FALSE),
      'radius_km', CASE
        WHEN COALESCE(m.is_active, FALSE) THEN public.merchant_area_radius_km(v_merchant, a.id)
        ELSE NULL
      END
    ) ORDER BY a.sort_order, a.display_label)
    FROM public.delivery_areas a
    LEFT JOIN public.delivery_area_merchants m
      ON m.area_id = a.id
     AND m.merchant_id = v_merchant
    WHERE a.is_active
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_set_delivery_areas(p_area_ids TEXT[])
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
  v_area TEXT;
BEGIN
  UPDATE public.delivery_area_merchants
  SET is_active = FALSE
  WHERE merchant_id = v_merchant;

  IF p_area_ids IS NOT NULL THEN
    FOREACH v_area IN ARRAY p_area_ids
    LOOP
      IF EXISTS (
        SELECT 1 FROM public.delivery_areas
        WHERE id = v_area AND is_active
      ) THEN
        INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active, radius_km)
        VALUES (
          v_area,
          v_merchant,
          TRUE,
          public.merchant_default_area_radius_km(v_merchant, v_area)
        )
        ON CONFLICT (area_id, merchant_id)
        DO UPDATE SET
          is_active = TRUE,
          radius_km = COALESCE(
            public.delivery_area_merchants.radius_km,
            EXCLUDED.radius_km
          );
      END IF;
    END LOOP;
  END IF;

  RETURN public.merchant_list_delivery_areas();
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_set_area_radius(
  p_area_id TEXT,
  p_radius_km DOUBLE PRECISION
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
BEGIN
  IF p_radius_km IS NULL OR p_radius_km < 0.5 OR p_radius_km > 30 THEN
    RAISE EXCEPTION 'AREA_RADIUS_INVALID';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.delivery_areas
    WHERE id = p_area_id AND is_active
  ) THEN
    RAISE EXCEPTION 'AREA_LOCATION_REQUIRED';
  END IF;

  INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active, radius_km)
  VALUES (p_area_id, v_merchant, TRUE, p_radius_km)
  ON CONFLICT (area_id, merchant_id)
  DO UPDATE SET
    is_active = TRUE,
    radius_km = EXCLUDED.radius_km;

  RETURN public.merchant_list_delivery_areas();
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_create_delivery_area(
  p_name TEXT,
  p_city TEXT,
  p_display_label TEXT,
  p_center_lat DOUBLE PRECISION,
  p_center_lng DOUBLE PRECISION,
  p_radius_km DOUBLE PRECISION DEFAULT 7
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
  v_name TEXT := TRIM(COALESCE(p_name, ''));
  v_city TEXT := TRIM(COALESCE(p_city, ''));
  v_label TEXT := TRIM(COALESCE(p_display_label, ''));
  v_id TEXT;
  v_base TEXT;
  v_suffix INT := 2;
  v_existing TEXT;
  v_reused BOOLEAN := FALSE;
BEGIN
  IF char_length(v_name) < 2 THEN
    RAISE EXCEPTION 'AREA_NAME_REQUIRED';
  END IF;
  IF char_length(v_city) < 2 THEN
    RAISE EXCEPTION 'AREA_CITY_REQUIRED';
  END IF;
  IF p_center_lat IS NULL OR p_center_lng IS NULL
     OR p_center_lat NOT BETWEEN -90 AND 90
     OR p_center_lng NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'AREA_LOCATION_REQUIRED';
  END IF;
  IF p_radius_km IS NULL OR p_radius_km < 0.5 OR p_radius_km > 30 THEN
    RAISE EXCEPTION 'AREA_RADIUS_INVALID';
  END IF;
  IF v_label = '' THEN
    v_label := v_name || ', ' || v_city;
  END IF;

  SELECT a.id
    INTO v_existing
  FROM public.delivery_areas a
  WHERE lower(a.city) = lower(v_city)
    AND lower(a.name) = lower(v_name)
  ORDER BY a.is_active DESC, a.sort_order, a.id
  LIMIT 1;

  IF v_existing IS NOT NULL THEN
    v_id := v_existing;
    v_reused := TRUE;
    UPDATE public.delivery_areas
    SET is_active = TRUE,
        updated_at = NOW()
    WHERE id = v_id
      AND is_active = FALSE;
  ELSE
    v_base := 'area_' || public.merchant_area_slug(v_city) || '_' || public.merchant_area_slug(v_name);
    IF v_base = 'area__' OR v_base = 'area_' THEN
      v_base := 'area_' || REPLACE(gen_random_uuid()::TEXT, '-', '');
    END IF;
    v_id := v_base;
    WHILE EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = v_id) LOOP
      v_id := v_base || '_' || v_suffix::TEXT;
      v_suffix := v_suffix + 1;
    END LOOP;

    INSERT INTO public.delivery_areas (
      id, city, name, display_label, center_lat, center_lng, radius_km,
      delivery_fee_pkr, free_delivery_threshold_pkr, min_order_pkr,
      is_active, sort_order, updated_at
    ) VALUES (
      v_id, v_city, v_name, v_label, p_center_lat, p_center_lng, GREATEST(p_radius_km, 0.5),
      100, 1500, 0, TRUE,
      COALESCE((SELECT MAX(sort_order) + 1 FROM public.delivery_areas), 1),
      NOW()
    );
  END IF;

  INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active, radius_km)
  VALUES (v_id, v_merchant, TRUE, p_radius_km)
  ON CONFLICT (area_id, merchant_id)
  DO UPDATE SET
    is_active = TRUE,
    radius_km = EXCLUDED.radius_km;

  RETURN jsonb_build_object(
    'id', v_id,
    'name', v_name,
    'city', v_city,
    'display_label', v_label,
    'radius_km', p_radius_km,
    'reused', v_reused,
    'areas', public.merchant_list_delivery_areas()
  );
END;
$$;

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

DO $$
DECLARE
  v_def TEXT;
  v_old TEXT := 'IF v_dist_km > LEAST(v_candidate.max_delivery_radius_km, v_area.radius_km, v_max_dist) THEN';
  v_new TEXT := 'IF v_dist_km > LEAST(public.merchant_area_radius_km(v_candidate.id, p_area_id), v_max_dist) THEN';
BEGIN
  SELECT pg_get_functiondef('public._select_best_merchant(text,double precision,double precision,jsonb,text)'::regprocedure)
    INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'MATCHING_FUNCTION_MISSING';
  END IF;
  IF position(v_new IN v_def) > 0 THEN
    NULL;
  ELSIF position(v_old IN v_def) = 0 THEN
    RAISE EXCEPTION 'MATCHING_RADIUS_CHECK_MISSING';
  ELSE
    EXECUTE replace(v_def, v_old, v_new);
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_area_radius_km(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_default_area_radius_km(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_list_delivery_areas() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_set_delivery_areas(TEXT[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_set_area_radius(TEXT, DOUBLE PRECISION) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_create_delivery_area(TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_update_shop_coverage(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_delivery_areas() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_delivery_areas(TEXT[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_area_radius(TEXT, DOUBLE PRECISION) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_create_delivery_area(TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_update_shop_coverage(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

NOTIFY pgrst, 'reload schema';
