-- ============================================================================
-- BFC — Prompt 12 Migration 013:
-- Real-Time Order Notifications (Super Admin & Merchants), Device Push Tokens,
-- Merchant Business Hours / Shop Timetable & Intelligent Availability Engine
-- ============================================================================
-- Business Timezone: Asia/Karachi (PKT, UTC+5)
-- Currency: Whole PKR integers
-- Safe additive migration preserving existing 001–012 schema, RLS & data.
-- ============================================================================

-- ============================================================================
-- 1. EXTEND EXISTING notifications TABLE & HARDEN IMMUTABILITY TRIGGER
-- ============================================================================

DO $$
DECLARE
  v_con TEXT;
BEGIN
  FOR v_con IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'notifications'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%type%'
  LOOP
    EXECUTE format('ALTER TABLE public.notifications DROP CONSTRAINT %I', v_con);
  END LOOP;
END $$;

ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_type_check
  CHECK (type IN (
    'ORDER_UPDATE','NEW_ORDER','NEW_DISPATCHED_ORDER','PAYMENT_VERIFIED',
    'ADMIN_ALERT','RIDER_OFFER','OFFER_PROMO','SYSTEM'
  ));

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'SYSTEM',
  ADD COLUMN IF NOT EXISTS merchant_id TEXT NULL,
  ADD COLUMN IF NOT EXISTS priority TEXT NOT NULL DEFAULT 'NORMAL',
  ADD COLUMN IF NOT EXISTS action_payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS read_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS event_key TEXT NULL;

ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_category_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_category_check
  CHECK (category IN (
    'NEW_ORDER','PAYMENT_VERIFIED','ORDER_DISPATCHED','ORDER_ACCEPTED',
    'ORDER_REJECTED','UNACKNOWLEDGED_ESCALATION','AVAILABILITY_HOLD',
    'REASSIGNMENT','RIDER_OFFER','ORDER_UPDATE','SYSTEM'
  ));

ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_priority_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_priority_check
  CHECK (priority IN ('LOW','NORMAL','HIGH','URGENT'));

CREATE UNIQUE INDEX IF NOT EXISTS idx_notifications_event_recipient_unique
  ON public.notifications (event_key, recipient_uid)
  WHERE event_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_notifications_recipient_unread
  ON public.notifications (recipient_uid, is_read, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_notifications_merchant_created
  ON public.notifications (merchant_id, created_at DESC)
  WHERE merchant_id IS NOT NULL;

-- Preserve 003 read-only lock while allowing recipients to set is_read & read_at
CREATE OR REPLACE FUNCTION public.enforce_notification_read_only_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF public.is_super_admin() THEN
    RETURN NEW;
  END IF;
  IF NEW.recipient_uid IS DISTINCT FROM OLD.recipient_uid
     OR NEW.role IS DISTINCT FROM OLD.role
     OR NEW.type IS DISTINCT FROM OLD.type
     OR NEW.category IS DISTINCT FROM OLD.category
     OR NEW.merchant_id IS DISTINCT FROM OLD.merchant_id
     OR NEW.priority IS DISTINCT FROM OLD.priority
     OR NEW.action_payload IS DISTINCT FROM OLD.action_payload
     OR NEW.event_key IS DISTINCT FROM OLD.event_key
     OR NEW.title IS DISTINCT FROM OLD.title
     OR NEW.body IS DISTINCT FROM OLD.body
     OR NEW.related_order_id IS DISTINCT FROM OLD.related_order_id
     OR NEW.related_offer_id IS DISTINCT FROM OLD.related_offer_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR NEW.expires_at IS DISTINCT FROM OLD.expires_at THEN
    RAISE EXCEPTION 'NOTIFICATION_IMMUTABLE_FIELDS';
  END IF;
  IF NEW.is_read = TRUE AND NEW.read_at IS NULL THEN
    NEW.read_at := NOW();
  END IF;
  RETURN NEW;
END;
$$;

-- Safely enable Supabase Realtime on notifications & orders if publication exists
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'notifications'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'orders'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.orders;
    END IF;
  END IF;
EXCEPTION WHEN OTHERS THEN
  NULL;
END $$;

-- ============================================================================
-- 2. MULTI-DEVICE PUSH TOKENS & DELIVERY ATTEMPT LOGGING
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.device_push_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('CUSTOMER','MERCHANT','RIDER','SUPER_ADMIN')),
  merchant_id TEXT NULL REFERENCES public.merchants(id) ON DELETE SET NULL,
  fcm_token TEXT NOT NULL UNIQUE,
  platform TEXT NOT NULL DEFAULT 'ANDROID' CHECK (platform IN ('ANDROID','IOS','WEB')),
  device_id TEXT NULL,
  app_version TEXT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_device_push_tokens_user_active
  ON public.device_push_tokens (user_uid, is_active);

CREATE INDEX IF NOT EXISTS idx_device_push_tokens_merchant_active
  ON public.device_push_tokens (merchant_id, is_active)
  WHERE merchant_id IS NOT NULL;

DROP TRIGGER IF EXISTS trg_device_push_tokens_updated ON public.device_push_tokens;
CREATE TRIGGER trg_device_push_tokens_updated
  BEFORE UPDATE ON public.device_push_tokens
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.device_push_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS device_push_tokens_owner_select ON public.device_push_tokens;
CREATE POLICY device_push_tokens_owner_select ON public.device_push_tokens
  FOR SELECT TO authenticated
  USING (user_uid = auth.uid() OR public.is_super_admin());

DROP POLICY IF EXISTS device_push_tokens_owner_write ON public.device_push_tokens;
CREATE POLICY device_push_tokens_owner_write ON public.device_push_tokens
  FOR ALL TO authenticated
  USING (user_uid = auth.uid() OR public.is_super_admin())
  WITH CHECK (user_uid = auth.uid() OR public.is_super_admin());

CREATE TABLE IF NOT EXISTS public.notification_delivery_attempts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  notification_id UUID NOT NULL REFERENCES public.notifications(id) ON DELETE CASCADE,
  device_token_id UUID NULL REFERENCES public.device_push_tokens(id) ON DELETE SET NULL,
  recipient_uid UUID NOT NULL,
  channel TEXT NOT NULL DEFAULT 'FCM_V1' CHECK (channel IN ('FCM_V1','IN_APP_REALTIME','IN_APP_POLL')),
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','SENT','FAILED','SKIPPED_NO_TOKEN','TOKEN_INVALIDATED')),
  provider_message_id TEXT NULL,
  error_code TEXT NULL,
  error_message TEXT NULL,
  attempt_count INT NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_notif_delivery_unique_token
  ON public.notification_delivery_attempts (notification_id, device_token_id, channel)
  WHERE device_token_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_notif_delivery_unique_notoken
  ON public.notification_delivery_attempts (notification_id, recipient_uid, channel)
  WHERE device_token_id IS NULL;

DROP TRIGGER IF EXISTS trg_notif_delivery_updated ON public.notification_delivery_attempts;
CREATE TRIGGER trg_notif_delivery_updated
  BEFORE UPDATE ON public.notification_delivery_attempts
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.notification_delivery_attempts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS notif_delivery_admin_select ON public.notification_delivery_attempts;
CREATE POLICY notif_delivery_admin_select ON public.notification_delivery_attempts
  FOR SELECT TO authenticated
  USING (public.is_super_admin());

-- ============================================================================
-- 3. MERCHANT TIMETABLE, SPECIAL HOURS, OVERRIDES & ORDERS TRACKING COLUMNS
-- ============================================================================

-- Unconfigured merchants remain unavailable by default until business hours are configured
ALTER TABLE public.merchants
  ADD COLUMN IF NOT EXISTS accepting_orders BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS paused_until TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS pause_reason TEXT NULL,
  ADD COLUMN IF NOT EXISTS schedule_configured BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS timezone TEXT NOT NULL DEFAULT 'Asia/Karachi';

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS merchant_acknowledged_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS reassigned_from_merchant_id TEXT NULL REFERENCES public.merchants(id),
  ADD COLUMN IF NOT EXISTS reassignment_reason TEXT NULL,
  ADD COLUMN IF NOT EXISTS availability_hold_reason TEXT NULL,
  ADD COLUMN IF NOT EXISTS availability_hold_at TIMESTAMPTZ NULL;

CREATE INDEX IF NOT EXISTS idx_orders_unacknowledged_placed
  ON public.orders (status, admin_approved_at)
  WHERE status = 'PLACED' AND merchant_acknowledged_at IS NULL;

CREATE TABLE IF NOT EXISTS public.merchant_business_hours (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  day_of_week INT NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),
  is_closed BOOLEAN NOT NULL DEFAULT FALSE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (merchant_id, day_of_week)
);

CREATE TABLE IF NOT EXISTS public.merchant_business_hour_intervals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_hour_id UUID NOT NULL REFERENCES public.merchant_business_hours(id) ON DELETE CASCADE,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  day_of_week INT NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),
  opens_at TIME NOT NULL,
  closes_at TIME NOT NULL,
  is_overnight BOOLEAN NOT NULL DEFAULT FALSE,
  sort_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (opens_at <> closes_at)
);

CREATE INDEX IF NOT EXISTS idx_merchant_bh_intervals_lookup
  ON public.merchant_business_hour_intervals (merchant_id, day_of_week, sort_order);

CREATE TABLE IF NOT EXISTS public.merchant_special_hours (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  special_date DATE NOT NULL,
  is_closed BOOLEAN NOT NULL DEFAULT FALSE,
  opens_at TIME NULL,
  closes_at TIME NULL,
  is_overnight BOOLEAN NOT NULL DEFAULT FALSE,
  label TEXT NOT NULL DEFAULT '',
  created_by_uid UUID REFERENCES auth.users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (merchant_id, special_date),
  CHECK (is_closed = TRUE OR (opens_at IS NOT NULL AND closes_at IS NOT NULL AND opens_at <> closes_at))
);

CREATE INDEX IF NOT EXISTS idx_merchant_special_hours_lookup
  ON public.merchant_special_hours (merchant_id, special_date);

CREATE TABLE IF NOT EXISTS public.merchant_availability_overrides (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  override_type TEXT NOT NULL CHECK (override_type IN ('FORCE_OPEN','FORCE_CLOSED','PAUSED')),
  starts_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ends_at TIMESTAMPTZ NULL,
  reason TEXT NOT NULL DEFAULT '',
  created_by_uid UUID REFERENCES auth.users(id),
  created_by_role TEXT NOT NULL CHECK (created_by_role IN ('MERCHANT','SUPER_ADMIN')),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  cleared_at TIMESTAMPTZ NULL,
  cleared_by_uid UUID NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (ends_at IS NULL OR ends_at > starts_at)
);

CREATE INDEX IF NOT EXISTS idx_merchant_avail_overrides_active
  ON public.merchant_availability_overrides (merchant_id, is_active, starts_at, ends_at);

ALTER TABLE public.merchant_business_hours ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_business_hour_intervals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_special_hours ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_availability_overrides ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS merchant_bh_scoped_select ON public.merchant_business_hours;
CREATE POLICY merchant_bh_scoped_select ON public.merchant_business_hours
  FOR SELECT TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_bh_scoped_write ON public.merchant_business_hours;
