-- Merchant-owned riders, catalog products, delivery areas, and sheet-shaped rows.
-- Rider passwords are hashed with bcrypt in auth.users and are never returned.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS cnic TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS bike_number TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS area_id TEXT REFERENCES public.delivery_areas(id);
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS is_removed BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.merchant_deals ADD COLUMN IF NOT EXISTS area_id TEXT REFERENCES public.delivery_areas(id);

CREATE TABLE IF NOT EXISTS public.merchant_delivery_areas (
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  area_id TEXT NOT NULL REFERENCES public.delivery_areas(id) ON DELETE CASCADE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (merchant_id, area_id)
);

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

ALTER TABLE public.merchant_delivery_areas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ops_catalog_sheet ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "merchant_areas_own" ON public.merchant_delivery_areas;
CREATE POLICY "merchant_areas_own" ON public.merchant_delivery_areas
  FOR SELECT USING (
    merchant_id = public.current_merchant_id() OR public.is_super_admin()
  );

DROP POLICY IF EXISTS "ops_sheet_public_read" ON public.ops_catalog_sheet;
CREATE POLICY "ops_sheet_public_read" ON public.ops_catalog_sheet
  FOR SELECT USING (is_active = TRUE OR public.is_super_admin());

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

CREATE OR REPLACE FUNCTION public.merchant_provision_auth_user(
  p_email TEXT,
  p_password TEXT,
  p_full_name TEXT,
  p_phone TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_uid UUID := gen_random_uuid();
  v_email TEXT := lower(trim(p_email));
  v_identity_id UUID := gen_random_uuid();
  v_has_provider_id BOOLEAN;
BEGIN
  PERFORM public.current_active_merchant_id();
  IF v_email IS NULL OR position('@' IN v_email) = 0 THEN
    RAISE EXCEPTION 'Valid email is required';
  END IF;
  IF p_password IS NULL
     OR length(p_password) < 8
     OR p_password !~ '[A-Za-z]'
     OR p_password !~ '[0-9]' THEN
    RAISE EXCEPTION 'Password must be at least 8 characters and include a letter and a number.';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users WHERE lower(email) = v_email) THEN
    RAISE EXCEPTION 'An account already exists for that email.';
  END IF;

  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change
  ) VALUES (
    '00000000-0000-0000-0000-000000000000',
    v_uid,
    'authenticated',
    'authenticated',
    v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    NOW(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object(
      'full_name', COALESCE(NULLIF(trim(p_full_name), ''), split_part(v_email, '@', 1)),
      'phone', NULLIF(trim(COALESCE(p_phone, '')), ''),
      'must_change_password', TRUE
    ),
    NOW(), NOW(), '', '', '', ''
  );

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'auth' AND table_name = 'identities' AND column_name = 'provider_id'
  ) INTO v_has_provider_id;

  IF v_has_provider_id THEN
    INSERT INTO auth.identities (
      id, user_id, identity_data, provider, provider_id,
      last_sign_in_at, created_at, updated_at
    ) VALUES (
      v_identity_id, v_uid,
      jsonb_build_object(
        'sub', v_uid::text, 'email', v_email,
        'email_verified', TRUE, 'phone_verified', FALSE
      ),
      'email', v_uid::text, NOW(), NOW(), NOW()
    );
  ELSE
    INSERT INTO auth.identities (
      id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at
    ) VALUES (
      v_uid, v_uid,
      jsonb_build_object('sub', v_uid::text, 'email', v_email, 'email_verified', TRUE),
      'email', NOW(), NOW(), NOW()
    );
  END IF;

  RETURN v_uid;
END;
$$;

