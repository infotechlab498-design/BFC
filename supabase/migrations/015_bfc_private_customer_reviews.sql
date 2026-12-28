-- ============================================================================
-- BFC (BFCpak.com) — Migration 015: Private Customer Review & Merchant
-- Improvement System
-- Run AFTER 014_bfc_phase15_pricing_deals_delivery.sql in Supabase SQL Editor.
-- Purely additive / idempotent. Zero public exposure — strictly private feedback.
-- DO NOT deploy to production without explicit authorization.
-- ============================================================================

-- 1. Extend existing notifications CHECK constraints additively
--    Preserves all 013 + 014 + 015 + ORDER_PLACED values so 014 -> 015 -> 016
--    and clean installs never fail with a CHECK constraint regression.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'notifications_type_check' AND conrelid = 'public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications DROP CONSTRAINT notifications_type_check;
  END IF;
  ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_type_check
    CHECK (type IN (
      'ORDER_UPDATE','NEW_ORDER','NEW_DISPATCHED_ORDER','ORDER_PLACED','PAYMENT_VERIFIED',
      'ADMIN_ALERT','RIDER_OFFER','OFFER_PROMO','PRICE_APPROVAL',
      'DEAL_APPROVAL','PLATFORM_PRICING','SYSTEM',
      'CUSTOMER_REVIEW','MERCHANT_INSTRUCTION','REVIEW_STATUS_UPDATE'
    ));

  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'notifications_category_check' AND conrelid = 'public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications DROP CONSTRAINT notifications_category_check;
  END IF;
  ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_category_check
    CHECK (category IN (
      'NEW_ORDER','PAYMENT_VERIFIED','ORDER_DISPATCHED','ORDER_ACCEPTED',
      'ORDER_REJECTED','UNACKNOWLEDGED_ESCALATION','AVAILABILITY_HOLD',
      'REASSIGNMENT','RIDER_OFFER','ORDER_UPDATE','PRICE_APPROVAL',
      'DEAL_APPROVAL','DEAL_STATUS','PLATFORM_PRICING','SYSTEM',
      'CUSTOMER_REVIEW','MERCHANT_INSTRUCTION','REVIEW_STATUS_UPDATE'
    ));
END $$;

-- 2. Immutable / No-delete guard helpers
CREATE OR REPLACE FUNCTION public._prevent_review_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'REVIEW_RECORDS_CANNOT_BE_DELETED';
END;
$$;

CREATE OR REPLACE FUNCTION public._prevent_review_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'REVIEW_HISTORY_IMMUTABLE';
END;
$$;

