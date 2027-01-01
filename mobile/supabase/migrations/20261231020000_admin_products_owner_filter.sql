-- Super Admin Products merchant filter returns only products owned by the
-- selected merchant. Shared platform catalog rows stay on All merchants and
-- keep their platform label instead of being rewritten as the selected kitchen.

CREATE OR REPLACE FUNCTION public.admin_list_products(
  p_search TEXT DEFAULT NULL,
  p_category_id TEXT DEFAULT NULL,
  p_include_inactive BOOLEAN DEFAULT TRUE,
  p_limit INT DEFAULT 40,
  p_offset INT DEFAULT 0,
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB;
  v_search TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
  v_cat TEXT := NULLIF(TRIM(COALESCE(p_category_id, '')), '');
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 300);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      p.id,
      p.category_id,
      COALESCE(c.name, p.category_id) AS category_name,
      p.name,
      p.description,
      p.image_key,
      p.image_url,
      p.base_retail_price_pkr,
      p.is_available,
      p.is_active,
      p.owner_merchant_id,
      p.owner_merchant_id AS merchant_id,
      m.name AS merchant_name,
      COALESCE(mp.platform_markup_percent, p.platform_markup_percent) AS product_markup_percent,
      CASE
        WHEN p.owner_merchant_id IS NULL THEN NULL
        ELSE public._get_effective_merchant_platform_charge_percent_internal(
          p.owner_merchant_id,
          NOW()
        )
      END AS merchant_markup_percent,
      CASE
        WHEN p.owner_merchant_id IS NULL THEN p.platform_markup_percent
        ELSE public._get_effective_product_markup_percent(
          p.owner_merchant_id,
          p.id
        )
      END AS effective_markup_percent,
      COALESCE(
        mp.approved_supply_standard_pkr,
        mp.pending_supply_standard_pkr
      ) AS merchant_price_pkr,
      mp.approval_status,
      (
        SELECT COUNT(*)::INT
        FROM public.merchant_product_variants v
        WHERE v.product_id = p.id
          AND v.is_active
          AND (
            p.owner_merchant_id IS NULL
            OR v.merchant_id = p.owner_merchant_id
          )
      ) AS variant_count
    FROM public.products p
    LEFT JOIN public.product_categories c ON c.id = p.category_id
    LEFT JOIN public.merchant_products mp
      ON mp.product_id = p.id
     AND mp.merchant_id = p.owner_merchant_id
    LEFT JOIN public.merchants m
      ON m.id = p.owner_merchant_id
    WHERE (COALESCE(p_include_inactive, TRUE) OR p.is_active = TRUE)
      AND (v_cat IS NULL OR v_cat = 'ALL' OR p.category_id = v_cat)
      AND (v_merchant IS NULL OR p.owner_merchant_id = v_merchant)
      AND (
        v_search IS NULL
        OR p.name ILIKE '%' || v_search || '%'
        OR p.description ILIKE '%' || v_search || '%'
        OR p.id ILIKE '%' || v_search || '%'
        OR COALESCE(m.name, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY p.sort_order ASC, p.name ASC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_products(TEXT, TEXT, BOOLEAN, INT, INT, TEXT) TO authenticated;
