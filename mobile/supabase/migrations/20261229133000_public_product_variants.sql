-- Customer menus need approved size prices. Recreate the public variants
-- reader if it is missing, and return only customer prices.

CREATE OR REPLACE FUNCTION public.get_public_product_variants()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', v.id,
    'product_id', v.product_id,
    'name', v.display_name,
    'price_pkr', ROUND(v.approved_customer_price_pkr)::INT,
    'sort_order', v.sort_order
  ) ORDER BY v.product_id, v.sort_order), '[]'::jsonb)
  FROM public.merchant_product_variants v
  JOIN public.products p ON p.id = v.product_id
  WHERE v.is_active
    AND v.approval_status = 'APPROVED'
    AND v.approved_customer_price_pkr IS NOT NULL
    AND p.is_active;
$$;

REVOKE ALL ON FUNCTION public.get_public_product_variants() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_product_variants() TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
