-- Merchant approval is separate from application delete.
-- Approval activates the kitchen and publishes coverage.
-- Delete only removes an ignored onboarding request.
-- Coverage cache invalidation must use a WHERE clause; Supabase rejects
-- DELETE FROM table with no predicate ("DELETE requires a WHERE clause").

CREATE OR REPLACE FUNCTION public.invalidate_delivery_coverage_cache()
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  DELETE FROM public.delivery_coverage_cache
  WHERE cell_key IS NOT NULL;
$$;

REVOKE ALL ON FUNCTION public.invalidate_delivery_coverage_cache() FROM PUBLIC, anon, authenticated;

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

  SELECT * INTO v_req
  FROM public.merchant_onboarding_requests
  WHERE id = p_request_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'REQUEST_NOT_FOUND'; END IF;

  v_merchant_id := NULLIF(TRIM(COALESCE(v_req.merchant_id, '')), '');

  IF v_next_status = 'APPROVED' THEN
    IF v_merchant_id IS NULL THEN
      v_slug := left(regexp_replace(lower(COALESCE(v_req.kitchen_name, '')), '[^a-z0-9]+', '_', 'g'), 20);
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
        COALESCE(v_req.address, '') || ', ' || COALESCE(v_req.area_name, '') || ', ' || COALESCE(v_req.city, ''),
        COALESCE(v_req.lat, 33.6261),
        COALESCE(v_req.lng, 73.0714),
        TRUE, FALSE, TRUE, FALSE, 'ACTIVE'
      );

      INSERT INTO public.merchant_private_configs (merchant_id, contact_phone)
      VALUES (v_merchant_id, COALESCE(NULLIF(TRIM(v_req.contact_phone), ''), '03000000000'))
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

    UPDATE public.merchant_onboarding_requests
    SET merchant_id = v_merchant_id,
        updated_at = NOW()
    WHERE id = p_request_id;

    PERFORM public.merchant_publish_shop_coverage(v_merchant_id);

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

CREATE OR REPLACE FUNCTION public.admin_delete_onboarding_request(
  p_request_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_req RECORD;
  v_merchant_status TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND';
  END IF;

  SELECT * INTO v_req
  FROM public.merchant_onboarding_requests
  WHERE id = p_request_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND';
  END IF;

  IF v_req.merchant_id IS NOT NULL THEN
    SELECT status INTO v_merchant_status
    FROM public.merchants
    WHERE id = v_req.merchant_id
    FOR UPDATE;

    IF v_merchant_status = 'PENDING' THEN
      UPDATE public.merchants
      SET status = 'REJECTED',
          is_active = FALSE,
          accepting_orders = FALSE,
          is_open_now = FALSE,
          updated_at = NOW()
      WHERE id = v_req.merchant_id;
    END IF;
  END IF;

  DELETE FROM public.merchant_onboarding_requests
  WHERE id = p_request_id;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body)
  VALUES (
    v_req.applicant_uid,
    'MERCHANT',
    'SYSTEM',
    'Partner Application Closed',
    'Your application for ' || v_req.kitchen_name || ' was closed by Super Admin.'
  );

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  ) VALUES (
    auth.uid(),
    'SUPER_ADMIN',
    'DELETE_ONBOARDING_REQUEST',
    'merchant_onboarding_requests',
    p_request_id::TEXT,
    jsonb_build_object(
      'status', v_req.status,
      'kitchen_name', v_req.kitchen_name,
      'merchant_id', v_req.merchant_id
    ),
    jsonb_build_object('deleted', TRUE),
    'Super Admin ignored and deleted the merchant application'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_onboarding_request(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_onboarding_request(UUID) TO authenticated;

NOTIFY pgrst, 'reload schema';
