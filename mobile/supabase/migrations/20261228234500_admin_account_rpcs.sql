-- Super Admin account provisioning for the live project.
-- Edge Functions create-merchant-account, create-rider-account, and
-- admin-reset-password are the primary path. These RPCs perform the same
-- privileged Auth writes when those functions are not deployed, so the
-- browser is not blocked by a 404 preflight.
-- Passwords are hashed with bcrypt and are never stored in public tables.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE OR REPLACE FUNCTION public.admin_provision_auth_user(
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
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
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
    instance_id,
    id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    raw_app_meta_data,
    raw_user_meta_data,
    created_at,
    updated_at,
    confirmation_token,
    recovery_token,
    email_change_token_new,
    email_change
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
      id,
      user_id,
      identity_data,
      provider,
      provider_id,
      last_sign_in_at,
      created_at,
      updated_at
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
      id,
      user_id,
      identity_data,
      provider,
      last_sign_in_at,
      created_at,
      updated_at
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

REVOKE ALL ON FUNCTION public.admin_provision_auth_user(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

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
  v_enable_catalog BOOLEAN := COALESCE((p_payload->>'enable_initial_catalog')::BOOLEAN, TRUE);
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

  IF v_enable_catalog THEN
    INSERT INTO public.merchant_products (merchant_id, product_id, is_available, approval_status)
    SELECT v_merchant_id, p.id, TRUE, 'PENDING'
    FROM public.products p
    WHERE p.is_active = TRUE
    ON CONFLICT (merchant_id, product_id) DO NOTHING;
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

CREATE OR REPLACE FUNCTION public.admin_create_rider_account(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_name TEXT := trim(COALESCE(p_payload->>'full_name', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_merchant_id TEXT := trim(COALESCE(p_payload->>'merchant_id', ''));
  v_vehicle TEXT := upper(trim(COALESCE(p_payload->>'vehicle_type', 'BIKE')));
  v_code_input TEXT := upper(trim(COALESCE(p_payload->>'rider_code', '')));
  v_status TEXT;
  v_active BOOLEAN;
  v_uid UUID;
  v_rider_id TEXT;
  v_code TEXT;
  v_suffix TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF length(v_name) < 2 OR v_merchant_id = '' THEN
    RAISE EXCEPTION 'Provide valid full name, email, assigned merchant, and password (min 8 chars with letter and number).';
  END IF;
  IF v_vehicle NOT IN ('BIKE', 'BICYCLE', 'CAR') THEN
    RAISE EXCEPTION 'Invalid vehicle type. Use BIKE, BICYCLE, or CAR.';
  END IF;

  SELECT status, is_active INTO v_status, v_active
  FROM public.merchants
  WHERE id = v_merchant_id;
  IF v_status IS NULL THEN
    RAISE EXCEPTION 'Assigned merchant not found.';
  END IF;
  IF v_status <> 'ACTIVE' OR NOT COALESCE(v_active, FALSE) THEN
    RAISE EXCEPTION 'Cannot assign a new rider to an inactive or suspended merchant.';
  END IF;

  v_uid := public.admin_provision_auth_user(v_email, v_password, v_name, v_phone);
  v_suffix := upper(right(extract(epoch FROM clock_timestamp())::bigint::text, 4));
  v_rider_id := 'r_' || left(regexp_replace(lower(v_name), '[^a-z0-9]+', '_', 'g'), 16) || '_' || lower(v_suffix);
  v_code := COALESCE(NULLIF(v_code_input, ''), 'BFC-R-' || v_suffix);

  INSERT INTO public.riders (
    id, uid, merchant_id, rider_code, full_name, phone, vehicle_type,
    status, is_online, is_available
  ) VALUES (
    v_rider_id, v_uid, v_merchant_id, v_code, v_name,
    COALESCE(NULLIF(v_phone, ''), 'N/A'), v_vehicle,
    'ACTIVE', FALSE, TRUE
  );

  UPDATE public.profiles
  SET role = 'RIDER',
      rider_id = v_rider_id,
      merchant_id = v_merchant_id,
      full_name = v_name,
      phone = NULLIF(v_phone, ''),
      email = v_email,
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, after_state, reason
  ) VALUES (
    auth.uid(), 'SUPER_ADMIN', 'CREATE_RIDER_ACCOUNT', 'riders', v_rider_id,
    jsonb_build_object(
      'full_name', v_name,
      'rider_code', v_code,
      'merchant_id', v_merchant_id,
      'vehicle_type', v_vehicle
    ),
    'Created via Super Admin dashboard'
  );

  RETURN jsonb_build_object(
    'rider_id', v_rider_id,
    'rider_code', v_code,
    'uid', v_uid,
    'email', v_email,
    'status', 'ACTIVE',
    'message', 'Rider ' || v_code || ' created. Share login credentials securely; password is never stored in plaintext.'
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

CREATE OR REPLACE FUNCTION public.admin_reset_account_password(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_password TEXT := NULLIF(trim(COALESCE(p_payload->>'new_password', '')), '');
  v_reason TEXT := COALESCE(NULLIF(trim(p_payload->>'reason'), ''), 'Admin password reset');
  v_uid UUID;
  v_role TEXT;
  v_count INT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF position('@' IN v_email) = 0 THEN
    RAISE EXCEPTION 'Valid email is required';
  END IF;
  IF v_password IS NULL THEN
    RAISE EXCEPTION 'Enter a temporary password. Recovery email requires the admin-reset-password function.';
  END IF;
  IF length(v_password) < 8 OR v_password !~ '[A-Za-z]' OR v_password !~ '[0-9]' THEN
    RAISE EXCEPTION 'Temporary password must be at least 8 characters and include a letter and a number.';
  END IF;

  SELECT count(*) INTO v_count FROM public.profiles WHERE lower(email) = v_email;
  IF v_count = 0 THEN
    RAISE EXCEPTION 'Account not found for that email.';
  END IF;
  IF v_count > 1 THEN
    RAISE EXCEPTION 'Multiple profiles match that email; resolve duplicates first.';
  END IF;

  SELECT id, role INTO v_uid, v_role
  FROM public.profiles
  WHERE lower(email) = v_email;

  IF v_role = 'SUPER_ADMIN' THEN
    RAISE EXCEPTION 'Cannot reset a SUPER_ADMIN password via this endpoint.';
  END IF;

  UPDATE auth.users
  SET encrypted_password = extensions.crypt(v_password, extensions.gen_salt('bf')),
      updated_at = NOW(),
      raw_user_meta_data = COALESCE(raw_user_meta_data, '{}'::jsonb) || '{"must_change_password": true}'::jsonb
  WHERE id = v_uid;

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, reason
  ) VALUES (
    auth.uid(), 'SUPER_ADMIN', 'ADMIN_TEMP_PASSWORD_RESET', 'profiles', v_uid::text, v_reason
  );

  RETURN jsonb_build_object(
    'message', 'Temporary password updated securely. Share directly and ask user to change it.'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_create_merchant_account(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_create_rider_account(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_reset_account_password(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_merchant_account(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_create_rider_account(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reset_account_password(JSONB) TO authenticated;

-- pgcrypto lives in the extensions schema on Supabase. Catalog pricing calls
-- digest(), and the function search_path was public only, which made the RPC 404.
ALTER FUNCTION public.get_public_catalog_pricing(TEXT)
  SET search_path = public, extensions;

NOTIFY pgrst, 'reload schema';
