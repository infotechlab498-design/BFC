-- Merchant variant prices: save each size, keep the last approved price live,
-- and publish approved customer prices after Super Admin review.

CREATE OR REPLACE FUNCTION public.merchant_list_my_catalog_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
BEGIN
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', p.id,
      'title', p.name,
      'description', p.description,
      'price_pkr', COALESCE(
        mp.pending_supply_standard_pkr,
        mp.approved_supply_standard_pkr,
        p.base_retail_price_pkr
      ),
      'category_id', p.category_id,
      'image_url', p.image_url,
      'is_active', mp.is_available AND (p.is_active OR mp.approval_status = 'PENDING'),
      'approval_status', mp.approval_status,
      'has_pending_price_change', COALESCE(mp.has_pending_price_change, FALSE),
      'variants', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'id', v.id,
          'name', COALESCE(NULLIF(trim(v.pending_display_name), ''), v.display_name),
          'price_pkr', COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr)
        ) ORDER BY v.sort_order)
        FROM public.merchant_product_variants v
        WHERE v.merchant_id = v_merchant AND v.product_id = p.id AND v.is_active
      ), '[]'::jsonb)
    ) ORDER BY p.updated_at DESC)
    FROM public.merchant_products mp
    JOIN public.products p ON p.id = mp.product_id
    WHERE mp.merchant_id = v_merchant
      AND p.owner_merchant_id = v_merchant
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_upsert_catalog_product(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_id TEXT := trim(COALESCE(p_payload->>'product_id', ''));
  v_title TEXT := trim(COALESCE(p_payload->>'title', ''));
  v_description TEXT := trim(COALESCE(p_payload->>'description', ''));
  v_category TEXT := upper(trim(COALESCE(p_payload->>'category_id', 'PIZZA')));
  v_price INT := COALESCE((p_payload->>'price_pkr')::INT, 0);
  v_image TEXT := NULLIF(trim(COALESCE(p_payload->>'image_url', '')), '');
  v_variants JSONB := COALESCE(p_payload->'variants', '[]'::jsonb);
  v_variant JSONB;
  v_variant_id TEXT;
  v_name TEXT;
  v_variant_price NUMERIC;
  v_sort INT := 0;
  v_owner TEXT;
  v_status TEXT;
  v_approved_price INT;
  v_mode TEXT;
  v_existing public.merchant_product_variants%ROWTYPE;
  v_kept TEXT[] := ARRAY[]::TEXT[];
  v_variant_changed BOOLEAN := FALSE;
  v_min_price INT;
BEGIN
  IF jsonb_typeof(v_variants) <> 'array' THEN
    v_variants := '[]'::jsonb;
  END IF;

  IF jsonb_array_length(v_variants) > 0 THEN
    SELECT MIN((item->>'price_pkr')::INT)
      INTO v_min_price
    FROM jsonb_array_elements(v_variants) item
    WHERE length(trim(COALESCE(item->>'name', ''))) > 0
      AND COALESCE((item->>'price_pkr')::INT, 0) > 0;
    IF v_min_price IS NULL OR v_min_price <= 0 THEN
      RAISE EXCEPTION 'Each variant needs a name and a price greater than zero.';
    END IF;
    v_price := v_min_price;
  END IF;

  IF length(v_title) < 2 OR v_price <= 0 THEN
    RAISE EXCEPTION 'Product title and a price greater than zero are required.';
  END IF;
  IF v_category IN ('BURGER', 'BURGERS') THEN
    v_category := 'BURGERS';
  ELSIF v_category IN ('ROLL', 'ROLLS') THEN
    v_category := 'ROLLS';
  ELSIF v_category IN ('DRINK', 'DRINKS') THEN
    v_category := 'DRINKS';
  ELSIF v_category IN ('FRY', 'FRIES') THEN
    v_category := 'FRIES';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product_categories WHERE id = v_category) THEN
    v_category := 'PIZZA';
  END IF;

  IF v_id = '' THEN
    v_id := 'p_' || left(regexp_replace(lower(v_title), '[^a-z0-9]+', '_', 'g'), 18)
      || '_' || lower(right(extract(epoch FROM clock_timestamp())::bigint::text, 5));
  ELSE
    SELECT owner_merchant_id INTO v_owner
    FROM public.products
    WHERE id = v_id;
    IF v_owner IS DISTINCT FROM v_merchant THEN
      RAISE EXCEPTION 'This product belongs to another kitchen.';
    END IF;
  END IF;

  SELECT approval_status, approved_supply_standard_pkr, pricing_mode
    INTO v_status, v_approved_price, v_mode
  FROM public.merchant_products
  WHERE merchant_id = v_merchant AND product_id = v_id;

  INSERT INTO public.products (
    id, category_id, name, description, image_key, image_url,
    base_retail_price_pkr, is_available, is_active, owner_merchant_id
  ) VALUES (
    v_id, v_category, v_title, v_description, v_category, v_image,
    v_price, FALSE, FALSE, v_merchant
  )
  ON CONFLICT (id) DO UPDATE SET
    category_id = EXCLUDED.category_id,
    name = EXCLUDED.name,
    description = EXCLUDED.description,
    image_url = COALESCE(EXCLUDED.image_url, public.products.image_url),
    owner_merchant_id = v_merchant,
    updated_at = NOW()
  WHERE public.products.owner_merchant_id = v_merchant;

  IF v_status = 'APPROVED' THEN
    UPDATE public.merchant_products
    SET pending_supply_standard_pkr = v_price,
        pending_base_std_pkr = v_price,
        has_pending_price_change = (v_approved_price IS DISTINCT FROM v_price),
        pending_submitted_at = NOW(),
        is_available = TRUE,
        updated_at = NOW()
    WHERE merchant_id = v_merchant AND product_id = v_id;
    IF v_approved_price IS NOT DISTINCT FROM v_price THEN
      UPDATE public.merchant_products
      SET has_pending_price_change = FALSE,
          pending_supply_standard_pkr = NULL,
          pending_base_std_pkr = NULL,
          updated_at = NOW()
      WHERE merchant_id = v_merchant AND product_id = v_id;
    END IF;
  ELSE
    INSERT INTO public.merchant_products (
      merchant_id, product_id, is_available, pending_supply_standard_pkr,
      pending_base_std_pkr, approval_status, has_pending_price_change,
      pending_submitted_at, pricing_mode, pending_pricing_mode
    ) VALUES (
      v_merchant, v_id, TRUE, v_price, v_price, 'PENDING', TRUE, NOW(),
      CASE WHEN jsonb_array_length(v_variants) > 0 THEN 'VARIANT' ELSE 'FIXED' END,
      CASE WHEN jsonb_array_length(v_variants) > 0 THEN 'VARIANT' ELSE 'FIXED' END
    )
    ON CONFLICT (merchant_id, product_id) DO UPDATE SET
      is_available = TRUE,
      pending_supply_standard_pkr = EXCLUDED.pending_supply_standard_pkr,
      pending_base_std_pkr = EXCLUDED.pending_base_std_pkr,
      approval_status = 'PENDING',
      has_pending_price_change = TRUE,
      pending_submitted_at = NOW(),
      pricing_mode = EXCLUDED.pricing_mode,
      pending_pricing_mode = EXCLUDED.pending_pricing_mode,
      updated_at = NOW();
  END IF;

  IF (
    SELECT COUNT(*) <> COUNT(DISTINCT lower(trim(COALESCE(item->>'name', ''))))
    FROM jsonb_array_elements(v_variants) item
  ) THEN
    RAISE EXCEPTION 'Variant names must be unique.';
  END IF;

  FOR v_variant IN SELECT value FROM jsonb_array_elements(v_variants)
  LOOP
    v_name := trim(COALESCE(v_variant->>'name', ''));
    v_variant_price := COALESCE((v_variant->>'price_pkr')::NUMERIC, 0);
    v_variant_id := NULLIF(trim(COALESCE(v_variant->>'id', '')), '');
    IF length(v_name) < 1 OR v_variant_price <= 0 THEN
      RAISE EXCEPTION 'Each variant needs a name and a price greater than zero.';
    END IF;

    v_existing := NULL;
    IF v_variant_id IS NOT NULL THEN
      SELECT * INTO v_existing
      FROM public.merchant_product_variants
      WHERE id = v_variant_id
        AND merchant_id = v_merchant
        AND product_id = v_id;
    END IF;
    IF v_existing.id IS NULL THEN
      SELECT * INTO v_existing
      FROM public.merchant_product_variants
      WHERE merchant_id = v_merchant
        AND product_id = v_id
        AND normalized_name = lower(v_name)
      ORDER BY is_active DESC, updated_at DESC
      LIMIT 1;
    END IF;

    IF v_existing.id IS NULL THEN
      INSERT INTO public.merchant_product_variants (
        merchant_id, product_id, display_name, normalized_name, sort_order,
        is_active, merchant_base_price_pkr, pending_base_price_pkr,
        approval_status, has_pending_change
      ) VALUES (
        v_merchant, v_id, v_name, lower(v_name), v_sort, TRUE,
        v_variant_price, v_variant_price,
        CASE WHEN v_status = 'APPROVED' THEN 'PENDING' ELSE 'PENDING' END,
        TRUE
      )
      RETURNING id INTO v_variant_id;
      v_variant_changed := TRUE;
    ELSE
      v_variant_id := v_existing.id;
      IF v_existing.approval_status = 'APPROVED'
         AND v_existing.merchant_base_price_pkr IS NOT DISTINCT FROM v_variant_price
         AND lower(v_existing.display_name) = lower(v_name) THEN
        UPDATE public.merchant_product_variants
        SET display_name = v_name,
            normalized_name = lower(v_name),
            sort_order = v_sort,
            is_active = TRUE,
            pending_base_price_pkr = NULL,
            pending_display_name = NULL,
            has_pending_change = FALSE,
            approval_status = 'APPROVED',
            updated_at = NOW()
        WHERE id = v_variant_id;
      ELSIF v_existing.approval_status = 'APPROVED' THEN
        UPDATE public.merchant_product_variants
        SET sort_order = v_sort,
            is_active = TRUE,
            pending_display_name = v_name,
            pending_base_price_pkr = v_variant_price,
            has_pending_change = TRUE,
            approval_status = 'APPROVED',
            updated_at = NOW()
        WHERE id = v_variant_id;
        v_variant_changed := TRUE;
      ELSE
        UPDATE public.merchant_product_variants
        SET display_name = v_name,
            normalized_name = lower(v_name),
            sort_order = v_sort,
            is_active = TRUE,
            merchant_base_price_pkr = v_variant_price,
            pending_base_price_pkr = v_variant_price,
            pending_display_name = NULL,
            approval_status = 'PENDING',
            has_pending_change = TRUE,
            updated_at = NOW()
        WHERE id = v_variant_id;
        v_variant_changed := TRUE;
      END IF;
    END IF;
    v_kept := array_append(v_kept, v_variant_id);
    v_sort := v_sort + 1;
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM public.merchant_product_variants
    WHERE merchant_id = v_merchant
      AND product_id = v_id
      AND is_active = TRUE
      AND NOT (id = ANY (v_kept))
  ) THEN
    v_variant_changed := TRUE;
  END IF;

  UPDATE public.merchant_product_variants
  SET is_active = FALSE,
      has_pending_change = FALSE,
      updated_at = NOW()
  WHERE merchant_id = v_merchant
    AND product_id = v_id
    AND is_active = TRUE
    AND NOT (id = ANY (v_kept));

  IF v_status = 'APPROVED' THEN
    UPDATE public.merchant_products
    SET pending_pricing_mode = CASE
          WHEN jsonb_array_length(v_variants) > 0 THEN 'VARIANT'
          ELSE 'FIXED'
        END,
        has_pending_price_change = has_pending_price_change
          OR v_variant_changed
          OR pricing_mode IS DISTINCT FROM CASE
            WHEN jsonb_array_length(v_variants) > 0 THEN 'VARIANT'
            ELSE 'FIXED'
          END,
        pending_submitted_at = NOW(),
        updated_at = NOW()
    WHERE merchant_id = v_merchant AND product_id = v_id;
  END IF;

  RETURN jsonb_build_object(
    'product_id', v_id,
    'image_url', v_image,
    'price_pkr', v_price,
    'approval_status', COALESCE(v_status, 'PENDING')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.publish_owned_merchant_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_product RECORD;
  v_price INT;
  v_variants JSONB := '[]'::jsonb;
BEGIN
  SELECT * INTO v_product
  FROM public.products
  WHERE id = NEW.product_id;
  IF NOT FOUND OR v_product.owner_merchant_id IS DISTINCT FROM NEW.merchant_id THEN
    RETURN NEW;
  END IF;

  IF NEW.approval_status = 'APPROVED' AND COALESCE(NEW.has_pending_price_change, FALSE) = FALSE THEN
    IF COALESCE(NEW.pending_pricing_mode, NEW.pricing_mode) = 'VARIANT'
       OR NEW.pricing_mode = 'VARIANT' THEN
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', v.id,
        'name', v.display_name,
        'price_pkr', ROUND(v.approved_customer_price_pkr)::INT,
        'sort_order', v.sort_order
      ) ORDER BY v.sort_order), '[]'::jsonb),
      MIN(ROUND(v.approved_customer_price_pkr)::INT)
        INTO v_variants, v_price
      FROM public.merchant_product_variants v
      WHERE v.merchant_id = NEW.merchant_id
        AND v.product_id = NEW.product_id
        AND v.is_active
        AND v.approval_status = 'APPROVED'
        AND v.approved_customer_price_pkr IS NOT NULL;
    END IF;

    IF v_price IS NULL THEN
      v_price := COALESCE(
        ROUND(NEW.approved_customer_std_pkr)::INT,
        NEW.approved_supply_standard_pkr,
        v_product.base_retail_price_pkr
      );
    END IF;

    UPDATE public.products
    SET is_active = COALESCE(NEW.is_available, TRUE),
        is_available = COALESCE(NEW.is_available, TRUE),
        base_retail_price_pkr = GREATEST(COALESCE(v_price, 0), 0),
        pricing_mode = CASE
          WHEN NEW.pricing_mode = 'VARIANT' THEN 'VARIANT'
          ELSE COALESCE(NEW.pricing_mode, 'FIXED')
        END,
        updated_at = NOW()
    WHERE id = NEW.product_id
      AND owner_merchant_id = NEW.merchant_id;

    BEGIN
      PERFORM public.ops_touch_sheet_row(
        'PRODUCT',
        NEW.merchant_id,
        NEW.product_id,
        v_product.name,
        v_product.description,
        v_price,
        v_product.image_url,
        NULL,
        v_product.category_id,
        v_variants,
        COALESCE(NEW.is_available, TRUE)
      );
    EXCEPTION WHEN undefined_table OR undefined_function THEN
      NULL;
    END;
  ELSIF NEW.approval_status = 'REJECTED' THEN
    UPDATE public.products
    SET is_active = FALSE,
        is_available = FALSE,
        updated_at = NOW()
    WHERE id = NEW.product_id
      AND owner_merchant_id = NEW.merchant_id;
    UPDATE public.ops_catalog_sheet
    SET is_active = FALSE, updated_at = NOW()
    WHERE row_kind = 'PRODUCT'
      AND merchant_id = NEW.merchant_id
      AND record_id = NEW.product_id;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.deactivate_variants_after_fixed_approval()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.approval_status = 'APPROVED'
     AND COALESCE(NEW.has_pending_price_change, FALSE) = FALSE
     AND NEW.pricing_mode IS DISTINCT FROM 'VARIANT'
     AND OLD.pending_pricing_mode = 'FIXED' THEN
    UPDATE public.merchant_product_variants
    SET is_active = FALSE,
        has_pending_change = FALSE,
        updated_at = NOW()
    WHERE merchant_id = NEW.merchant_id
      AND product_id = NEW.product_id
      AND is_active = TRUE;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_deactivate_variants_after_fixed_approval ON public.merchant_products;
