-- Each kitchen owns its own products, prices, and images.
-- A newly approved merchant starts with an empty menu and adds products.
-- Super Admin approval publishes a kitchen product to customers.

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS owner_merchant_id TEXT REFERENCES public.merchants(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_products_owner_merchant
  ON public.products (owner_merchant_id);

-- Live project may not have the merchant-ops sheet table yet.
CREATE TABLE IF NOT EXISTS public.ops_catalog_sheet (
  row_kind TEXT NOT NULL CHECK (row_kind IN ('PRODUCT', 'DEAL', 'AREA')),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  record_id TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  price_pkr INT,
  image_url TEXT,
  area_id TEXT,
  category_id TEXT,
  variants_json JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (row_kind, merchant_id, record_id)
);

ALTER TABLE public.ops_catalog_sheet ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "ops_sheet_public_read" ON public.ops_catalog_sheet;
CREATE POLICY "ops_sheet_public_read" ON public.ops_catalog_sheet
  FOR SELECT USING (is_active = TRUE OR public.is_super_admin());

CREATE OR REPLACE FUNCTION public.ops_touch_sheet_row(
  p_kind TEXT,
  p_merchant TEXT,
  p_record TEXT,
  p_title TEXT,
  p_description TEXT,
  p_price INT,
  p_image TEXT,
  p_area TEXT,
  p_category TEXT,
  p_variants JSONB,
  p_active BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.ops_catalog_sheet (
    row_kind, merchant_id, record_id, title, description, price_pkr,
    image_url, area_id, category_id, variants_json, is_active, updated_at
  ) VALUES (
    p_kind, p_merchant, p_record, COALESCE(p_title, ''), COALESCE(p_description, ''),
    p_price, p_image, p_area, p_category, COALESCE(p_variants, '[]'::jsonb),
    COALESCE(p_active, TRUE), NOW()
  )
  ON CONFLICT (row_kind, merchant_id, record_id) DO UPDATE SET
    title = EXCLUDED.title,
    description = EXCLUDED.description,
    price_pkr = EXCLUDED.price_pkr,
    image_url = EXCLUDED.image_url,
    area_id = EXCLUDED.area_id,
    category_id = EXCLUDED.category_id,
    variants_json = EXCLUDED.variants_json,
    is_active = EXCLUDED.is_active,
    updated_at = NOW();
END;
$$;

CREATE OR REPLACE FUNCTION public.current_active_merchant_id()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT;
  v_status TEXT;
  v_active BOOLEAN;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  SELECT p.merchant_id INTO v_id
  FROM public.profiles p
  WHERE p.id = auth.uid()
    AND p.role = 'MERCHANT'
    AND p.status = 'ACTIVE';
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  SELECT status, is_active INTO v_status, v_active
  FROM public.merchants WHERE id = v_id;
  IF v_status IS DISTINCT FROM 'ACTIVE' OR NOT COALESCE(v_active, FALSE) THEN
    RAISE EXCEPTION 'This kitchen is not active.';
  END IF;
  RETURN v_id;
END;
$$;

-- Merchant-created products use ids like p_zinger_12345.
-- Shared platform catalog rows stay unowned and stay off merchant dashboards.
UPDATE public.products p
SET owner_merchant_id = owned.merchant_id
FROM (
  SELECT mp.product_id, MIN(mp.merchant_id) AS merchant_id
  FROM public.merchant_products mp
  WHERE mp.approval_status = 'APPROVED'
  GROUP BY mp.product_id
  HAVING COUNT(*) FILTER (WHERE mp.approval_status = 'APPROVED') = 1
) owned
WHERE p.id = owned.product_id
  AND p.id LIKE 'p\_%' ESCAPE '\'
  AND p.owner_merchant_id IS NULL;

DROP POLICY IF EXISTS "merchant_read_own_catalog_products" ON public.products;
CREATE POLICY "merchant_read_own_catalog_products" ON public.products
  FOR SELECT USING (owner_merchant_id = public.current_merchant_id());

CREATE OR REPLACE FUNCTION public.guard_merchant_product_owner()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_owner TEXT;
BEGIN
  SELECT owner_merchant_id INTO v_owner
  FROM public.products
  WHERE id = NEW.product_id;
  IF v_owner IS NOT NULL AND v_owner <> NEW.merchant_id THEN
    RAISE EXCEPTION 'PRODUCT_OWNED_BY_ANOTHER_MERCHANT';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_merchant_product_owner ON public.merchant_products;
CREATE TRIGGER trg_guard_merchant_product_owner
  BEFORE INSERT OR UPDATE OF merchant_id, product_id ON public.merchant_products
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_merchant_product_owner();

CREATE OR REPLACE FUNCTION public.publish_owned_merchant_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_product RECORD;
  v_price INT;
BEGIN
  SELECT * INTO v_product
  FROM public.products
  WHERE id = NEW.product_id;
  IF NOT FOUND OR v_product.owner_merchant_id IS DISTINCT FROM NEW.merchant_id THEN
    RETURN NEW;
  END IF;

  IF NEW.approval_status = 'APPROVED' AND COALESCE(NEW.has_pending_price_change, FALSE) = FALSE THEN
    v_price := COALESCE(
      ROUND(NEW.approved_customer_std_pkr)::INT,
      NEW.approved_supply_standard_pkr,
      v_product.base_retail_price_pkr
    );
    UPDATE public.products
    SET is_active = COALESCE(NEW.is_available, TRUE),
        is_available = COALESCE(NEW.is_available, TRUE),
        base_retail_price_pkr = GREATEST(COALESCE(v_price, 0), 0),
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
        '[]'::jsonb,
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

DROP TRIGGER IF EXISTS trg_publish_owned_merchant_product ON public.merchant_products;
CREATE TRIGGER trg_publish_owned_merchant_product
  AFTER INSERT OR UPDATE OF approval_status, has_pending_price_change, is_available
  ON public.merchant_products
  FOR EACH ROW
  EXECUTE FUNCTION public.publish_owned_merchant_product();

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
          'name', v.display_name,
          'price_pkr', COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr, v.approved_customer_price_pkr)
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
  v_name TEXT;
  v_variant_price NUMERIC;
  v_sort INT := 0;
  v_owner TEXT;
  v_status TEXT;
  v_approved_price INT;
BEGIN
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

  SELECT approval_status, approved_supply_standard_pkr
    INTO v_status, v_approved_price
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
        has_pending_price_change = (v_approved_price IS DISTINCT FROM v_price),
        pending_submitted_at = NOW(),
        is_available = TRUE,
        updated_at = NOW()
    WHERE merchant_id = v_merchant AND product_id = v_id;
    IF v_approved_price IS NOT DISTINCT FROM v_price THEN
      UPDATE public.merchant_products
      SET has_pending_price_change = FALSE,
          pending_supply_standard_pkr = NULL,
          updated_at = NOW()
      WHERE merchant_id = v_merchant AND product_id = v_id;
      UPDATE public.products
      SET base_retail_price_pkr = COALESCE(
            (SELECT ROUND(approved_customer_std_pkr)::INT FROM public.merchant_products WHERE merchant_id = v_merchant AND product_id = v_id),
            v_price
          ),
          updated_at = NOW()
      WHERE id = v_id AND owner_merchant_id = v_merchant;
    END IF;
  ELSE
    INSERT INTO public.merchant_products (
      merchant_id, product_id, is_available, pending_supply_standard_pkr,
      approval_status, has_pending_price_change, pending_submitted_at
    ) VALUES (
      v_merchant, v_id, TRUE, v_price, 'PENDING', TRUE, NOW()
    )
    ON CONFLICT (merchant_id, product_id) DO UPDATE SET
      is_available = TRUE,
      pending_supply_standard_pkr = EXCLUDED.pending_supply_standard_pkr,
      approval_status = 'PENDING',
      has_pending_price_change = TRUE,
      pending_submitted_at = NOW(),
      updated_at = NOW();
  END IF;

  IF jsonb_typeof(v_variants) = 'array' THEN
    UPDATE public.merchant_product_variants
    SET is_active = FALSE, updated_at = NOW()
    WHERE merchant_id = v_merchant AND product_id = v_id;

    FOR v_variant IN SELECT * FROM jsonb_array_elements(v_variants)
    LOOP
      v_name := trim(COALESCE(v_variant->>'name', ''));
      v_variant_price := COALESCE((v_variant->>'price_pkr')::NUMERIC, v_price);
      IF length(v_name) < 1 OR v_variant_price <= 0 THEN
        CONTINUE;
      END IF;
      INSERT INTO public.merchant_product_variants (
        merchant_id, product_id, display_name, normalized_name, sort_order,
        is_active, merchant_base_price_pkr, pending_base_price_pkr,
        approval_status, has_pending_change
      ) VALUES (
        v_merchant, v_id, v_name, lower(v_name), v_sort, TRUE,
        v_variant_price, v_variant_price, 'PENDING', TRUE
      );
      v_sort := v_sort + 1;
    END LOOP;
    IF v_status = 'APPROVED' AND v_sort > 0 THEN
      UPDATE public.merchant_products
      SET has_pending_price_change = TRUE,
          pending_submitted_at = NOW(),
          updated_at = NOW()
      WHERE merchant_id = v_merchant AND product_id = v_id;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'product_id', v_id,
    'image_url', v_image,
    'price_pkr', v_price,
    'approval_status', COALESCE(v_status, 'PENDING')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_set_catalog_product_active(p_product_id TEXT, p_active BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
BEGIN
  UPDATE public.merchant_products
  SET is_available = COALESCE(p_active, FALSE), updated_at = NOW()
  WHERE merchant_id = v_merchant
    AND product_id = p_product_id
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = p_product_id AND p.owner_merchant_id = v_merchant
    );
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found for this kitchen.';
  END IF;
  UPDATE public.products
  SET is_active = COALESCE(p_active, FALSE) AND EXISTS (
        SELECT 1 FROM public.merchant_products mp
        WHERE mp.merchant_id = v_merchant
          AND mp.product_id = p_product_id
          AND mp.approval_status = 'APPROVED'
      ),
      is_available = COALESCE(p_active, FALSE),
      updated_at = NOW()
  WHERE id = p_product_id AND owner_merchant_id = v_merchant;
  UPDATE public.ops_catalog_sheet
  SET is_active = COALESCE(p_active, FALSE), updated_at = NOW()
  WHERE row_kind = 'PRODUCT' AND merchant_id = v_merchant AND record_id = p_product_id;
  RETURN jsonb_build_object('product_id', p_product_id, 'is_active', COALESCE(p_active, FALSE));
END;
$$;

CREATE OR REPLACE FUNCTION public.catalog_read_sheet_rows()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'row_kind', s.row_kind,
    'merchant_id', s.merchant_id,
    'record_id', s.record_id,
    'title', s.title,
    'description', s.description,
    'price_pkr', s.price_pkr,
    'image_url', s.image_url,
    'area_id', s.area_id,
    'category_id', s.category_id,
    'variants', s.variants_json
  ) ORDER BY s.updated_at DESC), '[]'::jsonb)
  FROM public.ops_catalog_sheet s
  LEFT JOIN public.products p ON p.id = s.record_id
  WHERE s.is_active
    AND (
      s.row_kind <> 'PRODUCT'
      OR p.id IS NULL
      OR p.owner_merchant_id IS NULL
      OR (
        p.is_active
        AND EXISTS (
          SELECT 1 FROM public.merchant_products mp
          WHERE mp.product_id = p.id
            AND mp.merchant_id = p.owner_merchant_id
            AND mp.approval_status = 'APPROVED'
        )
      )
    );