-- 3. Private Customer Reviews table
CREATE TABLE IF NOT EXISTS public.customer_reviews (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id UUID NOT NULL REFERENCES auth.users(id),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id),
  order_id UUID NULL REFERENCES public.orders(id) ON DELETE SET NULL,
  order_code TEXT NULL,
  category TEXT NOT NULL CHECK (category IN (
    'FOOD_QUALITY','SERVICE_BEHAVIOUR','PACKAGING',
    'DELIVERY_EXPERIENCE','OVERALL_EXPERIENCE','GENERAL_SUGGESTION'
  )),
  description TEXT NOT NULL CHECK (char_length(trim(description)) BETWEEN 5 AND 3000),
  internal_experience_score INT NULL CHECK (internal_experience_score BETWEEN 1 AND 5),
  status TEXT NOT NULL DEFAULT 'NEW' CHECK (status IN (
    'NEW','UNDER_REVIEW','INSTRUCTION_ISSUED','MERCHANT_RESPONDED','RESOLVED','CLOSED'
  )),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_customer_reviews_customer_created
  ON public.customer_reviews (customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_customer_reviews_merchant_status_created
  ON public.customer_reviews (merchant_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_customer_reviews_category_created
  ON public.customer_reviews (category, created_at DESC);

DROP TRIGGER IF EXISTS trg_customer_reviews_updated_at ON public.customer_reviews;
CREATE TRIGGER trg_customer_reviews_updated_at
  BEFORE UPDATE ON public.customer_reviews
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_customer_reviews_no_delete ON public.customer_reviews;
CREATE TRIGGER trg_customer_reviews_no_delete
  BEFORE DELETE ON public.customer_reviews
  FOR EACH ROW EXECUTE FUNCTION public._prevent_review_delete();

-- 4. Review Status History (append-only audit trail)
CREATE TABLE IF NOT EXISTS public.customer_review_status_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  review_id UUID NOT NULL REFERENCES public.customer_reviews(id),
  old_status TEXT NULL,
  new_status TEXT NOT NULL,
  changed_by_uid UUID NOT NULL REFERENCES auth.users(id),
  changed_by_role TEXT NOT NULL,
  reason TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_review_status_history_review
  ON public.customer_review_status_history (review_id, created_at DESC);

DROP TRIGGER IF EXISTS trg_review_status_history_immutable ON public.customer_review_status_history;
CREATE TRIGGER trg_review_status_history_immutable
  BEFORE UPDATE OR DELETE ON public.customer_review_status_history
  FOR EACH ROW EXECUTE FUNCTION public._prevent_review_history_mutation();

-- 5. Super Admin Private Internal Notes (ZERO customer or merchant access)
CREATE TABLE IF NOT EXISTS public.customer_review_internal_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  review_id UUID NOT NULL REFERENCES public.customer_reviews(id),
  author_uid UUID NOT NULL REFERENCES auth.users(id),
  note_text TEXT NOT NULL CHECK (char_length(trim(note_text)) BETWEEN 2 AND 3000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_review_internal_notes_review
  ON public.customer_review_internal_notes (review_id, created_at DESC);

DROP TRIGGER IF EXISTS trg_review_internal_notes_immutable ON public.customer_review_internal_notes;
CREATE TRIGGER trg_review_internal_notes_immutable
  BEFORE UPDATE OR DELETE ON public.customer_review_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public._prevent_review_history_mutation();

-- 6. Merchant Improvement Instructions (issued ONLY by Super Admin)
CREATE TABLE IF NOT EXISTS public.merchant_improvement_instructions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  review_id UUID NOT NULL REFERENCES public.customer_reviews(id),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id),
  issued_by_uid UUID NOT NULL REFERENCES auth.users(id),
  instruction_title TEXT NOT NULL CHECK (char_length(trim(instruction_title)) BETWEEN 3 AND 160),
  instruction_body TEXT NOT NULL CHECK (char_length(trim(instruction_body)) BETWEEN 5 AND 3000),
  shared_feedback_excerpt TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'ISSUED' CHECK (status IN ('ISSUED','IN_PROGRESS','COMPLETED')),
  issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_merchant_instructions_merchant_status
  ON public.merchant_improvement_instructions (merchant_id, status, issued_at DESC);
CREATE INDEX IF NOT EXISTS idx_merchant_instructions_review
  ON public.merchant_improvement_instructions (review_id, issued_at DESC);

DROP TRIGGER IF EXISTS trg_merchant_instructions_updated_at ON public.merchant_improvement_instructions;
CREATE TRIGGER trg_merchant_instructions_updated_at
  BEFORE UPDATE ON public.merchant_improvement_instructions
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_merchant_instructions_no_delete ON public.merchant_improvement_instructions;
CREATE TRIGGER trg_merchant_instructions_no_delete
  BEFORE DELETE ON public.merchant_improvement_instructions
  FOR EACH ROW EXECUTE FUNCTION public._prevent_review_delete();

-- 7. Merchant Improvement Responses (append-only corrective action log)
CREATE TABLE IF NOT EXISTS public.merchant_improvement_responses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  instruction_id UUID NOT NULL REFERENCES public.merchant_improvement_instructions(id),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id),
  responded_by_uid UUID NOT NULL REFERENCES auth.users(id),
  response_status TEXT NOT NULL CHECK (response_status IN ('IN_PROGRESS','COMPLETED')),
  corrective_action TEXT NOT NULL CHECK (char_length(trim(corrective_action)) BETWEEN 5 AND 3000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_merchant_responses_instruction
  ON public.merchant_improvement_responses (instruction_id, created_at DESC);

DROP TRIGGER IF EXISTS trg_merchant_responses_immutable ON public.merchant_improvement_responses;
CREATE TRIGGER trg_merchant_responses_immutable
  BEFORE UPDATE OR DELETE ON public.merchant_improvement_responses
  FOR EACH ROW EXECUTE FUNCTION public._prevent_review_history_mutation();

-- 8. Strict Row Level Security (Zero-Trust Deny by Default)
ALTER TABLE public.customer_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_review_status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_review_internal_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_improvement_instructions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_improvement_responses ENABLE ROW LEVEL SECURITY;

-- customer_reviews: Customer reads own only; Super Admin reads all; Merchant ZERO direct access
DROP POLICY IF EXISTS "reviews_select_own_or_admin" ON public.customer_reviews;
CREATE POLICY "reviews_select_own_or_admin" ON public.customer_reviews
  FOR SELECT TO authenticated
  USING (customer_id = auth.uid() OR public.is_super_admin());

DROP POLICY IF EXISTS "reviews_admin_update" ON public.customer_reviews;
CREATE POLICY "reviews_admin_update" ON public.customer_reviews
  FOR UPDATE TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- Status history: Super Admin ONLY (prevents leaking internal reasons/notes)
DROP POLICY IF EXISTS "review_status_history_admin_only" ON public.customer_review_status_history;
CREATE POLICY "review_status_history_admin_only" ON public.customer_review_status_history
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

-- Internal notes: Super Admin ONLY (ZERO customer/merchant access)
DROP POLICY IF EXISTS "review_internal_notes_admin_select" ON public.customer_review_internal_notes;
CREATE POLICY "review_internal_notes_admin_select" ON public.customer_review_internal_notes
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

DROP POLICY IF EXISTS "review_internal_notes_admin_insert" ON public.customer_review_internal_notes;
CREATE POLICY "review_internal_notes_admin_insert" ON public.customer_review_internal_notes
  FOR INSERT TO authenticated
  WITH CHECK (public.is_super_admin() AND author_uid = auth.uid());

-- Merchant instructions: Super Admin full select/insert/update; Merchant select own ONLY; Customer ZERO access
DROP POLICY IF EXISTS "merchant_instructions_select_scoped" ON public.merchant_improvement_instructions;
CREATE POLICY "merchant_instructions_select_scoped" ON public.merchant_improvement_instructions
  FOR SELECT TO authenticated
  USING (
    public.is_super_admin()
    OR (
      public.current_user_role() = 'MERCHANT'
      AND merchant_id = public.current_merchant_id()
    )
  );

DROP POLICY IF EXISTS "merchant_instructions_admin_write" ON public.merchant_improvement_instructions;
CREATE POLICY "merchant_instructions_admin_write" ON public.merchant_improvement_instructions
  FOR INSERT TO authenticated
  WITH CHECK (public.is_super_admin());

DROP POLICY IF EXISTS "merchant_instructions_admin_update" ON public.merchant_improvement_instructions;
CREATE POLICY "merchant_instructions_admin_update" ON public.merchant_improvement_instructions
  FOR UPDATE TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- Merchant responses: Super Admin reads all; Merchant reads own ONLY; inserts strictly via RPC
DROP POLICY IF EXISTS "merchant_responses_select_scoped" ON public.merchant_improvement_responses;
CREATE POLICY "merchant_responses_select_scoped" ON public.merchant_improvement_responses
  FOR SELECT TO authenticated
  USING (
    public.is_super_admin()
    OR (
      public.current_user_role() = 'MERCHANT'
      AND merchant_id = public.current_merchant_id()
    )
  );

-- 9. Secure RPCs

-- 9a. Safe minimal merchant list for Customer private feedback dropdown (NO ratings, NO counts, NO internal names)
CREATE OR REPLACE FUNCTION public.get_reviewable_merchants()
RETURNS TABLE (
  id TEXT,
  public_display_label TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  RETURN QUERY
    SELECT m.id, m.public_display_label
    FROM public.merchants m
    WHERE m.is_active = TRUE
    ORDER BY m.public_display_label ASC;
END;
$$;
REVOKE ALL ON FUNCTION public.get_reviewable_merchants() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_reviewable_merchants() TO authenticated;

-- 9b. Submit private customer review (notifies active Super Admins safely via _emit_bfc_notification)
CREATE OR REPLACE FUNCTION public.submit_customer_review(
  p_merchant_id TEXT,
  p_category TEXT,
  p_description TEXT,
  p_order_id UUID DEFAULT NULL,
  p_internal_score INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat TEXT := UPPER(TRIM(COALESCE(p_category, '')));
  v_desc TEXT := TRIM(COALESCE(p_description, ''));
  v_merchant RECORD;
  v_order RECORD;
  v_order_code TEXT := NULL;
  v_review_id UUID;
  v_admin RECORD;
  v_role TEXT;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  SELECT role INTO v_role FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'ACCOUNT_INACTIVE'; END IF;

  IF v_cat NOT IN (
    'FOOD_QUALITY','SERVICE_BEHAVIOUR','PACKAGING',
    'DELIVERY_EXPERIENCE','OVERALL_EXPERIENCE','GENERAL_SUGGESTION'
  ) THEN
    RAISE EXCEPTION 'INVALID_REVIEW_CATEGORY';
  END IF;
  IF char_length(v_desc) < 5 OR char_length(v_desc) > 3000 THEN
    RAISE EXCEPTION 'REVIEW_DESCRIPTION_REQUIRED';
  END IF;
  IF p_internal_score IS NOT NULL AND (p_internal_score < 1 OR p_internal_score > 5) THEN
    RAISE EXCEPTION 'INVALID_EXPERIENCE_SCORE';
  END IF;

  SELECT id, name, public_display_label INTO v_merchant
  FROM public.merchants
  WHERE id = TRIM(COALESCE(p_merchant_id, '')) AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;

  IF p_order_id IS NOT NULL THEN
    SELECT id, order_code, customer_id, merchant_id INTO v_order
    FROM public.orders
    WHERE id = p_order_id;
    IF NOT FOUND OR v_order.customer_id <> v_uid THEN
      RAISE EXCEPTION 'ORDER_NOT_OWNED_BY_CUSTOMER';
    END IF;
    IF v_order.merchant_id <> v_merchant.id THEN
      RAISE EXCEPTION 'ORDER_MERCHANT_MISMATCH';
    END IF;
    v_order_code := v_order.order_code;
  END IF;

  INSERT INTO public.customer_reviews (
    customer_id, merchant_id, order_id, order_code,
    category, description, internal_experience_score, status
  ) VALUES (
    v_uid, v_merchant.id, p_order_id, v_order_code,
    v_cat, v_desc, p_internal_score, 'NEW'
  )
  RETURNING id INTO v_review_id;

  INSERT INTO public.customer_review_status_history (
    review_id, old_status, new_status, changed_by_uid, changed_by_role, reason
  ) VALUES (
    v_review_id, NULL, 'NEW', v_uid, COALESCE(v_role, 'CUSTOMER'), 'Submitted by customer'
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    v_uid, COALESCE(v_role, 'CUSTOMER'), 'CUSTOMER_REVIEW_SUBMITTED',
    'customer_reviews', v_review_id::TEXT,
    jsonb_build_object('merchant_id', v_merchant.id, 'category', v_cat, 'order_code', v_order_code, 'status', 'NEW'),
    'Private customer review submitted'
  );

  -- Safe push/in-app notification to Super Admins (NO private feedback text in notification payload!)
  FOR v_admin IN
    SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      p_recipient_uid := v_admin.id,
      p_role := 'SUPER_ADMIN',
      p_type := 'CUSTOMER_REVIEW',
      p_category := 'CUSTOMER_REVIEW',
      p_priority := 'HIGH',
      p_title := 'New Private Customer Review',
      p_body := format('New feedback submitted for %s (%s). Open Customer Reviews to inspect.', v_merchant.name, v_cat),
      p_related_order_id := p_order_id,
      p_merchant_id := v_merchant.id,
      p_action_payload := jsonb_build_object('screen', 'ADMIN_CUSTOMER_REVIEWS', 'review_id', v_review_id),
      p_event_key := format('review_new_%s', v_review_id)
    );
  END LOOP;

  RETURN jsonb_build_object(
    'id', v_review_id,
    'status', 'NEW',
    'merchant_id', v_merchant.id,
    'order_code', v_order_code
  );
END;
$$;
REVOKE ALL ON FUNCTION public.submit_customer_review(TEXT, TEXT, TEXT, UUID, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_review(TEXT, TEXT, TEXT, UUID, INT) TO authenticated;

-- 9c. Customer's own private review history (NEVER exposes internal notes or merchant instructions)
CREATE OR REPLACE FUNCTION public.list_my_customer_reviews()
RETURNS TABLE (
  id UUID,
  merchant_id TEXT,
  merchant_display_label TEXT,
  order_code TEXT,
  category TEXT,
  description TEXT,
  internal_experience_score INT,
  status TEXT,
  created_label TEXT,
  updated_label TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  RETURN QUERY
    SELECT
      r.id,
      r.merchant_id,
      m.public_display_label,
      r.order_code,
      r.category,
      r.description,
      r.internal_experience_score,
      r.status,
      to_char(r.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
      to_char(r.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
    FROM public.customer_reviews r
    JOIN public.merchants m ON m.id = r.merchant_id
    WHERE r.customer_id = auth.uid()
    ORDER BY r.created_at DESC;
END;
$$;
REVOKE ALL ON FUNCTION public.list_my_customer_reviews() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_customer_reviews() TO authenticated;

-- 9d. Super Admin: list/filter customer reviews organized with merchant profile info
CREATE OR REPLACE FUNCTION public.admin_list_customer_reviews(
  p_merchant_id TEXT DEFAULT NULL,
  p_category TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_start TIMESTAMPTZ DEFAULT NULL,
  p_end TIMESTAMPTZ DEFAULT NULL,
  p_limit INT DEFAULT 60,
  p_offset INT DEFAULT 0
)
RETURNS TABLE (
  id UUID,
  merchant_id TEXT,
  merchant_name TEXT,
  merchant_display_label TEXT,
  customer_id UUID,
  customer_name TEXT,
  customer_phone TEXT,
  customer_email TEXT,
  order_id UUID,
  order_code TEXT,
  category TEXT,
  description TEXT,
  internal_experience_score INT,
  status TEXT,
  notes_count INT,
  instructions_count INT,
  latest_instruction_status TEXT,
  created_label TEXT,
  updated_label TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  RETURN QUERY
    SELECT
      r.id,
      r.merchant_id,
      m.name,
      m.public_display_label,
      r.customer_id,
      COALESCE(p.full_name, 'Customer'),
      COALESCE(p.phone, ''),
      COALESCE(p.email, ''),
      r.order_id,
      r.order_code,
      r.category,
      r.description,
      r.internal_experience_score,
      r.status,
      (SELECT COUNT(*)::INT FROM public.customer_review_internal_notes n WHERE n.review_id = r.id),
      (SELECT COUNT(*)::INT FROM public.merchant_improvement_instructions i WHERE i.review_id = r.id),
      (SELECT i.status FROM public.merchant_improvement_instructions i WHERE i.review_id = r.id ORDER BY i.issued_at DESC LIMIT 1),
      to_char(r.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
      to_char(r.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
    FROM public.customer_reviews r
    JOIN public.merchants m ON m.id = r.merchant_id
    LEFT JOIN public.profiles p ON p.id = r.customer_id
    WHERE (p_merchant_id IS NULL OR TRIM(p_merchant_id) = '' OR r.merchant_id = TRIM(p_merchant_id))
      AND (p_category IS NULL OR UPPER(TRIM(p_category)) IN ('', 'ALL') OR r.category = UPPER(TRIM(p_category)))
      AND (p_status IS NULL OR UPPER(TRIM(p_status)) IN ('', 'ALL') OR r.status = UPPER(TRIM(p_status)))
      AND (p_start IS NULL OR r.created_at >= p_start)
      AND (p_end IS NULL OR r.created_at <= p_end)
    ORDER BY r.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 60), 1), 200)
    OFFSET GREATEST(COALESCE(p_offset, 0), 0);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_customer_reviews(TEXT, TEXT, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_customer_reviews(TEXT, TEXT, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, INT, INT) TO authenticated;

-- 9e. Super Admin: full detail including status history, private notes, instructions & merchant responses
CREATE OR REPLACE FUNCTION public.admin_get_customer_review_detail(p_review_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_review RECORD;
  v_notes JSONB;
  v_history JSONB;
  v_instructions JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT
    r.*,
    m.name AS merchant_name,
    m.public_display_label AS merchant_display_label,
    COALESCE(p.full_name, 'Customer') AS customer_name,
    COALESCE(p.phone, '') AS customer_phone,
    COALESCE(p.email, '') AS customer_email
  INTO v_review
  FROM public.customer_reviews r
  JOIN public.merchants m ON m.id = r.merchant_id
  LEFT JOIN public.profiles p ON p.id = r.customer_id
  WHERE r.id = p_review_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'REVIEW_NOT_FOUND';
  END IF;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', n.id,
      'author_email', COALESCE(ap.email, 'admin'),
      'note_text', n.note_text,
      'created_label', to_char(n.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
    ) ORDER BY n.created_at DESC
  ), '[]'::jsonb)
  INTO v_notes
  FROM public.customer_review_internal_notes n
  LEFT JOIN public.profiles ap ON ap.id = n.author_uid
  WHERE n.review_id = p_review_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', h.id,
      'old_status', h.old_status,
      'new_status', h.new_status,
      'changed_by_role', h.changed_by_role,
      'changed_by_email', COALESCE(hp.email, ''),
      'reason', h.reason,
      'created_label', to_char(h.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
    ) ORDER BY h.created_at DESC
  ), '[]'::jsonb)
  INTO v_history
  FROM public.customer_review_status_history h
  LEFT JOIN public.profiles hp ON hp.id = h.changed_by_uid
  WHERE h.review_id = p_review_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', i.id,
      'review_id', i.review_id,
      'merchant_id', i.merchant_id,
      'instruction_title', i.instruction_title,
      'instruction_body', i.instruction_body,
      'shared_feedback_excerpt', i.shared_feedback_excerpt,
      'status', i.status,
      'issued_by_email', COALESCE(ip.email, 'admin'),
      'issued_label', to_char(i.issued_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
      'responses', COALESCE((
        SELECT jsonb_agg(
          jsonb_build_object(
            'id', mr.id,
            'response_status', mr.response_status,
            'corrective_action', mr.corrective_action,
            'responded_by_name', COALESCE(mp.full_name, 'Merchant'),
            'created_label', to_char(mr.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
          ) ORDER BY mr.created_at DESC
        )
        FROM public.merchant_improvement_responses mr
        LEFT JOIN public.profiles mp ON mp.id = mr.responded_by_uid
        WHERE mr.instruction_id = i.id
      ), '[]'::jsonb)
    ) ORDER BY i.issued_at DESC
  ), '[]'::jsonb)
  INTO v_instructions
  FROM public.merchant_improvement_instructions i
  LEFT JOIN public.profiles ip ON ip.id = i.issued_by_uid
  WHERE i.review_id = p_review_id;

  RETURN jsonb_build_object(
    'id', v_review.id,
    'merchant_id', v_review.merchant_id,
    'merchant_name', v_review.merchant_name,
    'merchant_display_label', v_review.merchant_display_label,
    'customer_id', v_review.customer_id,
    'customer_name', v_review.customer_name,
    'customer_phone', v_review.customer_phone,
    'customer_email', v_review.customer_email,
    'order_code', v_review.order_code,
    'category', v_review.category,
    'description', v_review.description,
    'internal_experience_score', v_review.internal_experience_score,
    'status', v_review.status,
    'created_label', to_char(v_review.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
    'internal_notes', v_notes,
    'status_history', v_history,
    'instructions', v_instructions
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_customer_review_detail(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_customer_review_detail(UUID) TO authenticated;

-- 9f. Super Admin: update review status + notify owning customer safely
CREATE OR REPLACE FUNCTION public.admin_update_customer_review_status(
  p_review_id UUID,
  p_new_status TEXT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_status TEXT := UPPER(TRIM(COALESCE(p_new_status, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_review RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_status NOT IN ('NEW','UNDER_REVIEW','INSTRUCTION_ISSUED','MERCHANT_RESPONDED','RESOLVED','CLOSED') THEN
    RAISE EXCEPTION 'INVALID_REVIEW_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_review FROM public.customer_reviews WHERE id = p_review_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'REVIEW_NOT_FOUND';
  END IF;

  UPDATE public.customer_reviews
  SET status = v_status
  WHERE id = p_review_id;

  INSERT INTO public.customer_review_status_history (
    review_id, old_status, new_status, changed_by_uid, changed_by_role, reason
  ) VALUES (
    p_review_id, v_review.status, v_status, v_uid, 'SUPER_ADMIN', v_reason
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    v_uid, 'SUPER_ADMIN', 'CUSTOMER_REVIEW_STATUS_CHANGED',
    'customer_reviews', p_review_id::TEXT,
    jsonb_build_object('status', v_review.status),
    jsonb_build_object('status', v_status),
    v_reason
  );

  -- Safe customer status notification (NEVER leaks internal notes/reasons)
  PERFORM public._emit_bfc_notification(
    p_recipient_uid := v_review.customer_id,
    p_role := 'CUSTOMER',
    p_type := 'REVIEW_STATUS_UPDATE',
    p_category := 'REVIEW_STATUS_UPDATE',
    p_priority := 'NORMAL',
    p_title := 'Feedback Status Updated',
    p_body := format('Your private feedback status is now %s.', replace(v_status, '_', ' ')),
    p_related_order_id := v_review.order_id,
    p_action_payload := jsonb_build_object('screen', 'CUSTOMER_REVIEWS', 'review_id', p_review_id),
    p_event_key := format('review_status_%s_%s_%s', p_review_id, v_status, extract(epoch from now())::bigint)
  );

  RETURN jsonb_build_object('id', p_review_id, 'status', v_status);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_customer_review_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_customer_review_status(UUID, TEXT, TEXT) TO authenticated;

-- 9g. Super Admin: add strictly private internal note (never notifies customer or merchant)
CREATE OR REPLACE FUNCTION public.admin_add_customer_review_note(
  p_review_id UUID,
  p_note_text TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_note TEXT := TRIM(COALESCE(p_note_text, ''));
  v_note_id UUID;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF char_length(v_note) < 2 OR char_length(v_note) > 3000 THEN
    RAISE EXCEPTION 'NOTE_TEXT_REQUIRED';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.customer_reviews WHERE id = p_review_id) THEN
    RAISE EXCEPTION 'REVIEW_NOT_FOUND';
  END IF;

  INSERT INTO public.customer_review_internal_notes (review_id, author_uid, note_text)
  VALUES (p_review_id, v_uid, v_note)
  RETURNING id INTO v_note_id;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, reason)
  VALUES (v_uid, 'SUPER_ADMIN', 'CUSTOMER_REVIEW_INTERNAL_NOTE_ADDED', 'customer_reviews', p_review_id::TEXT, 'Private internal note recorded');

  RETURN jsonb_build_object('id', v_note_id, 'review_id', p_review_id);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_add_customer_review_note(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_add_customer_review_note(UUID, TEXT) TO authenticated;

-- 9h. Super Admin: issue merchant improvement instruction + notify target merchant & customer safely
CREATE OR REPLACE FUNCTION public.admin_issue_merchant_instruction(
  p_review_id UUID,
  p_title TEXT,
  p_body TEXT,
  p_shared_feedback_excerpt TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_title TEXT := TRIM(COALESCE(p_title, ''));
  v_body TEXT := TRIM(COALESCE(p_body, ''));
  v_excerpt TEXT := TRIM(COALESCE(p_shared_feedback_excerpt, ''));
  v_review RECORD;
  v_instruction_id UUID;
  v_merchant_user RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF char_length(v_title) < 3 THEN
    RAISE EXCEPTION 'INSTRUCTION_TITLE_REQUIRED';
  END IF;
  IF char_length(v_body) < 5 THEN
    RAISE EXCEPTION 'INSTRUCTION_BODY_REQUIRED';
  END IF;

  SELECT * INTO v_review FROM public.customer_reviews WHERE id = p_review_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'REVIEW_NOT_FOUND';
  END IF;

  INSERT INTO public.merchant_improvement_instructions (
    review_id, merchant_id, issued_by_uid, instruction_title,
    instruction_body, shared_feedback_excerpt, status
  ) VALUES (
    p_review_id, v_review.merchant_id, v_uid, v_title,
    v_body, v_excerpt, 'ISSUED'
  )
  RETURNING id INTO v_instruction_id;

  IF v_review.status IN ('NEW','UNDER_REVIEW') THEN
    UPDATE public.customer_reviews SET status = 'INSTRUCTION_ISSUED' WHERE id = p_review_id;
    INSERT INTO public.customer_review_status_history (
      review_id, old_status, new_status, changed_by_uid, changed_by_role, reason
    ) VALUES (
      p_review_id, v_review.status, 'INSTRUCTION_ISSUED', v_uid, 'SUPER_ADMIN', 'Improvement instruction issued to merchant'
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    v_uid, 'SUPER_ADMIN', 'MERCHANT_INSTRUCTION_ISSUED',
    'merchant_improvement_instructions', v_instruction_id::TEXT,
    jsonb_build_object('review_id', p_review_id, 'merchant_id', v_review.merchant_id, 'title', v_title),
    'Improvement instruction issued by Super Admin'
  );

  -- Notify ONLY the target merchant's active accounts (NO customer PII, NO internal notes!)
  FOR v_merchant_user IN
    SELECT id FROM public.profiles
    WHERE role = 'MERCHANT' AND merchant_id = v_review.merchant_id AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      p_recipient_uid := v_merchant_user.id,
      p_role := 'MERCHANT',
      p_type := 'MERCHANT_INSTRUCTION',
      p_category := 'MERCHANT_INSTRUCTION',
      p_priority := 'HIGH',
      p_title := 'New Improvement Instruction',
      p_body := format('Super Admin issued an improvement instruction: %s', v_title),
      p_merchant_id := v_review.merchant_id,
      p_action_payload := jsonb_build_object('screen', 'MERCHANT_FEEDBACK', 'instruction_id', v_instruction_id),
      p_event_key := format('merchant_instr_%s', v_instruction_id)
    );
  END LOOP;

  -- Safe generic update to owning customer
  PERFORM public._emit_bfc_notification(
    p_recipient_uid := v_review.customer_id,
    p_role := 'CUSTOMER',
    p_type := 'REVIEW_STATUS_UPDATE',
    p_category := 'REVIEW_STATUS_UPDATE',
    p_priority := 'NORMAL',
    p_title := 'Feedback Update',
    p_body := 'BFC has shared improvement instructions with the kitchen regarding your private feedback.',
    p_related_order_id := v_review.order_id,
    p_action_payload := jsonb_build_object('screen', 'CUSTOMER_REVIEWS', 'review_id', p_review_id),
    p_event_key := format('review_instr_cust_%s', v_instruction_id)
  );

  RETURN jsonb_build_object('id', v_instruction_id, 'review_id', p_review_id, 'status', 'ISSUED');
END;
$$;
REVOKE ALL ON FUNCTION public.admin_issue_merchant_instruction(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_issue_merchant_instruction(UUID, TEXT, TEXT, TEXT) TO authenticated;

-- 9i. Merchant: view ONLY instructions issued to their own merchant_id (ZERO PII, ZERO internal notes)
CREATE OR REPLACE FUNCTION public.merchant_list_my_improvement_instructions()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_role TEXT := public.current_user_role();
BEGIN
  IF v_role <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(
      jsonb_build_object(
        'id', i.id,
        'instruction_title', i.instruction_title,
        'instruction_body', i.instruction_body,
        'shared_feedback_excerpt', i.shared_feedback_excerpt,
        'category', r.category,
        'order_code', r.order_code,
        'status', i.status,
        'issued_label', to_char(i.issued_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
        'updated_label', to_char(i.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'),
        'responses', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', mr.id,
              'response_status', mr.response_status,
              'corrective_action', mr.corrective_action,
              'responded_by_name', COALESCE(mp.full_name, 'Merchant'),
              'created_label', to_char(mr.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI')
            ) ORDER BY mr.created_at DESC
          )
          FROM public.merchant_improvement_responses mr
          LEFT JOIN public.profiles mp ON mp.id = mr.responded_by_uid
          WHERE mr.instruction_id = i.id AND mr.merchant_id = v_merchant_id
        ), '[]'::jsonb)
      ) ORDER BY i.issued_at DESC
    )
    FROM public.merchant_improvement_instructions i
    JOIN public.customer_reviews r ON r.id = i.review_id
    WHERE i.merchant_id = v_merchant_id
  ), '[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_list_my_improvement_instructions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_my_improvement_instructions() TO authenticated;

-- 9j. Merchant: submit corrective action response & mark IN_PROGRESS or COMPLETED (own merchant ONLY)
CREATE OR REPLACE FUNCTION public.merchant_respond_to_instruction(
  p_instruction_id UUID,
  p_status TEXT,
  p_corrective_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_merchant_id TEXT := public.current_merchant_id();
  v_role TEXT := public.current_user_role();
  v_status TEXT := UPPER(TRIM(COALESCE(p_status, '')));
  v_action TEXT := TRIM(COALESCE(p_corrective_action, ''));
  v_instr RECORD;
  v_review RECORD;
  v_resp_id UUID;
  v_admin RECORD;
BEGIN
  IF v_role <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;
  IF v_status NOT IN ('IN_PROGRESS','COMPLETED') THEN
    RAISE EXCEPTION 'INVALID_INSTRUCTION_STATUS';
  END IF;
  IF char_length(v_action) < 5 OR char_length(v_action) > 3000 THEN
    RAISE EXCEPTION 'CORRECTIVE_ACTION_REQUIRED';
  END IF;

  SELECT * INTO v_instr
  FROM public.merchant_improvement_instructions
  WHERE id = p_instruction_id AND merchant_id = v_merchant_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INSTRUCTION_NOT_FOUND';
  END IF;

  INSERT INTO public.merchant_improvement_responses (
    instruction_id, merchant_id, responded_by_uid, response_status, corrective_action
  ) VALUES (
    p_instruction_id, v_merchant_id, v_uid, v_status, v_action
  )
  RETURNING id INTO v_resp_id;

  UPDATE public.merchant_improvement_instructions
  SET status = v_status
  WHERE id = p_instruction_id;

  SELECT * INTO v_review FROM public.customer_reviews WHERE id = v_instr.review_id FOR UPDATE;
  IF FOUND AND v_review.status IN ('NEW','UNDER_REVIEW','INSTRUCTION_ISSUED') THEN
    UPDATE public.customer_reviews SET status = 'MERCHANT_RESPONDED' WHERE id = v_instr.review_id;
    INSERT INTO public.customer_review_status_history (
      review_id, old_status, new_status, changed_by_uid, changed_by_role, reason
    ) VALUES (
      v_instr.review_id, v_review.status, 'MERCHANT_RESPONDED', v_uid, 'MERCHANT', format('Merchant marked instruction %s', v_status)
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    v_uid, 'MERCHANT', 'MERCHANT_INSTRUCTION_RESPONDED',
    'merchant_improvement_instructions', p_instruction_id::TEXT,
    jsonb_build_object('response_id', v_resp_id, 'status', v_status, 'merchant_id', v_merchant_id),
    'Merchant corrective action recorded'
  );

  FOR v_admin IN
    SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      p_recipient_uid := v_admin.id,
      p_role := 'SUPER_ADMIN',
      p_type := 'MERCHANT_INSTRUCTION',
      p_category := 'MERCHANT_INSTRUCTION',
      p_priority := 'NORMAL',
      p_title := 'Merchant Responded to Instruction',
      p_body := format('Kitchen updated instruction "%s" to %s.', v_instr.instruction_title, replace(v_status, '_', ' ')),
      p_merchant_id := v_merchant_id,
      p_action_payload := jsonb_build_object('screen', 'ADMIN_CUSTOMER_REVIEWS', 'review_id', v_instr.review_id),
      p_event_key := format('merchant_resp_%s', v_resp_id)
    );
  END LOOP;

  RETURN jsonb_build_object('id', v_resp_id, 'instruction_id', p_instruction_id, 'status', v_status);
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_respond_to_instruction(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_respond_to_instruction(UUID, TEXT, TEXT) TO authenticated;