REVOKE ALL ON FUNCTION public.merchant_provision_auth_user(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_list_my_riders()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_name TEXT;
BEGIN
  SELECT name INTO v_name FROM public.merchants WHERE id = v_merchant;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', r.id,
      'rider_code', r.rider_code,
      'full_name', r.full_name,
      'phone', r.phone,
      'email', COALESCE(r.email, p.email, ''),
      'area_id', r.area_id,
      'area_label', a.display_label,
      'bike_number', COALESCE(r.bike_number, ''),
      'cnic', COALESCE(r.cnic, ''),
      'vehicle_type', r.vehicle_type,
      'status', r.status,
      'merchant_name', v_name,
      'is_online', r.is_online
    ) ORDER BY r.created_at DESC)
    FROM public.riders r
    LEFT JOIN public.profiles p ON p.id = r.uid
    LEFT JOIN public.delivery_areas a ON a.id = r.area_id
    WHERE r.merchant_id = v_merchant
      AND COALESCE(r.is_removed, FALSE) = FALSE
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_create_rider(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_name TEXT := trim(COALESCE(p_payload->>'full_name', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_area TEXT := trim(COALESCE(p_payload->>'area_id', ''));
  v_bike TEXT := upper(trim(COALESCE(p_payload->>'bike_number', '')));
  v_cnic TEXT := regexp_replace(COALESCE(p_payload->>'cnic', ''), '[^0-9]', '', 'g');
  v_uid UUID;
  v_rider_id TEXT;
  v_code TEXT;
  v_suffix TEXT;
  v_merchant_name TEXT;
BEGIN
  SELECT name INTO v_merchant_name FROM public.merchants WHERE id = v_merchant;
  IF length(v_name) < 2 OR length(v_phone) < 7 OR v_bike = '' OR length(v_cnic) <> 13 THEN
    RAISE EXCEPTION 'Provide rider name, phone, bike number, and a 13-digit CNIC.';
  END IF;
  IF v_area = '' OR NOT EXISTS (
    SELECT 1 FROM public.delivery_areas WHERE id = v_area AND is_active
  ) THEN
    RAISE EXCEPTION 'Select a delivery area for this rider.';
  END IF;

  v_uid := public.merchant_provision_auth_user(v_email, v_password, v_name, v_phone);
  v_suffix := upper(right(extract(epoch FROM clock_timestamp())::bigint::text, 4));
  v_rider_id := 'r_' || left(regexp_replace(lower(v_name), '[^a-z0-9]+', '_', 'g'), 16) || '_' || lower(v_suffix);
  v_code := upper(regexp_replace(v_merchant, '[^A-Za-z0-9]+', '', 'g')) || '-R-' || v_suffix;

  INSERT INTO public.riders (
    id, uid, merchant_id, rider_code, full_name, phone, email, vehicle_type,
    bike_number, cnic, area_id, status, is_online, is_available, is_removed
  ) VALUES (
    v_rider_id, v_uid, v_merchant, v_code, v_name, v_phone, v_email, 'BIKE',
    v_bike, v_cnic, v_area, 'ACTIVE', FALSE, TRUE, FALSE
  );

  UPDATE public.profiles
  SET role = 'RIDER',
      rider_id = v_rider_id,
      merchant_id = v_merchant,
      full_name = v_name,
      phone = v_phone,
      email = v_email,
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  RETURN jsonb_build_object(
    'rider_id', v_rider_id,
    'rider_code', v_code,
    'merchant_id', v_merchant,
    'email', v_email,
    'merchant_name', v_merchant_name,
    'status', 'ACTIVE',
    'message', 'Rider created. Share the email and temporary password once. The password is stored hashed.'
  );
EXCEPTION
  WHEN OTHERS THEN
    IF v_rider_id IS NOT NULL THEN
      DELETE FROM public.riders WHERE id = v_rider_id;
    END IF;
    IF v_uid IS NOT NULL THEN
      DELETE FROM auth.users WHERE id = v_uid;
    END IF;
    RAISE;
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_update_rider(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_id TEXT := trim(COALESCE(p_payload->>'rider_id', ''));
  v_name TEXT := trim(COALESCE(p_payload->>'full_name', ''));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_area TEXT := trim(COALESCE(p_payload->>'area_id', ''));
  v_bike TEXT := upper(trim(COALESCE(p_payload->>'bike_number', '')));
  v_cnic TEXT := regexp_replace(COALESCE(p_payload->>'cnic', ''), '[^0-9]', '', 'g');
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_rider public.riders%ROWTYPE;
BEGIN
  SELECT * INTO v_rider FROM public.riders
  WHERE id = v_id AND merchant_id = v_merchant AND COALESCE(is_removed, FALSE) = FALSE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider not found for this kitchen.';
  END IF;
  IF length(v_name) < 2 OR length(v_phone) < 7 OR v_bike = '' OR length(v_cnic) <> 13 THEN
    RAISE EXCEPTION 'Provide rider name, phone, bike number, and a 13-digit CNIC.';
  END IF;
  IF v_area <> '' AND NOT EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = v_area) THEN
    RAISE EXCEPTION 'Select a valid delivery area.';
  END IF;

  UPDATE public.riders SET
    full_name = v_name,
    phone = v_phone,
    email = COALESCE(NULLIF(v_email, ''), email),
    bike_number = v_bike,
    cnic = v_cnic,
    area_id = COALESCE(NULLIF(v_area, ''), area_id),
    updated_at = NOW()
  WHERE id = v_id;

  IF v_rider.uid IS NOT NULL THEN
    UPDATE public.profiles SET
      full_name = v_name,
      phone = v_phone,
      email = COALESCE(NULLIF(v_email, ''), email),
      updated_at = NOW()
    WHERE id = v_rider.uid;

    IF v_email <> '' AND v_email IS DISTINCT FROM lower(COALESCE(v_rider.email, '')) THEN
      IF EXISTS (SELECT 1 FROM auth.users WHERE lower(email) = v_email AND id <> v_rider.uid) THEN
        RAISE EXCEPTION 'An account already exists for that email.';
      END IF;
      UPDATE auth.users SET email = v_email, updated_at = NOW() WHERE id = v_rider.uid;
    END IF;

    IF v_password <> '' THEN
      IF length(v_password) < 8 OR v_password !~ '[A-Za-z]' OR v_password !~ '[0-9]' THEN
        RAISE EXCEPTION 'Password must be at least 8 characters and include a letter and a number.';
      END IF;
      UPDATE auth.users
      SET encrypted_password = extensions.crypt(v_password, extensions.gen_salt('bf')),
          updated_at = NOW()
      WHERE id = v_rider.uid;
    END IF;
  END IF;

  RETURN jsonb_build_object('rider_id', v_id, 'status', v_rider.status, 'password_updated', v_password <> '');
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_set_rider_status(p_rider_id TEXT, p_status TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_status TEXT := upper(trim(COALESCE(p_status, '')));
  v_uid UUID;
BEGIN
  IF v_status NOT IN ('ACTIVE', 'SUSPENDED') THEN
    RAISE EXCEPTION 'Rider status must be ACTIVE or SUSPENDED.';
  END IF;
  UPDATE public.riders
  SET status = v_status, is_online = FALSE, updated_at = NOW()
  WHERE id = p_rider_id AND merchant_id = v_merchant AND COALESCE(is_removed, FALSE) = FALSE
  RETURNING uid INTO v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider not found for this kitchen.';
  END IF;
  IF v_uid IS NOT NULL THEN
    UPDATE public.profiles
    SET status = v_status, updated_at = NOW()
    WHERE id = v_uid;
  END IF;
  RETURN jsonb_build_object('rider_id', p_rider_id, 'status', v_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_remove_rider(p_rider_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_uid UUID;
BEGIN
  UPDATE public.riders
  SET is_removed = TRUE, status = 'SUSPENDED', is_online = FALSE, is_available = FALSE, updated_at = NOW()
  WHERE id = p_rider_id AND merchant_id = v_merchant
  RETURNING uid INTO v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider not found for this kitchen.';
  END IF;
  IF v_uid IS NOT NULL THEN
    UPDATE public.profiles
    SET status = 'SUSPENDED', updated_at = NOW()
    WHERE id = v_uid;
  END IF;
  RETURN jsonb_build_object('rider_id', p_rider_id, 'removed', TRUE);
END;
$$;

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
      'price_pkr', COALESCE(mp.approved_supply_standard_pkr, p.base_retail_price_pkr),
      'category_id', p.category_id,
      'image_url', p.image_url,
      'is_active', p.is_active AND mp.is_available,
      'variants', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'id', v.id,
          'name', v.display_name,
          'price_pkr', COALESCE(v.merchant_base_price_pkr, v.approved_customer_price_pkr)
        ) ORDER BY v.sort_order)
        FROM public.merchant_product_variants v
        WHERE v.merchant_id = v_merchant AND v.product_id = p.id AND v.is_active
      ), '[]'::jsonb)
    ) ORDER BY p.updated_at DESC)
    FROM public.merchant_products mp
    JOIN public.products p ON p.id = mp.product_id
    WHERE mp.merchant_id = v_merchant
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
  v_existing BOOLEAN := FALSE;
