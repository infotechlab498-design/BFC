-- Merchant login CRUD for Super Admin.
-- Passwords are hashed in auth.users and are never stored or returned in plaintext.

CREATE OR REPLACE FUNCTION public.admin_get_merchant_login(p_merchant_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_profile public.profiles%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE merchant_id = p_merchant_id AND role = 'MERCHANT'
  ORDER BY updated_at DESC NULLS LAST
  LIMIT 1;

  RETURN jsonb_build_object(
    'merchant_id', v_merchant.id,
    'business_name', v_merchant.name,
    'owner_name', COALESCE(v_merchant.owner_name, ''),
    'email', COALESCE(v_profile.email, ''),
    'owner_uid', v_profile.id,
    'has_login', v_profile.id IS NOT NULL,
    'profile_status', COALESCE(v_profile.status, ''),
    'password_available', FALSE,
    'password_note', 'The login password is hashed and cannot be displayed again. Set a new temporary password to replace it.'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_merchant_login(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_merchant_id TEXT := trim(COALESCE(p_payload->>'merchant_id', ''));
  v_email TEXT := lower(trim(COALESCE(p_payload->>'email', '')));
  v_password TEXT := COALESCE(p_payload->>'password', '');
  v_owner TEXT := trim(COALESCE(p_payload->>'owner_name', ''));
  v_phone TEXT := trim(COALESCE(p_payload->>'phone', ''));
  v_merchant public.merchants%ROWTYPE;
  v_profile public.profiles%ROWTYPE;
  v_uid UUID;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_merchant_id = '' THEN
    RAISE EXCEPTION 'Merchant id is required.';
  END IF;

  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE merchant_id = v_merchant_id AND role = 'MERCHANT'
  ORDER BY updated_at DESC NULLS LAST
  LIMIT 1;

  IF v_profile.id IS NULL THEN
    IF v_email = '' OR position('@' IN v_email) = 0 THEN
      RAISE EXCEPTION 'Enter the merchant login email.';
    END IF;
    IF v_password = '' THEN
      RAISE EXCEPTION 'Enter a temporary password to create this merchant login.';
    END IF;
    v_uid := public.admin_provision_auth_user(
      v_email,
      v_password,
      COALESCE(NULLIF(v_owner, ''), COALESCE(v_merchant.owner_name, v_merchant.name)),
      v_phone
    );
    UPDATE public.profiles
    SET role = 'MERCHANT',
        merchant_id = v_merchant_id,
        full_name = COALESCE(NULLIF(v_owner, ''), COALESCE(v_merchant.owner_name, full_name)),
        phone = COALESCE(NULLIF(v_phone, ''), phone),
        email = v_email,
        status = 'ACTIVE',
        updated_at = NOW()
    WHERE id = v_uid;

    INSERT INTO public.audit_logs (
      actor_uid, actor_role, action, target_table, target_id, after_state, reason
    ) VALUES (
      auth.uid(), 'SUPER_ADMIN', 'CREATE_MERCHANT_LOGIN', 'profiles', v_uid::text,
      jsonb_build_object('merchant_id', v_merchant_id, 'email', v_email),
      'Created merchant login from Super Admin'
    );

    RETURN jsonb_build_object(
      'merchant_id', v_merchant_id,
      'owner_uid', v_uid,
      'email', v_email,
      'created_login', TRUE,
      'password_updated', TRUE,
      'message', 'Merchant login created. Share the temporary password securely.'
    );
  END IF;

  v_uid := v_profile.id;
  IF v_email = '' THEN
    v_email := lower(trim(COALESCE(v_profile.email, '')));
  END IF;
  IF v_email = '' OR position('@' IN v_email) = 0 THEN
    RAISE EXCEPTION 'Enter a valid merchant login email.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM auth.users
    WHERE lower(email) = v_email AND id <> v_uid
  ) THEN
    RAISE EXCEPTION 'An account already exists for that email.';
  END IF;

  UPDATE auth.users
  SET email = v_email,
      updated_at = NOW()
  WHERE id = v_uid;

  UPDATE auth.identities
  SET identity_data = COALESCE(identity_data, '{}'::jsonb) || jsonb_build_object(
        'email', v_email,
        'email_verified', TRUE
      ),
      updated_at = NOW()
  WHERE user_id = v_uid AND provider = 'email';

  UPDATE public.profiles
  SET email = v_email,
      full_name = COALESCE(NULLIF(v_owner, ''), full_name),
      phone = COALESCE(NULLIF(v_phone, ''), phone),
      role = 'MERCHANT',
      merchant_id = v_merchant_id,
      status = 'ACTIVE',
      updated_at = NOW()
  WHERE id = v_uid;

  IF v_password <> '' THEN
    IF length(v_password) < 8
       OR v_password !~ '[A-Za-z]'
       OR v_password !~ '[0-9]' THEN
      RAISE EXCEPTION 'Password must be at least 8 characters and include a letter and a number.';
    END IF;
    UPDATE auth.users
    SET encrypted_password = extensions.crypt(v_password, extensions.gen_salt('bf')),
        updated_at = NOW(),
        raw_user_meta_data = COALESCE(raw_user_meta_data, '{}'::jsonb) || '{"must_change_password": true}'::jsonb
    WHERE id = v_uid;
  END IF;

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, after_state, reason
  ) VALUES (
    auth.uid(), 'SUPER_ADMIN', 'UPDATE_MERCHANT_LOGIN', 'profiles', v_uid::text,
    jsonb_build_object(
      'merchant_id', v_merchant_id,
      'email', v_email,
      'password_updated', v_password <> ''
    ),
    'Updated merchant login from Super Admin'
  );

  RETURN jsonb_build_object(
    'merchant_id', v_merchant_id,
    'owner_uid', v_uid,
    'email', v_email,
    'created_login', FALSE,
    'password_updated', v_password <> '',
    'message', CASE
      WHEN v_password <> '' THEN 'Merchant login updated. Share the new temporary password securely.'
      ELSE 'Merchant login email updated.'
    END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_merchant_login(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_merchant_login(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_merchant_login(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_merchant_login(JSONB) TO authenticated;

NOTIFY pgrst, 'reload schema';
