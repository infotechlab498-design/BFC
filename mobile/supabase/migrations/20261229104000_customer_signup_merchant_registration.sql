-- Customer signup and merchant self-registration.
-- Auth users are created confirmed so the app does not depend on the
-- project email sender. Passwords are bcrypt-hashed and never stored in public tables.
-- New kitchens stay PENDING until Super Admin verifies the application.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

ALTER TABLE public.merchant_onboarding_requests
  ADD COLUMN IF NOT EXISTS owner_name TEXT,
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS cnic TEXT,
  ADD COLUMN IF NOT EXISTS business_type TEXT,
  ADD COLUMN IF NOT EXISTS lat DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS lng DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS merchant_id TEXT REFERENCES public.merchants(id) ON DELETE SET NULL;

ALTER TABLE public.merchants DROP CONSTRAINT IF EXISTS chk_merchants_status;
ALTER TABLE public.merchants
  ADD CONSTRAINT chk_merchants_status
  CHECK (status IN ('PENDING','ACTIVE','SUSPENDED','DEACTIVATED','REJECTED'));

CREATE OR REPLACE FUNCTION public.provision_confirmed_auth_user(
  p_email TEXT,
  p_password TEXT,
  p_full_name TEXT,
  p_phone TEXT,
  p_min_password INT DEFAULT 6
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
  IF v_email IS NULL OR position('@' IN v_email) = 0 OR position('.' IN split_part(v_email, '@', 2)) = 0 THEN
    RAISE EXCEPTION 'Please enter a valid email address.';
  END IF;
  IF p_password IS NULL OR length(p_password) < GREATEST(COALESCE(p_min_password, 6), 6) THEN
    RAISE EXCEPTION 'Password must be at least % characters.', GREATEST(COALESCE(p_min_password, 6), 6);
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
      'phone', NULLIF(trim(COALESCE(p_phone, '')), '')
    ),
    NOW(),
    NOW(),
    '',
    '',
    '',
    ''
  );

  SELECT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'auth'
      AND table_name = 'identities'
      AND column_name = 'provider_id'
  ) INTO v_has_provider_id;

  IF v_has_provider_id THEN
    INSERT INTO auth.identities (
      id, user_id, identity_data, provider, provider_id,
      last_sign_in_at, created_at, updated_at
    ) VALUES (
      v_identity_id,
      v_uid,
      jsonb_build_object(
        'sub', v_uid::text,
        'email', v_email,
        'email_verified', TRUE,
        'phone_verified', FALSE
      ),
      'email',
      v_uid::text,
      NOW(),
      NOW(),
      NOW()
    );
  ELSE
    INSERT INTO auth.identities (
      id, user_id, identity_data, provider,
      last_sign_in_at, created_at, updated_at
    ) VALUES (
      v_uid,
      v_uid,
      jsonb_build_object(
        'sub', v_uid::text,
        'email', v_email,
        'email_verified', TRUE
      ),
      'email',
      NOW(),
      NOW(),
      NOW()
    );
  END IF;

  RETURN v_uid;
END;
$$;