BEGIN
  IF length(v_title) < 2 OR v_price <= 0 THEN
    RAISE EXCEPTION 'Product title and a price greater than zero are required.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product_categories WHERE id = v_category) THEN
    v_category := 'PIZZA';
  END IF;
  IF v_id = '' THEN
    v_id := 'p_' || left(regexp_replace(lower(v_title), '[^a-z0-9]+', '_', 'g'), 18)
      || '_' || lower(right(extract(epoch FROM clock_timestamp())::bigint::text, 5));
  ELSE
    SELECT TRUE INTO v_existing
    FROM public.merchant_products
    WHERE merchant_id = v_merchant AND product_id = v_id;
    IF NOT COALESCE(v_existing, FALSE) AND EXISTS (SELECT 1 FROM public.products WHERE id = v_id) THEN
      RAISE EXCEPTION 'This product belongs to another catalog record.';
    END IF;
  END IF;

  INSERT INTO public.products (
    id, category_id, name, description, image_key, image_url,
    base_retail_price_pkr, is_available, is_active
  ) VALUES (
    v_id, v_category, v_title, v_description, v_category, v_image,
    v_price, TRUE, TRUE
  )
  ON CONFLICT (id) DO UPDATE SET
    category_id = EXCLUDED.category_id,
    name = EXCLUDED.name,
    description = EXCLUDED.description,
    image_url = COALESCE(EXCLUDED.image_url, public.products.image_url),
    base_retail_price_pkr = EXCLUDED.base_retail_price_pkr,
    is_available = TRUE,
    is_active = TRUE,
    updated_at = NOW();

  INSERT INTO public.merchant_products (
    merchant_id, product_id, is_available, approved_supply_standard_pkr, approval_status, approved_at
  ) VALUES (
    v_merchant, v_id, TRUE, v_price, 'APPROVED', NOW()
  )
  ON CONFLICT (merchant_id, product_id) DO UPDATE SET
    is_available = TRUE,
    approved_supply_standard_pkr = EXCLUDED.approved_supply_standard_pkr,
    approval_status = 'APPROVED',
    updated_at = NOW();

  IF jsonb_typeof(v_variants) = 'array' THEN
    DELETE FROM public.merchant_product_variants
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
        is_active, merchant_base_price_pkr, approved_customer_price_pkr, approval_status, approved_at
      ) VALUES (
        v_merchant, v_id, v_name, lower(v_name), v_sort, TRUE,
        v_variant_price, v_variant_price, 'APPROVED', NOW()
      );
      v_sort := v_sort + 1;
    END LOOP;
  END IF;

  PERFORM public.ops_touch_sheet_row(
    'PRODUCT', v_merchant, v_id, v_title, v_description, v_price, v_image,
    NULL, v_category, v_variants, TRUE
  );

  RETURN jsonb_build_object('product_id', v_id, 'image_url', v_image, 'price_pkr', v_price);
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
  WHERE merchant_id = v_merchant AND product_id = p_product_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found for this kitchen.';
  END IF;
  UPDATE public.products
  SET is_active = COALESCE(p_active, FALSE), is_available = COALESCE(p_active, FALSE), updated_at = NOW()
  WHERE id = p_product_id;
  UPDATE public.ops_catalog_sheet
  SET is_active = COALESCE(p_active, FALSE), updated_at = NOW()
  WHERE row_kind = 'PRODUCT' AND merchant_id = v_merchant AND record_id = p_product_id;
  RETURN jsonb_build_object('product_id', p_product_id, 'is_active', COALESCE(p_active, FALSE));
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_list_delivery_areas()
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
      'id', a.id,
      'label', a.display_label,
      'city', a.city,
      'selected', COALESCE(m.is_active, FALSE)
    ) ORDER BY a.sort_order, a.display_label)
    FROM public.delivery_areas a
    LEFT JOIN public.delivery_area_merchants m
      ON m.area_id = a.id AND m.merchant_id = v_merchant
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
  v_merchant TEXT := public.current_active_merchant_id();
  v_area TEXT;
