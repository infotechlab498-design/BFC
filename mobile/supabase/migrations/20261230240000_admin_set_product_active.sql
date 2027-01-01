-- Super Admin Activate/Deactivate must flip catalog visibility without
-- rewriting prices. Merchant-owned products stay unpublished until approved.

CREATE OR REPLACE FUNCTION public.admin_set_product_active(
  p_product_id TEXT,
  p_active BOOLEAN,
  p_reason TEXT DEFAULT 'Admin product activation change'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_product public.products%ROWTYPE;
  v_approved BOOLEAN := TRUE;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = p_product_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;

  IF v_product.owner_merchant_id IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.merchant_products mp
      WHERE mp.merchant_id = v_product.owner_merchant_id
        AND mp.product_id = v_product.id
        AND mp.approval_status = 'APPROVED'
        AND COALESCE(mp.has_pending_price_change, FALSE) = FALSE
    ) INTO v_approved;

    UPDATE public.merchant_products
    SET is_available = COALESCE(p_active, FALSE),
        updated_at = NOW()
    WHERE merchant_id = v_product.owner_merchant_id
      AND product_id = v_product.id;
  END IF;

  UPDATE public.products
  SET is_active = COALESCE(p_active, FALSE)
        AND (v_product.owner_merchant_id IS NULL OR v_approved),
      is_available = COALESCE(p_active, FALSE),
      updated_at = NOW()
  WHERE id = v_product.id;

  UPDATE public.product_categories
  SET item_count = (
        SELECT COUNT(*)::INT
        FROM public.products
        WHERE category_id = v_product.category_id
          AND is_active = TRUE
      ),
      updated_at = NOW()
  WHERE id = v_product.category_id;

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  )
  VALUES (
    auth.uid(),
    'SUPER_ADMIN',
    CASE WHEN COALESCE(p_active, FALSE) THEN 'ACTIVATE_PRODUCT' ELSE 'DEACTIVATE_PRODUCT' END,
    'products',
    v_product.id,
    jsonb_build_object('is_active', v_product.is_active, 'is_available', v_product.is_available),
    jsonb_build_object(
      'is_active', COALESCE(p_active, FALSE) AND (v_product.owner_merchant_id IS NULL OR v_approved),
      'is_available', COALESCE(p_active, FALSE)
    ),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Admin product activation change')
  );

  RETURN jsonb_build_object(
    'product_id', v_product.id,
    'is_active', COALESCE(p_active, FALSE) AND (v_product.owner_merchant_id IS NULL OR v_approved),
    'approval_required', v_product.owner_merchant_id IS NOT NULL AND NOT v_approved
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_product_active(TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_product_active(TEXT, BOOLEAN, TEXT) TO authenticated;