REVOKE ALL ON FUNCTION public.provision_confirmed_auth_user(TEXT, TEXT, TEXT, TEXT, INT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.register_customer_account(
  p_full_name TEXT,
  p_email TEXT,
  p_phone TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_name TEXT := trim(COALESCE(p_full_name, ''));
  v_phone TEXT := trim(COALESCE(p_phone, ''));
  v_uid UUID;
BEGIN
  IF length(v_name) < 2 THEN
    RAISE EXCEPTION 'Please enter your full name.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 10 THEN
    RAISE EXCEPTION 'Please enter a valid phone number.';
  END IF;

  v_uid := public.provision_confirmed_auth_user(
    p_email, p_password, v_name, v_phone, 6
  );

  UPDATE public.profiles
  SET full_name = v_name,
      phone = v_phone,
      email = lower(trim(p_email)),
      role = 'CUSTOMER',
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  RETURN jsonb_build_object(
    'user_id', v_uid,
    'email', lower(trim(p_email)),
    'role', 'CUSTOMER'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.register_customer_account(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer_account(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.register_merchant_application(
  p_owner_name TEXT,
  p_email TEXT,
  p_phone TEXT,
  p_password TEXT,
  p_cnic TEXT,
  p_business_name TEXT,
  p_business_type TEXT,
  p_city TEXT,
  p_area_name TEXT,
  p_address TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_opening_time TEXT DEFAULT '11:00 AM',
  p_closing_time TEXT DEFAULT '01:00 AM',
  p_notes TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_owner TEXT := trim(COALESCE(p_owner_name, ''));
  v_email TEXT := lower(trim(COALESCE(p_email, '')));
  v_phone TEXT := trim(COALESCE(p_phone, ''));
  v_cnic TEXT := regexp_replace(COALESCE(p_cnic, ''), '[^0-9]', '', 'g');
  v_business TEXT := trim(COALESCE(p_business_name, ''));
  v_type TEXT := trim(COALESCE(p_business_type, ''));
  v_city TEXT := trim(COALESCE(p_city, ''));
  v_area TEXT := trim(COALESCE(p_area_name, ''));
  v_address TEXT := trim(COALESCE(p_address, ''));
  v_notes TEXT := trim(COALESCE(p_notes, ''));
  v_open TEXT := COALESCE(NULLIF(trim(p_opening_time), ''), '11:00 AM');
  v_close TEXT := COALESCE(NULLIF(trim(p_closing_time), ''), '01:00 AM');
  v_uid UUID;
  v_slug TEXT;
  v_merchant_id TEXT;
  v_request_id UUID;
BEGIN
  IF length(v_owner) < 2 THEN
    RAISE EXCEPTION 'Please enter the owner full name.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 10 THEN
    RAISE EXCEPTION 'Please enter a valid phone number.';
  END IF;
  IF length(v_cnic) <> 13 THEN
    RAISE EXCEPTION 'Please enter a valid 13-digit CNIC number.';
  END IF;
  IF length(v_business) < 3 THEN
    RAISE EXCEPTION 'Please enter the business or kitchen name.';
  END IF;
  IF length(v_type) < 2 THEN
    RAISE EXCEPTION 'Please enter the business type.';
  END IF;
  IF length(v_city) < 2 OR length(v_area) < 2 OR length(v_address) < 8 THEN
    RAISE EXCEPTION 'Please enter the city, area, and full kitchen address.';
  END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Kitchen GPS location is required.';
  END IF;
  IF p_password IS NULL
     OR length(p_password) < 8
     OR p_password !~ '[A-Za-z]'
     OR p_password !~ '[0-9]' THEN
    RAISE EXCEPTION 'Password must be at least 8 characters and include a letter and a number.';
  END IF;

  v_uid := public.provision_confirmed_auth_user(
    v_email, p_password, v_owner, v_phone, 8
  );

  v_slug := left(regexp_replace(lower(v_business), '[^a-z0-9]+', '_', 'g'), 20);
  v_slug := trim(both '_' FROM v_slug);
  IF v_slug = '' THEN
    v_slug := 'kitchen';
  END IF;
  v_merchant_id := 'm_' || v_slug || '_' || right(extract(epoch FROM clock_timestamp())::bigint::text, 4);

  INSERT INTO public.merchants (
    id, name, public_display_label, owner_uid, owner_name, description, address,
    lat, lng, max_delivery_radius_km, avg_prep_minutes, default_delivery_fee_pkr,
    opening_time_label, closing_time_label,
    is_active, is_open_now, accepting_orders, schedule_configured, status
  ) VALUES (
    v_merchant_id,
    v_business,
    'BFC Partner Kitchen (' || left(v_business, 28) || ')',
    v_uid,
    v_owner,
    v_type,
    v_address || ', ' || v_area || ', ' || v_city,
    p_lat,
    p_lng,
    8.0,
    25,
    100,
    v_open,
    v_close,
    FALSE,
    FALSE,
    FALSE,
    FALSE,
    'PENDING'
  );

  INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
  VALUES (v_merchant_id, v_phone);

  UPDATE public.profiles
  SET role = 'MERCHANT',
      merchant_id = v_merchant_id,
      full_name = v_owner,
      phone = v_phone,
      email = v_email,
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  DELETE FROM public.customers WHERE uid = v_uid;

  INSERT INTO public.merchant_onboarding_requests (
    applicant_uid, kitchen_name, city, area_name, address, contact_phone, notes,
    status, owner_name, email, cnic, business_type, lat, lng, merchant_id
  ) VALUES (
    v_uid, v_business, v_city, v_area, v_address, v_phone, v_notes,
    'PENDING', v_owner, v_email, v_cnic, v_type, p_lat, p_lng, v_merchant_id
  )
  RETURNING id INTO v_request_id;

  RETURN jsonb_build_object(
    'user_id', v_uid,
    'merchant_id', v_merchant_id,
    'request_id', v_request_id,
    'email', v_email,
    'role', 'MERCHANT',
    'status', 'PENDING'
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

REVOKE ALL ON FUNCTION public.register_merchant_application(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT,
  DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_merchant_application(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT,
  DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT
) TO anon, authenticated;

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

    INSERT INTO public.merchant_products (merchant_id, product_id, is_available, approval_status)
    SELECT v_merchant_id, p.id, TRUE, 'PENDING'
    FROM public.products p
    WHERE p.is_active = TRUE
    ON CONFLICT (merchant_id, product_id) DO NOTHING;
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
    CASE WHEN v_next_status = 'APPROVED' THEN 'MERCHANT' ELSE 'MERCHANT' END,
    'SYSTEM',
    'Partner Application: ' || REPLACE(v_next_status, '_', ' '),
    COALESCE(
      NULLIF(v_notes, ''),
      CASE
        WHEN v_next_status = 'APPROVED' THEN 'Your kitchen ' || v_req.kitchen_name || ' is approved. Dashboard actions are now unlocked.'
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

CREATE OR REPLACE FUNCTION public.enforce_merchant_kitchen_active()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT;
  v_status TEXT;
  v_active BOOLEAN;
BEGIN
  IF auth.uid() IS NULL OR public.is_super_admin() THEN
    RETURN COALESCE(NEW, OLD);
  END IF;

  v_merchant_id := public.current_merchant_id();
  IF v_merchant_id IS NULL THEN
    RETURN COALESCE(NEW, OLD);
  END IF;

  SELECT status, is_active INTO v_status, v_active
  FROM public.merchants
  WHERE id = v_merchant_id;

  IF v_status IS DISTINCT FROM 'ACTIVE' OR NOT COALESCE(v_active, FALSE) THEN
    RAISE EXCEPTION 'Your kitchen is awaiting Super Admin approval. Dashboard actions stay locked until verification.';
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_merchants_require_active ON public.merchants;
CREATE TRIGGER trg_merchants_require_active
  BEFORE UPDATE ON public.merchants
  FOR EACH ROW EXECUTE FUNCTION public.enforce_merchant_kitchen_active();

DROP TRIGGER IF EXISTS trg_orders_require_active_merchant ON public.orders;
CREATE TRIGGER trg_orders_require_active_merchant
  BEFORE UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.enforce_merchant_kitchen_active();

DROP TRIGGER IF EXISTS trg_merchant_products_require_active ON public.merchant_products;
CREATE TRIGGER trg_merchant_products_require_active
  BEFORE INSERT OR UPDATE OR DELETE ON public.merchant_products
  FOR EACH ROW EXECUTE FUNCTION public.enforce_merchant_kitchen_active();

DROP TRIGGER IF EXISTS trg_riders_require_active_merchant ON public.riders;
CREATE TRIGGER trg_riders_require_active_merchant
  BEFORE INSERT OR UPDATE OR DELETE ON public.riders
  FOR EACH ROW EXECUTE FUNCTION public.enforce_merchant_kitchen_active();

DO $$
BEGIN
  IF to_regclass('public.merchant_delivery_areas') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS trg_merchant_areas_require_active ON public.merchant_delivery_areas;
    CREATE TRIGGER trg_merchant_areas_require_active
      BEFORE INSERT OR UPDATE OR DELETE ON public.merchant_delivery_areas
      FOR EACH ROW EXECUTE FUNCTION public.enforce_merchant_kitchen_active();
  END IF;
  IF to_regclass('public.merchant_deals') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS trg_merchant_deals_require_active ON public.merchant_deals;
    CREATE TRIGGER trg_merchant_deals_require_active
      BEFORE INSERT OR UPDATE OR DELETE ON public.merchant_deals
      FOR EACH ROW EXECUTE FUNCTION public.enforce_merchant_kitchen_active();
  END IF;
END $$;
