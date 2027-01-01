-- Merchant shop pins become delivery coverage.
-- After Super Admin approval, the kitchen location is published as a delivery
-- area. Checkout then serves customers who sit inside a nearby kitchen radius,
-- and caches that coverage cell for the next order from the same place.

CREATE TABLE IF NOT EXISTS public.delivery_coverage_cache (
  cell_key TEXT PRIMARY KEY,
  center_lat DOUBLE PRECISION NOT NULL,
  center_lng DOUBLE PRECISION NOT NULL,
  merchant_ids TEXT[] NOT NULL DEFAULT '{}',
  area_id TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.delivery_coverage_cache ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.coverage_cell_key(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT TRIM(TO_CHAR(ROUND(p_lat::NUMERIC, 3), '990.000'))
      || ','
      || TRIM(TO_CHAR(ROUND(p_lng::NUMERIC, 3), '990.000'));
$$;

CREATE OR REPLACE FUNCTION public.invalidate_delivery_coverage_cache()
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  DELETE FROM public.delivery_coverage_cache
  WHERE cell_key IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION public.merchant_covers_pin(
  p_merchant_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant RECORD;
  v_area RECORD;
BEGIN
  SELECT id, lat, lng, max_delivery_radius_km, is_active, status
    INTO v_merchant
  FROM public.merchants
  WHERE id = p_merchant_id;

  IF NOT FOUND
     OR NOT COALESCE(v_merchant.is_active, FALSE)
     OR v_merchant.status <> 'ACTIVE'
     OR v_merchant.lat IS NULL
     OR v_merchant.lng IS NULL THEN
    RETURN FALSE;
  END IF;

  IF public.haversine_km(v_merchant.lat, v_merchant.lng, p_lat, p_lng)
     <= GREATEST(0.5, COALESCE(v_merchant.max_delivery_radius_km, 8)) THEN
    RETURN TRUE;
  END IF;

  FOR v_area IN
    SELECT a.center_lat, a.center_lng,
           public.merchant_area_radius_km(p_merchant_id, a.id) AS radius_km
    FROM public.delivery_area_merchants dam
    JOIN public.delivery_areas a ON a.id = dam.area_id
    WHERE dam.merchant_id = p_merchant_id
      AND dam.is_active = TRUE
      AND a.is_active = TRUE
  LOOP
    IF public.haversine_km(v_area.center_lat, v_area.center_lng, p_lat, p_lng)
       <= GREATEST(0.5, COALESCE(v_area.radius_km, 8)) THEN
      RETURN TRUE;
    END IF;
  END LOOP;

  RETURN FALSE;
END;
$$;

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
  IF v_city IS NULL THEN
    v_city := CASE
      WHEN COALESCE(v_merchant.address, '') ILIKE '%islamabad%' THEN 'Islamabad'
      WHEN COALESCE(v_merchant.address, '') ILIKE '%lahore%' THEN 'Lahore'
      WHEN COALESCE(v_merchant.address, '') ILIKE '%karachi%' THEN 'Karachi'
      ELSE 'Rawalpindi'
    END;
  END IF;
  v_name := COALESCE(
    NULLIF(TRIM(COALESCE(v_req.area_name, '')), ''),
    NULLIF(TRIM(v_merchant.name), ''),
    'Kitchen coverage'
  );
  v_label := v_name || ', ' || v_city;

  SELECT a.id INTO v_area_id
  FROM public.delivery_areas a
  WHERE lower(a.city) = lower(v_city)
    AND (
      lower(a.name) = lower(v_name)
      OR lower(a.display_label) = lower(v_label)
    )
  ORDER BY a.is_active DESC, a.sort_order, a.id
  LIMIT 1;

  IF v_area_id IS NULL THEN
    SELECT a.id INTO v_area_id
    FROM public.delivery_areas a
    WHERE a.is_active = TRUE
      AND public.haversine_km(v_merchant.lat, v_merchant.lng, a.center_lat, a.center_lng) <= 1.2
    ORDER BY public.haversine_km(v_merchant.lat, v_merchant.lng, a.center_lat, a.center_lng) ASC
    LIMIT 1;
  END IF;

  IF v_area_id IS NULL THEN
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
  ELSE
    UPDATE public.delivery_areas
    SET is_active = TRUE,
        updated_at = NOW()
    WHERE id = v_area_id;
  END IF;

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

REVOKE ALL ON FUNCTION public.coverage_cell_key(DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.invalidate_delivery_coverage_cache() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.merchant_covers_pin(TEXT, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.merchant_publish_shop_coverage(TEXT) FROM PUBLIC, anon, authenticated;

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

  PERFORM public.merchant_publish_shop_coverage(v_merchant);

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

CREATE OR REPLACE FUNCTION public.merchants_covering_customer(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION
)
RETURNS TEXT[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_key TEXT := public.coverage_cell_key(p_lat, p_lng);
  v_ids TEXT[];
BEGIN
  SELECT merchant_ids INTO v_ids
  FROM public.delivery_coverage_cache
  WHERE cell_key = v_key
    AND updated_at > NOW() - INTERVAL '6 hours';
  IF FOUND THEN
    RETURN COALESCE(v_ids, '{}');
  END IF;

  SELECT COALESCE(array_agg(m.id ORDER BY public.haversine_km(m.lat, m.lng, p_lat, p_lng)), '{}')
    INTO v_ids
  FROM public.merchants m
  WHERE public.merchant_covers_pin(m.id, p_lat, p_lng);

  INSERT INTO public.delivery_coverage_cache (
    cell_key, center_lat, center_lng, merchant_ids, updated_at
  ) VALUES (
    v_key, p_lat, p_lng, COALESCE(v_ids, '{}'), NOW()
  )
  ON CONFLICT (cell_key) DO UPDATE SET
    center_lat = EXCLUDED.center_lat,
    center_lng = EXCLUDED.center_lng,
    merchant_ids = EXCLUDED.merchant_ids,
    updated_at = NOW();

  RETURN COALESCE(v_ids, '{}');
END;
$$;

REVOKE ALL ON FUNCTION public.merchants_covering_customer(DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchants_covering_customer(DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

-- Publish coverage for kitchens that are already approved.
DO $$
DECLARE
  v_id TEXT;
BEGIN
  FOR v_id IN
    SELECT id FROM public.merchants
    WHERE is_active = TRUE AND status = 'ACTIVE'
  LOOP
    PERFORM public.merchant_publish_shop_coverage(v_id);
  END LOOP;
END;
$$;

-- After approval, publish the kitchen pin onto the admin delivery-area list.
DO $$
DECLARE
  v_def TEXT;
  v_old TEXT := $old$    UPDATE public.profiles
    SET role = 'MERCHANT',
        merchant_id = v_merchant_id,
        status = 'ACTIVE',
        updated_at = NOW()
    WHERE id = v_req.applicant_uid;$old$;
  v_new TEXT := $new$    UPDATE public.profiles
    SET role = 'MERCHANT',
        merchant_id = v_merchant_id,
        status = 'ACTIVE',
        updated_at = NOW()
    WHERE id = v_req.applicant_uid;

    PERFORM public.merchant_publish_shop_coverage(v_merchant_id);$new$;
BEGIN
  SELECT replace(pg_get_functiondef('public.admin_review_onboarding_request(uuid,text,text)'::regprocedure), chr(13), '')
    INTO v_def;
  v_old := replace(v_old, chr(13), '');
  v_new := replace(v_new, chr(13), '');
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'ONBOARDING_REVIEW_MISSING';
  END IF;
  IF position('merchant_publish_shop_coverage(v_merchant_id)' IN v_def) > 0 THEN
    NULL;
  ELSIF position(v_old IN v_def) > 0 THEN
    EXECUTE replace(v_def, v_old, v_new);
  ELSIF position(replace(v_old, chr(10), chr(13) || chr(10)) IN v_def) > 0 THEN
    EXECUTE replace(
      v_def,
      replace(v_old, chr(10), chr(13) || chr(10)),
      replace(v_new, chr(10), chr(13) || chr(10))
    );
  ELSIF position('WHERE id = v_req.applicant_uid;' IN v_def) > 0 THEN
    EXECUTE regexp_replace(
      v_def,
      'WHERE id = v_req\.applicant_uid;',
      'WHERE id = v_req.applicant_uid;' || chr(10) || chr(10) ||
      '    PERFORM public.merchant_publish_shop_coverage(v_merchant_id);'
    );
  ELSE
    RAISE EXCEPTION 'ONBOARDING_APPROVAL_PATCH_MISSING';
  END IF;
END;
$$;

-- Checkout can use any open kitchen whose radius covers the customer pin.
DO $$
DECLARE
  v_def TEXT;
  v_old_count TEXT := $old$
  FROM public.delivery_area_merchants dam
  JOIN public.merchants m ON m.id = dam.merchant_id
  CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
  WHERE dam.area_id = p_area_id
    AND dam.is_active = TRUE
    AND m.is_active = TRUE
    AND m.status = 'ACTIVE'
    AND (v_first_deal_merchant_id IS NULL OR m.id = v_first_deal_merchant_id);$old$;
  v_new_count TEXT := $new$
  FROM public.merchants m
  CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
  WHERE m.is_active = TRUE
    AND m.status = 'ACTIVE'
    AND m.lat IS NOT NULL
    AND m.lng IS NOT NULL
    AND (v_first_deal_merchant_id IS NULL OR m.id = v_first_deal_merchant_id)
    AND (
      m.id = ANY(public.merchants_covering_customer(p_lat, p_lng))
      OR EXISTS (
        SELECT 1 FROM public.delivery_area_merchants dam
        WHERE dam.merchant_id = m.id
          AND dam.area_id = p_area_id
          AND dam.is_active = TRUE
      )
    );$new$;
  v_old_cand TEXT := $old$
    FROM public.delivery_area_merchants dam
    JOIN public.merchants m ON m.id = dam.merchant_id
    JOIN public.merchant_private_configs cfg ON cfg.merchant_id = m.id
    CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
    WHERE dam.area_id = p_area_id
      AND dam.is_active = TRUE
      AND m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND (v_first_deal_merchant_id IS NULL OR m.id = v_first_deal_merchant_id)
      AND COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) = TRUE$old$;
  v_new_cand TEXT := $new$
    FROM public.merchants m
    JOIN public.merchant_private_configs cfg ON cfg.merchant_id = m.id
    CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, v_now) AS eval) av
    WHERE m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND m.lat IS NOT NULL
      AND m.lng IS NOT NULL
      AND (v_first_deal_merchant_id IS NULL OR m.id = v_first_deal_merchant_id)
      AND COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) = TRUE
      AND (
        m.id = ANY(public.merchants_covering_customer(p_lat, p_lng))
        OR EXISTS (
          SELECT 1 FROM public.delivery_area_merchants dam
          WHERE dam.merchant_id = m.id
            AND dam.area_id = p_area_id
            AND dam.is_active = TRUE
        )
      )$new$;
  v_old_radius TEXT := 'IF v_dist_km > LEAST(public.merchant_area_radius_km(v_candidate.id, p_area_id), v_max_dist) THEN';
  v_new_radius TEXT := 'IF v_dist_km > LEAST(CASE WHEN public.merchant_covers_pin(v_candidate.id, p_lat, p_lng) THEN GREATEST(public.merchant_area_radius_km(v_candidate.id, p_area_id), COALESCE(v_candidate.max_delivery_radius_km, 8)) ELSE public.merchant_area_radius_km(v_candidate.id, p_area_id) END, v_max_dist) THEN';
BEGIN
  SELECT replace(pg_get_functiondef('public._select_best_merchant(text,double precision,double precision,jsonb,text)'::regprocedure), chr(13), '')
    INTO v_def;
  v_old_count := replace(v_old_count, chr(13), '');
  v_new_count := replace(v_new_count, chr(13), '');
  v_old_cand := replace(v_old_cand, chr(13), '');
  v_new_cand := replace(v_new_cand, chr(13), '');
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'MATCHING_FUNCTION_MISSING';
  END IF;
  IF position('merchants_covering_customer(p_lat, p_lng)' IN v_def) = 0 THEN
    IF position(v_old_count IN v_def) = 0 THEN
      RAISE EXCEPTION 'MATCHING_OPEN_COUNT_MISSING';
    END IF;
    IF position(v_old_cand IN v_def) = 0 THEN
      RAISE EXCEPTION 'MATCHING_CANDIDATE_QUERY_MISSING';
    END IF;
    v_def := replace(v_def, v_old_count, v_new_count);
    v_def := replace(v_def, v_old_cand, v_new_cand);
  END IF;
  IF position('merchant_covers_pin(v_candidate.id, p_lat, p_lng)' IN v_def) = 0 THEN
    IF position(v_old_radius IN v_def) = 0 THEN
      RAISE EXCEPTION 'MATCHING_RADIUS_CHECK_MISSING';
    END IF;
    v_def := replace(v_def, v_old_radius, v_new_radius);
  END IF;
  EXECUTE v_def;
END;
$$;

-- Keep the coverage cache fresh when a kitchen changes area coverage.
DO $$
DECLARE
  v_def TEXT;
BEGIN
  SELECT replace(pg_get_functiondef('public.merchant_set_area_radius(text,double precision)'::regprocedure), chr(13), '')
    INTO v_def;
  IF v_def IS NOT NULL
     AND position('invalidate_delivery_coverage_cache()' IN v_def) = 0
     AND position('RETURN public.merchant_list_delivery_areas();' IN v_def) > 0 THEN
    EXECUTE replace(
      v_def,
      'RETURN public.merchant_list_delivery_areas();',
      'PERFORM public.invalidate_delivery_coverage_cache();' || chr(10) ||
      '  RETURN public.merchant_list_delivery_areas();'
    );
  END IF;

  SELECT replace(pg_get_functiondef('public.merchant_create_delivery_area(text,text,text,double precision,double precision,double precision)'::regprocedure), chr(13), '')
    INTO v_def;
  IF v_def IS NOT NULL
     AND position('invalidate_delivery_coverage_cache()' IN v_def) = 0
     AND position('RETURN jsonb_build_object(' IN v_def) > 0 THEN
    EXECUTE replace(
      v_def,
      'RETURN jsonb_build_object(',
      'PERFORM public.invalidate_delivery_coverage_cache();' || chr(10) ||
      '  RETURN jsonb_build_object('
    );
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
