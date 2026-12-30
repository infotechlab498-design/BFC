-- Super Admin can delete a merchant application they want to ignore.
-- A kitchen that is still waiting for approval is closed so it cannot stay pending with no request to review.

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