$$;

-- Approving a kitchen must not copy another kitchen's menu onto it.
CREATE OR REPLACE FUNCTION public.admin_review_onboarding_request(
  p_request_id UUID,
  p_decision TEXT,
  p_admin_notes TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_req RECORD;
  v_dec TEXT := UPPER(TRIM(COALESCE(p_decision, '')));
  v_notes TEXT := TRIM(COALESCE(p_admin_notes, ''));
  v_next_status TEXT;
  v_merchant_id TEXT;
  v_slug TEXT;
  v_charge NUMERIC(6,2) := 15.00;
  v_admin_email TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  v_next_status := CASE v_dec
    WHEN 'APPROVE' THEN 'APPROVED'
    WHEN 'APPROVED' THEN 'APPROVED'
    WHEN 'REJECT' THEN 'REJECTED'
    WHEN 'REJECTED' THEN 'REJECTED'
    WHEN 'REQUEST_INFO' THEN 'INFO_REQUESTED'
    WHEN 'INFO_REQUESTED' THEN 'INFO_REQUESTED'
    ELSE NULL
  END;
  IF v_next_status IS NULL THEN RAISE EXCEPTION 'INVALID_DECISION'; END IF;
  IF v_next_status IN ('REJECTED','INFO_REQUESTED') AND char_length(v_notes) < 3 THEN
    RAISE EXCEPTION 'NOTES_REQUIRED';
  END IF;

  SELECT * INTO v_req FROM public.merchant_onboarding_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'REQUEST_NOT_FOUND'; END IF;

  v_merchant_id := v_req.merchant_id;

  IF v_next_status = 'APPROVED' THEN
    IF v_merchant_id IS NULL THEN
      v_slug := left(regexp_replace(lower(v_req.kitchen_name), '[^a-z0-9]+', '_', 'g'), 20);
      v_slug := trim(both '_' FROM COALESCE(v_slug, ''));
      IF v_slug = '' THEN v_slug := 'kitchen'; END IF;
      v_merchant_id := 'm_' || v_slug || '_' || right(extract(epoch FROM clock_timestamp())::bigint::text, 4);

      INSERT INTO public.merchants (
        id, name, public_display_label, owner_uid, owner_name, description, address,
        lat, lng, is_active, is_open_now, accepting_orders, schedule_configured, status
      ) VALUES (
        v_merchant_id,
        v_req.kitchen_name,
        'BFC Partner Kitchen (' || left(v_req.kitchen_name, 28) || ')',
        v_req.applicant_uid,
        COALESCE(NULLIF(v_req.owner_name, ''), v_req.kitchen_name),
        COALESCE(v_req.business_type, ''),
        v_req.address || ', ' || v_req.area_name || ', ' || v_req.city,
        COALESCE(v_req.lat, 33.6261),
        COALESCE(v_req.lng, 73.0714),
        TRUE, FALSE, TRUE, FALSE, 'ACTIVE'
      );

      INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
      VALUES (v_merchant_id, v_req.contact_phone)
      ON CONFLICT (merchant_id) DO NOTHING;
    END IF;

    UPDATE public.merchants
    SET status = 'ACTIVE',
        is_active = TRUE,
        accepting_orders = TRUE,
        is_open_now = FALSE,
        updated_at = NOW()
    WHERE id = v_merchant_id;

    UPDATE public.profiles
    SET role = 'MERCHANT',
        merchant_id = v_merchant_id,
        status = 'ACTIVE',
        updated_at = NOW()
    WHERE id = v_req.applicant_uid;

    SELECT round(COALESCE((value->>'markup_percent')::NUMERIC, 15.00), 2)
      INTO v_charge
    FROM public.app_settings
    WHERE key = 'platform_markup_config';
    IF v_charge IS NULL OR v_charge < 0 OR v_charge > 200 THEN
      v_charge := 15.00;
    END IF;

    SELECT email INTO v_admin_email FROM public.profiles WHERE id = auth.uid();

    INSERT INTO public.merchant_platform_charges (
      merchant_id, charge_percent, effective_from, version, is_active,
      created_by_uid, created_by_email, reason
    )
    SELECT
      v_merchant_id, v_charge, NOW(), 1, TRUE,
      auth.uid(), COALESCE(v_admin_email, 'super-admin'),
      'Initial merchant platform charge seeded at application approval'
    WHERE NOT EXISTS (
      SELECT 1 FROM public.merchant_platform_charges
      WHERE merchant_id = v_merchant_id AND is_active = TRUE
    );
  ELSIF v_next_status = 'REJECTED' AND v_merchant_id IS NOT NULL THEN
    UPDATE public.merchants
    SET status = 'REJECTED',
        is_active = FALSE,
        accepting_orders = FALSE,
        is_open_now = FALSE,
        updated_at = NOW()
    WHERE id = v_merchant_id;
  END IF;

  UPDATE public.merchant_onboarding_requests SET
    status = v_next_status,
    merchant_id = COALESCE(v_merchant_id, merchant_id),
    admin_notes = NULLIF(v_notes, ''),
    reviewed_by_uid = auth.uid(),
    reviewed_at = NOW(),
    approval_history = COALESCE(approval_history, '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object('decision', v_next_status, 'notes', v_notes, 'by_uid', auth.uid(), 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_request_id;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body)
  VALUES (
    v_req.applicant_uid,
    'MERCHANT',
    'SYSTEM',
    'Partner Application: ' || REPLACE(v_next_status, '_', ' '),
    COALESCE(
      NULLIF(v_notes, ''),
      CASE
        WHEN v_next_status = 'APPROVED' THEN 'Your kitchen ' || v_req.kitchen_name || ' is approved. Add your own products and prices for Super Admin review.'
        ELSE 'Your application for ' || v_req.kitchen_name || ' has been updated.'
      END
    )
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    'REVIEW_ONBOARDING_' || v_next_status,
    'merchant_onboarding_requests', p_request_id::TEXT,
    jsonb_build_object('status', v_req.status),
    jsonb_build_object('status', v_next_status, 'kitchen_name', v_req.kitchen_name, 'merchant_id', v_merchant_id),
    v_notes
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_review_onboarding_request(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_onboarding_request(UUID, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_list_my_catalog_products() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_catalog_products() TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_upsert_catalog_product(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_catalog_product(JSONB) TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_set_catalog_product_active(TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_set_catalog_product_active(TEXT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.catalog_read_sheet_rows() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_create_merchant_account(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_business TEXT := trim(COALESCE(p_payload->>'business_name', ''));
  v_owner TEXT := trim(COALESCE(p_payload->>'owner_name', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_address TEXT := trim(COALESCE(p_payload->>'address', ''));
  v_description TEXT := trim(COALESCE(p_payload->>'description', ''));
  v_lat DOUBLE PRECISION := COALESCE((p_payload->>'lat')::DOUBLE PRECISION, 33.6261);
  v_lng DOUBLE PRECISION := COALESCE((p_payload->>'lng')::DOUBLE PRECISION, 73.0714);
  v_radius DOUBLE PRECISION := COALESCE((p_payload->>'max_radius_km')::DOUBLE PRECISION, 8.0);
  v_prep INT := COALESCE((p_payload->>'avg_prep_minutes')::INT, 25);
  v_fee INT := COALESCE((p_payload->>'default_delivery_fee_pkr')::INT, 100);
  v_commission INT := COALESCE((p_payload->>'commission_rate_bps')::INT, 1500);
  v_notes TEXT := trim(COALESCE(p_payload->>'commission_notes', ''));
  v_open TEXT := COALESCE(NULLIF(trim(p_payload->>'opening_time_label'), ''), '11:00 AM');
  v_close TEXT := COALESCE(NULLIF(trim(p_payload->>'closing_time_label'), ''), '01:00 AM');
  v_charge NUMERIC(6,2) := 15.00;
  v_uid UUID;
  v_slug TEXT;
  v_merchant_id TEXT;
  v_label TEXT;
  v_area TEXT;
  v_creator_email TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF length(v_business) < 3 OR length(v_owner) < 2 THEN
    RAISE EXCEPTION 'Provide valid business name, owner name, email, and password (min 8 chars with letter and number).';
  END IF;

  IF p_payload ? 'platform_charge_percent'
     AND NULLIF(trim(p_payload->>'platform_charge_percent'), '') IS NOT NULL THEN
    v_charge := round((p_payload->>'platform_charge_percent')::NUMERIC, 2);
    IF v_charge < 0 OR v_charge > 200 THEN
      RAISE EXCEPTION 'Invalid platform_charge_percent (must be between 0 and 200).';
    END IF;
  ELSE
    SELECT round(COALESCE((value->>'markup_percent')::NUMERIC, 15.00), 2)
      INTO v_charge
    FROM public.app_settings
    WHERE key = 'platform_markup_config';
    IF v_charge IS NULL OR v_charge < 0 OR v_charge > 200 THEN
      v_charge := 15.00;
    END IF;
  END IF;

  v_uid := public.admin_provision_auth_user(v_email, v_password, v_owner, v_phone);
  v_slug := left(regexp_replace(lower(v_business), '[^a-z0-9]+', '_', 'g'), 20);
  v_slug := trim(both '_' FROM v_slug);
  IF v_slug = '' THEN
    v_slug := 'kitchen';
  END IF;
  v_merchant_id := 'm_' || v_slug || '_' || right(extract(epoch FROM clock_timestamp())::bigint::text, 4);
  v_label := 'BFC Partner Kitchen (' || left(v_business, 28) || ')';

  INSERT INTO public.merchants (
    id, name, public_display_label, owner_uid, owner_name, description, address,
    lat, lng, max_delivery_radius_km, avg_prep_minutes, default_delivery_fee_pkr,
    commission_rate_bps, commission_notes, opening_time_label, closing_time_label,
    is_active, is_open_now, accepting_orders, schedule_configured, status
  ) VALUES (
    v_merchant_id, v_business, v_label, v_uid, v_owner, v_description,
    COALESCE(NULLIF(v_address, ''), 'Pakistan'),
    v_lat, v_lng, v_radius, v_prep, GREATEST(v_fee, 0),
    v_commission, v_notes, v_open, v_close,
    TRUE, FALSE, TRUE, FALSE, 'ACTIVE'
  );

  INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
  VALUES (v_merchant_id, COALESCE(NULLIF(v_phone, ''), 'N/A'));

  SELECT email INTO v_creator_email FROM public.profiles WHERE id = auth.uid();

  INSERT INTO public.merchant_platform_charges (
    merchant_id, charge_percent, effective_from, version, is_active,
    created_by_uid, created_by_email, reason
  ) VALUES (
    v_merchant_id, v_charge, NOW(), 1, TRUE,
    auth.uid(), COALESCE(v_creator_email, 'super-admin'),
    'Initial merchant platform charge seeded at account creation'
  );

  IF jsonb_typeof(p_payload->'area_ids') = 'array' THEN
    FOR v_area IN SELECT jsonb_array_elements_text(p_payload->'area_ids')
    LOOP
      INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active)
      VALUES (v_area, v_merchant_id, TRUE)
      ON CONFLICT DO NOTHING;
    END LOOP;
  END IF;

  UPDATE public.profiles
  SET role = 'MERCHANT',
      merchant_id = v_merchant_id,
      full_name = v_owner,
      phone = NULLIF(v_phone, ''),
      email = v_email,
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  INSERT INTO public.merchant_platform_charge_history (
    merchant_id, old_charge_percent, new_charge_percent, old_version, new_version,
    effective_from, changed_by_uid, changed_by_email, reason
  ) VALUES (
    v_merchant_id, NULL, v_charge, NULL, 1, NOW(), auth.uid(),
    COALESCE(v_creator_email, 'super-admin'),
    'Initial merchant platform charge seeded at account creation'
  );

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, after_state, reason
  ) VALUES (
    auth.uid(), 'SUPER_ADMIN', 'CREATE_MERCHANT_ACCOUNT', 'merchants', v_merchant_id,
    jsonb_build_object(
      'business_name', v_business,
      'owner_name', v_owner,
      'email', v_email
    ),
    'Created via Super Admin dashboard'
  );

  RETURN jsonb_build_object(
    'merchant_id', v_merchant_id,
    'owner_uid', v_uid,
    'email', v_email,
    'initial_platform_charge_percent', v_charge,
    'status', 'ACTIVE',
    'message', 'Merchant account created. Share login credentials securely; password is never stored in plaintext.'
  );
EXCEPTION
  WHEN OTHERS THEN
    IF v_merchant_id IS NOT NULL THEN
      DELETE FROM public.merchants WHERE id = v_merchant_id;
    END IF;
    IF v_uid IS NOT NULL THEN
      DELETE FROM auth.users WHERE id = v_uid;
    END IF;
    RAISE;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_create_merchant_account(JSONB) TO authenticated;

NOTIFY pgrst, 'reload schema';
