-- Merchant new-order bell alarm controls.
-- Live kitchen orders arrive as status PLACED. PENDING is accepted as an alias
-- so a webhook or older writer still rings the assigned kitchen.

CREATE TABLE IF NOT EXISTS public.alarm_settings (
  id TEXT PRIMARY KEY DEFAULT 'global',
  is_alarm_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  sound_key TEXT NOT NULL DEFAULT 'order_bell'
    CHECK (sound_key IN ('order_bell', 'urgent_chime', 'kitchen_gong')),
  loop_until_accepted BOOLEAN NOT NULL DEFAULT TRUE,
  max_ring_seconds INT NOT NULL DEFAULT 60
    CHECK (max_ring_seconds BETWEEN 15 AND 120),
  override_silent_mode BOOLEAN NOT NULL DEFAULT TRUE,
  updated_by UUID REFERENCES auth.users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.merchant_devices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  fcm_token TEXT NOT NULL UNIQUE,
  platform TEXT CHECK (platform IN ('android', 'ios')),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_merchant_devices_merchant_active
  ON public.merchant_devices (merchant_id, is_active);

INSERT INTO public.alarm_settings (id)
VALUES ('global')
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.alarm_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_devices ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS alarm_settings_select ON public.alarm_settings;
CREATE POLICY alarm_settings_select ON public.alarm_settings
  FOR SELECT TO authenticated
  USING (
    public.is_super_admin()
    OR id = 'global'
    OR id = public.current_merchant_id()
  );

DROP POLICY IF EXISTS alarm_settings_admin_write ON public.alarm_settings;
CREATE POLICY alarm_settings_admin_write ON public.alarm_settings
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

DROP POLICY IF EXISTS merchant_devices_select ON public.merchant_devices;
CREATE POLICY merchant_devices_select ON public.merchant_devices
  FOR SELECT TO authenticated
  USING (
    public.is_super_admin()
    OR (
      merchant_id = public.current_merchant_id()
      AND user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS merchant_devices_admin_write ON public.merchant_devices;
CREATE POLICY merchant_devices_admin_write ON public.merchant_devices
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

CREATE OR REPLACE FUNCTION public.alarm_settings_scope_ok()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.id <> 'global' AND NOT EXISTS (
    SELECT 1 FROM public.merchants WHERE id = NEW.id
  ) THEN
    RAISE EXCEPTION 'UNKNOWN_MERCHANT';
  END IF;
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_alarm_settings_scope ON public.alarm_settings;
CREATE TRIGGER trg_alarm_settings_scope
  BEFORE INSERT OR UPDATE ON public.alarm_settings
  FOR EACH ROW EXECUTE FUNCTION public.alarm_settings_scope_ok();

CREATE OR REPLACE FUNCTION public.effective_alarm_settings(p_merchant_id TEXT)
RETURNS public.alarm_settings
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_row public.alarm_settings;
BEGIN
  SELECT * INTO v_row
  FROM public.alarm_settings
  WHERE id = NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');

  IF NOT FOUND THEN
    SELECT * INTO v_row
    FROM public.alarm_settings
    WHERE id = 'global';
  END IF;

  IF NOT FOUND THEN
    v_row.id := 'global';
    v_row.is_alarm_enabled := TRUE;
    v_row.sound_key := 'order_bell';
    v_row.loop_until_accepted := TRUE;
    v_row.max_ring_seconds := 60;
    v_row.override_silent_mode := TRUE;
    v_row.updated_at := NOW();
  END IF;

  RETURN v_row;
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_effective_alarm_settings()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
  v_row public.alarm_settings := public.effective_alarm_settings(v_merchant);
BEGIN
  RETURN jsonb_build_object(
    'id', v_row.id,
    'merchant_id', v_merchant,
    'is_alarm_enabled', v_row.is_alarm_enabled,
    'sound_key', v_row.sound_key,
    'loop_until_accepted', v_row.loop_until_accepted,
    'max_ring_seconds', v_row.max_ring_seconds,
    'override_silent_mode', v_row.override_silent_mode
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_alarm_settings(
  p_id TEXT,
  p_is_alarm_enabled BOOLEAN,
  p_sound_key TEXT,
  p_loop_until_accepted BOOLEAN,
  p_max_ring_seconds INT,
  p_override_silent_mode BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := COALESCE(NULLIF(TRIM(p_id), ''), 'global');
  v_sound TEXT := COALESCE(NULLIF(TRIM(p_sound_key), ''), 'order_bell');
  v_seconds INT := COALESCE(p_max_ring_seconds, 60);
  v_row public.alarm_settings;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_sound NOT IN ('order_bell', 'urgent_chime', 'kitchen_gong') THEN
    RAISE EXCEPTION 'INVALID_SOUND_KEY';
  END IF;
  IF v_seconds < 15 OR v_seconds > 120 THEN
    RAISE EXCEPTION 'INVALID_RING_SECONDS';
  END IF;
  IF v_id <> 'global' AND NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = v_id) THEN
    RAISE EXCEPTION 'UNKNOWN_MERCHANT';
  END IF;

  INSERT INTO public.alarm_settings (
    id, is_alarm_enabled, sound_key, loop_until_accepted,
    max_ring_seconds, override_silent_mode, updated_by, updated_at
  ) VALUES (
    v_id,
    COALESCE(p_is_alarm_enabled, TRUE),
    v_sound,
    COALESCE(p_loop_until_accepted, TRUE),
    v_seconds,
    COALESCE(p_override_silent_mode, TRUE),
    auth.uid(),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    is_alarm_enabled = EXCLUDED.is_alarm_enabled,
    sound_key = EXCLUDED.sound_key,
    loop_until_accepted = EXCLUDED.loop_until_accepted,
    max_ring_seconds = EXCLUDED.max_ring_seconds,
    override_silent_mode = EXCLUDED.override_silent_mode,
    updated_by = EXCLUDED.updated_by,
    updated_at = NOW()
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'is_alarm_enabled', v_row.is_alarm_enabled,
    'sound_key', v_row.sound_key,
    'loop_until_accepted', v_row.loop_until_accepted,
    'max_ring_seconds', v_row.max_ring_seconds,
    'override_silent_mode', v_row.override_silent_mode,
    'updated_at', v_row.updated_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_clear_merchant_alarm_override(p_merchant_id TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF NULLIF(TRIM(COALESCE(p_merchant_id, '')), '') IS NULL OR p_merchant_id = 'global' THEN
    RAISE EXCEPTION 'MERCHANT_REQUIRED';
  END IF;
  DELETE FROM public.alarm_settings WHERE id = p_merchant_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_register_fcm_token(
  p_fcm_token TEXT,
  p_platform TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
  v_token TEXT := TRIM(COALESCE(p_fcm_token, ''));
  v_platform TEXT := LOWER(TRIM(COALESCE(p_platform, '')));
  v_id UUID;
BEGIN
  IF LENGTH(v_token) < 20 THEN
    RAISE EXCEPTION 'INVALID_FCM_TOKEN';
  END IF;
  IF v_platform NOT IN ('android', 'ios') THEN
    RAISE EXCEPTION 'INVALID_PLATFORM';
  END IF;

  INSERT INTO public.merchant_devices (
    merchant_id, user_id, fcm_token, platform, is_active, last_seen_at
  ) VALUES (
    v_merchant, auth.uid(), v_token, v_platform, TRUE, NOW()
  )
  ON CONFLICT (fcm_token) DO UPDATE SET
    merchant_id = EXCLUDED.merchant_id,
    user_id = EXCLUDED.user_id,
    platform = EXCLUDED.platform,
    is_active = TRUE,
    last_seen_at = NOW()
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'id', v_id,
    'merchant_id', v_merchant,
    'platform', v_platform,
    'is_active', TRUE
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_merchant_devices(p_merchant_id TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', d.id,
      'merchant_id', d.merchant_id,
      'platform', d.platform,
      'is_active', d.is_active,
      'last_seen_at', d.last_seen_at,
      'token_hint', RIGHT(d.fcm_token, 8)
    ) ORDER BY d.last_seen_at DESC)
    FROM public.merchant_devices d
    WHERE p_merchant_id IS NULL
       OR TRIM(p_merchant_id) = ''
       OR d.merchant_id = p_merchant_id
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_merchant_device_active(
  p_device_id UUID,
  p_is_active BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  UPDATE public.merchant_devices
  SET is_active = COALESCE(p_is_active, FALSE),
      last_seen_at = NOW()
  WHERE id = p_device_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'DEVICE_NOT_FOUND';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_alarm_control_snapshot(p_merchant_id TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_scope TEXT := COALESCE(NULLIF(TRIM(p_merchant_id), ''), 'global');
  v_effective public.alarm_settings;
  v_override public.alarm_settings;
  v_has_override BOOLEAN := FALSE;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  v_effective := public.effective_alarm_settings(
    CASE WHEN v_scope = 'global' THEN NULL ELSE v_scope END
  );

  IF v_scope <> 'global' THEN
    SELECT * INTO v_override FROM public.alarm_settings WHERE id = v_scope;
    v_has_override := FOUND;
  END IF;

  RETURN jsonb_build_object(
    'scope', v_scope,
    'has_override', v_has_override,
    'settings', jsonb_build_object(
      'id', CASE WHEN v_has_override THEN v_override.id ELSE 'global' END,
      'is_alarm_enabled', CASE WHEN v_has_override THEN v_override.is_alarm_enabled ELSE v_effective.is_alarm_enabled END,
      'sound_key', CASE WHEN v_has_override THEN v_override.sound_key ELSE v_effective.sound_key END,
      'loop_until_accepted', CASE WHEN v_has_override THEN v_override.loop_until_accepted ELSE v_effective.loop_until_accepted END,
      'max_ring_seconds', CASE WHEN v_has_override THEN v_override.max_ring_seconds ELSE v_effective.max_ring_seconds END,
      'override_silent_mode', CASE WHEN v_has_override THEN v_override.override_silent_mode ELSE v_effective.override_silent_mode END
    ),
    'effective', jsonb_build_object(
      'is_alarm_enabled', v_effective.is_alarm_enabled,
      'sound_key', v_effective.sound_key,
      'loop_until_accepted', v_effective.loop_until_accepted,
      'max_ring_seconds', v_effective.max_ring_seconds,
      'override_silent_mode', v_effective.override_silent_mode
    ),
    'devices', public.admin_list_merchant_devices(
      CASE WHEN v_scope = 'global' THEN NULL ELSE v_scope END
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.effective_alarm_settings(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_effective_alarm_settings() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_alarm_settings(TEXT, BOOLEAN, TEXT, BOOLEAN, INT, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_clear_merchant_alarm_override(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_register_fcm_token(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_list_merchant_devices(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_merchant_device_active(UUID, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_alarm_control_snapshot(TEXT) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.merchant_effective_alarm_settings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_register_fcm_token(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_alarm_settings(TEXT, BOOLEAN, TEXT, BOOLEAN, INT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_clear_merchant_alarm_override(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_devices(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_device_active(UUID, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_alarm_control_snapshot(TEXT) TO authenticated;

GRANT SELECT ON public.alarm_settings TO authenticated;
GRANT SELECT ON public.merchant_devices TO authenticated;