BEGIN
  UPDATE public.delivery_area_merchants
  SET is_active = FALSE
  WHERE merchant_id = v_merchant;

  IF p_area_ids IS NOT NULL THEN
    FOREACH v_area IN ARRAY p_area_ids
    LOOP
      IF EXISTS (SELECT 1 FROM public.delivery_areas WHERE id = v_area AND is_active) THEN
        INSERT INTO public.delivery_area_merchants (area_id, merchant_id, is_active)
        VALUES (v_area, v_merchant, TRUE)
        ON CONFLICT (area_id, merchant_id) DO UPDATE SET is_active = TRUE;
        PERFORM public.ops_touch_sheet_row(
          'AREA', v_merchant, v_area, v_area, '', NULL, NULL, v_area, NULL, '[]'::jsonb, TRUE
        );
      END IF;
    END LOOP;
  END IF;

  RETURN public.merchant_list_delivery_areas();
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_set_deal_area(p_deal_id TEXT, p_area_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.current_active_merchant_id();
  v_title TEXT;
  v_description TEXT;
  v_price NUMERIC;
  v_image TEXT;
BEGIN
  IF p_area_id IS NOT NULL AND p_area_id <> '' AND NOT EXISTS (
    SELECT 1 FROM public.delivery_areas WHERE id = p_area_id AND is_active
  ) THEN
    RAISE EXCEPTION 'Select a valid delivery area.';
  END IF;
  UPDATE public.merchant_deals
  SET area_id = NULLIF(p_area_id, ''), updated_at = NOW()
  WHERE id = p_deal_id AND merchant_id = v_merchant
  RETURNING title, description, merchant_deal_price_pkr, cover_image_url
  INTO v_title, v_description, v_price, v_image;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Deal not found for this kitchen.';
  END IF;
  PERFORM public.ops_touch_sheet_row(
    'DEAL', v_merchant, p_deal_id, v_title, v_description, ROUND(v_price)::INT,
    v_image, NULLIF(p_area_id, ''), 'DEALS', '[]'::jsonb, TRUE
  );
  RETURN jsonb_build_object('deal_id', p_deal_id, 'area_id', NULLIF(p_area_id, ''));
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
    'price_pkr', COALESCE(v.approved_customer_price_pkr, v.merchant_base_price_pkr),
    'sort_order', v.sort_order
  ) ORDER BY v.product_id, v.sort_order), '[]'::jsonb)
  FROM public.merchant_product_variants v
  JOIN public.products p ON p.id = v.product_id
  WHERE v.is_active
    AND v.approval_status = 'APPROVED'
    AND p.is_active;