CREATE TRIGGER trg_deactivate_variants_after_fixed_approval
  AFTER UPDATE OF approval_status, has_pending_price_change, pricing_mode
  ON public.merchant_products
  FOR EACH ROW
  EXECUTE FUNCTION public.deactivate_variants_after_fixed_approval();

-- Approving a variant product must also store the lowest customer price,
-- because the publish step reads that standard customer price.
CREATE OR REPLACE FUNCTION public.capture_variant_approval_price()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_base INT;
  v_customer INT;
BEGIN
  IF NEW.approval_status = 'APPROVED'
     AND COALESCE(NEW.has_pending_price_change, FALSE) = FALSE
     AND NEW.pricing_mode = 'VARIANT' THEN
    SELECT MIN(ROUND(merchant_base_price_pkr)::INT),
           MIN(ROUND(approved_customer_price_pkr)::INT)
      INTO v_base, v_customer
    FROM public.merchant_product_variants
    WHERE merchant_id = NEW.merchant_id
      AND product_id = NEW.product_id
      AND is_active
      AND approval_status = 'APPROVED';
    IF v_customer IS NOT NULL THEN
      UPDATE public.merchant_products
      SET approved_supply_standard_pkr = COALESCE(v_base, approved_supply_standard_pkr),
          approved_base_std_pkr = COALESCE(v_base, approved_base_std_pkr),
          approved_customer_std_pkr = v_customer,
          pending_supply_standard_pkr = NULL,
          pending_base_std_pkr = NULL,
          pending_pricing_mode = NULL,
          updated_at = NOW()
      WHERE merchant_id = NEW.merchant_id
        AND product_id = NEW.product_id
        AND (
          approved_customer_std_pkr IS DISTINCT FROM v_customer
          OR pending_pricing_mode IS NOT NULL
        );
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_capture_variant_approval_price ON public.merchant_products;
CREATE TRIGGER trg_capture_variant_approval_price
  AFTER UPDATE OF approval_status, has_pending_price_change, pricing_mode
  ON public.merchant_products
  FOR EACH ROW
  EXECUTE FUNCTION public.capture_variant_approval_price();

REVOKE ALL ON FUNCTION public.merchant_list_my_catalog_products() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_catalog_products() TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_upsert_catalog_product(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_catalog_product(JSONB) TO authenticated;

NOTIFY pgrst, 'reload schema';
