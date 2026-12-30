-- Merchants can add a delivery area from the kitchen Areas screen.
-- The area id is generated on the server. The new area is enabled for the
-- creating kitchen. An existing city + name match is reused instead of duplicated.

CREATE OR REPLACE FUNCTION public.merchant_area_slug(p_value TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT TRIM(BOTH '_' FROM LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_value, '')), '[^a-zA-Z0-9]+', '_', 'g')));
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

  INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active)
  VALUES (v_id, v_merchant, TRUE)
  ON CONFLICT (area_id, merchant_id)
  DO UPDATE SET is_active = TRUE;

  RETURN jsonb_build_object(
    'id', v_id,
    'name', v_name,
    'city', v_city,
    'display_label', v_label,
    'reused', v_reused,
    'areas', public.merchant_list_delivery_areas()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_area_slug(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_create_delivery_area(TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_create_delivery_area(TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

NOTIFY pgrst, 'reload schema';
