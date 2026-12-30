-- Category-aware variants: bottle sizes, piece counts, sub-labels, flavors, dips,
-- crusts, and add-ons. Customer prices for paid extras are marked up on publish.

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS option_config JSONB NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.merchant_products
  ADD COLUMN IF NOT EXISTS option_config JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE OR REPLACE FUNCTION public.customer_option_config(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_config JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_markup NUMERIC;
  v_groups JSONB := '[]'::jsonb;
  v_group JSONB;
  v_choices JSONB;
  v_choice JSONB;
  v_price NUMERIC;
BEGIN
  IF p_config IS NULL OR jsonb_typeof(p_config) <> 'object' THEN
    RETURN '{}'::jsonb;
  END IF;
  v_markup := public._get_effective_product_markup_percent(p_merchant_id, p_product_id);
  FOR v_group IN
    SELECT value FROM jsonb_array_elements(COALESCE(p_config->'groups', '[]'::jsonb))
  LOOP
    v_choices := '[]'::jsonb;
    FOR v_choice IN
      SELECT value FROM jsonb_array_elements(COALESCE(v_group->'choices', '[]'::jsonb))
    LOOP
      v_price := COALESCE((v_choice->>'price_pkr')::NUMERIC, 0);
      IF v_price > 0 THEN
        v_price := public.calculate_markup_price(v_price, v_markup);
      END IF;
      v_choices := v_choices || jsonb_build_array(
        jsonb_build_object(
          'id', v_choice->>'id',
          'label', v_choice->>'label',
          'price_pkr', ROUND(COALESCE(v_price, 0))::INT
        )
      );
    END LOOP;
    IF jsonb_array_length(v_choices) > 0 THEN
      v_groups := v_groups || jsonb_build_array(
        jsonb_build_object(
          'id', v_group->>'id',
          'title', v_group->>'title',
          'required', COALESCE((v_group->>'required')::BOOLEAN, FALSE),
          'multi', COALESCE((v_group->>'multi')::BOOLEAN, FALSE),
          'choices', v_choices
        )
      );
    END IF;
  END LOOP;
  RETURN jsonb_build_object(
    'profile_id', COALESCE(p_config->>'profile_id', ''),
    'section_title', COALESCE(p_config->>'section_title', ''),
    'groups', v_groups
  );
END;
$$;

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
      'option_config', COALESCE(mp.option_config, '{}'::jsonb),
      'variants', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'id', v.id,
          'name', COALESCE(NULLIF(trim(v.pending_display_name), ''), v.display_name),
          'price_pkr', COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr),
          'size_measurement', COALESCE(NULLIF(trim(v.pending_size_measurement), ''), v.size_measurement)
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
  v_options JSONB := COALESCE(p_payload->'option_config', '{}'::jsonb);
  v_variant JSONB;
  v_variant_id TEXT;
  v_name TEXT;
  v_measure TEXT;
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
  v_prev_options JSONB;
BEGIN
  IF jsonb_typeof(v_variants) <> 'array' THEN
    v_variants := '[]'::jsonb;
  END IF;
  IF jsonb_typeof(v_options) <> 'object' THEN
    v_options := '{}'::jsonb;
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

  SELECT approval_status, approved_supply_standard_pkr, pricing_mode, option_config
    INTO v_status, v_approved_price, v_mode, v_prev_options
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
        has_pending_price_change = (v_approved_price IS DISTINCT FROM v_price)
          OR COALESCE(v_prev_options, '{}'::jsonb) IS DISTINCT FROM v_options,
        pending_submitted_at = NOW(),
        is_available = TRUE,
        option_config = v_options,
        updated_at = NOW()
    WHERE merchant_id = v_merchant AND product_id = v_id;
    IF v_approved_price IS NOT DISTINCT FROM v_price
       AND COALESCE(v_prev_options, '{}'::jsonb) IS NOT DISTINCT FROM v_options THEN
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
      pending_submitted_at, pricing_mode, pending_pricing_mode, option_config
    ) VALUES (
      v_merchant, v_id, TRUE, v_price, v_price, 'PENDING', TRUE, NOW(),
      CASE WHEN jsonb_array_length(v_variants) > 0 THEN 'VARIANT' ELSE 'FIXED' END,
      CASE WHEN jsonb_array_length(v_variants) > 0 THEN 'VARIANT' ELSE 'FIXED' END,
      v_options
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
      option_config = EXCLUDED.option_config,
      updated_at = NOW();

    UPDATE public.products
    SET option_config = public.customer_option_config(v_merchant, v_id, v_options),
        updated_at = NOW()
    WHERE id = v_id AND owner_merchant_id = v_merchant;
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
    v_measure := trim(COALESCE(v_variant->>'size_measurement', ''));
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
        merchant_id, product_id, display_name, normalized_name, size_measurement,
        sort_order, is_active, merchant_base_price_pkr, pending_base_price_pkr,
        approval_status, has_pending_change
      ) VALUES (
        v_merchant, v_id, v_name, lower(v_name), v_measure, v_sort, TRUE,
        v_variant_price, v_variant_price, 'PENDING', TRUE
      )
      RETURNING id INTO v_variant_id;
      v_variant_changed := TRUE;
    ELSE
      v_variant_id := v_existing.id;
      IF v_existing.approval_status = 'APPROVED'
         AND v_existing.merchant_base_price_pkr IS NOT DISTINCT FROM v_variant_price
         AND lower(v_existing.display_name) = lower(v_name)
         AND COALESCE(v_existing.size_measurement, '') = v_measure THEN
        UPDATE public.merchant_product_variants
        SET display_name = v_name,
            normalized_name = lower(v_name),
            size_measurement = v_measure,
            sort_order = v_sort,
            is_active = TRUE,
            pending_base_price_pkr = NULL,
            pending_display_name = NULL,
            pending_size_measurement = NULL,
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
            pending_size_measurement = v_measure,
            has_pending_change = TRUE,
            approval_status = 'APPROVED',
            updated_at = NOW()
        WHERE id = v_variant_id;
        v_variant_changed := TRUE;
      ELSE
        UPDATE public.merchant_product_variants
        SET display_name = v_name,
            normalized_name = lower(v_name),
            size_measurement = v_measure,
            sort_order = v_sort,
            is_active = TRUE,
            merchant_base_price_pkr = v_variant_price,
            pending_base_price_pkr = v_variant_price,
            pending_display_name = NULL,
            pending_size_measurement = NULL,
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
    'size_measurement', NULLIF(v.size_measurement, ''),
    'sort_order', v.sort_order
  ) ORDER BY v.product_id, v.sort_order), '[]'::jsonb)
  FROM public.merchant_product_variants v
  JOIN public.products p ON p.id = v.product_id
  WHERE v.is_active
    AND v.approval_status = 'APPROVED'
    AND v.approved_customer_price_pkr IS NOT NULL
    AND p.is_active;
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
        'size_measurement', NULLIF(v.size_measurement, ''),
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
        option_config = public.customer_option_config(
          NEW.merchant_id,
          NEW.product_id,
          COALESCE(NEW.option_config, '{}'::jsonb)
        ),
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

REVOKE ALL ON FUNCTION public.customer_option_config(TEXT, TEXT, JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.merchant_list_my_catalog_products() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_catalog_products() TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_upsert_catalog_product(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_catalog_product(JSONB) TO authenticated;
REVOKE ALL ON FUNCTION public.get_public_product_variants() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_product_variants() TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