$$;

CREATE OR REPLACE FUNCTION public.catalog_read_sheet_rows()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'row_kind', row_kind,
    'merchant_id', merchant_id,
    'record_id', record_id,
    'title', title,
    'description', description,
    'price_pkr', price_pkr,
    'image_url', image_url,
    'area_id', area_id,
    'category_id', category_id,
    'variants', variants_json
  ) ORDER BY updated_at DESC), '[]'::jsonb)
  FROM public.ops_catalog_sheet
  WHERE is_active;
$$;

DROP POLICY IF EXISTS "bfc_product_images_merchant_write" ON storage.objects;
CREATE POLICY "bfc_product_images_merchant_write" ON storage.objects
  FOR ALL USING (
    bucket_id = 'product-images'
    AND public.current_merchant_id() IS NOT NULL
    AND (storage.foldername(name))[1] = public.current_merchant_id()
  )
  WITH CHECK (
    bucket_id = 'product-images'
    AND public.current_merchant_id() IS NOT NULL
    AND (storage.foldername(name))[1] = public.current_merchant_id()
  );

GRANT EXECUTE ON FUNCTION public.merchant_list_my_riders() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_create_rider(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_update_rider(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_rider_status(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_remove_rider(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_catalog_products() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_catalog_product(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_catalog_product_active(TEXT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_list_delivery_areas() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_delivery_areas(TEXT[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_set_deal_area(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_public_product_variants() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.catalog_read_sheet_rows() TO anon, authenticated;
GRANT SELECT ON public.ops_catalog_sheet TO anon, authenticated;
GRANT SELECT ON public.merchant_delivery_areas TO authenticated;
