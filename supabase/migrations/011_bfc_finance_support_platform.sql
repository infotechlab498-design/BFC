-- ============================================================================
-- BFC (BFCpak.com) — Migration 011: Finance, Support & Platform (Phases E-G)
-- Run AFTER 010_bfc_orders_riders.sql in Supabase SQL Editor.
-- Purely additive / idempotent — reuses all existing BFC tables.
-- ============================================================================

-- ============================================================================
-- PHASE E: FINANCE, COD RECONCILIATION, SETTLEMENTS & EXPENSES
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.operational_expenses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  category TEXT NOT NULL CHECK (category IN ('MARKETING','OPS','INFRA','REFUND','PACKAGING','OTHER')),
  title TEXT NOT NULL CHECK (char_length(title) BETWEEN 2 AND 160),
  amount_pkr INT NOT NULL CHECK (amount_pkr >= 0),
  expense_date DATE NOT NULL DEFAULT CURRENT_DATE,
  reference_id TEXT,
  notes TEXT NOT NULL DEFAULT '',
  created_by_uid UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.operational_expenses ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "admin_manage_expenses" ON public.operational_expenses;
CREATE POLICY "admin_manage_expenses" ON public.operational_expenses
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE TABLE IF NOT EXISTS public.merchant_settlements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE RESTRICT,
  period_label TEXT NOT NULL,
  gross_supply_pkr BIGINT NOT NULL DEFAULT 0,
  promo_share_pkr BIGINT NOT NULL DEFAULT 0,
  net_payout_pkr BIGINT NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','PAID')),
  payment_reference TEXT,
  notes TEXT NOT NULL DEFAULT '',
  created_by_uid UUID REFERENCES auth.users(id),
  approved_at TIMESTAMPTZ,
  paid_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.merchant_settlements ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "admin_manage_settlements" ON public.merchant_settlements;
CREATE POLICY "admin_manage_settlements" ON public.merchant_settlements
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());
DROP POLICY IF EXISTS "merchant_read_own_settlements" ON public.merchant_settlements;
CREATE POLICY "merchant_read_own_settlements" ON public.merchant_settlements
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid() AND p.role = 'MERCHANT' AND p.merchant_id = merchant_settlements.merchant_id
    )
  );

