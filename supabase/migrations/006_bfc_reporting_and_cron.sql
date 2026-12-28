-- ============================================================================
-- BFC (BFCpak.com) — Migration 006: Daily Financial Rollups & pg_cron Setup
-- Run AFTER 005_bfc_storage_and_triggers.sql.
-- ============================================================================

-- 1. Daily marketplace reports table (Super Admin only)
CREATE TABLE IF NOT EXISTS public.daily_reports (
  report_date DATE PRIMARY KEY,
  total_orders INT NOT NULL DEFAULT 0,
  delivered_orders INT NOT NULL DEFAULT 0,
  rejected_orders INT NOT NULL DEFAULT 0,
  gross_retail_pkr INT NOT NULL DEFAULT 0,
  total_delivery_fees_pkr INT NOT NULL DEFAULT 0,
  total_discounts_pkr INT NOT NULL DEFAULT 0,
  total_supply_cost_pkr INT NOT NULL DEFAULT 0,
  net_contribution_pkr INT NOT NULL DEFAULT 0,
  cod_collected_pkr INT NOT NULL DEFAULT 0,
  cod_disputed_count INT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.daily_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "daily_reports_admin_only" ON public.daily_reports;
CREATE POLICY "daily_reports_admin_only" ON public.daily_reports
  FOR ALL USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- 2. Idempotent rollup builder (call manually or via pg_cron)
CREATE OR REPLACE FUNCTION public.refresh_daily_report(p_date DATE DEFAULT CURRENT_DATE)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  INSERT INTO public.daily_reports (
    report_date, total_orders, delivered_orders, rejected_orders,
    gross_retail_pkr, total_delivery_fees_pkr, total_discounts_pkr,
    total_supply_cost_pkr, net_contribution_pkr, cod_collected_pkr, cod_disputed_count, updated_at
  )
  SELECT
    p_date,
    COUNT(o.id),
    COUNT(o.id) FILTER (WHERE o.status = 'DELIVERED'),
    COUNT(o.id) FILTER (WHERE o.status = 'REJECTED'),
    COALESCE(SUM(o.subtotal_pkr) FILTER (WHERE o.status = 'DELIVERED'), 0),
    COALESCE(SUM(o.delivery_fee_pkr) FILTER (WHERE o.status = 'DELIVERED'), 0),
    COALESCE(SUM(o.discount_pkr) FILTER (WHERE o.status = 'DELIVERED'), 0),
    COALESCE(SUM(c.total_supply_cost_pkr) FILTER (WHERE c.status = 'FINALIZED'), 0),
    COALESCE(SUM(c.net_expected_contribution_pkr) FILTER (WHERE c.status = 'FINALIZED'), 0),
    COALESCE(SUM(pay.amount_collected_pkr) FILTER (WHERE pay.status IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT')), 0),
    COUNT(pay.id) FILTER (WHERE pay.status = 'DISPUTED'),
    NOW()
  FROM public.orders o
  LEFT JOIN public.commission_records c ON c.order_id = o.id
  LEFT JOIN public.payments pay ON pay.order_id = o.id
  WHERE (o.created_at AT TIME ZONE 'Asia/Karachi')::DATE = p_date
  ON CONFLICT (report_date) DO UPDATE SET
    total_orders = EXCLUDED.total_orders,
    delivered_orders = EXCLUDED.delivered_orders,
    rejected_orders = EXCLUDED.rejected_orders,
    gross_retail_pkr = EXCLUDED.gross_retail_pkr,
    total_delivery_fees_pkr = EXCLUDED.total_delivery_fees_pkr,
    total_discounts_pkr = EXCLUDED.total_discounts_pkr,
    total_supply_cost_pkr = EXCLUDED.total_supply_cost_pkr,
    net_contribution_pkr = EXCLUDED.net_contribution_pkr,
    cod_collected_pkr = EXCLUDED.cod_collected_pkr,
    cod_disputed_count = EXCLUDED.cod_disputed_count,
    updated_at = NOW();
END;
$$;
GRANT EXECUTE ON FUNCTION public.refresh_daily_report(DATE) TO authenticated;

-- 3. Optional pg_cron scheduling (enable pg_cron extension in Supabase Dashboard first):
-- SELECT cron.schedule(
--   'bfc-expire-rider-offers',
--   '30 seconds',
--   $$ SELECT public.expire_rider_offers(); $$
-- );
-- SELECT cron.schedule(
--   'bfc-refresh-daily-report',
--   '5 * * * *',
--   $$ SELECT public.refresh_daily_report((NOW() AT TIME ZONE 'Asia/Karachi')::DATE); $$
-- );
