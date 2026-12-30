-- Merchant delivery-area selection against the live coverage table.
-- Orders and catalog already route kitchens through delivery_area_merchants.

CREATE OR REPLACE FUNCTION public.merchant_require_active_kitchen()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT;
  v_role TEXT;
  v_profile_status TEXT;
  v_merchant_status TEXT;
  v_active BOOLEAN;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  SELECT merchant_id, role, status
    INTO v_id, v_role, v_profile_status
  FROM public.profiles
  WHERE id = auth.uid();

  IF v_id IS NULL OR v_role IS DISTINCT FROM 'MERCHANT' OR v_profile_status IS DISTINCT FROM 'ACTIVE' THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT status, is_active
    INTO v_merchant_status, v_active
  FROM public.merchants
  WHERE id = v_id;

  IF v_merchant_status IS DISTINCT FROM 'ACTIVE' OR NOT COALESCE(v_active, FALSE) THEN
    RAISE EXCEPTION 'This kitchen is not active.';
  END IF;

  RETURN v_id;
END;
$$;

DROP POLICY IF EXISTS "merchant_read_own_area_coverage" ON public.delivery_area_merchants;
CREATE POLICY "merchant_read_own_area_coverage" ON public.delivery_area_merchants
  FOR SELECT USING (
    merchant_id = public.current_merchant_id()
    OR public.is_super_admin()
  );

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
      'selected', COALESCE(m.is_active, FALSE)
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
        INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active)
        VALUES (v_area, v_merchant, TRUE)
        ON CONFLICT (area_id, merchant_id)
        DO UPDATE SET is_active = TRUE;
      END IF;
    END LOOP;
  END IF;

  RETURN public.merchant_list_delivery_areas();
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_require_active_kitchen() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_list_delivery_areas() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_set_delivery_areas(TEXT[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_delivery_areas() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_delivery_areas(TEXT[]) TO authenticated;
GRANT SELECT ON public.delivery_area_merchants TO authenticated;

NOTIFY pgrst, 'reload schema';
