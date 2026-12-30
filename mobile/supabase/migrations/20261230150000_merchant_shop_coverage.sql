-- Merchants can save the kitchen pin and the distance used to deliver orders.
-- Area creation still stores the same radius on the new delivery area.

CREATE OR REPLACE FUNCTION public.merchant_update_shop_coverage(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_max_radius_km DOUBLE PRECISION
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
  IF p_max_radius_km IS NULL OR p_max_radius_km < 0.5 OR p_max_radius_km > 30 THEN
    RAISE EXCEPTION 'AREA_RADIUS_INVALID';
  END IF;

  UPDATE public.merchants
  SET lat = p_lat,
      lng = p_lng,
      max_delivery_radius_km = p_max_radius_km,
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

REVOKE ALL ON FUNCTION public.merchant_update_shop_coverage(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_update_shop_coverage(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

NOTIFY pgrst, 'reload schema';