CREATE POLICY merchant_bh_scoped_write ON public.merchant_business_hours
  FOR ALL TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()))
  WITH CHECK (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_bh_int_scoped_select ON public.merchant_business_hour_intervals;
CREATE POLICY merchant_bh_int_scoped_select ON public.merchant_business_hour_intervals
  FOR SELECT TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_bh_int_scoped_write ON public.merchant_business_hour_intervals;
CREATE POLICY merchant_bh_int_scoped_write ON public.merchant_business_hour_intervals
  FOR ALL TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()))
  WITH CHECK (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_sh_scoped_select ON public.merchant_special_hours;
CREATE POLICY merchant_sh_scoped_select ON public.merchant_special_hours
  FOR SELECT TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_sh_scoped_write ON public.merchant_special_hours;
CREATE POLICY merchant_sh_scoped_write ON public.merchant_special_hours
  FOR ALL TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()))
  WITH CHECK (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_ovr_scoped_select ON public.merchant_availability_overrides;
CREATE POLICY merchant_ovr_scoped_select ON public.merchant_availability_overrides
  FOR SELECT TO authenticated
  USING (public.is_super_admin() OR (public.current_user_role() = 'MERCHANT' AND merchant_id = public.current_merchant_id()));

DROP POLICY IF EXISTS merchant_ovr_admin_write ON public.merchant_availability_overrides;
CREATE POLICY merchant_ovr_admin_write ON public.merchant_availability_overrides
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- ============================================================================
-- 4. INTERNAL NOTIFICATION HELPER & NOTIFICATION CENTER / TOKEN RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public._emit_bfc_notification(
  p_recipient_uid UUID,
  p_role TEXT,
  p_type TEXT,
  p_category TEXT,
  p_priority TEXT,
  p_title TEXT,
  p_body TEXT,
  p_related_order_id UUID DEFAULT NULL,
  p_related_offer_id TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_action_payload JSONB DEFAULT '{}'::jsonb,
  p_event_key TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id UUID;
BEGIN
  IF p_recipient_uid IS NULL THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.notifications (
    recipient_uid, role, type, category, merchant_id, priority,
    title, body, related_order_id, related_offer_id, action_payload, event_key
  ) VALUES (
    p_recipient_uid,
    COALESCE(NULLIF(UPPER(TRIM(p_role)), ''), 'CUSTOMER'),
    p_type,
    p_category,
    p_merchant_id,
    COALESCE(NULLIF(UPPER(TRIM(p_priority)), ''), 'NORMAL'),
    p_title,
    p_body,
    p_related_order_id,
    p_related_offer_id,
    COALESCE(p_action_payload, '{}'::jsonb),
    NULLIF(TRIM(COALESCE(p_event_key, '')), '')
  )
  ON CONFLICT (event_key, recipient_uid) WHERE event_key IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public._emit_bfc_notification(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, TEXT, TEXT, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.register_device_push_token(
  p_fcm_token TEXT,
  p_platform TEXT DEFAULT 'ANDROID',
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_token TEXT := TRIM(COALESCE(p_fcm_token, ''));
  v_plat TEXT := UPPER(TRIM(COALESCE(p_platform, 'ANDROID')));
  v_profile RECORD;
  v_id UUID;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF char_length(v_token) < 16 THEN RAISE EXCEPTION 'INVALID_FCM_TOKEN'; END IF;
  IF v_plat NOT IN ('ANDROID','IOS','WEB') THEN v_plat := 'ANDROID'; END IF;

  SELECT role, merchant_id, status INTO v_profile FROM public.profiles WHERE id = v_uid;
  IF NOT FOUND OR v_profile.status <> 'ACTIVE' THEN
    RAISE EXCEPTION 'ACCOUNT_INACTIVE';
  END IF;

  INSERT INTO public.device_push_tokens (
    user_uid, role, merchant_id, fcm_token, platform, device_id, app_version, is_active, last_seen_at
  ) VALUES (
    v_uid, v_profile.role, v_profile.merchant_id, v_token, v_plat,
    NULLIF(TRIM(COALESCE(p_device_id, '')), ''),
    NULLIF(TRIM(COALESCE(p_app_version, '')), ''),
    TRUE, NOW()
  )
  ON CONFLICT (fcm_token) DO UPDATE SET
    user_uid = EXCLUDED.user_uid,
    role = EXCLUDED.role,
    merchant_id = EXCLUDED.merchant_id,
    platform = EXCLUDED.platform,
    device_id = COALESCE(EXCLUDED.device_id, public.device_push_tokens.device_id),
    app_version = COALESCE(EXCLUDED.app_version, public.device_push_tokens.app_version),
    is_active = TRUE,
    last_seen_at = NOW(),
    updated_at = NOW()
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('token_id', v_id, 'registered', TRUE, 'role', v_profile.role);
END;
$$;
REVOKE ALL ON FUNCTION public.register_device_push_token(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_device_push_token(TEXT, TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.deactivate_device_push_token(
  p_fcm_token TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_token TEXT := NULLIF(TRIM(COALESCE(p_fcm_token, '')), '');
  v_device TEXT := NULLIF(TRIM(COALESCE(p_device_id, '')), '');
  v_count INT := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;

  UPDATE public.device_push_tokens
  SET is_active = FALSE, updated_at = NOW()
  WHERE user_uid = v_uid
    AND is_active = TRUE
    AND (
      (v_token IS NOT NULL AND fcm_token = v_token)
      OR (v_device IS NOT NULL AND device_id = v_device)
      OR (v_token IS NULL AND v_device IS NULL)
    );
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION public.deactivate_device_push_token(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.deactivate_device_push_token(TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.list_my_notifications(
  p_category TEXT DEFAULT NULL,
  p_unread_only BOOLEAN DEFAULT FALSE,
  p_limit INT DEFAULT 50,
  p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat TEXT := NULLIF(UPPER(TRIM(COALESCE(p_category, ''))), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
  v_unread_count INT := 0;
  v_urgent_count INT := 0;
  v_rows JSONB := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;

  SELECT
    COUNT(*) FILTER (WHERE is_read = FALSE)::INT,
    COUNT(*) FILTER (WHERE is_read = FALSE AND priority IN ('HIGH','URGENT'))::INT
  INTO v_unread_count, v_urgent_count
  FROM public.notifications
  WHERE recipient_uid = v_uid AND expires_at > NOW();

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      id, recipient_uid, role, type, category, merchant_id, priority,
      title, body, related_order_id, related_offer_id, action_payload,
      is_read, read_at, created_at,
      to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.notifications
    WHERE recipient_uid = v_uid
      AND expires_at > NOW()
      AND (v_cat IS NULL OR v_cat = 'ALL' OR category = v_cat)
      AND (NOT COALESCE(p_unread_only, FALSE) OR is_read = FALSE)
    ORDER BY is_read ASC, created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN jsonb_build_object(
    'unread_count', v_unread_count,
    'urgent_unread_count', v_urgent_count,
    'items', v_rows
  );
END;
$$;
REVOKE ALL ON FUNCTION public.list_my_notifications(TEXT, BOOLEAN, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_notifications(TEXT, BOOLEAN, INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_notification_read(p_notification_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_updated INT := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  UPDATE public.notifications
  SET is_read = TRUE, read_at = COALESCE(read_at, NOW())
  WHERE id = p_notification_id AND recipient_uid = v_uid;
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN v_updated > 0;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_notification_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_notification_read(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_all_notifications_read(p_category TEXT DEFAULT NULL)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat TEXT := NULLIF(UPPER(TRIM(COALESCE(p_category, ''))), '');
  v_count INT := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  UPDATE public.notifications
  SET is_read = TRUE, read_at = COALESCE(read_at, NOW())
  WHERE recipient_uid = v_uid
    AND is_read = FALSE
    AND (v_cat IS NULL OR v_cat = 'ALL' OR category = v_cat);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_all_notifications_read(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_all_notifications_read(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_notification_center(
  p_category TEXT DEFAULT NULL,
  p_unread_only BOOLEAN DEFAULT FALSE,
  p_limit INT DEFAULT 50
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_base JSONB;
  v_unack_count INT := 0;
  v_hold_count INT := 0;
  v_awaiting_pay INT := 0;
  v_awaiting_appr INT := 0;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  v_base := public.list_my_notifications(p_category, p_unread_only, p_limit, 0);

  SELECT COUNT(*)::INT INTO v_unack_count
  FROM public.orders
  WHERE status = 'PLACED'
    AND merchant_acknowledged_at IS NULL
    AND COALESCE(admin_approved_at, created_at) <= NOW() - INTERVAL '5 minutes';

  SELECT COUNT(*)::INT INTO v_hold_count
  FROM public.orders
  WHERE status = 'AWAITING_ADMIN_APPROVAL' AND availability_hold_at IS NOT NULL;

  SELECT COUNT(*)::INT INTO v_awaiting_pay FROM public.orders WHERE status = 'AWAITING_PAYMENT';
  SELECT COUNT(*)::INT INTO v_awaiting_appr FROM public.orders WHERE status = 'AWAITING_ADMIN_APPROVAL';

  RETURN v_base || jsonb_build_object(
    'unacknowledged_orders_count', v_unack_count,
    'availability_holds_count', v_hold_count,
    'awaiting_payment_count', v_awaiting_pay,
    'awaiting_approval_count', v_awaiting_appr
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_notification_center(TEXT, BOOLEAN, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_notification_center(TEXT, BOOLEAN, INT) TO authenticated;

-- Escalate unacknowledged dispatched orders to Super Admin idempotently
CREATE OR REPLACE FUNCTION public.check_unacknowledged_merchant_orders(
  p_timeout_minutes INT DEFAULT 5
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mins INT := LEAST(GREATEST(COALESCE(p_timeout_minutes, 5), 1), 120);
  v_order RECORD;
  v_alerted INT := 0;
  v_rows JSONB := '[]'::jsonb;
  v_admin RECORD;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  FOR v_order IN
    SELECT
      o.id, o.order_code, o.merchant_id, o.total_pkr,
      COALESCE(m.name, o.merchant_display_label) AS merchant_name,
      COALESCE(o.admin_approved_at, o.created_at) AS dispatched_at,
      ROUND(EXTRACT(EPOCH FROM (NOW() - COALESCE(o.admin_approved_at, o.created_at))) / 60.0)::INT AS elapsed_minutes
    FROM public.orders o
    LEFT JOIN public.merchants m ON m.id = o.merchant_id
    WHERE o.status = 'PLACED'
      AND o.merchant_acknowledged_at IS NULL
      AND COALESCE(o.admin_approved_at, o.created_at) <= NOW() - make_interval(mins => v_mins)
    ORDER BY COALESCE(o.admin_approved_at, o.created_at) ASC
  LOOP
    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id,
        'SUPER_ADMIN',
        'ADMIN_ALERT',
        'UNACKNOWLEDGED_ESCALATION',
        'URGENT',
        'Merchant Unacknowledged: ' || v_order.order_code,
        v_order.merchant_name || ' has not accepted ' || v_order.order_code || ' after ' || v_order.elapsed_minutes || ' min (Rs. ' || v_order.total_pkr || ').',
        v_order.id,
        NULL,
        v_order.merchant_id,
        jsonb_build_object(
          'screen', 'SUPER_ADMIN_ORDERS',
          'order_id', v_order.id,
          'order_code', v_order.order_code,
          'merchant_id', v_order.merchant_id,
          'elapsed_minutes', v_order.elapsed_minutes
        ),
        'UNACK:' || v_order.id::TEXT
      );
    END LOOP;

    v_alerted := v_alerted + 1;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object(
      'order_id', v_order.id,
      'order_code', v_order.order_code,
      'merchant_id', v_order.merchant_id,
      'merchant_name', v_order.merchant_name,
      'elapsed_minutes', v_order.elapsed_minutes
    ));
  END LOOP;

  RETURN jsonb_build_object(
    'timeout_minutes', v_mins,
    'unacknowledged_count', v_alerted,
    'orders', v_rows
  );
END;
$$;
REVOKE ALL ON FUNCTION public.check_unacknowledged_merchant_orders(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_unacknowledged_merchant_orders(INT) TO authenticated;

-- ============================================================================
-- 5. AUTHORITATIVE MERCHANT AVAILABILITY ENGINE (Asia/Karachi PKT)
-- ============================================================================

-- Internal helper: check if merchant is open strictly by timetable + special hours at a PKT timestamp
CREATE OR REPLACE FUNCTION public._merchant_schedule_window_at(
  p_merchant_id TEXT,
  p_local_ts TIMESTAMP
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_date DATE := p_local_ts::DATE;
  v_prev_date DATE := (p_local_ts::DATE - 1);
  v_time TIME := p_local_ts::TIME;
  v_dow INT := EXTRACT(DOW FROM p_local_ts)::INT;
  v_prev_dow INT := (EXTRACT(DOW FROM p_local_ts)::INT + 6) % 7;
  v_sp_today RECORD;
  v_sp_prev RECORD;
  v_bh_today RECORD;
  v_bh_prev RECORD;
  v_int RECORD;
  v_close_ts TIMESTAMPTZ;
BEGIN
  -- 1. Check yesterday overnight special hours spillover first
  SELECT * INTO v_sp_prev FROM public.merchant_special_hours
  WHERE merchant_id = p_merchant_id AND special_date = v_prev_date;
  IF FOUND THEN
    IF NOT v_sp_prev.is_closed AND (v_sp_prev.is_overnight OR v_sp_prev.closes_at <= v_sp_prev.opens_at) THEN
      IF v_time < v_sp_prev.closes_at THEN
        v_close_ts := ((v_date::TIMESTAMP + v_sp_prev.closes_at) AT TIME ZONE 'Asia/Karachi');
        RETURN jsonb_build_object(
          'open', TRUE,
          'reason', CASE WHEN NULLIF(v_sp_prev.label, '') IS NOT NULL THEN 'SPECIAL_HOURS' ELSE 'OPEN_BY_SCHEDULE' END,
          'closes_at', v_close_ts
        );
      END IF;
    END IF;
  ELSE
    SELECT * INTO v_bh_prev FROM public.merchant_business_hours
    WHERE merchant_id = p_merchant_id AND day_of_week = v_prev_dow;
    IF FOUND AND NOT v_bh_prev.is_closed THEN
      FOR v_int IN
        SELECT * FROM public.merchant_business_hour_intervals
        WHERE business_hour_id = v_bh_prev.id
          AND (is_overnight = TRUE OR closes_at <= opens_at)
        ORDER BY sort_order ASC
      LOOP
        IF v_time < v_int.closes_at THEN
          v_close_ts := ((v_date::TIMESTAMP + v_int.closes_at) AT TIME ZONE 'Asia/Karachi');
          RETURN jsonb_build_object('open', TRUE, 'reason', 'OPEN_BY_SCHEDULE', 'closes_at', v_close_ts);
        END IF;
      END LOOP;
    END IF;
  END IF;

  -- 2. Check today's special hours if present
  SELECT * INTO v_sp_today FROM public.merchant_special_hours
  WHERE merchant_id = p_merchant_id AND special_date = v_date;
  IF FOUND THEN
    IF v_sp_today.is_closed THEN
      RETURN jsonb_build_object('open', FALSE, 'reason', 'SPECIAL_HOLIDAY_CLOSED');
    END IF;
    IF v_sp_today.is_overnight OR v_sp_today.closes_at <= v_sp_today.opens_at THEN
      IF v_time >= v_sp_today.opens_at THEN
        v_close_ts := (((v_date + 1)::TIMESTAMP + v_sp_today.closes_at) AT TIME ZONE 'Asia/Karachi');
        RETURN jsonb_build_object('open', TRUE, 'reason', 'SPECIAL_HOURS', 'closes_at', v_close_ts);
      END IF;
    ELSE
      IF v_time >= v_sp_today.opens_at AND v_time < v_sp_today.closes_at THEN
        v_close_ts := ((v_date::TIMESTAMP + v_sp_today.closes_at) AT TIME ZONE 'Asia/Karachi');
        RETURN jsonb_build_object('open', TRUE, 'reason', 'SPECIAL_HOURS', 'closes_at', v_close_ts);
      END IF;
    END IF;
    RETURN jsonb_build_object('open', FALSE, 'reason', 'OUTSIDE_SPECIAL_HOURS');
  END IF;

  -- 3. Check today's weekly schedule intervals
  SELECT * INTO v_bh_today FROM public.merchant_business_hours
  WHERE merchant_id = p_merchant_id AND day_of_week = v_dow;
  IF NOT FOUND OR v_bh_today.is_closed THEN
    RETURN jsonb_build_object('open', FALSE, 'reason', 'CLOSED_FOR_DAY');
  END IF;

  FOR v_int IN
    SELECT * FROM public.merchant_business_hour_intervals
    WHERE business_hour_id = v_bh_today.id
    ORDER BY sort_order ASC
  LOOP
    IF v_int.is_overnight OR v_int.closes_at <= v_int.opens_at THEN
      IF v_time >= v_int.opens_at THEN
        v_close_ts := (((v_date + 1)::TIMESTAMP + v_int.closes_at) AT TIME ZONE 'Asia/Karachi');
        RETURN jsonb_build_object('open', TRUE, 'reason', 'OPEN_BY_SCHEDULE', 'closes_at', v_close_ts);
      END IF;
    ELSE
      IF v_time >= v_int.opens_at AND v_time < v_int.closes_at THEN
        v_close_ts := ((v_date::TIMESTAMP + v_int.closes_at) AT TIME ZONE 'Asia/Karachi');
        RETURN jsonb_build_object('open', TRUE, 'reason', 'OPEN_BY_SCHEDULE', 'closes_at', v_close_ts);
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('open', FALSE, 'reason', 'OUTSIDE_BUSINESS_HOURS');
END;
$$;
REVOKE ALL ON FUNCTION public._merchant_schedule_window_at(TEXT, TIMESTAMP) FROM PUBLIC, anon, authenticated;

-- Internal helper: compute next scheduled opening time in Asia/Karachi up to 8 days ahead
CREATE OR REPLACE FUNCTION public._merchant_next_open_at(
  p_merchant_id TEXT,
  p_after_time TIMESTAMPTZ
)
RETURNS TIMESTAMPTZ
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_local TIMESTAMP := p_after_time AT TIME ZONE 'Asia/Karachi';
  v_start_date DATE := v_local::DATE;
  v_start_time TIME := v_local::TIME;
  v_offset INT;
  v_d DATE;
  v_dow INT;
  v_sp RECORD;
  v_bh RECORD;
  v_int RECORD;
  v_candidate TIMESTAMPTZ;
BEGIN
  FOR v_offset IN 0..7 LOOP
    v_d := v_start_date + v_offset;
    v_dow := EXTRACT(DOW FROM v_d)::INT;

    SELECT * INTO v_sp FROM public.merchant_special_hours
    WHERE merchant_id = p_merchant_id AND special_date = v_d;
    IF FOUND THEN
      IF NOT v_sp.is_closed THEN
        IF v_offset > 0 OR v_sp.opens_at > v_start_time THEN
          v_candidate := ((v_d::TIMESTAMP + v_sp.opens_at) AT TIME ZONE 'Asia/Karachi');
          RETURN v_candidate;
        END IF;
      END IF;
      CONTINUE;
    END IF;

    SELECT * INTO v_bh FROM public.merchant_business_hours
    WHERE merchant_id = p_merchant_id AND day_of_week = v_dow;
    IF FOUND AND NOT v_bh.is_closed THEN
      FOR v_int IN
        SELECT * FROM public.merchant_business_hour_intervals
        WHERE business_hour_id = v_bh.id
        ORDER BY opens_at ASC
      LOOP
        IF v_offset > 0 OR v_int.opens_at > v_start_time THEN
          v_candidate := ((v_d::TIMESTAMP + v_int.opens_at) AT TIME ZONE 'Asia/Karachi');
          RETURN v_candidate;
        END IF;
      END LOOP;
    END IF;
  END LOOP;

  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public._merchant_next_open_at(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;

-- Authoritative Single Source of Truth for merchant availability
CREATE OR REPLACE FUNCTION public.is_merchant_accepting_orders(
  p_merchant_id TEXT,
  p_at_time TIMESTAMPTZ DEFAULT NOW()
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_now TIMESTAMPTZ := COALESCE(p_at_time, NOW());
  v_local TIMESTAMP := v_now AT TIME ZONE 'Asia/Karachi';
  v_m RECORD;
  v_admin_ovr RECORD;
  v_merch_ovr RECORD;
  v_merch_ovr_type TEXT := NULL;
  v_merch_ovr_ends TIMESTAMPTZ := NULL;
  v_merch_ovr_reason TEXT := NULL;
  v_sched JSONB;
  v_next_open TIMESTAMPTZ := NULL;
BEGIN
  SELECT * INTO v_m FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'is_available', FALSE,
      'availability_reason', 'MERCHANT_NOT_FOUND',
      'current_status', 'UNAVAILABLE',
      'next_open_at', NULL,
      'next_close_at', NULL,
      'timezone', 'Asia/Karachi'
    );
  END IF;

  -- 1. Account suspension / deactivation overrides everything
  IF NOT v_m.is_active OR v_m.status <> 'ACTIVE' THEN
    RETURN jsonb_build_object(
      'is_available', FALSE,
      'availability_reason', 'ACCOUNT_' || v_m.status,
      'current_status', v_m.status,
      'next_open_at', NULL,
      'next_close_at', NULL,
      'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
    );
  END IF;

  -- 2. Super Admin active override takes top operational precedence
  SELECT * INTO v_admin_ovr
  FROM public.merchant_availability_overrides
  WHERE merchant_id = p_merchant_id
    AND is_active = TRUE
    AND created_by_role = 'SUPER_ADMIN'
    AND starts_at <= v_now
    AND (ends_at IS NULL OR ends_at > v_now)
  ORDER BY created_at DESC
  LIMIT 1;

  IF FOUND THEN
    IF v_admin_ovr.override_type = 'FORCE_CLOSED' THEN
      v_next_open := COALESCE(v_admin_ovr.ends_at, public._merchant_next_open_at(p_merchant_id, v_now));
      RETURN jsonb_build_object(
        'is_available', FALSE,
        'availability_reason', 'ADMIN_FORCE_CLOSED',
        'current_status', 'FORCE_CLOSED',
        'override_reason', v_admin_ovr.reason,
        'next_open_at', v_next_open,
        'next_close_at', NULL,
        'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
      );
    ELSIF v_admin_ovr.override_type = 'PAUSED' THEN
      v_next_open := COALESCE(v_admin_ovr.ends_at, public._merchant_next_open_at(p_merchant_id, v_now));
      RETURN jsonb_build_object(
        'is_available', FALSE,
        'availability_reason', 'ADMIN_PAUSED',
        'current_status', 'PAUSED',
        'override_reason', v_admin_ovr.reason,
        'next_open_at', v_next_open,
        'next_close_at', NULL,
        'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
      );
    ELSIF v_admin_ovr.override_type = 'FORCE_OPEN' THEN
      RETURN jsonb_build_object(
        'is_available', TRUE,
        'availability_reason', 'ADMIN_FORCE_OPEN',
        'current_status', 'FORCE_OPEN',
        'override_reason', v_admin_ovr.reason,
        'next_open_at', NULL,
        'next_close_at', v_admin_ovr.ends_at,
        'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
      );
    END IF;
  END IF;

  -- 3. Merchant quick temporary pause
  IF v_m.paused_until IS NOT NULL AND v_m.paused_until > v_now THEN
    RETURN jsonb_build_object(
      'is_available', FALSE,
      'availability_reason', 'TEMPORARILY_PAUSED',
      'current_status', 'PAUSED',
      'override_reason', COALESCE(v_m.pause_reason, ''),
      'next_open_at', v_m.paused_until,
      'next_close_at', NULL,
      'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
    );
  END IF;

  -- 4. Merchant manual overrides (FORCE_CLOSED / PAUSED / FORCE_OPEN)
  SELECT * INTO v_merch_ovr
  FROM public.merchant_availability_overrides
  WHERE merchant_id = p_merchant_id
    AND is_active = TRUE
    AND created_by_role = 'MERCHANT'
    AND starts_at <= v_now
    AND (ends_at IS NULL OR ends_at > v_now)
  ORDER BY created_at DESC
  LIMIT 1;

  IF FOUND THEN
    v_merch_ovr_type := v_merch_ovr.override_type;
    v_merch_ovr_ends := v_merch_ovr.ends_at;
    v_merch_ovr_reason := v_merch_ovr.reason;

    IF v_merch_ovr_type = 'FORCE_CLOSED' THEN
      v_next_open := COALESCE(v_merch_ovr_ends, public._merchant_next_open_at(p_merchant_id, v_now));
      RETURN jsonb_build_object(
        'is_available', FALSE,
        'availability_reason', 'MANUAL_FORCE_CLOSED',
        'current_status', 'FORCE_CLOSED',
        'override_reason', v_merch_ovr_reason,
        'next_open_at', v_next_open,
        'next_close_at', NULL,
        'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
      );
    ELSIF v_merch_ovr_type = 'PAUSED' THEN
      v_next_open := COALESCE(v_merch_ovr_ends, public._merchant_next_open_at(p_merchant_id, v_now));
      RETURN jsonb_build_object(
        'is_available', FALSE,
        'availability_reason', 'TEMPORARILY_PAUSED',
        'current_status', 'PAUSED',
        'override_reason', v_merch_ovr_reason,
        'next_open_at', v_next_open,
        'next_close_at', NULL,
        'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
      );
    END IF;
  END IF;

  -- 5. Merchant Accepting Orders toggle
  IF NOT COALESCE(v_m.accepting_orders, TRUE) THEN
    RETURN jsonb_build_object(
      'is_available', FALSE,
      'availability_reason', 'NOT_ACCEPTING_ORDERS',
      'current_status', 'CLOSED',
      'next_open_at', public._merchant_next_open_at(p_merchant_id, v_now),
      'next_close_at', NULL,
      'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
    );
  END IF;

  IF v_merch_ovr_type = 'FORCE_OPEN' THEN
    RETURN jsonb_build_object(
      'is_available', TRUE,
      'availability_reason', 'MANUAL_FORCE_OPEN',
      'current_status', 'FORCE_OPEN',
      'override_reason', v_merch_ovr_reason,
      'next_open_at', NULL,
      'next_close_at', v_merch_ovr_ends,
      'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
    );
  END IF;

  -- 6. Unconfigured merchants remain unavailable by default
  IF NOT COALESCE(v_m.schedule_configured, FALSE) THEN
    RETURN jsonb_build_object(
      'is_available', FALSE,
      'availability_reason', 'SCHEDULE_NOT_CONFIGURED',
      'current_status', 'UNCONFIGURED',
      'next_open_at', NULL,
      'next_close_at', NULL,
      'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
    );
  END IF;

  -- 7. Evaluate timetable + special hours strictly in Asia/Karachi
  v_sched := public._merchant_schedule_window_at(p_merchant_id, v_local);
  IF COALESCE((v_sched ->> 'open')::BOOLEAN, FALSE) THEN
    RETURN jsonb_build_object(
      'is_available', TRUE,
      'availability_reason', COALESCE(v_sched ->> 'reason', 'OPEN_BY_SCHEDULE'),
      'current_status', 'OPEN',
      'next_open_at', NULL,
      'next_close_at', v_sched -> 'closes_at',
      'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
    );
  END IF;

  v_next_open := public._merchant_next_open_at(p_merchant_id, v_now);
  RETURN jsonb_build_object(
    'is_available', FALSE,
    'availability_reason', COALESCE(v_sched ->> 'reason', 'OUTSIDE_BUSINESS_HOURS'),
    'current_status', 'CLOSED',
    'next_open_at', v_next_open,
    'next_close_at', NULL,
    'timezone', COALESCE(v_m.timezone, 'Asia/Karachi')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.is_merchant_accepting_orders(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_merchant_accepting_orders(TEXT, TIMESTAMPTZ) TO authenticated;

-- ============================================================================
-- 6. SHOP TIMETABLE, QUICK PAUSE, SPECIAL HOURS & ADMIN OVERRIDE RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_merchant_availability_state(
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT;
  v_m RECORD;
  v_eval JSONB;
  v_days JSONB;
  v_specials JSONB;
  v_overrides JSONB;
BEGIN
  IF public.is_super_admin() THEN
    v_target := COALESCE(NULLIF(TRIM(p_merchant_id), ''), public.current_merchant_id());
  ELSIF public.current_user_role() = 'MERCHANT' THEN
    v_target := public.current_merchant_id();
    IF p_merchant_id IS NOT NULL AND TRIM(p_merchant_id) <> '' AND TRIM(p_merchant_id) <> v_target THEN
      RAISE EXCEPTION 'FORBIDDEN_MERCHANT_SCOPE';
    END IF;
  ELSE
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;

  IF v_target IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  SELECT * INTO v_m FROM public.merchants WHERE id = v_target;
  IF NOT FOUND THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  v_eval := public.is_merchant_accepting_orders(v_target, NOW());

  SELECT COALESCE(jsonb_agg(row_to_json(d) ORDER BY d.day_of_week), '[]'::jsonb) INTO v_days
  FROM (
    SELECT
      gs.day_of_week,
      COALESCE(bh.is_closed, TRUE) AS is_closed,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'id', i.id,
            'opens_at', to_char(i.opens_at, 'HH24:MI'),
            'closes_at', to_char(i.closes_at, 'HH24:MI'),
            'is_overnight', i.is_overnight,
            'sort_order', i.sort_order
          ) ORDER BY i.sort_order ASC, i.opens_at ASC)
          FROM public.merchant_business_hour_intervals i
          WHERE i.merchant_id = v_target AND i.day_of_week = gs.day_of_week
        ),
        '[]'::jsonb
      ) AS intervals
    FROM generate_series(0, 6) AS gs(day_of_week)
    LEFT JOIN public.merchant_business_hours bh
      ON bh.merchant_id = v_target AND bh.day_of_week = gs.day_of_week
  ) d;

  SELECT COALESCE(jsonb_agg(row_to_json(s) ORDER BY s.special_date ASC), '[]'::jsonb) INTO v_specials
  FROM (
    SELECT
      id, special_date::TEXT AS special_date, is_closed,
      CASE WHEN opens_at IS NOT NULL THEN to_char(opens_at, 'HH24:MI') ELSE NULL END AS opens_at,
      CASE WHEN closes_at IS NOT NULL THEN to_char(closes_at, 'HH24:MI') ELSE NULL END AS closes_at,
      is_overnight, label
    FROM public.merchant_special_hours
    WHERE merchant_id = v_target
      AND special_date >= ((NOW() AT TIME ZONE 'Asia/Karachi')::DATE - 1)
  ) s;

  SELECT COALESCE(jsonb_agg(row_to_json(o) ORDER BY o.created_at DESC), '[]'::jsonb) INTO v_overrides
  FROM (
    SELECT
      id, override_type, starts_at, ends_at, reason, created_by_role, created_at
    FROM public.merchant_availability_overrides
    WHERE merchant_id = v_target
      AND is_active = TRUE
      AND (ends_at IS NULL OR ends_at > NOW())
  ) o;

  RETURN jsonb_build_object(
    'merchant_id', v_m.id,
    'merchant_name', v_m.name,
    'public_display_label', v_m.public_display_label,
    'status', v_m.status,
    'accepting_orders', v_m.accepting_orders,
    'schedule_configured', v_m.schedule_configured,
    'paused_until', v_m.paused_until,
    'pause_reason', v_m.pause_reason,
    'timezone', COALESCE(v_m.timezone, 'Asia/Karachi'),
    'evaluation', v_eval,
    'weekly_schedule', v_days,
    'special_hours', v_specials,
    'active_overrides', v_overrides
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_merchant_availability_state(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_merchant_availability_state(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.save_merchant_weekly_schedule(
  p_days JSONB,
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT;
  v_day JSONB;
  v_dow INT;
  v_is_closed BOOLEAN;
  v_intervals JSONB;
  v_int JSONB;
  v_open_t TIME;
  v_close_t TIME;
  v_overnight BOOLEAN;
  v_bh_id UUID;
  v_idx INT;
  v_has_any_open BOOLEAN := FALSE;
  v_intervals_flat RECORD;
  v_prev_end INT;
  v_start_min INT;
  v_end_min INT;
BEGIN
  IF public.is_super_admin() THEN
    v_target := COALESCE(NULLIF(TRIM(p_merchant_id), ''), public.current_merchant_id());
  ELSIF public.current_user_role() = 'MERCHANT' THEN
    v_target := public.current_merchant_id();
    IF p_merchant_id IS NOT NULL AND TRIM(p_merchant_id) <> '' AND TRIM(p_merchant_id) <> v_target THEN
      RAISE EXCEPTION 'FORBIDDEN_MERCHANT_SCOPE';
    END IF;
  ELSE
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;

  IF v_target IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;
  IF p_days IS NULL OR jsonb_typeof(p_days) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_SCHEDULE_PAYLOAD';
  END IF;

  -- Upsert each day & interval inside transaction
  FOR v_day IN SELECT * FROM jsonb_array_elements(p_days)
  LOOP
    v_dow := (v_day ->> 'day_of_week')::INT;
    IF v_dow IS NULL OR v_dow < 0 OR v_dow > 6 THEN
      RAISE EXCEPTION 'INVALID_DAY_OF_WEEK';
    END IF;

    v_is_closed := COALESCE((v_day ->> 'is_closed')::BOOLEAN, FALSE);
    v_intervals := COALESCE(v_day -> 'intervals', '[]'::jsonb);

    IF NOT v_is_closed AND jsonb_array_length(v_intervals) = 0 THEN
      RAISE EXCEPTION 'DAY_REQUIRES_AT_LEAST_ONE_INTERVAL';
    END IF;

    INSERT INTO public.merchant_business_hours (merchant_id, day_of_week, is_closed, updated_at)
    VALUES (v_target, v_dow, v_is_closed, NOW())
    ON CONFLICT (merchant_id, day_of_week) DO UPDATE
      SET is_closed = EXCLUDED.is_closed, updated_at = NOW()
    RETURNING id INTO v_bh_id;

    DELETE FROM public.merchant_business_hour_intervals WHERE business_hour_id = v_bh_id;

    IF NOT v_is_closed THEN
      v_has_any_open := TRUE;
      v_idx := 0;
      FOR v_int IN SELECT * FROM jsonb_array_elements(v_intervals)
      LOOP
        v_open_t := (v_int ->> 'opens_at')::TIME;
        v_close_t := (v_int ->> 'closes_at')::TIME;
        IF v_open_t IS NULL OR v_close_t IS NULL OR v_open_t = v_close_t THEN
          RAISE EXCEPTION 'INVALID_SCHEDULE_INTERVAL';
        END IF;
        v_overnight := COALESCE((v_int ->> 'is_overnight')::BOOLEAN, v_close_t <= v_open_t);
        IF NOT v_overnight AND v_close_t < v_open_t THEN
          v_overnight := TRUE;
        END IF;

        INSERT INTO public.merchant_business_hour_intervals (
          business_hour_id, merchant_id, day_of_week, opens_at, closes_at, is_overnight, sort_order
        ) VALUES (
          v_bh_id, v_target, v_dow, v_open_t, v_close_t, v_overnight, v_idx
        );
        v_idx := v_idx + 1;
      END LOOP;
    END IF;
  END LOOP;

  -- Strict overlap validation across entire week (including overnight spillover across days)
  v_prev_end := -1;
  FOR v_intervals_flat IN
    SELECT
      (i.day_of_week * 1440) + (EXTRACT(HOUR FROM i.opens_at)::INT * 60 + EXTRACT(MINUTE FROM i.opens_at)::INT) AS s_min,
      (i.day_of_week * 1440) + (EXTRACT(HOUR FROM i.closes_at)::INT * 60 + EXTRACT(MINUTE FROM i.closes_at)::INT)
        + CASE WHEN i.is_overnight OR i.closes_at <= i.opens_at THEN 1440 ELSE 0 END AS e_min
    FROM public.merchant_business_hour_intervals i
    JOIN public.merchant_business_hours bh ON bh.id = i.business_hour_id
    WHERE i.merchant_id = v_target AND bh.is_closed = FALSE
    ORDER BY 1 ASC, 2 ASC
  LOOP
    v_start_min := v_intervals_flat.s_min;
    v_end_min := v_intervals_flat.e_min;
    IF v_prev_end > v_start_min THEN
      RAISE EXCEPTION 'OVERLAPPING_SCHEDULE_INTERVALS';
    END IF;
    v_prev_end := v_end_min;
  END LOOP;

  -- Also check Saturday (6) overnight spillover into Sunday (0)
  IF v_prev_end > 10080 THEN
    IF EXISTS (
      SELECT 1 FROM public.merchant_business_hour_intervals i
      JOIN public.merchant_business_hours bh ON bh.id = i.business_hour_id
      WHERE i.merchant_id = v_target AND bh.is_closed = FALSE AND i.day_of_week = 0
        AND (EXTRACT(HOUR FROM i.opens_at)::INT * 60 + EXTRACT(MINUTE FROM i.opens_at)::INT) < (v_prev_end - 10080)
    ) THEN
      RAISE EXCEPTION 'OVERLAPPING_SCHEDULE_INTERVALS';
    END IF;
  END IF;

  UPDATE public.merchants
  SET schedule_configured = EXISTS (
        SELECT 1 FROM public.merchant_business_hours WHERE merchant_id = v_target
      ),
      is_open_now = COALESCE((public.is_merchant_accepting_orders(v_target, NOW()) ->> 'is_available')::BOOLEAN, FALSE),
      updated_at = NOW()
  WHERE id = v_target;

  RETURN public.get_merchant_availability_state(v_target);
END;
$$;
REVOKE ALL ON FUNCTION public.save_merchant_weekly_schedule(JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_merchant_weekly_schedule(JSONB, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.copy_merchant_day_schedule(
  p_source_day INT,
  p_target_days INT[],
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT;
  v_src_bh RECORD;
  v_tgt_day INT;
  v_tgt_bh_id UUID;
BEGIN
  IF public.is_super_admin() THEN
    v_target := COALESCE(NULLIF(TRIM(p_merchant_id), ''), public.current_merchant_id());
  ELSIF public.current_user_role() = 'MERCHANT' THEN
    v_target := public.current_merchant_id();
  ELSE
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;

  IF p_source_day < 0 OR p_source_day > 6 THEN RAISE EXCEPTION 'INVALID_DAY_OF_WEEK'; END IF;
  SELECT * INTO v_src_bh FROM public.merchant_business_hours
  WHERE merchant_id = v_target AND day_of_week = p_source_day;
  IF NOT FOUND THEN RAISE EXCEPTION 'SOURCE_DAY_NOT_CONFIGURED'; END IF;

  FOREACH v_tgt_day IN ARRAY p_target_days
  LOOP
    IF v_tgt_day < 0 OR v_tgt_day > 6 OR v_tgt_day = p_source_day THEN CONTINUE; END IF;

    INSERT INTO public.merchant_business_hours (merchant_id, day_of_week, is_closed, updated_at)
    VALUES (v_target, v_tgt_day, v_src_bh.is_closed, NOW())
    ON CONFLICT (merchant_id, day_of_week) DO UPDATE
      SET is_closed = EXCLUDED.is_closed, updated_at = NOW()
    RETURNING id INTO v_tgt_bh_id;

    DELETE FROM public.merchant_business_hour_intervals WHERE business_hour_id = v_tgt_bh_id;

    IF NOT v_src_bh.is_closed THEN
      INSERT INTO public.merchant_business_hour_intervals (
        business_hour_id, merchant_id, day_of_week, opens_at, closes_at, is_overnight, sort_order
      )
      SELECT v_tgt_bh_id, v_target, v_tgt_day, opens_at, closes_at, is_overnight, sort_order
      FROM public.merchant_business_hour_intervals
      WHERE business_hour_id = v_src_bh.id;
    END IF;
  END LOOP;

  UPDATE public.merchants
  SET schedule_configured = TRUE,
      is_open_now = COALESCE((public.is_merchant_accepting_orders(v_target, NOW()) ->> 'is_available')::BOOLEAN, FALSE),
      updated_at = NOW()
  WHERE id = v_target;

  RETURN public.get_merchant_availability_state(v_target);
END;
$$;
REVOKE ALL ON FUNCTION public.copy_merchant_day_schedule(INT, INT[], TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.copy_merchant_day_schedule(INT, INT[], TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_merchant_accepting_orders(
  p_accepting BOOLEAN,
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT;
  v_eval JSONB;
BEGIN
  IF public.is_super_admin() THEN
    v_target := COALESCE(NULLIF(TRIM(p_merchant_id), ''), public.current_merchant_id());
  ELSIF public.current_user_role() = 'MERCHANT' THEN
    v_target := public.current_merchant_id();
  ELSE
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;

  IF v_target IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  UPDATE public.merchants
  SET accepting_orders = p_accepting,
      paused_until = CASE WHEN p_accepting THEN NULL ELSE paused_until END,
      pause_reason = CASE WHEN p_accepting THEN NULL ELSE pause_reason END,
      updated_at = NOW()
  WHERE id = v_target;

  IF p_accepting THEN
    UPDATE public.merchant_availability_overrides
    SET is_active = FALSE, cleared_at = NOW(), cleared_by_uid = auth.uid()
    WHERE merchant_id = v_target AND is_active = TRUE AND created_by_role = 'MERCHANT';
  END IF;

  v_eval := public.is_merchant_accepting_orders(v_target, NOW());
  UPDATE public.merchants
  SET is_open_now = COALESCE((v_eval ->> 'is_available')::BOOLEAN, FALSE),
      updated_at = NOW()
  WHERE id = v_target;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), public.current_user_role(),
    CASE WHEN p_accepting THEN 'MERCHANT_ACCEPTING_ORDERS_ON' ELSE 'MERCHANT_ACCEPTING_ORDERS_OFF' END,
    'merchants', v_target,
    jsonb_build_object('accepting_orders', p_accepting, 'evaluation', v_eval),
    'Toggled accepting_orders'
  );

  RETURN public.get_merchant_availability_state(v_target);
END;
$$;
REVOKE ALL ON FUNCTION public.set_merchant_accepting_orders(BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_merchant_accepting_orders(BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_merchant_temporary_pause(
  p_pause_minutes INT DEFAULT NULL,
  p_reason TEXT DEFAULT '',
  p_resume BOOLEAN DEFAULT FALSE,
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT;
  v_until TIMESTAMPTZ := NULL;
  v_eval JSONB;
BEGIN
  IF public.is_super_admin() THEN
    v_target := COALESCE(NULLIF(TRIM(p_merchant_id), ''), public.current_merchant_id());
  ELSIF public.current_user_role() = 'MERCHANT' THEN
    v_target := public.current_merchant_id();
  ELSE
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;

  IF v_target IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  IF COALESCE(p_resume, FALSE) THEN
    UPDATE public.merchants
    SET paused_until = NULL, pause_reason = NULL, accepting_orders = TRUE, updated_at = NOW()
    WHERE id = v_target;

    UPDATE public.merchant_availability_overrides
    SET is_active = FALSE, cleared_at = NOW(), cleared_by_uid = auth.uid()
    WHERE merchant_id = v_target
      AND is_active = TRUE
      AND override_type IN ('PAUSED','FORCE_CLOSED')
      AND (public.is_super_admin() OR created_by_role = 'MERCHANT');
  ELSE
    IF p_pause_minutes IS NULL OR p_pause_minutes < 5 OR p_pause_minutes > 1440 THEN
      RAISE EXCEPTION 'INVALID_PAUSE_DURATION_MINUTES';
    END IF;
    v_until := NOW() + make_interval(mins => p_pause_minutes);

    UPDATE public.merchants
    SET paused_until = v_until,
        pause_reason = NULLIF(TRIM(COALESCE(p_reason, '')), ''),
        updated_at = NOW()
    WHERE id = v_target;

    INSERT INTO public.merchant_availability_overrides (
      merchant_id, override_type, starts_at, ends_at, reason, created_by_uid, created_by_role, is_active
    ) VALUES (
      v_target, 'PAUSED', NOW(), v_until, COALESCE(NULLIF(TRIM(p_reason), ''), 'Temporary kitchen pause'),
      auth.uid(), CASE WHEN public.is_super_admin() THEN 'SUPER_ADMIN' ELSE 'MERCHANT' END, TRUE
    );
  END IF;

  v_eval := public.is_merchant_accepting_orders(v_target, NOW());
  UPDATE public.merchants
  SET is_open_now = COALESCE((v_eval ->> 'is_available')::BOOLEAN, FALSE), updated_at = NOW()
  WHERE id = v_target;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), public.current_user_role(),
    CASE WHEN COALESCE(p_resume, FALSE) THEN 'MERCHANT_PAUSE_RESUMED' ELSE 'MERCHANT_PAUSED' END,
    'merchants', v_target,
    jsonb_build_object('paused_until', v_until, 'evaluation', v_eval),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Availability pause update')
  );

  RETURN public.get_merchant_availability_state(v_target);
END;
$$;
REVOKE ALL ON FUNCTION public.set_merchant_temporary_pause(INT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_merchant_temporary_pause(INT, TEXT, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_merchant_availability_override(
  p_merchant_id TEXT,
  p_override_type TEXT,
  p_duration_minutes INT DEFAULT NULL,
  p_reason TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_type TEXT := UPPER(TRIM(COALESCE(p_override_type, '')));
  v_role TEXT := public.current_user_role();
  v_target TEXT := p_merchant_id;
  v_ends TIMESTAMPTZ := NULL;
  v_eval JSONB;
BEGIN
  IF NOT public.is_super_admin() AND v_role <> 'MERCHANT' THEN
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;
  IF v_role = 'MERCHANT' AND v_target <> public.current_merchant_id() THEN
    RAISE EXCEPTION 'FORBIDDEN_MERCHANT_SCOPE';
  END IF;
  IF v_type NOT IN ('FORCE_OPEN','FORCE_CLOSED','PAUSED','CLEAR') THEN
    RAISE EXCEPTION 'INVALID_OVERRIDE_TYPE';
  END IF;
  IF v_role = 'MERCHANT' AND v_type = 'FORCE_OPEN' THEN
    -- Merchants can pause/close manually or use accepting_orders; FORCE_OPEN over closed schedule requires Super Admin or schedule edit
    RAISE EXCEPTION 'ADMIN_REQUIRED_FOR_FORCE_OPEN';
  END IF;

  -- Clear matching active overrides
  UPDATE public.merchant_availability_overrides
  SET is_active = FALSE, cleared_at = NOW(), cleared_by_uid = auth.uid()
  WHERE merchant_id = v_target
    AND is_active = TRUE
    AND (public.is_super_admin() OR created_by_role = 'MERCHANT');

  IF v_type = 'CLEAR' THEN
    UPDATE public.merchants
    SET paused_until = NULL, pause_reason = NULL, updated_at = NOW()
    WHERE id = v_target;
  ELSE
    IF p_duration_minutes IS NOT NULL AND p_duration_minutes > 0 THEN
      v_ends := NOW() + make_interval(mins => LEAST(p_duration_minutes, 10080));
    END IF;
    INSERT INTO public.merchant_availability_overrides (
      merchant_id, override_type, starts_at, ends_at, reason, created_by_uid, created_by_role, is_active
    ) VALUES (
      v_target, v_type, NOW(), v_ends, COALESCE(NULLIF(TRIM(p_reason), ''), v_type),
      auth.uid(), CASE WHEN public.is_super_admin() THEN 'SUPER_ADMIN' ELSE 'MERCHANT' END, TRUE
    );
    IF v_type = 'FORCE_OPEN' THEN
      UPDATE public.merchants SET paused_until = NULL, pause_reason = NULL, accepting_orders = TRUE WHERE id = v_target;
    END IF;
  END IF;

  v_eval := public.is_merchant_accepting_orders(v_target, NOW());
  UPDATE public.merchants
  SET is_open_now = COALESCE((v_eval ->> 'is_available')::BOOLEAN, FALSE), updated_at = NOW()
  WHERE id = v_target;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), CASE WHEN public.is_super_admin() THEN 'SUPER_ADMIN' ELSE v_role END,
    'MERCHANT_OVERRIDE_' || v_type, 'merchants', v_target,
    jsonb_build_object('override_type', v_type, 'ends_at', v_ends, 'evaluation', v_eval),
    COALESCE(NULLIF(TRIM(p_reason), ''), 'Availability override')
  );

  RETURN public.get_merchant_availability_state(v_target);
END;
$$;
REVOKE ALL ON FUNCTION public.set_merchant_availability_override(TEXT, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_merchant_availability_override(TEXT, TEXT, INT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.upsert_merchant_special_hours(
  p_special_date DATE,
  p_is_closed BOOLEAN,
  p_opens_at TEXT DEFAULT NULL,
  p_closes_at TEXT DEFAULT NULL,
  p_is_overnight BOOLEAN DEFAULT FALSE,
  p_label TEXT DEFAULT '',
  p_merchant_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT;
  v_open_t TIME := CASE WHEN p_is_closed THEN NULL ELSE NULLIF(TRIM(COALESCE(p_opens_at, '')), '')::TIME END;
  v_close_t TIME := CASE WHEN p_is_closed THEN NULL ELSE NULLIF(TRIM(COALESCE(p_closes_at, '')), '')::TIME END;
  v_overnight BOOLEAN := COALESCE(p_is_overnight, FALSE);
BEGIN
  IF public.is_super_admin() THEN
    v_target := COALESCE(NULLIF(TRIM(p_merchant_id), ''), public.current_merchant_id());
  ELSIF public.current_user_role() = 'MERCHANT' THEN
    v_target := public.current_merchant_id();
  ELSE
    RAISE EXCEPTION 'MERCHANT_OR_ADMIN_ONLY';
  END IF;

  IF NOT p_is_closed AND (v_open_t IS NULL OR v_close_t IS NULL OR v_open_t = v_close_t) THEN
    RAISE EXCEPTION 'INVALID_SPECIAL_HOURS_INTERVAL';
  END IF;
  IF NOT p_is_closed AND v_close_t <= v_open_t THEN
    v_overnight := TRUE;
  END IF;

  INSERT INTO public.merchant_special_hours (
    merchant_id, special_date, is_closed, opens_at, closes_at, is_overnight, label, created_by_uid, updated_at
  ) VALUES (
    v_target, p_special_date, p_is_closed, v_open_t, v_close_t, v_overnight, COALESCE(TRIM(p_label), ''), auth.uid(), NOW()
  )
  ON CONFLICT (merchant_id, special_date) DO UPDATE SET
    is_closed = EXCLUDED.is_closed,
    opens_at = EXCLUDED.opens_at,
    closes_at = EXCLUDED.closes_at,
    is_overnight = EXCLUDED.is_overnight,
    label = EXCLUDED.label,
    updated_at = NOW();

  RETURN public.get_merchant_availability_state(v_target);
END;
$$;
REVOKE ALL ON FUNCTION public.upsert_merchant_special_hours(DATE, BOOLEAN, TEXT, TEXT, BOOLEAN, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_merchant_special_hours(DATE, BOOLEAN, TEXT, TEXT, BOOLEAN, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_merchant_special_hours(
  p_special_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_row RECORD;
BEGIN
  SELECT * INTO v_row FROM public.merchant_special_hours WHERE id = p_special_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPECIAL_HOURS_NOT_FOUND'; END IF;
  IF NOT public.is_super_admin() AND (public.current_user_role() <> 'MERCHANT' OR v_row.merchant_id <> public.current_merchant_id()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  DELETE FROM public.merchant_special_hours WHERE id = p_special_id;
  RETURN public.get_merchant_availability_state(v_row.merchant_id);
END;
$$;
REVOKE ALL ON FUNCTION public.delete_merchant_special_hours(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_merchant_special_hours(UUID) TO authenticated;

-- Keep legacy toggle_merchant_open_status wired cleanly to accepting_orders + evaluator
CREATE OR REPLACE FUNCTION public.toggle_merchant_open_status(p_is_open BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_state JSONB;
  v_avail BOOLEAN;
BEGIN
  v_state := public.set_merchant_accepting_orders(p_is_open, NULL);
  v_avail := COALESCE((v_state -> 'evaluation' ->> 'is_available')::BOOLEAN, p_is_open);
  RETURN jsonb_build_object(
    'merchant_id', v_state ->> 'merchant_id',
    'is_open_now', v_avail,
    'accepting_orders', (v_state ->> 'accepting_orders')::BOOLEAN,
    'evaluation', v_state -> 'evaluation'
  );
END;
$$;
GRANT EXECUTE ON FUNCTION public.toggle_merchant_open_status(BOOLEAN) TO authenticated;

-- Public customer-safe area service availability (never exposes merchant identity or supply costs)
CREATE OR REPLACE FUNCTION public.get_public_service_availability(
  p_area_id TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_area RECORD;
  v_open_count INT := 0;
  v_active_count INT := 0;
  v_next_open TIMESTAMPTZ := NULL;
BEGIN
  SELECT * INTO v_area FROM public.delivery_areas WHERE id = p_area_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'area_id', p_area_id,
      'is_service_available', FALSE,
      'reason', 'AREA_UNAVAILABLE',
      'next_available_at', NULL,
      'timezone', 'Asia/Karachi',
      'message', 'Delivery is currently unavailable in this area.'
    );
  END IF;

  SELECT
    COUNT(*)::INT,
    COUNT(*) FILTER (WHERE COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE))::INT,
    MIN((av.eval ->> 'next_open_at')::TIMESTAMPTZ) FILTER (WHERE NOT COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) AND (av.eval ->> 'next_open_at') IS NOT NULL)
  INTO v_active_count, v_open_count, v_next_open
  FROM public.delivery_area_merchants dam
  JOIN public.merchants m ON m.id = dam.merchant_id
  CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, NOW()) AS eval) av
  WHERE dam.area_id = p_area_id
    AND dam.is_active = TRUE
    AND m.is_active = TRUE
    AND m.status = 'ACTIVE';

  IF v_open_count > 0 THEN
    RETURN jsonb_build_object(
      'area_id', p_area_id,
      'area_name', v_area.display_label,
      'is_service_available', TRUE,
      'reason', 'OPEN',
      'next_available_at', NULL,
      'timezone', 'Asia/Karachi',
      'message', 'Kitchens are open and accepting orders.'
    );
  END IF;

  RETURN jsonb_build_object(
    'area_id', p_area_id,
    'area_name', v_area.display_label,
    'is_service_available', FALSE,
    'reason', CASE WHEN v_active_count = 0 THEN 'AREA_UNAVAILABLE' ELSE 'SERVICE_UNAVAILABLE' END,
    'next_available_at', v_next_open,
    'timezone', 'Asia/Karachi',
    'message', CASE
      WHEN v_next_open IS NOT NULL THEN
        'All partner kitchens in ' || v_area.display_label || ' are currently closed. Next opening: ' ||
        to_char(v_next_open AT TIME ZONE 'Asia/Karachi', 'Dy DD Mon, HH12:MI AM') || ' PKT'
      ELSE
        'Service is temporarily unavailable in ' || v_area.display_label || '. Please check back soon.'
    END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_public_service_availability(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_service_availability(TEXT) TO anon, authenticated;

-- ============================================================================
-- 7. UPDATE _select_best_merchant WITH AUTHORITATIVE AVAILABILITY FILTER
-- ============================================================================

CREATE OR REPLACE FUNCTION public._select_best_merchant(
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_items JSONB,
  p_promo_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_area RECORD;
  v_rules JSONB;
  v_max_dist DOUBLE PRECISION;
  v_min_contribution INT;
  v_rule_version TEXT;
  v_offer RECORD;
  v_bfc_funding DOUBLE PRECISION := 100.0;
  v_merchant_funding DOUBLE PRECISION := 0.0;
  v_subtotal INT := 0;
  v_delivery_fee INT := 0;
  v_discount INT := 0;
  v_item JSONB;
  v_prod RECORD;
  v_override RECORD;
  v_size TEXT;
  v_qty INT;
  v_unit_retail INT;
  v_best JSONB;
  v_runner_up JSONB;
  v_candidate RECORD;
  v_supply_total INT;
  v_dist_km DOUBLE PRECISION;
  v_delivery_exp INT;
  v_var_cost INT;
  v_bfc_subsidy INT;
  v_merch_share INT;
  v_net_contrib INT;
  v_all_ok BOOLEAN;
  v_mp RECORD;
  v_unit_supply INT;
  v_breakdown JSONB;
  v_ranked JSONB := '[]'::jsonb;
  v_item_lines JSONB := '[]'::jsonb;
  v_area_active_count INT := 0;
  v_area_open_count INT := 0;
  v_next_avail TIMESTAMPTZ := NULL;
BEGIN
  SELECT * INTO v_area FROM public.delivery_areas WHERE id = p_area_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'AREA_UNAVAILABLE');
  END IF;

  IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'EMPTY_CART');
  END IF;

  SELECT value INTO v_rules FROM public.app_settings WHERE key = 'selection_rules';
  v_rule_version := COALESCE(v_rules ->> 'version', 'v1.0');
  v_max_dist := COALESCE((v_rules ->> 'max_accepted_distance_km')::DOUBLE PRECISION, 12.0);
  v_min_contribution := (v_rules ->> 'min_contribution_threshold_pkr')::INT;

  -- Re-price every line item strictly from DB (never trust client unit_price!)
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1)));
    v_size := COALESCE(UPPER(v_item ->> 'size'), 'STANDARD');

    IF COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE) AND NULLIF(v_item ->> 'offer_id', '') IS NOT NULL THEN
      SELECT * INTO v_offer FROM public.special_offers
      WHERE id = v_item ->> 'offer_id' AND is_active = TRUE AND NOW() BETWEEN starts_at AND ends_at;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'OFFER_EXPIRED');
      END IF;
      v_unit_retail := v_offer.discounted_price_pkr;
      v_subtotal := v_subtotal + (v_unit_retail * v_qty);
      v_item_lines := v_item_lines || jsonb_build_array(jsonb_build_object(
        'product_id', COALESCE(v_offer.linked_product_id, v_offer.id),
        'name', v_offer.title,
        'image_key', v_offer.image_key,
        'size', 'STANDARD',
        'size_label', 'Deal',
        'quantity', v_qty,
        'unit_retail_pkr', v_unit_retail,
        'line_retail_pkr', v_unit_retail * v_qty,
        'is_offer_bundle', TRUE,
        'offer_id', v_offer.id
      ));
    ELSE
      SELECT * INTO v_prod FROM public.products
      WHERE id = v_item ->> 'product_id' AND is_active = TRUE AND is_available = TRUE;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('eligible', FALSE, 'reason', 'PRODUCT_UNAVAILABLE', 'product_id', v_item ->> 'product_id');
      END IF;

      SELECT * INTO v_override FROM public.price_lists
      WHERE type = 'AREA_RETAIL_OVERRIDE'
        AND area_id = p_area_id
        AND product_id = v_prod.id
        AND is_active = TRUE
        AND effective_from <= NOW()
        AND (effective_to IS NULL OR effective_to >= NOW())
      ORDER BY effective_from DESC LIMIT 1;

      v_unit_retail := CASE v_size
        WHEN 'HALF' THEN COALESCE(v_override.half_price_pkr, v_prod.half_retail_price_pkr, v_override.standard_price_pkr, v_prod.base_retail_price_pkr)
        WHEN 'FULL' THEN COALESCE(v_override.full_price_pkr, v_prod.full_retail_price_pkr, v_override.standard_price_pkr, v_prod.base_retail_price_pkr)
        ELSE COALESCE(v_override.standard_price_pkr, v_prod.base_retail_price_pkr)
      END;

      v_subtotal := v_subtotal + (v_unit_retail * v_qty);
      v_item_lines := v_item_lines || jsonb_build_array(jsonb_build_object(
        'product_id', v_prod.id,
        'name', v_prod.name,
        'image_key', v_prod.image_key,
        'size', v_size,
        'size_label', CASE v_size WHEN 'HALF' THEN 'Half' WHEN 'FULL' THEN 'Full' ELSE 'Standard' END,
        'quantity', v_qty,
        'unit_retail_pkr', v_unit_retail,
        'line_retail_pkr', v_unit_retail * v_qty,
        'is_offer_bundle', FALSE,
        'offer_id', NULL
      ));
    END IF;
  END LOOP;

  IF v_subtotal < v_area.min_order_pkr THEN
    RETURN jsonb_build_object(
      'eligible', FALSE,
      'reason', 'BELOW_MIN_ORDER',
      'min_order_pkr', v_area.min_order_pkr,
      'subtotal_pkr', v_subtotal
    );
  END IF;

  v_delivery_fee := CASE
    WHEN v_subtotal >= v_area.free_delivery_threshold_pkr THEN 0
    ELSE v_area.delivery_fee_pkr
  END;

  IF NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    SELECT * INTO v_offer FROM public.special_offers
    WHERE UPPER(promo_code) = UPPER(TRIM(p_promo_code))
      AND is_active = TRUE
      AND NOW() BETWEEN starts_at AND ends_at
      AND (array_length(area_ids, 1) IS NULL OR p_area_id = ANY(area_ids))
    LIMIT 1;
    IF FOUND AND v_subtotal >= v_offer.min_order_pkr THEN
      v_discount := LEAST(GREATEST(0, v_offer.original_price_pkr - v_offer.discounted_price_pkr), FLOOR(v_subtotal * 0.45)::INT);
      SELECT bfc_funding_percent, merchant_funding_percent
        INTO v_bfc_funding, v_merchant_funding
      FROM public.special_offer_funding WHERE offer_id = v_offer.id;
      v_bfc_funding := COALESCE(v_bfc_funding, 100.0);
      v_merchant_funding := COALESCE(v_merchant_funding, 0.0);
    END IF;
  END IF;

  v_bfc_subsidy := ROUND(v_discount * (v_bfc_funding / 100.0))::INT;
  v_merch_share := v_discount - v_bfc_subsidy;

  -- Check area merchant availability summary first
  SELECT
    COUNT(*)::INT,
    COUNT(*) FILTER (WHERE COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE))::INT,
    MIN((av.eval ->> 'next_open_at')::TIMESTAMPTZ) FILTER (WHERE NOT COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) AND (av.eval ->> 'next_open_at') IS NOT NULL)
  INTO v_area_active_count, v_area_open_count, v_next_avail
  FROM public.delivery_area_merchants dam
  JOIN public.merchants m ON m.id = dam.merchant_id
  CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, NOW()) AS eval) av
  WHERE dam.area_id = p_area_id
    AND dam.is_active = TRUE
    AND m.is_active = TRUE
    AND m.status = 'ACTIVE';

  IF v_area_open_count = 0 THEN
    RETURN jsonb_build_object(
      'eligible', FALSE,
      'reason', CASE WHEN v_area_active_count = 0 THEN 'NO_ELIGIBLE_MERCHANT' ELSE 'SERVICE_UNAVAILABLE' END,
      'next_available_at', v_next_avail,
      'message', CASE
        WHEN v_next_avail IS NOT NULL THEN
          'All kitchens in this area are currently closed. Next opening: ' ||
          to_char(v_next_avail AT TIME ZONE 'Asia/Karachi', 'Dy DD Mon, HH12:MI AM') || ' PKT'
        ELSE 'Service is currently unavailable in this area.'
      END
    );
  END IF;

  -- Evaluate only merchants currently accepting orders per authoritative PKT evaluator
  FOR v_candidate IN
    SELECT
      m.id,
      m.public_display_label,
      m.lat,
      m.lng,
      m.max_delivery_radius_km,
      m.avg_prep_minutes,
      cfg.base_delivery_expense_pkr,
      cfg.extra_per_km_expense_pkr,
      cfg.variable_ops_cost_pkr,
      cfg.cod_risk_bps,
      cfg.reliability_score,
      cfg.priority_weight,
      (SELECT COUNT(*) FROM public.orders o WHERE o.merchant_id = m.id AND o.status IN ('PLACED','MERCHANT_ACCEPTED','PREPARING')) AS active_orders
    FROM public.delivery_area_merchants dam
    JOIN public.merchants m ON m.id = dam.merchant_id
    JOIN public.merchant_private_configs cfg ON cfg.merchant_id = m.id
    CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, NOW()) AS eval) av
    WHERE dam.area_id = p_area_id
      AND dam.is_active = TRUE
      AND m.is_active = TRUE
      AND m.status = 'ACTIVE'
      AND COALESCE((av.eval ->> 'is_available')::BOOLEAN, FALSE) = TRUE
  LOOP
    v_dist_km := public.haversine_km(v_candidate.lat, v_candidate.lng, p_lat, p_lng);
    IF v_dist_km > LEAST(v_candidate.max_delivery_radius_km, v_area.radius_km, v_max_dist) THEN
      CONTINUE;
    END IF;

    v_all_ok := TRUE;
    v_supply_total := 0;
    v_breakdown := '[]'::jsonb;

    FOR v_item IN SELECT * FROM jsonb_array_elements(v_item_lines)
    LOOP
      SELECT * INTO v_mp FROM public.merchant_products
      WHERE merchant_id = v_candidate.id
        AND product_id = v_item ->> 'product_id'
        AND is_available = TRUE
        AND is_out_of_stock_today = FALSE
        AND approval_status = 'APPROVED';

      IF NOT FOUND THEN
        IF COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE) THEN
          v_unit_supply := ROUND(((v_item ->> 'unit_retail_pkr')::INT) * 0.72)::INT;
        ELSE
          v_all_ok := FALSE;
          EXIT;
        END IF;
      ELSE
        v_unit_supply := CASE v_item ->> 'size'
          WHEN 'HALF' THEN COALESCE(v_mp.approved_supply_half_pkr, v_mp.approved_supply_standard_pkr)
          WHEN 'FULL' THEN COALESCE(v_mp.approved_supply_full_pkr, v_mp.approved_supply_standard_pkr)
          ELSE v_mp.approved_supply_standard_pkr
        END;
        IF v_unit_supply IS NULL THEN
          v_all_ok := FALSE;
          EXIT;
        END IF;
      END IF;

      v_qty := (v_item ->> 'quantity')::INT;
      v_supply_total := v_supply_total + (v_unit_supply * v_qty);
      v_breakdown := v_breakdown || jsonb_build_array(jsonb_build_object(
        'product_id', v_item ->> 'product_id',
        'size', v_item ->> 'size',
        'quantity', v_qty,
        'unit_supply_pkr', v_unit_supply,
        'line_supply_pkr', v_unit_supply * v_qty
      ));
    END LOOP;

    IF NOT v_all_ok THEN
      CONTINUE;
    END IF;

    v_delivery_exp := v_candidate.base_delivery_expense_pkr + ROUND(v_dist_km * v_candidate.extra_per_km_expense_pkr)::INT;
    v_var_cost := v_candidate.variable_ops_cost_pkr + ROUND((v_subtotal + v_delivery_fee - v_discount) * (v_candidate.cod_risk_bps / 10000.0))::INT;

    v_net_contrib := (v_subtotal + v_delivery_fee) - v_supply_total - v_delivery_exp - v_bfc_subsidy - v_var_cost;

    IF v_min_contribution IS NOT NULL AND v_net_contrib < v_min_contribution THEN
      CONTINUE;
    END IF;

    v_ranked := v_ranked || jsonb_build_array(jsonb_build_object(
      'merchant_id', v_candidate.id,
      'public_display_label', v_candidate.public_display_label,
      'avg_prep_minutes', v_candidate.avg_prep_minutes,
      'distance_km', ROUND(v_dist_km::numeric, 2),
      'reliability_score', v_candidate.reliability_score,
      'priority_weight', v_candidate.priority_weight,
      'active_orders', v_candidate.active_orders,
      'supply_total_pkr', v_supply_total,
      'delivery_expense_pkr', v_delivery_exp,
      'variable_cost_pkr', v_var_cost,
      'net_contribution_pkr', v_net_contrib,
      'breakdown', v_breakdown
    ));
  END LOOP;

  IF jsonb_array_length(v_ranked) = 0 THEN
    RETURN jsonb_build_object(
      'eligible', FALSE,
      'reason', 'SERVICE_UNAVAILABLE',
      'next_available_at', v_next_avail,
      'message', 'No open merchant can currently fulfill every item at your location.'
    );
  END IF;

  SELECT elem INTO v_best
  FROM jsonb_array_elements(v_ranked) AS elem
  ORDER BY
    (elem ->> 'net_contribution_pkr')::INT DESC,
    (elem ->> 'distance_km')::DOUBLE PRECISION ASC,
    (elem ->> 'reliability_score')::DOUBLE PRECISION DESC,
    (elem ->> 'priority_weight')::INT DESC,
    (elem ->> 'active_orders')::INT ASC
  LIMIT 1;

  SELECT elem INTO v_runner_up
  FROM jsonb_array_elements(v_ranked) AS elem
  ORDER BY
    (elem ->> 'net_contribution_pkr')::INT DESC,
    (elem ->> 'distance_km')::DOUBLE PRECISION ASC,
    (elem ->> 'reliability_score')::DOUBLE PRECISION DESC,
    (elem ->> 'priority_weight')::INT DESC,
    (elem ->> 'active_orders')::INT ASC
  OFFSET 1 LIMIT 1;

  RETURN jsonb_build_object(
    'eligible', TRUE,
    'rule_version', v_rule_version,
    'area_id', v_area.id,
    'area_name', v_area.display_label,
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery_fee,
    'discount_pkr', v_discount,
    'total_pkr', GREATEST(0, v_subtotal + v_delivery_fee - v_discount),
    'free_delivery_threshold_pkr', v_area.free_delivery_threshold_pkr,
    'bfc_subsidy_pkr', v_bfc_subsidy,
    'merchant_promo_share_pkr', v_merch_share,
    'items', v_item_lines,
    'winner', v_best,
    'runner_up', v_runner_up
  );
END;
$$;
REVOKE ALL ON FUNCTION public._select_best_merchant(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- 8. ORDER PLACEMENT, PAYMENT VERIFICATION, DISPATCH REVALIDATION & ACTIONS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.place_prepaid_order(
  p_idempotency_key TEXT,
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_full_address TEXT,
  p_contact_phone TEXT,
  p_instructions TEXT,
  p_items JSONB,
  p_promo_code TEXT DEFAULT NULL,
  p_reward_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_existing RECORD;
  v_profile RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_reward_res JSONB;
  v_reward_disc INT := 0;
  v_promo_disc INT := 0;
  v_total_disc INT := 0;
  v_subtotal INT := 0;
  v_delivery INT := 0;
  v_final_total INT := 0;
  v_order_id UUID;
  v_order_code TEXT;
  v_seq BIGINT;
  v_prep INT;
  v_item JSONB;
  v_item_count INT := 0;
  v_admin RECORD;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NULLIF(TRIM(COALESCE(p_idempotency_key, '')), '') IS NULL THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED'; END IF;

  SELECT * INTO v_existing FROM public.orders
  WHERE idempotency_key = p_idempotency_key AND customer_id = v_uid;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'order_id', v_existing.id,
      'order_code', v_existing.order_code,
      'status', v_existing.status,
      'payment_method', v_existing.payment_method,
      'payment_status', v_existing.payment_status,
      'subtotal_pkr', v_existing.subtotal_pkr,
      'delivery_fee_pkr', v_existing.delivery_fee_pkr,
      'discount_pkr', v_existing.discount_pkr,
      'total_pkr', v_existing.total_pkr,
      'merchant_display_label', v_existing.merchant_display_label,
      'estimated_delivery_label', v_existing.estimated_delivery_label,
      'duplicate', TRUE
    );
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'ACCOUNT_INACTIVE'; END IF;

  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RAISE EXCEPTION 'CANNOT_COMBINE_REWARD_AND_PROMO';
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'SERVICE_UNAVAILABLE');
  END IF;

  v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
  v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := (v_res ->> 'delivery_fee_pkr')::INT;
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(v_subtotal + v_delivery - v_total_disc, 0);

  v_winner := v_res -> 'winner';
  v_runner := v_res -> 'runner_up';
  v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
  v_seq := nextval('public.bfc_order_code_seq');
  v_order_code := 'BFC-' || v_seq;

  SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) INTO v_item_count
  FROM jsonb_array_elements(v_res -> 'items') e;

  INSERT INTO public.orders (
    order_code, idempotency_key, customer_id, customer_name, customer_phone,
    merchant_id, merchant_display_label, area_id, delivery_address_snapshot,
    delivery_instructions, payment_method, payment_status,
    subtotal_pkr, delivery_fee_pkr, discount_pkr, total_pkr,
    applied_promo_code, loyalty_reward_code, loyalty_discount_pkr,
    status, status_history, estimated_delivery_label, item_count
  ) VALUES (
    v_order_code, p_idempotency_key, v_uid, v_profile.full_name,
    COALESCE(NULLIF(TRIM(p_contact_phone), ''), COALESCE(v_profile.phone, '')),
    v_winner ->> 'merchant_id', v_winner ->> 'public_display_label',
    v_res ->> 'area_id',
    jsonb_build_object('full_address', p_full_address, 'area_name', v_res ->> 'area_name', 'lat', p_lat, 'lng', p_lng),
    COALESCE(p_instructions, ''), 'PREPAID', 'AWAITING_PAYMENT',
    v_subtotal, v_delivery, v_total_disc, v_final_total,
    NULLIF(TRIM(COALESCE(p_promo_code, '')), ''),
    NULLIF(v_reward_res ->> 'reward_code', ''),
    v_reward_disc,
    'AWAITING_PAYMENT',
    jsonb_build_array(jsonb_build_object('status', 'AWAITING_PAYMENT', 'at', NOW())),
    v_prep || '-' || (v_prep + 10) || ' min',
    v_item_count
  ) RETURNING id INTO v_order_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_res -> 'items')
  LOOP
    INSERT INTO public.order_items (
      order_id, customer_id, merchant_id, product_id, product_name_snapshot,
      image_key_snapshot, size, size_label_snapshot, quantity,
      unit_retail_price_pkr, line_retail_total_pkr, is_offer_bundle, offer_id
    ) VALUES (
      v_order_id, v_uid, v_winner ->> 'merchant_id',
      v_item ->> 'product_id', v_item ->> 'name', v_item ->> 'image_key',
      v_item ->> 'size', v_item ->> 'size_label', (v_item ->> 'quantity')::INT,
      (v_item ->> 'unit_retail_pkr')::INT, (v_item ->> 'line_retail_pkr')::INT,
      COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE),
      NULLIF(v_item ->> 'offer_id', '')
    );
  END LOOP;

  INSERT INTO public.payments (
    order_id, order_code, customer_id, merchant_id, method, amount_expected_pkr, status
  ) VALUES (
    v_order_id, v_order_code, v_uid, v_winner ->> 'merchant_id', 'PREPAID',
    v_final_total, 'AWAITING_PAYMENT'
  );

  INSERT INTO public.commission_records (
    order_id, order_code, merchant_id, area_id,
    retail_subtotal_pkr, total_supply_cost_pkr, gross_product_contribution_pkr,
    delivery_fee_collected_pkr, merchant_delivery_expense_pkr,
    promo_discount_pkr, bfc_promo_subsidy_pkr, merchant_promo_share_pkr,
    other_variable_cost_pkr, net_expected_contribution_pkr,
    selection_rule_version, runner_up_merchant_id, runner_up_contribution_pkr,
    status, item_cost_breakdown
  ) VALUES (
    v_order_id, v_order_code, v_winner ->> 'merchant_id', v_res ->> 'area_id',
    v_subtotal, (v_winner ->> 'supply_total_pkr')::INT,
    v_subtotal - (v_winner ->> 'supply_total_pkr')::INT,
    v_delivery, (v_winner ->> 'delivery_expense_pkr')::INT,
    v_total_disc, (v_res ->> 'bfc_subsidy_pkr')::INT + v_reward_disc,
    (v_res ->> 'merchant_promo_share_pkr')::INT,
    (v_winner ->> 'variable_cost_pkr')::INT,
    (v_winner ->> 'net_contribution_pkr')::INT - v_reward_disc,
    v_res ->> 'rule_version',
    CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
    CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
    'PROVISIONAL',
    v_winner -> 'breakdown'
  );

  IF COALESCE((v_reward_res ->> 'applied')::BOOLEAN, FALSE) THEN
    UPDATE public.loyalty_rewards
    SET status = 'RESERVED', redeemed_order_id = v_order_id, redeemed_at = NULL
    WHERE id = (v_reward_res ->> 'reward_id')::UUID;
  END IF;

  DELETE FROM public.cart_items WHERE customer_id = v_uid;

  PERFORM public._emit_bfc_notification(
    v_uid, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_UPDATE', 'NORMAL',
    'Order ' || v_order_code || ' Created — Awaiting Payment',
    'Pay Rs. ' || v_final_total || '. Your order will be sent to the partner kitchen after payment verification and approval.',
    v_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', v_order_id, 'order_code', v_order_code),
    NULL
  );

  -- Notify Super Admin ONLY (NEVER merchant pre-verification/pre-approval)
  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'NEW_ORDER', 'NEW_ORDER', 'HIGH',
      'New Prepaid Order: ' || v_order_code,
      'Rs. ' || v_final_total || ' • ' || v_profile.full_name || ' (' || (v_res ->> 'area_name') || ') • Awaiting payment',
      v_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', v_order_id, 'order_code', v_order_code, 'payment_method', 'PREPAID'),
      'NEW_ORDER:' || v_order_id::TEXT
    );
  END LOOP;

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_code', v_order_code,
    'status', 'AWAITING_PAYMENT',
    'payment_method', 'PREPAID',
    'payment_status', 'AWAITING_PAYMENT',
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery,
    'discount_pkr', v_total_disc,
    'total_pkr', v_final_total,
    'merchant_display_label', 'Pending Approval',
    'estimated_delivery_label', v_prep || '-' || (v_prep + 10) || ' min',
    'duplicate', FALSE
  );
END;
$$;
REVOKE ALL ON FUNCTION public.place_prepaid_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_prepaid_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.place_cod_order(
  p_idempotency_key TEXT,
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_full_address TEXT,
  p_contact_phone TEXT,
  p_instructions TEXT,
  p_items JSONB,
  p_promo_code TEXT DEFAULT NULL,
  p_reward_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_existing RECORD;
  v_profile RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_reward_res JSONB;
  v_reward_disc INT := 0;
  v_promo_disc INT := 0;
  v_total_disc INT := 0;
  v_subtotal INT := 0;
  v_delivery INT := 0;
  v_final_total INT := 0;
  v_order_id UUID;
  v_order_code TEXT;
  v_seq BIGINT;
  v_prep INT;
  v_item JSONB;
  v_item_count INT := 0;
  v_admin RECORD;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NULLIF(TRIM(COALESCE(p_idempotency_key, '')), '') IS NULL THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED'; END IF;

  SELECT * INTO v_existing FROM public.orders
  WHERE idempotency_key = p_idempotency_key AND customer_id = v_uid;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'order_id', v_existing.id,
      'order_code', v_existing.order_code,
      'status', v_existing.status,
      'total_pkr', v_existing.total_pkr,
      'subtotal_pkr', v_existing.subtotal_pkr,
      'delivery_fee_pkr', v_existing.delivery_fee_pkr,
      'discount_pkr', v_existing.discount_pkr,
      'merchant_display_label', v_existing.merchant_display_label,
      'estimated_delivery_label', v_existing.estimated_delivery_label,
      'duplicate', TRUE
    );
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid AND status = 'ACTIVE';
  IF NOT FOUND THEN RAISE EXCEPTION 'ACCOUNT_INACTIVE'; END IF;

  IF NOT public._is_customer_cod_eligible(v_uid) THEN
    RAISE EXCEPTION 'COD_REQUIRES_VERIFIED_CUSTOMER';
  END IF;

  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RAISE EXCEPTION 'CANNOT_COMBINE_REWARD_AND_PROMO';
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'SERVICE_UNAVAILABLE');
  END IF;

  v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
  v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := (v_res ->> 'delivery_fee_pkr')::INT;
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(v_subtotal + v_delivery - v_total_disc, 0);

  v_winner := v_res -> 'winner';
  v_runner := v_res -> 'runner_up';
  v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
  v_seq := nextval('public.bfc_order_code_seq');
  v_order_code := 'BFC-' || v_seq;

  SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) INTO v_item_count
  FROM jsonb_array_elements(v_res -> 'items') e;

  INSERT INTO public.orders (
    order_code, idempotency_key, customer_id, customer_name, customer_phone,
    merchant_id, merchant_display_label, area_id, delivery_address_snapshot,
    delivery_instructions, payment_method, payment_status,
    subtotal_pkr, delivery_fee_pkr, discount_pkr, total_pkr,
    applied_promo_code, loyalty_reward_code, loyalty_discount_pkr,
    status, status_history, estimated_delivery_label, item_count
  ) VALUES (
    v_order_code, p_idempotency_key, v_uid, v_profile.full_name,
    COALESCE(NULLIF(TRIM(p_contact_phone), ''), COALESCE(v_profile.phone, '')),
    v_winner ->> 'merchant_id', v_winner ->> 'public_display_label',
    v_res ->> 'area_id',
    jsonb_build_object('full_address', p_full_address, 'area_name', v_res ->> 'area_name', 'lat', p_lat, 'lng', p_lng),
    COALESCE(p_instructions, ''), 'COD', 'PENDING',
    v_subtotal, v_delivery, v_total_disc, v_final_total,
    NULLIF(TRIM(COALESCE(p_promo_code, '')), ''),
    NULLIF(v_reward_res ->> 'reward_code', ''),
    v_reward_disc,
    'AWAITING_ADMIN_APPROVAL',
    jsonb_build_array(jsonb_build_object('status', 'AWAITING_ADMIN_APPROVAL', 'at', NOW())),
    v_prep || '-' || (v_prep + 10) || ' min',
    v_item_count
  ) RETURNING id INTO v_order_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_res -> 'items')
  LOOP
    INSERT INTO public.order_items (
      order_id, customer_id, merchant_id, product_id, product_name_snapshot,
      image_key_snapshot, size, size_label_snapshot, quantity,
      unit_retail_price_pkr, line_retail_total_pkr, is_offer_bundle, offer_id
    ) VALUES (
      v_order_id, v_uid, v_winner ->> 'merchant_id',
      v_item ->> 'product_id', v_item ->> 'name', v_item ->> 'image_key',
      v_item ->> 'size', v_item ->> 'size_label', (v_item ->> 'quantity')::INT,
      (v_item ->> 'unit_retail_pkr')::INT, (v_item ->> 'line_retail_pkr')::INT,
      COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE),
      NULLIF(v_item ->> 'offer_id', '')
    );
  END LOOP;

  INSERT INTO public.payments (
    order_id, order_code, customer_id, merchant_id, method, amount_expected_pkr, status
  ) VALUES (
    v_order_id, v_order_code, v_uid, v_winner ->> 'merchant_id', 'COD',
    v_final_total, 'PENDING'
  );

  INSERT INTO public.commission_records (
    order_id, order_code, merchant_id, area_id,
    retail_subtotal_pkr, total_supply_cost_pkr, gross_product_contribution_pkr,
    delivery_fee_collected_pkr, merchant_delivery_expense_pkr,
    promo_discount_pkr, bfc_promo_subsidy_pkr, merchant_promo_share_pkr,
    other_variable_cost_pkr, net_expected_contribution_pkr,
    selection_rule_version, runner_up_merchant_id, runner_up_contribution_pkr,
    status, item_cost_breakdown
  ) VALUES (
    v_order_id, v_order_code, v_winner ->> 'merchant_id', v_res ->> 'area_id',
    v_subtotal, (v_winner ->> 'supply_total_pkr')::INT,
    v_subtotal - (v_winner ->> 'supply_total_pkr')::INT,
    v_delivery, (v_winner ->> 'delivery_expense_pkr')::INT,
    v_total_disc, (v_res ->> 'bfc_subsidy_pkr')::INT + v_reward_disc,
    (v_res ->> 'merchant_promo_share_pkr')::INT,
    (v_winner ->> 'variable_cost_pkr')::INT,
    (v_winner ->> 'net_contribution_pkr')::INT - v_reward_disc,
    v_res ->> 'rule_version',
    CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
    CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
    'PROVISIONAL',
    v_winner -> 'breakdown'
  );

  IF COALESCE((v_reward_res ->> 'applied')::BOOLEAN, FALSE) THEN
    UPDATE public.loyalty_rewards
    SET status = 'RESERVED', redeemed_order_id = v_order_id, redeemed_at = NULL
    WHERE id = (v_reward_res ->> 'reward_id')::UUID;
  END IF;

  DELETE FROM public.cart_items WHERE customer_id = v_uid;

  PERFORM public._emit_bfc_notification(
    v_uid, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_UPDATE', 'NORMAL',
    'COD Order ' || v_order_code || ' Placed — Pending Approval',
    'Your verified COD order is awaiting Super Admin approval before kitchen dispatch.',
    v_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', v_order_id, 'order_code', v_order_code),
    NULL
  );

  -- Notify Super Admin ONLY (NEVER merchant before approval!)
  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'NEW_ORDER', 'NEW_ORDER', 'HIGH',
      'New COD Order Awaiting Approval: ' || v_order_code,
      'Rs. ' || v_final_total || ' • ' || v_profile.full_name || ' (' || (v_res ->> 'area_name') || ')',
      v_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', v_order_id, 'order_code', v_order_code, 'payment_method', 'COD'),
      'NEW_ORDER:' || v_order_id::TEXT
    );
  END LOOP;

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_code', v_order_code,
    'status', 'AWAITING_ADMIN_APPROVAL',
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery,
    'discount_pkr', v_total_disc,
    'total_pkr', v_final_total,
    'merchant_display_label', 'Pending Approval',
    'estimated_delivery_label', v_prep || '-' || (v_prep + 10) || ' min',
    'duplicate', FALSE
  );
END;
$$;
REVOKE ALL ON FUNCTION public.place_cod_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_cod_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_verify_prepaid_payment(
  p_order_id UUID,
  p_transaction_reference TEXT,
  p_amount_paid_pkr INT,
  p_notes TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ref TEXT := TRIM(COALESCE(p_transaction_reference, ''));
  v_order RECORD;
  v_pay RECORD;
  v_admin RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_ref) < 3 THEN RAISE EXCEPTION 'TRANSACTION_REF_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.payment_method <> 'PREPAID' THEN RAISE EXCEPTION 'ORDER_NOT_PREPAID'; END IF;
  IF v_order.status IN ('CANCELLED','REJECTED') THEN RAISE EXCEPTION 'ORDER_CANCELLED'; END IF;
  IF v_order.payment_status IN ('PAYMENT_VERIFIED','SETTLED') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;
  IF p_amount_paid_pkr <> v_order.total_pkr THEN
    RAISE EXCEPTION 'PAYMENT_AMOUNT_MISMATCH';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;
  IF v_pay.status IN ('PREPAID_VERIFIED','SETTLED_WITH_MERCHANT') THEN
    RAISE EXCEPTION 'PAYMENT_ALREADY_VERIFIED';
  END IF;

  UPDATE public.payments SET
    status = 'PREPAID_VERIFIED',
    amount_collected_pkr = p_amount_paid_pkr,
    transaction_reference = v_ref,
    collection_outcome = 'PREPAID_VERIFIED',
    collection_notes = COALESCE(TRIM(p_notes), ''),
    verified_by_uid = auth.uid(),
    verified_at = NOW(),
    collected_at = NOW(),
    updated_at = NOW()
  WHERE order_id = p_order_id;

  UPDATE public.orders SET
    payment_status = 'PAYMENT_VERIFIED',
    payment_reference = v_ref,
    payment_verified_at = NOW(),
    payment_verified_by_uid = auth.uid(),
    status = CASE WHEN status = 'AWAITING_PAYMENT' THEN 'AWAITING_ADMIN_APPROVAL' ELSE status END,
    status_history = status_history || jsonb_build_array(
      jsonb_build_object('status', 'PAYMENT_VERIFIED', 'ref', v_ref, 'by', 'SUPER_ADMIN', 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  PERFORM public._emit_bfc_notification(
    v_order.customer_id, 'CUSTOMER', 'PAYMENT_VERIFIED', 'PAYMENT_VERIFIED', 'NORMAL',
    'Payment Verified: #' || v_order.order_code,
    'Your payment (Ref: ' || v_ref || ') is confirmed. Order is now queued for admin approval.',
    p_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
    NULL
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  LOOP
    PERFORM public._emit_bfc_notification(
      v_admin.id, 'SUPER_ADMIN', 'PAYMENT_VERIFIED', 'PAYMENT_VERIFIED', 'HIGH',
      'Ready to Dispatch: ' || v_order.order_code,
      'Prepaid payment Rs. ' || p_amount_paid_pkr || ' verified (Ref: ' || v_ref || '). Approve to dispatch to kitchen.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
      'PAY_VERIFIED:' || p_order_id::TEXT
    );
  END LOOP;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'VERIFY_PREPAID_PAYMENT', 'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'payment_status', v_order.payment_status),
    jsonb_build_object('payment_status', 'PAYMENT_VERIFIED', 'tx_ref', v_ref, 'amount_pkr', p_amount_paid_pkr),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Prepaid payment verified')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_verify_prepaid_payment(UUID, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_verify_prepaid_payment(UUID, TEXT, INT, TEXT) TO authenticated;

-- Revalidate merchant availability at dispatch time; reassign atomically or hold & alert Admin
DROP FUNCTION IF EXISTS public.admin_approve_and_dispatch_order(UUID, TEXT);
CREATE OR REPLACE FUNCTION public.admin_approve_and_dispatch_order(
  p_order_id UUID,
  p_notes TEXT DEFAULT 'Approved for merchant dispatch'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order RECORD;
  v_avail JSONB;
  v_target_merchant_id TEXT;
  v_target_label TEXT;
  v_prep INT := 25;
  v_reassigned BOOLEAN := FALSE;
  v_items JSONB;
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_area RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_old_comm RECORD;
  v_admin RECORD;
  v_owner_uid UUID;
  v_hold_reason TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status <> 'AWAITING_ADMIN_APPROVAL' THEN
    RAISE EXCEPTION 'ORDER_NOT_AWAITING_APPROVAL';
  END IF;
  IF v_order.payment_method = 'PREPAID' AND v_order.payment_status <> 'PAYMENT_VERIFIED' THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;

  v_target_merchant_id := v_order.merchant_id;
  v_target_label := v_order.merchant_display_label;
  v_avail := public.is_merchant_accepting_orders(v_target_merchant_id, NOW());

  -- If assigned merchant is currently closed/paused/unavailable, attempt intelligent reassignment
  IF NOT COALESCE((v_avail ->> 'is_available')::BOOLEAN, FALSE) THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'product_id', oi.product_id,
      'size', oi.size,
      'quantity', oi.quantity,
      'is_offer_bundle', oi.is_offer_bundle,
      'offer_id', oi.offer_id
    )), '[]'::jsonb) INTO v_items
    FROM public.order_items oi
    WHERE oi.order_id = p_order_id;

    SELECT * INTO v_area FROM public.delivery_areas WHERE id = v_order.area_id;
    v_lat := COALESCE((v_order.delivery_address_snapshot ->> 'lat')::DOUBLE PRECISION, v_area.center_lat, 33.6261);
    v_lng := COALESCE((v_order.delivery_address_snapshot ->> 'lng')::DOUBLE PRECISION, v_area.center_lng, 73.0714);

    v_res := public._select_best_merchant(v_order.area_id, v_lat, v_lng, v_items, v_order.applied_promo_code);

    IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
      v_hold_reason := COALESCE(v_avail ->> 'availability_reason', v_res ->> 'reason', 'NO_MERCHANT_AVAILABLE');
      UPDATE public.orders
      SET availability_hold_reason = v_hold_reason,
          availability_hold_at = NOW(),
          status_history = status_history || jsonb_build_array(
            jsonb_build_object('status', 'AVAILABILITY_HOLD', 'reason', v_hold_reason, 'at', NOW())
          ),
          updated_at = NOW()
      WHERE id = p_order_id;

      FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
      LOOP
        PERFORM public._emit_bfc_notification(
          v_admin.id, 'SUPER_ADMIN', 'ADMIN_ALERT', 'AVAILABILITY_HOLD', 'URGENT',
          'Dispatch Held — No Open Kitchen: ' || v_order.order_code,
          'Assigned kitchen is ' || REPLACE(v_hold_reason, '_', ' ') || ' and no alternate kitchen in ' || COALESCE(v_area.display_label, v_order.area_id) || ' is currently open.',
          p_order_id, NULL, v_order.merchant_id,
          jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code, 'hold_reason', v_hold_reason),
          'HOLD:' || p_order_id::TEXT
        );
      END LOOP;

      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
      VALUES (
        auth.uid(), 'SUPER_ADMIN', 'APPROVE_DISPATCH_AVAILABILITY_HOLD', 'orders', p_order_id::TEXT,
        jsonb_build_object('merchant_id', v_order.merchant_id, 'status', v_order.status),
        jsonb_build_object('availability_hold_reason', v_hold_reason, 'next_available_at', v_res -> 'next_available_at'),
        COALESCE(NULLIF(TRIM(p_notes), ''), 'No eligible open merchant at dispatch')
      );

      RETURN jsonb_build_object(
        'dispatched', FALSE,
        'reassigned', FALSE,
        'status', 'AWAITING_ADMIN_APPROVAL',
        'availability_hold_reason', v_hold_reason,
        'next_available_at', v_res -> 'next_available_at',
        'message', 'Order held: no open kitchen is currently available in this area.'
      );
    END IF;

    -- Reassign to the newly selected eligible merchant preserving retail total & payment state!
    v_winner := v_res -> 'winner';
    v_runner := v_res -> 'runner_up';
    v_target_merchant_id := v_winner ->> 'merchant_id';
    v_target_label := v_winner ->> 'public_display_label';
    v_prep := COALESCE((v_winner ->> 'avg_prep_minutes')::INT, 25);
    v_reassigned := TRUE;

    SELECT * INTO v_old_comm FROM public.commission_records WHERE order_id = p_order_id;

    UPDATE public.order_items
    SET merchant_id = v_target_merchant_id
    WHERE order_id = p_order_id;

    UPDATE public.payments
    SET merchant_id = v_target_merchant_id, updated_at = NOW()
    WHERE order_id = p_order_id;

    IF FOUND THEN
      UPDATE public.commission_records SET
        merchant_id = v_target_merchant_id,
        total_supply_cost_pkr = (v_winner ->> 'supply_total_pkr')::INT,
        gross_product_contribution_pkr = v_old_comm.retail_subtotal_pkr - (v_winner ->> 'supply_total_pkr')::INT,
        merchant_delivery_expense_pkr = (v_winner ->> 'delivery_expense_pkr')::INT,
        other_variable_cost_pkr = (v_winner ->> 'variable_cost_pkr')::INT,
        net_expected_contribution_pkr = (v_winner ->> 'net_contribution_pkr')::INT - COALESCE(v_order.loyalty_discount_pkr, 0),
        runner_up_merchant_id = CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
        runner_up_contribution_pkr = CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
        item_cost_breakdown = v_winner -> 'breakdown'
      WHERE order_id = p_order_id;
    END IF;
  END IF;

  UPDATE public.orders SET
    merchant_id = v_target_merchant_id,
    merchant_display_label = v_target_label,
    estimated_delivery_label = CASE WHEN v_reassigned THEN v_prep || '-' || (v_prep + 10) || ' min' ELSE estimated_delivery_label END,
    reassigned_from_merchant_id = CASE WHEN v_reassigned THEN v_order.merchant_id ELSE reassigned_from_merchant_id END,
    reassignment_reason = CASE WHEN v_reassigned THEN 'Previous kitchen unavailable (' || COALESCE(v_avail ->> 'availability_reason', 'CLOSED') || ')' ELSE reassignment_reason END,
    availability_hold_reason = NULL,
    availability_hold_at = NULL,
    status = 'PLACED',
    admin_approved_at = NOW(),
    admin_approved_by_uid = auth.uid(),
    status_history = status_history || jsonb_build_array(
      jsonb_build_object(
        'status', 'ADMIN_APPROVED_DISPATCHED',
        'merchant_id', v_target_merchant_id,
        'reassigned', v_reassigned,
        'by', 'SUPER_ADMIN',
        'at', NOW()
      )
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  -- NOW notify selected Merchant (URGENT order dispatch) and Customer
  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = v_target_merchant_id;
  IF v_owner_uid IS NOT NULL THEN
    PERFORM public._emit_bfc_notification(
      v_owner_uid, 'MERCHANT', 'NEW_DISPATCHED_ORDER', 'ORDER_DISPATCHED', 'URGENT',
      'New Approved Order: ' || v_order.order_code,
      v_order.item_count || ' items • Total Rs. ' || v_order.total_pkr || ' • ' || v_order.payment_method || ' • Tap to Accept',
      p_order_id, NULL, v_target_merchant_id,
      jsonb_build_object(
        'screen', 'MERCHANT_DASHBOARD',
        'order_id', p_order_id,
        'order_code', v_order.order_code,
        'merchant_id', v_target_merchant_id,
        'total_pkr', v_order.total_pkr
      ),
      'DISPATCH:' || p_order_id::TEXT || ':' || v_target_merchant_id
    );
  END IF;

  PERFORM public._emit_bfc_notification(
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_UPDATE', 'NORMAL',
    'Order Approved: #' || v_order.order_code,
    'Your order has been approved and sent to our partner kitchen.',
    p_order_id, NULL, NULL,
    jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
    NULL
  );

  IF v_reassigned THEN
    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'SYSTEM', 'REASSIGNMENT', 'HIGH',
        'Order Reassigned & Dispatched: ' || v_order.order_code,
        'Reassigned from ' || v_order.merchant_id || ' to ' || v_target_merchant_id || ' because original kitchen was unavailable.',
        p_order_id, NULL, v_target_merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
        'REASSIGN:' || p_order_id::TEXT || ':' || v_target_merchant_id
      );
    END LOOP;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN v_reassigned THEN 'REASSIGN_AND_DISPATCH_ORDER' ELSE 'APPROVE_DISPATCH_ORDER' END,
    'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'merchant_id', v_order.merchant_id, 'payment_status', v_order.payment_status),
    jsonb_build_object('status', 'PLACED', 'merchant_id', v_target_merchant_id, 'reassigned', v_reassigned),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Approved for dispatch')
  );

  RETURN jsonb_build_object(
    'dispatched', TRUE,
    'reassigned', v_reassigned,
    'status', 'PLACED',
    'merchant_id', v_target_merchant_id,
    'merchant_label', v_target_label,
    'old_merchant_id', CASE WHEN v_reassigned THEN v_order.merchant_id ELSE NULL END,
    'message', CASE
      WHEN v_reassigned THEN 'Original kitchen was closed. Order automatically reassigned and dispatched!'
      ELSE 'Order approved and dispatched to kitchen.'
    END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_approve_and_dispatch_order(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_approve_and_dispatch_order(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_order_action(
  p_order_id UUID,
  p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
  v_order RECORD;
  v_act TEXT := UPPER(TRIM(COALESCE(p_action, '')));
  v_next TEXT;
  v_allowed BOOLEAN := FALSE;
  v_restored_id UUID;
  v_admin RECORD;
  v_merchant_name TEXT;
BEGIN
  IF NOT public.is_super_admin() AND (public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL) THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.merchant_id <> v_merchant_id) THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.status IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL') THEN
    RAISE EXCEPTION 'ORDER_NOT_DISPATCHED_TO_MERCHANT';
  END IF;

  v_next := CASE v_act
    WHEN 'ACCEPT' THEN 'MERCHANT_ACCEPTED'
    WHEN 'START_PREPARING' THEN 'PREPARING'
    WHEN 'MARK_READY' THEN 'READY_FOR_PICKUP'
    WHEN 'REJECT' THEN 'REJECTED'
    ELSE NULL
  END;
  IF v_next IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;

  v_allowed := CASE
    WHEN v_act = 'ACCEPT' AND v_order.status = 'PLACED' THEN TRUE
    WHEN v_act = 'START_PREPARING' AND v_order.status IN ('PLACED', 'MERCHANT_ACCEPTED') THEN TRUE
    WHEN v_act = 'MARK_READY' AND v_order.status IN ('MERCHANT_ACCEPTED', 'PREPARING') THEN TRUE
    WHEN v_act = 'REJECT' AND v_order.status IN ('PLACED', 'MERCHANT_ACCEPTED', 'PREPARING') THEN TRUE
    ELSE FALSE
  END;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'INVALID_ORDER_TRANSITION: % -> %', v_order.status, v_next;
  END IF;

  UPDATE public.orders
  SET status = v_next,
      payment_status = CASE WHEN v_next = 'REJECTED' THEN 'CANCELLED' ELSE payment_status END,
      merchant_acknowledged_at = CASE
        WHEN v_act IN ('ACCEPT','START_PREPARING','REJECT') THEN COALESCE(merchant_acknowledged_at, NOW())
        ELSE merchant_acknowledged_at
      END,
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', v_next, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

  SELECT COALESCE(name, v_order.merchant_display_label) INTO v_merchant_name
  FROM public.merchants WHERE id = v_order.merchant_id;

  IF v_next = 'REJECTED' THEN
    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;
    UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;

    UPDATE public.loyalty_rewards
    SET status = CASE WHEN expires_at IS NOT NULL AND expires_at < NOW() THEN 'EXPIRED' ELSE 'AVAILABLE' END,
        redeemed_order_id = NULL,
        redeemed_at = NULL
    WHERE redeemed_order_id = p_order_id AND status IN ('RESERVED', 'REDEEMED')
    RETURNING id INTO v_restored_id;

    IF v_restored_id IS NOT NULL THEN
      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
      VALUES (
        auth.uid(), public.current_user_role(), 'RESTORE_LOYALTY_REWARD', 'loyalty_rewards', v_restored_id::TEXT,
        jsonb_build_object('order_id', p_order_id, 'trigger', 'MERCHANT_REJECTED'),
        'Restored reserved loyalty reward after merchant rejection'
      );
    END IF;

    PERFORM public._emit_bfc_notification(
      v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_REJECTED', 'HIGH',
      'Order Cancelled: #' || v_order.order_code,
      'Sorry, the assigned kitchen could not fulfill this order. Any reserved loyalty reward has been restored.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
      NULL
    );

    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'ADMIN_ALERT', 'ORDER_REJECTED', 'URGENT',
        'Merchant Rejected Order: ' || v_order.order_code,
        v_merchant_name || ' rejected ' || v_order.order_code || ' (Rs. ' || v_order.total_pkr || ', ' || v_order.payment_method || ').',
        p_order_id, NULL, v_order.merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
        'MERCH_REJECT:' || p_order_id::TEXT
      );
    END LOOP;
  ELSIF v_next = 'MERCHANT_ACCEPTED' THEN
    PERFORM public._emit_bfc_notification(
      v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'ORDER_ACCEPTED', 'NORMAL',
      'Kitchen Accepted #' || v_order.order_code,
      'Your meal is being prepared now.',
      p_order_id, NULL, NULL,
      jsonb_build_object('screen', 'ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
      NULL
    );

    FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'ORDER_UPDATE', 'ORDER_ACCEPTED', 'NORMAL',
        'Merchant Accepted: ' || v_order.order_code,
        v_merchant_name || ' accepted ' || v_order.order_code || '.',
        p_order_id, NULL, v_order.merchant_id,
        jsonb_build_object('screen', 'SUPER_ADMIN_ORDERS', 'order_id', p_order_id, 'order_code', v_order.order_code),
        'MERCH_ACCEPT:' || p_order_id::TEXT
      );
    END LOOP;
  END IF;

  IF v_next = 'READY_FOR_PICKUP' THEN
    RETURN public.dispatch_rider_offers(p_order_id, 1);
  END IF;

  RETURN jsonb_build_object('order_id', p_order_id, 'status', v_next);
END;
$$;
REVOKE ALL ON FUNCTION public.merchant_order_action(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_order_action(UUID, TEXT) TO authenticated;

-- ============================================================================
-- 9. ADMIN AVAILABILITY OVERVIEW & ENHANCED admin_list_merchants
-- ============================================================================

CREATE OR REPLACE FUNCTION public.admin_get_merchants_availability_overview()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      m.id AS merchant_id,
      m.name,
      m.status,
      m.accepting_orders,
      m.schedule_configured,
      m.paused_until,
      m.pause_reason,
      public.is_merchant_accepting_orders(m.id, NOW()) AS evaluation
    FROM public.merchants m
    ORDER BY m.name ASC
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_merchants_availability_overview() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_merchants_availability_overview() TO authenticated;

-- Enhance admin_list_merchants to include live PKT availability evaluation + fields
CREATE OR REPLACE FUNCTION public.admin_list_merchants(
  p_search TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_area_id TEXT DEFAULT NULL,
  p_limit INT DEFAULT 25,
  p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rows JSONB;
  v_search TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
  v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      m.id,
      m.name,
      m.public_display_label,
      COALESCE(m.owner_name, '') AS owner_name,
      m.description,
      m.address,
      m.lat,
      m.lng,
      m.max_delivery_radius_km,
      m.avg_prep_minutes,
      m.is_active,
      COALESCE((av.eval ->> 'is_available')::BOOLEAN, m.is_open_now) AS is_open_now,
      m.accepting_orders,
      m.schedule_configured,
      m.paused_until,
      COALESCE(m.pause_reason, '') AS pause_reason,
      COALESCE(av.eval ->> 'current_status', m.status) AS availability_status,
      COALESCE(av.eval ->> 'availability_reason', '') AS availability_reason,
      av.eval ->> 'next_open_at' AS next_open_at,
      av.eval ->> 'next_close_at' AS next_close_at,
      m.status,
      m.default_delivery_fee_pkr,
      m.commission_rate_bps,
      m.commission_notes,
      m.opening_time_label,
      m.closing_time_label,
      m.logo_url,
      m.cover_image_url,
      COALESCE(cfg.contact_phone, '') AS contact_phone,
      COALESCE(cfg.base_delivery_expense_pkr, 60) AS base_delivery_expense_pkr,
      COALESCE(cfg.extra_per_km_expense_pkr, 15) AS extra_per_km_expense_pkr,
      COALESCE(cfg.variable_ops_cost_pkr, 10) AS variable_ops_cost_pkr,
      COALESCE(
        (SELECT jsonb_agg(dam.area_id) FROM public.delivery_area_merchants dam WHERE dam.merchant_id = m.id AND dam.is_active = TRUE),
        '[]'::jsonb
      ) AS area_ids,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.merchant_id = m.id AND o.status IN ('PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY')) AS active_orders_count,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.merchant_id = m.id AND o.status = 'DELIVERED') AS delivered_orders_count,
      (SELECT COALESCE(SUM(o.subtotal_pkr), 0)::BIGINT FROM public.orders o WHERE o.merchant_id = m.id AND o.status = 'DELIVERED') AS total_gmv_pkr,
      (SELECT COALESCE(SUM(c.gross_product_contribution_pkr - c.bfc_promo_subsidy_pkr), 0)::BIGINT FROM public.commission_records c WHERE c.merchant_id = m.id AND c.status = 'FINALIZED') AS total_commission_pkr,
      (SELECT COALESCE(SUM(GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)), 0)::BIGINT
       FROM public.commission_records c
       JOIN public.payments p ON p.order_id = c.order_id
       WHERE c.merchant_id = m.id AND c.status = 'FINALIZED' AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED')) AS outstanding_settlement_pkr,
      (SELECT COUNT(*)::INT FROM public.complaints cp WHERE cp.merchant_id = m.id AND cp.status IN ('OPEN','IN_REVIEW','ESCALATED')) AS open_complaints_count,
      (SELECT p.email FROM public.profiles p WHERE p.merchant_id = m.id AND p.role = 'MERCHANT' LIMIT 1) AS owner_email
    FROM public.merchants m
    LEFT JOIN public.merchant_private_configs cfg ON cfg.merchant_id = m.id
    CROSS JOIN LATERAL (SELECT public.is_merchant_accepting_orders(m.id, NOW()) AS eval) av
    WHERE (v_status IS NULL OR v_status = 'ALL' OR m.status = v_status)
      AND (
        v_search IS NULL
        OR m.name ILIKE '%' || v_search || '%'
        OR m.public_display_label ILIKE '%' || v_search || '%'
        OR COALESCE(m.owner_name, '') ILIKE '%' || v_search || '%'
        OR COALESCE(cfg.contact_phone, '') ILIKE '%' || v_search || '%'
      )
      AND (
        v_area IS NULL OR v_area = 'ALL'
        OR EXISTS (
          SELECT 1 FROM public.delivery_area_merchants dam
          WHERE dam.merchant_id = m.id AND dam.area_id = v_area AND dam.is_active = TRUE
        )
      )
    ORDER BY m.created_at DESC, m.name ASC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_merchants(TEXT, TEXT, TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchants(TEXT, TEXT, TEXT, INT, INT) TO authenticated;
