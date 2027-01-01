-- Every approved kitchen pin is published as its own admin delivery area.
-- Merchant-added locations stay coverage, and checkout keeps using the cache.

CREATE OR REPLACE FUNCTION public.merchant_publish_shop_coverage(
  p_merchant_id TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant RECORD;
  v_req RECORD;
  v_area_id TEXT;
  v_name TEXT;
  v_city TEXT;
  v_label TEXT;
  v_radius DOUBLE PRECISION;
BEGIN
  SELECT id, name, address, lat, lng, max_delivery_radius_km, is_active, status
    INTO v_merchant
  FROM public.merchants
  WHERE id = p_merchant_id;

  IF NOT FOUND OR v_merchant.lat IS NULL OR v_merchant.lng IS NULL THEN
    RETURN NULL;
  END IF;
  IF NOT COALESCE(v_merchant.is_active, FALSE) OR v_merchant.status <> 'ACTIVE' THEN
    RETURN NULL;
  END IF;

  SELECT city, area_name
    INTO v_req
  FROM public.merchant_onboarding_requests
  WHERE merchant_id = p_merchant_id
  ORDER BY reviewed_at DESC NULLS LAST, updated_at DESC
  LIMIT 1;

  v_radius := GREATEST(0.5, LEAST(30, COALESCE(v_merchant.max_delivery_radius_km, 7)));
  v_city := NULLIF(TRIM(COALESCE(v_req.city, '')), '');
  IF v_city IS NULL OR char_length(v_city) > 40 THEN
    v_city := CASE
      WHEN COALESCE(v_merchant.address, '') ILIKE '%islamabad%' THEN 'Islamabad'
      WHEN COALESCE(v_merchant.address, '') ILIKE '%lahore%' THEN 'Lahore'
      WHEN COALESCE(v_merchant.address, '') ILIKE '%karachi%' THEN 'Karachi'
      ELSE 'Rawalpindi'
    END;
  END IF;
  IF v_merchant.lat BETWEEN 33.45 AND 33.80
     AND v_merchant.lng BETWEEN 72.80 AND 73.30
     AND lower(v_city) = 'islamabad'
     AND COALESCE(v_merchant.address, '') NOT ILIKE '%islamabad%' THEN
    v_city := 'Rawalpindi';
  END IF;
  v_name := COALESCE(
    NULLIF(TRIM(v_merchant.name), ''),
    'Kitchen coverage'
  );
  v_label := v_name || ', ' || v_city;
  v_area_id := 'area_shop_' || regexp_replace(v_merchant.id, '[^a-zA-Z0-9_]+', '_', 'g');

  INSERT INTO public.delivery_areas (
    id, city, name, display_label, center_lat, center_lng, radius_km,
    delivery_fee_pkr, free_delivery_threshold_pkr, min_order_pkr,
    is_active, sort_order, updated_at
  ) VALUES (
    v_area_id, v_city, v_name, v_label, v_merchant.lat, v_merchant.lng, v_radius,
    100, 1500, 0, TRUE,
    COALESCE((SELECT MAX(sort_order) + 1 FROM public.delivery_areas), 1),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    city = EXCLUDED.city,
    name = EXCLUDED.name,
    display_label = EXCLUDED.display_label,
    center_lat = EXCLUDED.center_lat,
    center_lng = EXCLUDED.center_lng,
    radius_km = EXCLUDED.radius_km,
    is_active = TRUE,
    updated_at = NOW();

  INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active, radius_km)
  VALUES (v_area_id, v_merchant.id, TRUE, v_radius)
  ON CONFLICT (area_id, merchant_id)
  DO UPDATE SET
    is_active = TRUE,
    radius_km = COALESCE(public.delivery_area_merchants.radius_km, EXCLUDED.radius_km);

  PERFORM public.merchant_link_shop_to_nearest_area(v_merchant.id);
  PERFORM public.invalidate_delivery_coverage_cache();
  RETURN v_area_id;
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_publish_shop_coverage(TEXT) FROM PUBLIC, anon, authenticated;

-- Publish shop pins that are already approved.
DO $$
DECLARE
  v_id TEXT;
BEGIN
  FOR v_id IN
    SELECT id FROM public.merchants
    WHERE is_active = TRUE AND status = 'ACTIVE'
      AND lat IS NOT NULL AND lng IS NOT NULL
  LOOP
    PERFORM public.merchant_publish_shop_coverage(v_id);
  END LOOP;
END;
$$;

NOTIFY pgrst, 'reload schema';
