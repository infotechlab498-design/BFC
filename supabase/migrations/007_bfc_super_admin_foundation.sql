-- ============================================================================
-- BFC (BFCpak.com) — Migration 007: Super Admin Foundation (Phase A)
-- Run AFTER 006_bfc_reporting_and_cron.sql in Supabase SQL Editor.
-- Purely additive / idempotent — preserves all existing data and policies.
-- ============================================================================

-- 1. Enhance audit_logs with reason & reference_id + enforce append-only immutability
ALTER TABLE public.audit_logs
  ADD COLUMN IF NOT EXISTS reason TEXT,
  ADD COLUMN IF NOT EXISTS reference_id TEXT;

CREATE INDEX IF NOT EXISTS idx_audit_logs_created_at
  ON public.audit_logs (created_at DESC);

CREATE OR REPLACE FUNCTION public.prevent_audit_log_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'AUDIT_LOGS_IMMUTABLE';
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_logs_immutable ON public.audit_logs;
CREATE TRIGGER trg_audit_logs_immutable
  BEFORE UPDATE OR DELETE ON public.audit_logs
  FOR EACH ROW EXECUTE FUNCTION public.prevent_audit_log_mutation();

-- 2. Baseline complaints / disputes table (reused in Phases D & F)
CREATE TABLE IF NOT EXISTS public.complaints (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL,
  order_code TEXT,
  customer_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  merchant_id TEXT REFERENCES public.merchants(id) ON DELETE SET NULL,
  rider_id TEXT REFERENCES public.riders(id) ON DELETE SET NULL,
  subject TEXT NOT NULL CHECK (char_length(subject) BETWEEN 3 AND 160),
  description TEXT NOT NULL DEFAULT '',
  severity TEXT NOT NULL DEFAULT 'MEDIUM' CHECK (severity IN ('LOW','MEDIUM','HIGH','URGENT')),
  status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','IN_REVIEW','ESCALATED','RESOLVED','DISMISSED')),
  resolution_notes TEXT,
  resolved_by_uid UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  resolved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_complaints_status_created
  ON public.complaints (status, created_at DESC);

ALTER TABLE public.complaints ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "complaints_select_scoped" ON public.complaints;
CREATE POLICY "complaints_select_scoped" ON public.complaints
  FOR SELECT USING (
    customer_id = auth.uid()
    OR merchant_id = public.current_merchant_id()
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

DROP POLICY IF EXISTS "complaints_customer_insert" ON public.complaints;
CREATE POLICY "complaints_customer_insert" ON public.complaints
  FOR INSERT WITH CHECK (
    customer_id = auth.uid()
    AND status = 'OPEN'
  );

DROP POLICY IF EXISTS "complaints_admin_manage" ON public.complaints;
CREATE POLICY "complaints_admin_manage" ON public.complaints
  FOR ALL USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

DROP TRIGGER IF EXISTS trg_complaints_updated_at ON public.complaints;
CREATE TRIGGER trg_complaints_updated_at
  BEFORE UPDATE ON public.complaints
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 3. Real-database Command Center Metrics RPC (SUPER_ADMIN ONLY)
CREATE OR REPLACE FUNCTION public.get_admin_dashboard_metrics(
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
  v_start TIMESTAMPTZ := LEAST(p_start, p_end);
  v_end TIMESTAMPTZ := GREATEST(p_start, p_end);
  v_start_date DATE;
  v_end_date DATE;
  v_total_merchants INT;
  v_active_merchants INT;
  v_suspended_merchants INT;
  v_pending_applications INT;
  v_total_customers INT;
  v_total_riders INT;
  v_active_riders INT;
  v_pending_price_approvals INT;
  v_open_complaints INT;
  v_total_orders INT;
  v_new_orders INT;
  v_processing_orders INT;
  v_out_for_delivery_orders INT;
  v_delivered_orders INT;
  v_cancelled_orders INT;
  v_gmv_pkr BIGINT;
  v_commission_revenue_pkr BIGINT;
  v_delivery_revenue_pkr BIGINT;
  v_operational_expenses_pkr BIGINT;
  v_net_bfc_profit_pkr BIGINT;
  v_outstanding_settlements_pkr BIGINT;
  v_daily_trends JSONB;
  v_top_merchants JSONB;
  v_top_products JSONB;
  v_rider_perf JSONB;
  v_recent_orders JSONB;
  v_recent_complaints JSONB;
BEGIN
  -- Strict backend authorization guard
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  v_start_date := (v_start AT TIME ZONE 'Asia/Karachi')::DATE;
  v_end_date := (v_end AT TIME ZONE 'Asia/Karachi')::DATE;

  -- Keep trend series bounded (max 92 days) for mobile performance
  IF (v_end_date - v_start_date) > 91 THEN
    v_start_date := v_end_date - 91;
  END IF;

  -- Marketplace entity counts (point-in-time)
  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE is_active = TRUE),
    COUNT(*) FILTER (WHERE is_active = FALSE)
  INTO v_total_merchants, v_active_merchants, v_suspended_merchants
  FROM public.merchants;

  SELECT COUNT(*) INTO v_pending_applications
  FROM public.merchant_onboarding_requests
  WHERE status IN ('PENDING', 'UNDER_REVIEW');

  SELECT COUNT(*) INTO v_total_customers
  FROM public.profiles
  WHERE role = 'CUSTOMER';

  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE status = 'ACTIVE' AND is_online = TRUE)
  INTO v_total_riders, v_active_riders
  FROM public.riders;

  SELECT COUNT(*) INTO v_pending_price_approvals
  FROM public.merchant_products
  WHERE has_pending_price_change = TRUE OR approval_status = 'PENDING';

  SELECT COUNT(*) INTO v_open_complaints
  FROM public.complaints
  WHERE status IN ('OPEN', 'IN_REVIEW', 'ESCALATED');

  -- Order status counts inside requested date range
  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE status = 'PLACED'),
    COUNT(*) FILTER (WHERE status IN ('MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED','NO_RIDER_AVAILABLE')),
    COUNT(*) FILTER (WHERE status IN ('PICKED_UP','ON_THE_WAY')),
    COUNT(*) FILTER (WHERE status = 'DELIVERED'),
    COUNT(*) FILTER (WHERE status IN ('CANCELLED','REJECTED')),
    COALESCE(SUM(subtotal_pkr) FILTER (WHERE status NOT IN ('CANCELLED','REJECTED')), 0),
    COALESCE(SUM(delivery_fee_pkr) FILTER (WHERE status = 'DELIVERED'), 0)
  INTO
    v_total_orders,
    v_new_orders,
    v_processing_orders,
    v_out_for_delivery_orders,
    v_delivered_orders,
    v_cancelled_orders,
    v_gmv_pkr,
    v_delivery_revenue_pkr
  FROM public.orders
  WHERE created_at >= v_start AND created_at <= v_end;

  -- Honest BFC financial metrics (strictly separating GMV vs earned revenue vs profit)
  SELECT
    COALESCE(SUM(c.gross_product_contribution_pkr - c.bfc_promo_subsidy_pkr), 0),
    COALESCE(SUM(c.merchant_delivery_expense_pkr + c.other_variable_cost_pkr), 0),
    COALESCE(SUM(c.net_expected_contribution_pkr), 0)
  INTO
    v_commission_revenue_pkr,
    v_operational_expenses_pkr,
    v_net_bfc_profit_pkr
  FROM public.commission_records c
  JOIN public.orders o ON o.id = c.order_id
  WHERE c.status = 'FINALIZED'
    AND o.created_at >= v_start AND o.created_at <= v_end;

  -- Outstanding merchant settlements (finalized orders not yet marked SETTLED_WITH_MERCHANT)
  SELECT COALESCE(SUM(c.total_supply_cost_pkr - c.merchant_promo_share_pkr), 0)
  INTO v_outstanding_settlements_pkr
  FROM public.commission_records c
  LEFT JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.status = 'FINALIZED'
    AND COALESCE(p.status, 'PENDING') <> 'SETTLED_WITH_MERCHANT';

  -- Daily trend series (Asia/Karachi)
  SELECT COALESCE(jsonb_agg(row_to_json(t) ORDER BY t.day_date), '[]'::jsonb)
  INTO v_daily_trends
  FROM (
    SELECT
      d::DATE AS day_date,
      to_char(d::DATE, 'MM-DD') AS label,
      COUNT(o.id)::INT AS orders,
      COALESCE(SUM(o.subtotal_pkr) FILTER (WHERE o.status NOT IN ('CANCELLED','REJECTED')), 0)::BIGINT AS gmv_pkr,
      COALESCE(SUM(c.net_expected_contribution_pkr) FILTER (WHERE c.status = 'FINALIZED'), 0)::BIGINT AS profit_pkr
    FROM generate_series(v_start_date, v_end_date, INTERVAL '1 day') AS d
    LEFT JOIN public.orders o
      ON (o.created_at AT TIME ZONE 'Asia/Karachi')::DATE = d::DATE
      AND o.created_at >= v_start AND o.created_at <= v_end
    LEFT JOIN public.commission_records c ON c.order_id = o.id
    GROUP BY d::DATE
  ) t;

  -- Top merchants by delivered GMV in window
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_top_merchants
  FROM (
    SELECT
      m.id AS merchant_id,
      m.name AS merchant_name,
      m.public_display_label,
      COUNT(o.id)::INT AS orders_count,
      COALESCE(SUM(o.subtotal_pkr), 0)::BIGINT AS gmv_pkr,
      COALESCE(SUM(c.net_expected_contribution_pkr) FILTER (WHERE c.status = 'FINALIZED'), 0)::BIGINT AS profit_pkr
    FROM public.merchants m
    LEFT JOIN public.orders o
      ON o.merchant_id = m.id
      AND o.status = 'DELIVERED'
      AND o.created_at >= v_start AND o.created_at <= v_end
    LEFT JOIN public.commission_records c ON c.order_id = o.id
    GROUP BY m.id, m.name, m.public_display_label
    ORDER BY gmv_pkr DESC, orders_count DESC
    LIMIT 5
  ) t;

  -- Best-selling products in window
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_top_products
  FROM (
    SELECT
      oi.product_id,
      oi.product_name_snapshot AS product_name,
      SUM(oi.quantity)::INT AS qty_sold,
      SUM(oi.line_retail_total_pkr)::BIGINT AS revenue_pkr
    FROM public.order_items oi
    JOIN public.orders o ON o.id = oi.order_id
    WHERE o.status = 'DELIVERED'
      AND o.created_at >= v_start AND o.created_at <= v_end
    GROUP BY oi.product_id, oi.product_name_snapshot
    ORDER BY qty_sold DESC, revenue_pkr DESC
    LIMIT 5
  ) t;

  -- Rider delivery performance in window
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rider_perf
  FROM (
    SELECT
      r.id AS rider_id,
      r.rider_code,
      r.full_name,
      r.is_online,
      COUNT(o.id) FILTER (WHERE o.status = 'DELIVERED')::INT AS delivered_count,
      COUNT(o.id) FILTER (WHERE o.status IN ('PICKED_UP','ON_THE_WAY','RIDER_ASSIGNED'))::INT AS active_count
    FROM public.riders r
    LEFT JOIN public.orders o
      ON o.rider_id = r.id
      AND o.created_at >= v_start AND o.created_at <= v_end
    GROUP BY r.id, r.rider_code, r.full_name, r.is_online
    ORDER BY delivered_count DESC, active_count DESC
    LIMIT 5
  ) t;

  -- Recent orders (all merchants)
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_recent_orders
  FROM (
    SELECT
      o.id AS order_uuid,
      o.order_code,
      o.customer_name,
      o.merchant_display_label,
      o.status,
      o.payment_status,
      o.total_pkr,
      to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.orders o
    ORDER BY o.created_at DESC
    LIMIT 8
  ) t;

  -- Recent complaints
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_recent_complaints
  FROM (
    SELECT
      c.id,
      COALESCE(c.order_code, 'General') AS order_code,
      c.subject,
      c.severity,
      c.status,
      to_char(c.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.complaints c
    ORDER BY c.created_at DESC
    LIMIT 5
  ) t;

  RETURN jsonb_build_object(
    'total_merchants', v_total_merchants,
    'active_merchants', v_active_merchants,
    'suspended_merchants', v_suspended_merchants,
    'pending_applications', v_pending_applications,
    'total_customers', v_total_customers,
    'total_riders', v_total_riders,
    'active_riders', v_active_riders,
    'pending_price_approvals', v_pending_price_approvals,
    'open_complaints', v_open_complaints,
    'total_orders', v_total_orders,
    'new_orders', v_new_orders,
    'processing_orders', v_processing_orders,
    'out_for_delivery_orders', v_out_for_delivery_orders,
    'delivered_orders', v_delivered_orders,
    'cancelled_orders', v_cancelled_orders,
    'gross_order_value_pkr', v_gmv_pkr,
    'bfc_commission_revenue_pkr', v_commission_revenue_pkr,
    'delivery_revenue_pkr', v_delivery_revenue_pkr,
    'operational_expenses_pkr', v_operational_expenses_pkr,
    'net_bfc_profit_pkr', v_net_bfc_profit_pkr,
    'outstanding_merchant_settlements_pkr', v_outstanding_settlements_pkr,
    'daily_trends', v_daily_trends,
    'top_merchants', v_top_merchants,
    'top_products', v_top_products,
    'rider_performance', v_rider_perf,
    'recent_orders', v_recent_orders,
    'recent_complaints', v_recent_complaints
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_admin_dashboard_metrics(TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_admin_dashboard_metrics(TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;