CREATE OR REPLACE FUNCTION public.admin_get_finance_summary(
  p_start TIMESTAMPTZ,
  p_end TIMESTAMPTZ
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_gmv BIGINT;
  v_supply BIGINT;
  v_gross_contrib BIGINT;
  v_delivery_rev BIGINT;
  v_delivery_exp BIGINT;
  v_bfc_promo BIGINT;
  v_merchant_promo BIGINT;
  v_other_var BIGINT;
  v_op_expenses BIGINT;
  v_cod_expected BIGINT;
  v_cod_held BIGINT;
  v_cod_settled BIGINT;
  v_cod_disputed BIGINT;
  v_pending_settlements BIGINT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT
    COALESCE(SUM(retail_subtotal_pkr), 0)::BIGINT,
    COALESCE(SUM(total_supply_cost_pkr), 0)::BIGINT,
    COALESCE(SUM(gross_product_contribution_pkr), 0)::BIGINT,
    COALESCE(SUM(delivery_fee_collected_pkr), 0)::BIGINT,
    COALESCE(SUM(merchant_delivery_expense_pkr), 0)::BIGINT,
    COALESCE(SUM(bfc_promo_subsidy_pkr), 0)::BIGINT,
    COALESCE(SUM(merchant_promo_share_pkr), 0)::BIGINT,
    COALESCE(SUM(other_variable_cost_pkr), 0)::BIGINT
  INTO
    v_gmv, v_supply, v_gross_contrib, v_delivery_rev,
    v_delivery_exp, v_bfc_promo, v_merchant_promo, v_other_var
  FROM public.commission_records
  WHERE status = 'FINALIZED'
    AND COALESCE(finalized_at, created_at) BETWEEN p_start AND p_end;

  SELECT COALESCE(SUM(amount_pkr), 0)::BIGINT INTO v_op_expenses
  FROM public.operational_expenses
  WHERE expense_date BETWEEN (p_start AT TIME ZONE 'Asia/Karachi')::DATE AND (p_end AT TIME ZONE 'Asia/Karachi')::DATE;

  SELECT
    COALESCE(SUM(CASE WHEN status <> 'CANCELLED' THEN amount_expected_pkr ELSE 0 END), 0)::BIGINT,
    COALESCE(SUM(CASE WHEN status = 'COLLECTED_BY_RIDER' THEN amount_collected_pkr ELSE 0 END), 0)::BIGINT,
    COALESCE(SUM(CASE WHEN status = 'SETTLED_WITH_MERCHANT' THEN amount_collected_pkr ELSE 0 END), 0)::BIGINT,
    COALESCE(SUM(CASE WHEN status = 'DISPUTED' THEN amount_expected_pkr ELSE 0 END), 0)::BIGINT
  INTO v_cod_expected, v_cod_held, v_cod_settled, v_cod_disputed
  FROM public.payments
  WHERE created_at BETWEEN p_start AND p_end;

  SELECT COALESCE(SUM(c.total_supply_cost_pkr - c.merchant_promo_share_pkr), 0)::BIGINT
  INTO v_pending_settlements
  FROM public.commission_records c
  LEFT JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.status = 'FINALIZED' AND COALESCE(p.status, 'PENDING') <> 'SETTLED_WITH_MERCHANT';

  RETURN jsonb_build_object(
    'gmv_pkr', v_gmv,
    'total_supply_cost_pkr', v_supply,
    'gross_product_contribution_pkr', v_gross_contrib,
    'delivery_revenue_pkr', v_delivery_rev,
    'delivery_expense_pkr', v_delivery_exp,
    'bfc_promo_subsidy_pkr', v_bfc_promo,
    'merchant_promo_share_pkr', v_merchant_promo,
    'other_variable_cost_pkr', v_other_var,
    'operational_expenses_pkr', v_op_expenses,
    'net_bfc_profit_pkr', (v_gross_contrib + v_delivery_rev - v_delivery_exp - v_bfc_promo - v_other_var - v_op_expenses),
    'cod_expected_pkr', v_cod_expected,
    'cod_held_by_riders_pkr', v_cod_held,
    'cod_settled_pkr', v_cod_settled,
    'cod_disputed_pkr', v_cod_disputed,
    'outstanding_settlements_pkr', v_pending_settlements
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_finance_summary(TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_finance_summary(TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_cod_payments(
  p_status TEXT DEFAULT NULL,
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
  v_rows JSONB;
  v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 150);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      p.id, p.order_id, p.order_code,
      COALESCE(m.name, p.merchant_id) AS merchant_name,
      COALESCE(r.full_name, 'Unassigned') AS rider_name,
      p.amount_expected_pkr, p.amount_collected_pkr, p.status,
      to_char(p.updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS updated_label
    FROM public.payments p
    LEFT JOIN public.merchants m ON m.id = p.merchant_id
    LEFT JOIN public.riders r ON r.id = p.rider_id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR p.status = v_status)
    ORDER BY p.updated_at DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_cod_payments(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_cod_payments(TEXT, INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_reconcile_cod_payment(
  p_payment_id UUID,
  p_status TEXT,
  p_amount_collected_pkr INT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT := UPPER(TRIM(COALESCE(p_status, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_pay RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT','DISPUTED') THEN RAISE EXCEPTION 'INVALID_PAYMENT_STATUS'; END IF;
  IF p_amount_collected_pkr < 0 THEN RAISE EXCEPTION 'INVALID_PRICE'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_NOT_FOUND'; END IF;

  UPDATE public.payments SET
    status = v_target,
    amount_collected_pkr = p_amount_collected_pkr,
    collected_at = CASE WHEN v_target IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT') THEN COALESCE(collected_at, NOW()) ELSE collected_at END,
    settled_at = CASE WHEN v_target = 'SETTLED_WITH_MERCHANT' THEN NOW() ELSE settled_at END,
    updated_at = NOW()
  WHERE id = p_payment_id;

  UPDATE public.orders SET
    payment_status = CASE WHEN v_target = 'SETTLED_WITH_MERCHANT' THEN 'SETTLED' WHEN v_target = 'COLLECTED_BY_RIDER' THEN 'COLLECTED' ELSE payment_status END,
    updated_at = NOW()
  WHERE id = v_pay.order_id;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'RECONCILE_COD_' || v_target, 'payments', p_payment_id::TEXT,
    jsonb_build_object('status', v_pay.status, 'collected', v_pay.amount_collected_pkr),
    jsonb_build_object('status', v_target, 'collected', p_amount_collected_pkr),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reconcile_cod_payment(UUID, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reconcile_cod_payment(UUID, TEXT, INT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_settlements(
  p_status TEXT DEFAULT NULL,
  p_limit INT DEFAULT 40,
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
  v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      s.id, s.merchant_id, COALESCE(m.name, s.merchant_id) AS merchant_name,
      s.period_label, s.gross_supply_pkr, s.promo_share_pkr, s.net_payout_pkr,
      s.status, COALESCE(s.payment_reference, '') AS payment_reference, s.notes,
      to_char(s.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label,
      COALESCE(to_char(s.paid_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI'), '') AS paid_label
    FROM public.merchant_settlements s
    LEFT JOIN public.merchants m ON m.id = s.merchant_id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR s.status = v_status)
    ORDER BY s.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 150) OFFSET GREATEST(COALESCE(p_offset, 0), 0)
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_settlements(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_settlements(TEXT, INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_create_merchant_settlement(
  p_merchant_id TEXT,
  p_period_label TEXT,
  p_notes TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_gross BIGINT;
  v_promo BIGINT;
  v_net BIGINT;
  v_id UUID;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  SELECT
    COALESCE(SUM(c.total_supply_cost_pkr), 0)::BIGINT,
    COALESCE(SUM(c.merchant_promo_share_pkr), 0)::BIGINT
  INTO v_gross, v_promo
  FROM public.commission_records c
  LEFT JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.merchant_id = p_merchant_id
    AND c.status = 'FINALIZED'
    AND COALESCE(p.status, 'PENDING') <> 'SETTLED_WITH_MERCHANT';

  v_net := GREATEST(v_gross - v_promo, 0);
  IF v_net = 0 THEN
    RAISE EXCEPTION 'NO_UNSETTLED_BALANCE';
  END IF;

  INSERT INTO public.merchant_settlements (merchant_id, period_label, gross_supply_pkr, promo_share_pkr, net_payout_pkr, status, notes, created_by_uid)
  VALUES (p_merchant_id, COALESCE(NULLIF(TRIM(p_period_label), ''), 'Settlement Batch'), v_gross, v_promo, v_net, 'PENDING', COALESCE(TRIM(p_notes), ''), auth.uid())
  RETURNING id INTO v_id;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'CREATE_SETTLEMENT', 'merchant_settlements', v_id::TEXT, jsonb_build_object('merchant_id', p_merchant_id, 'net_payout_pkr', v_net), COALESCE(TRIM(p_notes), 'Settlement created'));

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_create_merchant_settlement(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_merchant_settlement(TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_settlement_status(
  p_settlement_id UUID,
  p_status TEXT,
  p_payment_reference TEXT DEFAULT '',
  p_notes TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT := UPPER(TRIM(COALESCE(p_status, '')));
  v_s RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN ('APPROVED','PAID') THEN RAISE EXCEPTION 'INVALID_SETTLEMENT_STATUS'; END IF;

  SELECT * INTO v_s FROM public.merchant_settlements WHERE id = p_settlement_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'SETTLEMENT_NOT_FOUND'; END IF;

  UPDATE public.merchant_settlements SET
    status = v_target,
    payment_reference = COALESCE(NULLIF(TRIM(p_payment_reference), ''), payment_reference),
    notes = CASE WHEN TRIM(COALESCE(p_notes, '')) <> '' THEN TRIM(p_notes) ELSE notes END,
    approved_at = CASE WHEN v_target = 'APPROVED' THEN COALESCE(approved_at, NOW()) ELSE approved_at END,
    paid_at = CASE WHEN v_target = 'PAID' THEN NOW() ELSE paid_at END,
    updated_at = NOW()
  WHERE id = p_settlement_id;

  IF v_target = 'PAID' THEN
    UPDATE public.payments p SET
      status = 'SETTLED_WITH_MERCHANT',
      settled_at = NOW(),
      updated_at = NOW()
    FROM public.commission_records c
    WHERE p.order_id = c.order_id
      AND c.merchant_id = v_s.merchant_id
      AND c.status = 'FINALIZED'
      AND p.status <> 'SETTLED_WITH_MERCHANT';

    UPDATE public.orders o SET payment_status = 'SETTLED', updated_at = NOW()
    FROM public.commission_records c
    WHERE o.id = c.order_id
      AND c.merchant_id = v_s.merchant_id
      AND c.status = 'FINALIZED'
      AND o.payment_status <> 'SETTLED';
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'SETTLEMENT_' || v_target, 'merchant_settlements', p_settlement_id::TEXT, jsonb_build_object('status', v_target, 'ref', p_payment_reference), COALESCE(NULLIF(TRIM(p_notes), ''), 'Settlement status updated'));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_settlement_status(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_settlement_status(UUID, TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_expenses(
  p_limit INT DEFAULT 50,
  p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT id, category, title, amount_pkr, expense_date::TEXT AS expense_date,
           COALESCE(reference_id, '') AS reference_id, notes
    FROM public.operational_expenses
    ORDER BY expense_date DESC, created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 150) OFFSET GREATEST(COALESCE(p_offset, 0), 0)
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_expenses(INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_expenses(INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_add_expense(
  p_category TEXT,
  p_title TEXT,
  p_amount_pkr INT,
  p_expense_date DATE DEFAULT CURRENT_DATE,
  p_reference_id TEXT DEFAULT '',
  p_notes TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_id UUID;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF p_amount_pkr < 0 THEN RAISE EXCEPTION 'INVALID_PRICE'; END IF;
  INSERT INTO public.operational_expenses (category, title, amount_pkr, expense_date, reference_id, notes, created_by_uid)
  VALUES (UPPER(TRIM(p_category)), TRIM(p_title), p_amount_pkr, COALESCE(p_expense_date, CURRENT_DATE), NULLIF(TRIM(p_reference_id), ''), COALESCE(TRIM(p_notes), ''), auth.uid())
  RETURNING id INTO v_id;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'ADD_EXPENSE', 'operational_expenses', v_id::TEXT, jsonb_build_object('category', p_category, 'amount_pkr', p_amount_pkr), TRIM(p_title));

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_add_expense(TEXT, TEXT, INT, DATE, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_add_expense(TEXT, TEXT, INT, DATE, TEXT, TEXT) TO authenticated;

-- ============================================================================
-- PHASE F: CUSTOMERS, COMPLAINTS & MONITORED SUPPORT INBOX
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.support_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  thread_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sender_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sender_role TEXT NOT NULL CHECK (sender_role IN ('CUSTOMER','MERCHANT','RIDER','SUPER_ADMIN')),
  order_code TEXT,
  body TEXT NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000),
  is_flagged_intent BOOLEAN NOT NULL DEFAULT FALSE,
  is_read_by_admin BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_support_messages_thread ON public.support_messages(thread_uid, created_at ASC);
ALTER TABLE public.support_messages ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "support_read_own_or_admin" ON public.support_messages;
CREATE POLICY "support_read_own_or_admin" ON public.support_messages
  FOR SELECT USING (thread_uid = auth.uid() OR public.is_super_admin());
DROP POLICY IF EXISTS "support_insert_own_or_admin" ON public.support_messages;
CREATE POLICY "support_insert_own_or_admin" ON public.support_messages
  FOR INSERT WITH CHECK ((thread_uid = auth.uid() AND sender_uid = auth.uid()) OR public.is_super_admin());

CREATE OR REPLACE FUNCTION public.admin_list_customers(
  p_search TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_limit INT DEFAULT 40,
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
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      p.id AS uid, p.full_name, COALESCE(p.email, '') AS email,
      COALESCE(p.phone, '') AS phone, p.status,
      (SELECT COUNT(*)::INT FROM public.orders o WHERE o.customer_id = p.id) AS orders_count,
      (SELECT COALESCE(SUM(o.total_pkr), 0)::BIGINT FROM public.orders o WHERE o.customer_id = p.id AND o.status = 'DELIVERED') AS total_spend_pkr,
      (SELECT COUNT(*)::INT FROM public.addresses a WHERE a.customer_id = p.id) AS addresses_count,
      to_char(p.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD') AS joined_label
    FROM public.profiles p
    WHERE p.role = 'CUSTOMER'
      AND (v_status IS NULL OR v_status = 'ALL' OR p.status = v_status)
      AND (
        v_search IS NULL
        OR p.full_name ILIKE '%' || v_search || '%'
        OR COALESCE(p.email, '') ILIKE '%' || v_search || '%'
        OR COALESCE(p.phone, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY p.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 150) OFFSET GREATEST(COALESCE(p_offset, 0), 0)
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_customers(TEXT, TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_customers(TEXT, TEXT, INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_customer_status(
  p_customer_uid UUID,
  p_status TEXT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target TEXT := UPPER(TRIM(COALESCE(p_status, '')));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN ('ACTIVE','SUSPENDED') THEN RAISE EXCEPTION 'INVALID_STATUS'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  UPDATE public.profiles SET status = v_target, updated_at = NOW() WHERE id = p_customer_uid AND role = 'CUSTOMER';
  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'SET_CUSTOMER_STATUS_' || v_target, 'profiles', p_customer_uid::TEXT, jsonb_build_object('status', v_target), v_reason);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_customer_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_customer_status(UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_complaints(
  p_status TEXT DEFAULT NULL,
  p_limit INT DEFAULT 40,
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
  v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      c.id, COALESCE(c.order_code, 'General') AS order_code,
      c.subject, COALESCE(c.description, '') AS description,
      c.severity, c.status, COALESCE(c.resolution_notes, '') AS resolution_notes,
      COALESCE(m.name, '') AS merchant_name,
      to_char(c.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.complaints c
    LEFT JOIN public.merchants m ON m.id = c.merchant_id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR c.status = v_status)
    ORDER BY c.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 150) OFFSET GREATEST(COALESCE(p_offset, 0), 0)
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_complaints(TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_complaints(TEXT, INT, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_complaint(
  p_complaint_id UUID,
  p_status TEXT,
  p_resolution_notes TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_target TEXT := UPPER(TRIM(COALESCE(p_status, '')));
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN ('OPEN','IN_REVIEW','ESCALATED','RESOLVED','CLOSED') THEN RAISE EXCEPTION 'INVALID_STATUS'; END IF;
  UPDATE public.complaints SET
    status = v_target,
    resolution_notes = NULLIF(TRIM(p_resolution_notes), ''),
    updated_at = NOW()
  WHERE id = p_complaint_id;
  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'UPDATE_COMPLAINT_' || v_target, 'complaints', p_complaint_id::TEXT, jsonb_build_object('status', v_target), TRIM(COALESCE(p_resolution_notes, '')));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_complaint(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_complaint(UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_support_threads(p_limit INT DEFAULT 40)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT DISTINCT ON (sm.thread_uid)
      sm.thread_uid,
      COALESCE(p.full_name, 'User') AS user_name,
      COALESCE(p.email, '') AS user_email,
      COALESCE(p.role, 'CUSTOMER') AS user_role,
      sm.body AS last_message,
      (SELECT COUNT(*)::INT FROM public.support_messages u WHERE u.thread_uid = sm.thread_uid AND u.is_read_by_admin = FALSE AND u.sender_role <> 'SUPER_ADMIN') AS unread_count,
      EXISTS(SELECT 1 FROM public.support_messages f WHERE f.thread_uid = sm.thread_uid AND f.is_flagged_intent = TRUE) AS has_flag,
      to_char(sm.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS last_at
    FROM public.support_messages sm
    LEFT JOIN public.profiles p ON p.id = sm.thread_uid
    ORDER BY sm.thread_uid, sm.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 100)
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_support_threads(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_support_threads(INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_support_messages(p_thread_uid UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  UPDATE public.support_messages SET is_read_by_admin = TRUE
  WHERE thread_uid = p_thread_uid AND is_read_by_admin = FALSE AND sender_role <> 'SUPER_ADMIN';

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT id, thread_uid, sender_role, COALESCE(order_code, '') AS order_code, body, is_flagged_intent,
           to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS sent_at
    FROM public.support_messages
    WHERE thread_uid = p_thread_uid
    ORDER BY created_at ASC
    LIMIT 100
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_support_messages(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_support_messages(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_send_support_reply(
  p_thread_uid UUID,
  p_body TEXT,
  p_order_code TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(TRIM(COALESCE(p_body, ''))) < 1 THEN RAISE EXCEPTION 'EMPTY_MESSAGE'; END IF;
  INSERT INTO public.support_messages (thread_uid, sender_uid, sender_role, order_code, body, is_read_by_admin)
  VALUES (p_thread_uid, auth.uid(), 'SUPER_ADMIN', NULLIF(TRIM(p_order_code), ''), TRIM(p_body), TRUE);

  INSERT INTO public.notifications (recipient_uid, role, type, title, body)
  VALUES (p_thread_uid, 'CUSTOMER', 'SYSTEM', 'Support Reply', LEFT(TRIM(p_body), 140));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_send_support_reply(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_send_support_reply(UUID, TEXT, TEXT) TO authenticated;

-- ============================================================================
-- PHASE G: DELIVERY AREAS, OFFERS, REPORTS & PLATFORM SETTINGS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.admin_list_delivery_areas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      da.id, da.city, da.name, da.display_label, da.center_lat, da.center_lng,
      da.radius_km, da.delivery_fee_pkr, da.free_delivery_threshold_pkr,
      da.min_order_pkr, da.is_active, da.sort_order,
      (SELECT COUNT(*)::INT FROM public.delivery_area_merchants dam WHERE dam.area_id = da.id AND dam.is_active = TRUE) AS merchants_count
    FROM public.delivery_areas da
    ORDER BY da.sort_order ASC, da.name ASC
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_delivery_areas() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_delivery_areas() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_delivery_area(
  p_id TEXT,
  p_city TEXT,
  p_name TEXT,
  p_display_label TEXT,
  p_center_lat DOUBLE PRECISION,
  p_center_lng DOUBLE PRECISION,
  p_radius_km DOUBLE PRECISION,
  p_delivery_fee_pkr INT,
  p_free_threshold_pkr INT,
  p_min_order_pkr INT,
  p_is_active BOOLEAN,
  p_sort_order INT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_id, '')), '[^a-zA-Z0-9_]+', '_', 'g'));
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF p_center_lat NOT BETWEEN -90 AND 90 OR p_center_lng NOT BETWEEN -180 AND 180 THEN RAISE EXCEPTION 'INVALID_COORDINATES'; END IF;
  IF p_delivery_fee_pkr < 0 OR p_free_threshold_pkr < 0 OR p_min_order_pkr < 0 THEN RAISE EXCEPTION 'INVALID_PRICE'; END IF;
  IF v_id = '' THEN
    v_id := 'area_' || LOWER(REGEXP_REPLACE(TRIM(p_name), '[^a-zA-Z0-9]+', '_', 'g'));
  END IF;

  INSERT INTO public.delivery_areas (
    id, city, name, display_label, center_lat, center_lng, radius_km,
    delivery_fee_pkr, free_delivery_threshold_pkr, min_order_pkr, is_active, sort_order, updated_at
  )
  VALUES (
    v_id, TRIM(p_city), TRIM(p_name), COALESCE(NULLIF(TRIM(p_display_label), ''), TRIM(p_name) || ', ' || TRIM(p_city)),
    p_center_lat, p_center_lng, GREATEST(p_radius_km, 0.5),
    p_delivery_fee_pkr, p_free_threshold_pkr, p_min_order_pkr, COALESCE(p_is_active, TRUE), COALESCE(p_sort_order, 0), NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    city = EXCLUDED.city, name = EXCLUDED.name, display_label = EXCLUDED.display_label,
    center_lat = EXCLUDED.center_lat, center_lng = EXCLUDED.center_lng, radius_km = EXCLUDED.radius_km,
    delivery_fee_pkr = EXCLUDED.delivery_fee_pkr, free_delivery_threshold_pkr = EXCLUDED.free_delivery_threshold_pkr,
    min_order_pkr = EXCLUDED.min_order_pkr, is_active = EXCLUDED.is_active, sort_order = EXCLUDED.sort_order, updated_at = NOW();

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'UPSERT_DELIVERY_AREA', 'delivery_areas', v_id, jsonb_build_object('name', p_name, 'fee', p_delivery_fee_pkr, 'active', p_is_active), 'Admin delivery area update');

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_delivery_area(TEXT, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT, INT, INT, BOOLEAN, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_delivery_area(TEXT, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT, INT, INT, BOOLEAN, INT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_offers()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT
      o.id, o.title, o.highlight_badge, o.subtitle, o.description,
      o.image_key, o.banner_image_key, o.original_price_pkr, o.discounted_price_pkr,
      o.expiry_label, o.promo_code, o.min_order_pkr, o.is_active, o.sort_order,
      COALESCE(f.bfc_funding_percent, 100.0) AS bfc_funding_percent,
      COALESCE(f.merchant_funding_percent, 0.0) AS merchant_funding_percent
    FROM public.special_offers o
    LEFT JOIN public.special_offer_funding f ON f.offer_id = o.id
    ORDER BY o.sort_order ASC, o.title ASC
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_offers() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_offers() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_offer(
  p_id TEXT,
  p_title TEXT,
  p_highlight_badge TEXT,
  p_subtitle TEXT,
  p_description TEXT,
  p_promo_code TEXT,
  p_original_price_pkr INT,
  p_discounted_price_pkr INT,
  p_min_order_pkr INT,
  p_expiry_label TEXT,
  p_bfc_funding_percent DOUBLE PRECISION,
  p_is_active BOOLEAN
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_id, '')), '[^a-zA-Z0-9_]+', '_', 'g'));
  v_bfc DOUBLE PRECISION := LEAST(GREATEST(COALESCE(p_bfc_funding_percent, 100.0), 0.0), 100.0);
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF p_original_price_pkr < 0 OR p_discounted_price_pkr < 0 OR p_min_order_pkr < 0 THEN RAISE EXCEPTION 'INVALID_PRICE'; END IF;
  IF v_id = '' THEN
    v_id := 'offer_' || LEFT(LOWER(REGEXP_REPLACE(TRIM(p_title), '[^a-zA-Z0-9]+', '_', 'g')), 20) || '_' || RIGHT(EXTRACT(EPOCH FROM NOW())::BIGINT::TEXT, 4);
  END IF;

  INSERT INTO public.special_offers (
    id, title, highlight_badge, subtitle, description, image_key, banner_image_key,
    original_price_pkr, discounted_price_pkr, expiry_label, promo_code, min_order_pkr, is_active, updated_at
  )
  VALUES (
    v_id, TRIM(p_title), COALESCE(NULLIF(TRIM(p_highlight_badge), ''), 'DEAL'),
    COALESCE(TRIM(p_subtitle), ''), COALESCE(TRIM(p_description), ''), 'DEAL_COMBO', 'HERO_BANNER',
    p_original_price_pkr, p_discounted_price_pkr, COALESCE(NULLIF(TRIM(p_expiry_label), ''), 'Limited time'),
    UPPER(TRIM(p_promo_code)), p_min_order_pkr, COALESCE(p_is_active, TRUE), NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    title = EXCLUDED.title, highlight_badge = EXCLUDED.highlight_badge,
    subtitle = EXCLUDED.subtitle, description = EXCLUDED.description,
    original_price_pkr = EXCLUDED.original_price_pkr, discounted_price_pkr = EXCLUDED.discounted_price_pkr,
    expiry_label = EXCLUDED.expiry_label, promo_code = EXCLUDED.promo_code,
    min_order_pkr = EXCLUDED.min_order_pkr, is_active = EXCLUDED.is_active, updated_at = NOW();

  INSERT INTO public.special_offer_funding (offer_id, bfc_funding_percent, merchant_funding_percent)
  VALUES (v_id, v_bfc, 100.0 - v_bfc)
  ON CONFLICT (offer_id) DO UPDATE SET
    bfc_funding_percent = EXCLUDED.bfc_funding_percent,
    merchant_funding_percent = EXCLUDED.merchant_funding_percent;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'UPSERT_OFFER', 'special_offers', v_id, jsonb_build_object('promo_code', UPPER(TRIM(p_promo_code)), 'bfc_pct', v_bfc, 'active', p_is_active), 'Admin offer update');

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_offer(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INT, INT, INT, TEXT, DOUBLE PRECISION, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_offer(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INT, INT, INT, TEXT, DOUBLE PRECISION, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_report_rows(
  p_report_type TEXT,
  p_start TIMESTAMPTZ,
  p_end TIMESTAMPTZ
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_type TEXT := UPPER(TRIM(COALESCE(p_report_type, 'ORDERS')));
  v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  IF v_type = 'MERCHANTS' THEN
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows FROM (
      SELECT m.id, m.name, m.status, m.commission_rate_bps,
             (SELECT COUNT(*)::INT FROM public.orders o WHERE o.merchant_id = m.id AND o.status = 'DELIVERED' AND o.created_at BETWEEN p_start AND p_end) AS delivered_orders,
             (SELECT COALESCE(SUM(o.subtotal_pkr), 0)::BIGINT FROM public.orders o WHERE o.merchant_id = m.id AND o.status = 'DELIVERED' AND o.created_at BETWEEN p_start AND p_end) AS gmv_pkr
      FROM public.merchants m ORDER BY m.name
    ) t;
  ELSIF v_type = 'PAYMENTS' THEN
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows FROM (
      SELECT p.order_code, p.status, p.amount_expected_pkr, p.amount_collected_pkr,
             to_char(p.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_at
      FROM public.payments p WHERE p.created_at BETWEEN p_start AND p_end ORDER BY p.created_at DESC LIMIT 500
    ) t;
  ELSIF v_type = 'EXPENSES' THEN
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows FROM (
      SELECT category, title, amount_pkr, expense_date::TEXT AS expense_date, COALESCE(reference_id, '') AS reference_id
      FROM public.operational_expenses
      WHERE expense_date BETWEEN (p_start AT TIME ZONE 'Asia/Karachi')::DATE AND (p_end AT TIME ZONE 'Asia/Karachi')::DATE
      ORDER BY expense_date DESC LIMIT 500
    ) t;
  ELSE
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows FROM (
      SELECT o.order_code, o.customer_name, o.merchant_display_label, o.status, o.payment_status,
             o.subtotal_pkr, o.delivery_fee_pkr, o.discount_pkr, o.total_pkr,
             to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_at
      FROM public.orders o WHERE o.created_at BETWEEN p_start AND p_end ORDER BY o.created_at DESC LIMIT 500
    ) t;
  END IF;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_report_rows(TEXT, TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_report_rows(TEXT, TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_app_settings()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_rows JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rows FROM (
    SELECT key, value::TEXT AS value_json, is_public,
           to_char(updated_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS updated_label
    FROM public.app_settings ORDER BY key ASC
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_app_settings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_app_settings() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_upsert_app_setting(
  p_key TEXT,
  p_value_json TEXT,
  p_is_public BOOLEAN DEFAULT FALSE,
  p_reason TEXT DEFAULT 'Admin platform setting update'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_key TEXT := LOWER(REGEXP_REPLACE(TRIM(COALESCE(p_key, '')), '[^a-zA-Z0-9_.-]+', '_', 'g'));
  v_json JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_key = '' THEN RAISE EXCEPTION 'INVALID_KEY'; END IF;
  BEGIN
    v_json := p_value_json::JSONB;
  EXCEPTION WHEN OTHERS THEN
    v_json := to_jsonb(p_value_json);
  END;

  INSERT INTO public.app_settings (key, value, is_public, updated_at)
  VALUES (v_key, v_json, COALESCE(p_is_public, FALSE), NOW())
  ON CONFLICT (key) DO UPDATE SET
    value = EXCLUDED.value, is_public = EXCLUDED.is_public, updated_at = NOW();

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'UPSERT_APP_SETTING', 'app_settings', v_key, jsonb_build_object('is_public', COALESCE(p_is_public, FALSE)), COALESCE(NULLIF(TRIM(p_reason), ''), 'Setting updated'));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_upsert_app_setting(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_app_setting(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;
