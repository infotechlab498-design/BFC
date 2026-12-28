-- ============================================================================
-- BFC (BFCpak.com) — Migration 012: Critical Security, Financial,
-- Prepaid/COD Eligibility, Loyalty & Rider-Only Chat Hardening
-- Run AFTER 011_bfc_finance_support_platform.sql in Supabase SQL Editor.
-- DO NOT run automatically against production; review before executing.
-- Purely additive / idempotent — preserves all existing tables and records.
-- ============================================================================

-- ============================================================================
-- 1. SCHEMA CONSTRAINTS & ADDITIVE COLUMNS (PRESERVES ALL EXISTING DATA)
-- ============================================================================

-- 1a. Align complaints.status CHECK with 'CLOSED' (keeps 'DISMISSED' for backward compatibility)
ALTER TABLE public.complaints
  DROP CONSTRAINT IF EXISTS complaints_status_check;
ALTER TABLE public.complaints
  ADD CONSTRAINT complaints_status_check
  CHECK (status IN ('OPEN','IN_REVIEW','ESCALATED','RESOLVED','CLOSED','DISMISSED'));

-- 1b. Extend orders payment_method, payment_status, and status for Prepaid + Admin Approval
ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_payment_method_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_payment_method_check
  CHECK (payment_method IN ('COD','PREPAID'));

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_payment_status_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_payment_status_check
  CHECK (payment_status IN (
    'PENDING','AWAITING_PAYMENT','PAYMENT_VERIFIED','PARTIAL',
    'COLLECTED','SETTLED','FAILED','DISPUTED','REFUNDED','CANCELLED'
  ));

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_status_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_status_check
  CHECK (status IN (
    'AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL',
    'PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP',
    'RIDER_OFFERED','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY',
    'DELIVERED','CANCELLED','REJECTED','NO_RIDER_AVAILABLE'
  ));

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS payment_verified_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS payment_verified_by_uid UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS payment_reference TEXT,
  ADD COLUMN IF NOT EXISTS admin_approved_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS admin_approved_by_uid UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS loyalty_reward_code TEXT,
  ADD COLUMN IF NOT EXISTS loyalty_discount_pkr INT NOT NULL DEFAULT 0 CHECK (loyalty_discount_pkr >= 0);

-- 1c. Extend payments.status + metadata for Prepaid verification & explicit COD outcomes
ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_status_check;
ALTER TABLE public.payments
  ADD CONSTRAINT payments_status_check
  CHECK (status IN (
    'PENDING','AWAITING_PAYMENT','PREPAID_VERIFIED',
    'COLLECTED_BY_RIDER','PARTIAL_COLLECTION','FAILED_COLLECTION',
    'SETTLED_WITH_MERCHANT','DISPUTED','REFUNDED','CANCELLED'
  ));

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS transaction_reference TEXT,
  ADD COLUMN IF NOT EXISTS verified_by_uid UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS collection_outcome TEXT
    CHECK (collection_outcome IS NULL OR collection_outcome IN ('FULL','PARTIAL','NONE','DISPUTED','PREPAID_VERIFIED')),
  ADD COLUMN IF NOT EXISTS collection_notes TEXT NOT NULL DEFAULT '';

-- 1d. Extend customers table for server-maintained COD verification, coins & Premium status
-- Separate fields: COD eligibility (monthly) vs Premium status (permanent at 50 coins)
ALTER TABLE public.customers
  ADD COLUMN IF NOT EXISTS is_cod_verified BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS cod_verified_month TEXT,
  ADD COLUMN IF NOT EXISTS is_premium_customer BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS total_coins INT NOT NULL DEFAULT 0 CHECK (total_coins >= 0);

-- Prevent direct client mutations of sensitive customer flags (server RPCs only)
REVOKE UPDATE ON public.customers FROM authenticated, anon;
GRANT SELECT ON public.customers TO authenticated;

-- 1e. Extend merchant_settlements status to allow audited reversal + add updated_at trigger
ALTER TABLE public.merchant_settlements
  DROP CONSTRAINT IF EXISTS merchant_settlements_status_check;
ALTER TABLE public.merchant_settlements
  ADD CONSTRAINT merchant_settlements_status_check
  CHECK (status IN ('PENDING','APPROVED','PAID','REVERSED'));

DROP TRIGGER IF EXISTS trg_merchant_settlements_updated_at ON public.merchant_settlements;
CREATE TRIGGER trg_merchant_settlements_updated_at
  BEFORE UPDATE ON public.merchant_settlements
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 1f. Harden support_messages INSERT RLS (block sender_role spoofing & self-marking read)
DROP POLICY IF EXISTS "support_insert_own_or_admin" ON public.support_messages;
CREATE POLICY "support_insert_own_or_admin" ON public.support_messages
  FOR INSERT WITH CHECK (
    public.is_super_admin()
    OR (
      thread_uid = auth.uid()
      AND sender_uid = auth.uid()
      AND sender_role = public.current_user_role()
      AND sender_role <> 'SUPER_ADMIN'
      AND is_read_by_admin = FALSE
      AND is_flagged_intent = FALSE
    )
  );

-- 1g. Audit log TRUNCATE protection (note: table owner/superuser still governs DDL privileges)
DROP TRIGGER IF EXISTS trg_audit_logs_no_truncate ON public.audit_logs;
CREATE TRIGGER trg_audit_logs_no_truncate
  BEFORE TRUNCATE ON public.audit_logs
  FOR EACH STATEMENT EXECUTE FUNCTION public.prevent_audit_log_mutation();

-- 1h. Seed configurable loyalty/COD rules in app_settings (idempotent)
INSERT INTO public.app_settings (key, value, is_public, updated_at)
VALUES (
  'loyalty_config',
  jsonb_build_object(
    'minimum_monthly_qualifying_orders', 5,
    'coins_per_qualifying_month', 5,
    'reward_milestone_coins', 50,
    'reward_discount_percent', 70,
    'reward_max_deal_price_pkr', 1500,
    'auto_issue_subsequent_milestones', FALSE,
    'timezone', 'Asia/Karachi'
  ),
  TRUE,
  NOW()
)
ON CONFLICT (key) DO NOTHING;

-- ============================================================================
-- 2. NEW HARDENING TABLES (SETTLEMENT ITEMS, ORDER CHAT, LOYALTY LEDGER)
-- ============================================================================

-- 2a. Explicit order-to-settlement linkage (preserves reversal history + prevents overlapping active batches)
CREATE TABLE IF NOT EXISTS public.merchant_settlement_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  settlement_id UUID NOT NULL REFERENCES public.merchant_settlements(id) ON DELETE CASCADE,
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE RESTRICT,
  supply_cost_pkr INT NOT NULL CHECK (supply_cost_pkr >= 0),
  merchant_promo_share_pkr INT NOT NULL DEFAULT 0 CHECK (merchant_promo_share_pkr >= 0),
  net_order_payout_pkr INT NOT NULL CHECK (net_order_payout_pkr >= 0),
  is_reversed BOOLEAN NOT NULL DEFAULT FALSE,
  reversed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.merchant_settlement_items
  ADD COLUMN IF NOT EXISTS is_reversed BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS reversed_at TIMESTAMPTZ;

DO $$
DECLARE v_con TEXT;
BEGIN
  SELECT c.conname INTO v_con
  FROM pg_constraint c
  JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
  WHERE c.conrelid = 'public.merchant_settlement_items'::regclass
    AND c.contype = 'u'
    AND array_length(c.conkey, 1) = 1
    AND a.attname = 'order_id'
  LIMIT 1;
  IF v_con IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.merchant_settlement_items DROP CONSTRAINT %I', v_con);
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_merchant_settlement_items_active_order
  ON public.merchant_settlement_items (order_id)
  WHERE is_reversed = FALSE;
CREATE INDEX IF NOT EXISTS idx_settlement_items_settlement
  ON public.merchant_settlement_items (settlement_id);
CREATE INDEX IF NOT EXISTS idx_settlement_items_merchant
  ON public.merchant_settlement_items (merchant_id, created_at DESC);

ALTER TABLE public.merchant_settlement_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "admin_manage_settlement_items" ON public.merchant_settlement_items;
CREATE POLICY "admin_manage_settlement_items" ON public.merchant_settlement_items
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());
DROP POLICY IF EXISTS "merchant_read_own_settlement_items" ON public.merchant_settlement_items;
CREATE POLICY "merchant_read_own_settlement_items" ON public.merchant_settlement_items
  FOR SELECT USING (merchant_id = public.current_merchant_id());

-- Safe backfill for historical pre-012 settlement batches that had no settlement_items rows
DO $$
DECLARE
  v_paid_batch UUID;
  v_open_batch UUID;
  v_m RECORD;
BEGIN
  FOR v_m IN SELECT DISTINCT merchant_id FROM public.merchant_settlements LOOP
    SELECT s.id INTO v_paid_batch
    FROM public.merchant_settlements s
    WHERE s.merchant_id = v_m.merchant_id AND s.status = 'PAID'
    ORDER BY COALESCE(s.paid_at, s.created_at) DESC
    LIMIT 1;

    IF v_paid_batch IS NOT NULL THEN
      INSERT INTO public.merchant_settlement_items (
        settlement_id, order_id, merchant_id, supply_cost_pkr, merchant_promo_share_pkr, net_order_payout_pkr
      )
      SELECT
        v_paid_batch, c.order_id, c.merchant_id,
        c.total_supply_cost_pkr, c.merchant_promo_share_pkr,
        GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)
      FROM public.commission_records c
      JOIN public.payments p ON p.order_id = c.order_id
      WHERE c.merchant_id = v_m.merchant_id
        AND c.status = 'FINALIZED'
        AND p.status = 'SETTLED_WITH_MERCHANT'
        AND NOT EXISTS (
          SELECT 1 FROM public.merchant_settlement_items si
          WHERE si.order_id = c.order_id AND si.is_reversed = FALSE
        )
      ON CONFLICT DO NOTHING;
    END IF;

    SELECT s.id INTO v_open_batch
    FROM public.merchant_settlements s
    WHERE s.merchant_id = v_m.merchant_id
      AND s.status IN ('PENDING', 'APPROVED')
      AND NOT EXISTS (SELECT 1 FROM public.merchant_settlement_items si WHERE si.settlement_id = s.id)
    ORDER BY s.created_at DESC
    LIMIT 1;

    IF v_open_batch IS NOT NULL THEN
      INSERT INTO public.merchant_settlement_items (
        settlement_id, order_id, merchant_id, supply_cost_pkr, merchant_promo_share_pkr, net_order_payout_pkr
      )
      SELECT
        v_open_batch, c.order_id, c.merchant_id,
        c.total_supply_cost_pkr, c.merchant_promo_share_pkr,
        GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)
      FROM public.commission_records c
      JOIN public.payments p ON p.order_id = c.order_id
      WHERE c.merchant_id = v_m.merchant_id
        AND c.status = 'FINALIZED'
        AND p.status IN ('COLLECTED_BY_RIDER', 'PREPAID_VERIFIED')
        AND NOT EXISTS (
          SELECT 1 FROM public.merchant_settlement_items si
          WHERE si.order_id = c.order_id AND si.is_reversed = FALSE
        )
      ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;
END $$;

-- 2b. Rider-only Order Chat (Customer <-> assigned Rider while order is ON_THE_WAY ONLY)
CREATE TABLE IF NOT EXISTS public.order_chat_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  sender_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sender_role TEXT NOT NULL CHECK (sender_role IN ('CUSTOMER','RIDER')),
  body TEXT NOT NULL CHECK (char_length(TRIM(body)) BETWEEN 1 AND 1000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_order_chat_order_created
  ON public.order_chat_messages (order_id, created_at ASC);

ALTER TABLE public.order_chat_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "order_chat_select_participants_or_admin" ON public.order_chat_messages;
CREATE POLICY "order_chat_select_participants_or_admin" ON public.order_chat_messages
  FOR SELECT USING (
    public.is_super_admin()
    OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_chat_messages.order_id
        AND (
          o.customer_id = auth.uid()
          OR (o.rider_id IS NOT NULL AND o.rider_id = public.current_rider_id())
        )
    )
  );

DROP POLICY IF EXISTS "order_chat_insert_active_only" ON public.order_chat_messages;
CREATE POLICY "order_chat_insert_active_only" ON public.order_chat_messages
  FOR INSERT WITH CHECK (
    sender_uid = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_chat_messages.order_id
        AND o.status = 'ON_THE_WAY'
        AND o.rider_id IS NOT NULL
        AND (
          (sender_role = 'CUSTOMER' AND o.customer_id = auth.uid())
          OR (sender_role = 'RIDER' AND o.rider_id = public.current_rider_id())
        )
    )
  );

-- 2c. Monthly qualification history (PKT calendar months, idempotent)
CREATE TABLE IF NOT EXISTS public.customer_monthly_qualifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  month_key TEXT NOT NULL CHECK (month_key ~ '^\d{4}-\d{2}$'),
  qualifying_orders_count INT NOT NULL DEFAULT 0 CHECK (qualifying_orders_count >= 0),
  threshold_snapshot INT NOT NULL DEFAULT 5 CHECK (threshold_snapshot >= 1),
  is_qualified BOOLEAN NOT NULL DEFAULT FALSE,
  coins_awarded INT NOT NULL DEFAULT 0 CHECK (coins_awarded >= 0),
  qualified_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (customer_uid, month_key)
);
CREATE INDEX IF NOT EXISTS idx_cust_monthly_qual_month
  ON public.customer_monthly_qualifications (month_key, is_qualified);

ALTER TABLE public.customer_monthly_qualifications ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "cust_monthly_qual_select_own_or_admin" ON public.customer_monthly_qualifications;
CREATE POLICY "cust_monthly_qual_select_own_or_admin" ON public.customer_monthly_qualifications
  FOR SELECT USING (customer_uid = auth.uid() OR public.is_super_admin());

-- 2d. Immutable BFC Coin Ledger (append-only; unique per customer+month for MONTHLY_QUALIFICATION)
CREATE TABLE IF NOT EXISTS public.coin_ledger (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  month_key TEXT,
  delta_coins INT NOT NULL CHECK (delta_coins <> 0),
  reason TEXT NOT NULL CHECK (reason IN ('MONTHLY_QUALIFICATION','ADMIN_ADJUSTMENT','EXPIRY','REVERSAL')),
  reference_id TEXT,
  notes TEXT NOT NULL DEFAULT '',
  created_by_uid UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_coin_ledger_unique_monthly
  ON public.coin_ledger (customer_uid, month_key, reason)
  WHERE reason = 'MONTHLY_QUALIFICATION' AND month_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_coin_ledger_customer
  ON public.coin_ledger (customer_uid, created_at DESC);

CREATE OR REPLACE FUNCTION public.prevent_coin_ledger_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'COIN_LEDGER_IMMUTABLE';
END;
$$;
DROP TRIGGER IF EXISTS trg_coin_ledger_immutable ON public.coin_ledger;
CREATE TRIGGER trg_coin_ledger_immutable
  BEFORE UPDATE OR DELETE ON public.coin_ledger
  FOR EACH ROW EXECUTE FUNCTION public.prevent_coin_ledger_mutation();

ALTER TABLE public.coin_ledger ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "coin_ledger_select_own_or_admin" ON public.coin_ledger;
CREATE POLICY "coin_ledger_select_own_or_admin" ON public.coin_ledger
  FOR SELECT USING (customer_uid = auth.uid() OR public.is_super_admin());

-- 2e. Milestone Loyalty Rewards (50-coin 70% discount one-time reward, configurable)
CREATE TABLE IF NOT EXISTS public.loyalty_rewards (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  milestone_coins INT NOT NULL CHECK (milestone_coins > 0),
  reward_code TEXT NOT NULL UNIQUE,
  reward_type TEXT NOT NULL DEFAULT 'DISCOUNT_70_PERCENT'
    CHECK (reward_type IN ('DISCOUNT_70_PERCENT')),
  discount_percent INT NOT NULL DEFAULT 70 CHECK (discount_percent BETWEEN 1 AND 100),
  max_deal_price_pkr INT NOT NULL DEFAULT 1500 CHECK (max_deal_price_pkr > 0),
  status TEXT NOT NULL DEFAULT 'AVAILABLE'
    CHECK (status IN ('AVAILABLE','RESERVED','REDEEMED','EXPIRED','CANCELLED')),
  redeemed_order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL,
  redeemed_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (customer_uid, milestone_coins)
);
ALTER TABLE public.loyalty_rewards DROP CONSTRAINT IF EXISTS loyalty_rewards_status_check;
ALTER TABLE public.loyalty_rewards ADD CONSTRAINT loyalty_rewards_status_check
  CHECK (status IN ('AVAILABLE','RESERVED','REDEEMED','EXPIRED','CANCELLED'));

CREATE INDEX IF NOT EXISTS idx_loyalty_rewards_customer
  ON public.loyalty_rewards (customer_uid, status, created_at DESC);

ALTER TABLE public.loyalty_rewards ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "loyalty_rewards_select_own_or_admin" ON public.loyalty_rewards;
CREATE POLICY "loyalty_rewards_select_own_or_admin" ON public.loyalty_rewards
  FOR SELECT USING (customer_uid = auth.uid() OR public.is_super_admin());

-- Prevent merchants from viewing orders, order items, or payments before payment verification & Super Admin approval
DROP POLICY IF EXISTS "orders_read_scoped" ON public.orders;
CREATE POLICY "orders_read_scoped" ON public.orders
  FOR SELECT USING (
    customer_id = auth.uid()
    OR (
      merchant_id = public.current_merchant_id()
      AND status NOT IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL')
    )
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

DROP POLICY IF EXISTS "order_items_read_scoped" ON public.order_items;
CREATE POLICY "order_items_read_scoped" ON public.order_items
  FOR SELECT USING (
    customer_id = auth.uid()
    OR (
      merchant_id = public.current_merchant_id()
      AND EXISTS (
        SELECT 1 FROM public.orders o
        WHERE o.id = order_items.order_id
          AND o.merchant_id = public.current_merchant_id()
          AND o.status NOT IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL')
      )
    )
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

DROP POLICY IF EXISTS "payments_read_scoped" ON public.payments;
CREATE POLICY "payments_read_scoped" ON public.payments
  FOR SELECT USING (
    customer_id = auth.uid()
    OR (
      merchant_id = public.current_merchant_id()
      AND EXISTS (
        SELECT 1 FROM public.orders o
        WHERE o.id = payments.order_id
          AND o.merchant_id = public.current_merchant_id()
          AND o.status NOT IN ('AWAITING_PAYMENT', 'AWAITING_ADMIN_APPROVAL')
      )
    )
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

-- 2f. Missing performance indexes identified in Prompt 08 audit
CREATE INDEX IF NOT EXISTS idx_operational_expenses_date
  ON public.operational_expenses (expense_date DESC);
CREATE INDEX IF NOT EXISTS idx_merchant_settlements_merchant_status
  ON public.merchant_settlements (merchant_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_complaints_merchant_status
  ON public.complaints (merchant_id, status, created_at DESC);

-- ============================================================================
-- 3. LOYALTY, MONTHLY COD ELIGIBILITY & REWARD HELPERS / RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public._get_loyalty_config()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (SELECT value FROM public.app_settings WHERE key = 'loyalty_config'),
    jsonb_build_object(
      'minimum_monthly_qualifying_orders', 5,
      'coins_per_qualifying_month', 5,
      'reward_milestone_coins', 50,
      'reward_discount_percent', 70,
      'reward_max_deal_price_pkr', 1500,
      'auto_issue_subsequent_milestones', FALSE,
      'timezone', 'Asia/Karachi'
    )
  );
$$;

CREATE OR REPLACE FUNCTION public._current_pkt_month_key()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT to_char(NOW() AT TIME ZONE 'Asia/Karachi', 'YYYY-MM');
$$;

CREATE OR REPLACE FUNCTION public._previous_pkt_month_key()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT to_char((NOW() AT TIME ZONE 'Asia/Karachi') - INTERVAL '1 month', 'YYYY-MM');
$$;

-- Server-side idempotent monthly qualification evaluation (PKT calendar month)
CREATE OR REPLACE FUNCTION public.evaluate_customer_monthly_qualification(
  p_customer_uid UUID,
  p_month_key TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cfg JSONB := public._get_loyalty_config();
  v_threshold INT := GREATEST(COALESCE((v_cfg ->> 'minimum_monthly_qualifying_orders')::INT, 5), 1);
  v_coins_month INT := GREATEST(COALESCE((v_cfg ->> 'coins_per_qualifying_month')::INT, 5), 1);
  v_milestone INT := GREATEST(COALESCE((v_cfg ->> 'reward_milestone_coins')::INT, 50), 1);
  v_disc_pct INT := LEAST(GREATEST(COALESCE((v_cfg ->> 'reward_discount_percent')::INT, 70), 1), 100);
  v_max_deal INT := GREATEST(COALESCE((v_cfg ->> 'reward_max_deal_price_pkr')::INT, 1500), 1);
  v_auto_next BOOLEAN := COALESCE((v_cfg ->> 'auto_issue_subsequent_milestones')::BOOLEAN, FALSE);
  v_month TEXT := COALESCE(NULLIF(TRIM(p_month_key), ''), public._current_pkt_month_key());
  v_month_start TIMESTAMPTZ;
  v_month_end TIMESTAMPTZ;
  v_qual_count INT := 0;
  v_is_qualified BOOLEAN := FALSE;
  v_prev_awarded INT := 0;
  v_coins_inserted BOOLEAN := FALSE;
  v_total_coins INT := 0;
  v_reward_code TEXT;
  v_target_milestone INT;
BEGIN
  IF v_month !~ '^\d{4}-\d{2}$' THEN
    RAISE EXCEPTION 'INVALID_MONTH_KEY';
  END IF;

  -- Ensure customer row exists
  INSERT INTO public.customers (uid) VALUES (p_customer_uid) ON CONFLICT (uid) DO NOTHING;

  -- Calendar month boundaries in Asia/Karachi (PKT)
  v_month_start := (to_date(v_month || '-01', 'YYYY-MM-DD')::TIMESTAMP AT TIME ZONE 'Asia/Karachi');
  v_month_end := ((to_date(v_month || '-01', 'YYYY-MM-DD') + INTERVAL '1 month')::TIMESTAMP AT TIME ZONE 'Asia/Karachi');

  -- Qualifying order = DELIVERED + full verified payment (never unpaid, partial, failed, disputed, cancelled)
  SELECT COUNT(*)::INT INTO v_qual_count
  FROM public.orders o
  JOIN public.payments p ON p.order_id = o.id
  WHERE o.customer_id = p_customer_uid
    AND o.status = 'DELIVERED'
    AND o.delivered_at >= v_month_start
    AND o.delivered_at < v_month_end
    AND o.payment_status IN ('PAYMENT_VERIFIED','COLLECTED','SETTLED')
    AND p.status IN ('PREPAID_VERIFIED','COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT')
    AND p.amount_collected_pkr >= p.amount_expected_pkr;

  v_is_qualified := (v_qual_count >= v_threshold);

  SELECT coins_awarded INTO v_prev_awarded
  FROM public.customer_monthly_qualifications
  WHERE customer_uid = p_customer_uid AND month_key = v_month
  FOR UPDATE;

  INSERT INTO public.customer_monthly_qualifications (
    customer_uid, month_key, qualifying_orders_count, threshold_snapshot,
    is_qualified, coins_awarded, qualified_at, updated_at
  )
  VALUES (
    p_customer_uid, v_month, v_qual_count, v_threshold,
    v_is_qualified, 0, CASE WHEN v_is_qualified THEN NOW() ELSE NULL END, NOW()
  )
  ON CONFLICT (customer_uid, month_key) DO UPDATE SET
    qualifying_orders_count = EXCLUDED.qualifying_orders_count,
    threshold_snapshot = EXCLUDED.threshold_snapshot,
    is_qualified = EXCLUDED.is_qualified,
    qualified_at = CASE
      WHEN EXCLUDED.is_qualified THEN COALESCE(customer_monthly_qualifications.qualified_at, EXCLUDED.qualified_at)
      ELSE NULL
    END,
    updated_at = NOW();

  -- Award coins AT MOST ONCE per customer per qualifying month
  IF v_is_qualified AND COALESCE(v_prev_awarded, 0) = 0 THEN
    BEGIN
      INSERT INTO public.coin_ledger (customer_uid, month_key, delta_coins, reason, reference_id, notes)
      VALUES (
        p_customer_uid, v_month, v_coins_month, 'MONTHLY_QUALIFICATION', v_month,
        'Qualified with ' || v_qual_count || ' verified delivered orders in ' || v_month || ' (PKT)'
      );
      v_coins_inserted := TRUE;
    EXCEPTION WHEN unique_violation THEN
      v_coins_inserted := FALSE;
    END;

    IF v_coins_inserted THEN
      UPDATE public.customer_monthly_qualifications
      SET coins_awarded = v_coins_month, updated_at = NOW()
      WHERE customer_uid = p_customer_uid AND month_key = v_month;
    END IF;
  END IF;

  -- Recompute total coins strictly from immutable ledger
  SELECT COALESCE(SUM(delta_coins), 0)::INT INTO v_total_coins
  FROM public.coin_ledger
  WHERE customer_uid = p_customer_uid;

  UPDATE public.customers
  SET total_coins = GREATEST(v_total_coins, 0),
      is_cod_verified = public._is_customer_cod_eligible(p_customer_uid),
      cod_verified_month = CASE WHEN v_is_qualified THEN v_month ELSE cod_verified_month END,
      is_premium_customer = CASE WHEN v_total_coins >= v_milestone THEN TRUE ELSE is_premium_customer END,
      updated_at = NOW()
  WHERE uid = p_customer_uid;

  -- Issue one-time 50-coin reward (never auto-issue 100/150 unless config explicitly enables it)
  IF v_total_coins >= v_milestone THEN
    v_target_milestone := CASE
      WHEN v_auto_next THEN (v_total_coins / v_milestone) * v_milestone
      ELSE v_milestone
    END;
    IF NOT EXISTS (
      SELECT 1 FROM public.loyalty_rewards
      WHERE customer_uid = p_customer_uid AND milestone_coins = v_target_milestone
    ) THEN
      v_reward_code := 'BFCPREM-' || UPPER(SUBSTR(MD5(p_customer_uid::TEXT || '-' || v_target_milestone::TEXT || '-' || clock_timestamp()::TEXT), 1, 8));
      INSERT INTO public.loyalty_rewards (
        customer_uid, milestone_coins, reward_code, reward_type,
        discount_percent, max_deal_price_pkr, status
      )
      VALUES (
        p_customer_uid, v_target_milestone, v_reward_code, 'DISCOUNT_70_PERCENT',
        v_disc_pct, v_max_deal, 'AVAILABLE'
      )
      ON CONFLICT (customer_uid, milestone_coins) DO NOTHING;

      INSERT INTO public.notifications (recipient_uid, role, type, title, body)
      VALUES (
        p_customer_uid, 'CUSTOMER', 'SYSTEM',
        'You are now a BFC Premium Customer!',
        'You earned ' || v_total_coins || ' BFC Coins and unlocked a one-time ' || v_disc_pct || '% reward code: ' || v_reward_code
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'customer_uid', p_customer_uid,
    'month_key', v_month,
    'qualifying_orders_count', v_qual_count,
    'threshold', v_threshold,
    'is_qualified', v_is_qualified,
    'coins_awarded_now', CASE WHEN v_coins_inserted THEN v_coins_month ELSE 0 END,
    'total_coins', GREATEST(v_total_coins, 0)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.evaluate_customer_monthly_qualification(UUID, TEXT) FROM PUBLIC, anon, authenticated;

-- Helper: strict server-side check whether customer is eligible for COD right now
CREATE OR REPLACE FUNCTION public._is_customer_cod_eligible(p_customer_uid UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_blocked BOOLEAN;
  v_cur TEXT := public._current_pkt_month_key();
  v_prev TEXT := public._previous_pkt_month_key();
BEGIN
  SELECT cod_blocked INTO v_blocked FROM public.customers WHERE uid = p_customer_uid;
  IF COALESCE(v_blocked, FALSE) THEN
    RETURN FALSE;
  END IF;
  -- Eligible if customer qualified in current PKT month OR previous PKT month (monthly renewal)
  RETURN EXISTS (
    SELECT 1 FROM public.customer_monthly_qualifications q
    WHERE q.customer_uid = p_customer_uid
      AND q.month_key IN (v_cur, v_prev)
      AND q.is_qualified = TRUE
  );
END;
$$;

-- Helper: validate & compute one-time loyalty reward discount strictly on server
CREATE OR REPLACE FUNCTION public._validate_loyalty_reward(
  p_customer_uid UUID,
  p_reward_code TEXT,
  p_items JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_code TEXT := UPPER(TRIM(COALESCE(p_reward_code, '')));
  v_reward RECORD;
  v_item JSONB;
  v_best_price INT := 0;
  v_cat_id TEXT;
  v_size TEXT;
  v_qty INT;
  v_unit INT;
  v_is_bundle BOOLEAN;
  v_disc INT := 0;
BEGIN
  IF v_code = '' THEN
    RETURN jsonb_build_object('applied', FALSE, 'discount_pkr', 0);
  END IF;

  SELECT * INTO v_reward
  FROM public.loyalty_rewards
  WHERE customer_uid = p_customer_uid
    AND UPPER(reward_code) = v_code
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'REWARD_CODE_INVALID';
  END IF;
  IF v_reward.status <> 'AVAILABLE' THEN
    RAISE EXCEPTION 'REWARD_CODE_ALREADY_USED_OR_EXPIRED';
  END IF;
  IF v_reward.expires_at IS NOT NULL AND v_reward.expires_at < NOW() THEN
    UPDATE public.loyalty_rewards SET status = 'EXPIRED' WHERE id = v_reward.id;
    RAISE EXCEPTION 'REWARD_CODE_EXPIRED';
  END IF;

  -- Eligible item (discount applies to 1 unit): Large (FULL) non-bundle pizza OR deal/bundle strictly under max_deal_price_pkr (PKR 1,500)
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb))
  LOOP
    v_qty := COALESCE((v_item ->> 'quantity')::INT, 1);
    IF v_qty <= 0 THEN
      CONTINUE;
    END IF;
    v_size := UPPER(COALESCE(v_item ->> 'size', 'STANDARD'));
    v_unit := COALESCE((v_item ->> 'unit_retail_pkr')::INT, 0);
    v_is_bundle := COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE);
    SELECT category_id INTO v_cat_id FROM public.products WHERE id = (v_item ->> 'product_id');

    IF (v_cat_id = 'PIZZA' AND v_size = 'FULL' AND NOT v_is_bundle)
       OR ((v_is_bundle OR v_cat_id = 'DEALS') AND v_unit > 0 AND v_unit < v_reward.max_deal_price_pkr) THEN
      IF v_unit > v_best_price THEN
        v_best_price := v_unit;
      END IF;
    END IF;
  END LOOP;

  IF v_best_price <= 0 THEN
    RAISE EXCEPTION 'REWARD_NOT_ELIGIBLE_FOR_CART';
  END IF;

  v_disc := LEAST(ROUND((v_best_price * v_reward.discount_percent) / 100.0)::INT, v_best_price);

  RETURN jsonb_build_object(
    'applied', TRUE,
    'reward_id', v_reward.id,
    'reward_code', v_reward.reward_code,
    'discount_pkr', v_disc,
    'discount_percent', v_reward.discount_percent
  );
END;
$$;

-- Customer-facing read-only loyalty & COD eligibility summary
CREATE OR REPLACE FUNCTION public.get_my_loyalty_summary()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cfg JSONB := public._get_loyalty_config();
  v_cur TEXT := public._current_pkt_month_key();
  v_prev TEXT := public._previous_pkt_month_key();
  v_month_start TIMESTAMPTZ := (to_date(v_cur || '-01', 'YYYY-MM-DD')::TIMESTAMP AT TIME ZONE 'Asia/Karachi');
  v_month_end TIMESTAMPTZ := ((to_date(v_cur || '-01', 'YYYY-MM-DD') + INTERVAL '1 month')::TIMESTAMP AT TIME ZONE 'Asia/Karachi');
  v_threshold INT := GREATEST(COALESCE((v_cfg ->> 'minimum_monthly_qualifying_orders')::INT, 5), 1);
  v_milestone INT := GREATEST(COALESCE((v_cfg ->> 'reward_milestone_coins')::INT, 50), 1);
  v_cur_count INT := 0;
  v_cod_eligible BOOLEAN := FALSE;
  v_cod_blocked BOOLEAN := FALSE;
  v_is_premium BOOLEAN := FALSE;
  v_total_coins INT := 0;
  v_rewards JSONB;
  v_history JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  SELECT
    COALESCE(cod_blocked, FALSE),
    COALESCE(is_premium_customer, FALSE),
    COALESCE(total_coins, 0)
  INTO v_cod_blocked, v_is_premium, v_total_coins
  FROM public.customers WHERE uid = v_uid;

  SELECT COUNT(*)::INT INTO v_cur_count
  FROM public.orders o
  JOIN public.payments p ON p.order_id = o.id
  WHERE o.customer_id = v_uid
    AND o.status = 'DELIVERED'
    AND o.delivered_at >= v_month_start
    AND o.delivered_at < v_month_end
    AND o.payment_status IN ('PAYMENT_VERIFIED','COLLECTED','SETTLED')
    AND p.status IN ('PREPAID_VERIFIED','COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT')
    AND p.amount_collected_pkr >= p.amount_expected_pkr;

  v_cod_eligible := public._is_customer_cod_eligible(v_uid);

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rewards
  FROM (
    SELECT reward_code, milestone_coins, discount_percent, max_deal_price_pkr, status,
           to_char(redeemed_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD') AS redeemed_label
    FROM public.loyalty_rewards
    WHERE customer_uid = v_uid
    ORDER BY created_at DESC
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_history
  FROM (
    SELECT month_key, qualifying_orders_count, threshold_snapshot, is_qualified, coins_awarded
    FROM public.customer_monthly_qualifications
    WHERE customer_uid = v_uid
    ORDER BY month_key DESC
    LIMIT 12
  ) t;

  RETURN jsonb_build_object(
    'current_month_key', v_cur,
    'previous_month_key', v_prev,
    'monthly_threshold', v_threshold,
    'current_month_qualifying_orders', v_cur_count,
    'is_cod_verified', v_cod_eligible,
    'cod_blocked', v_cod_blocked,
    'is_premium_customer', v_is_premium,
    'total_coins', v_total_coins,
    'reward_milestone_coins', v_milestone,
    'coins_to_next_reward', GREATEST(v_milestone - v_total_coins, 0),
    'rewards', v_rewards,
    'monthly_history', v_history
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_my_loyalty_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_loyalty_summary() TO authenticated;

-- Super Admin view of customer COD eligibility, coins & rewards
CREATE OR REPLACE FUNCTION public.admin_get_customer_loyalty_detail(p_customer_uid UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cust RECORD;
  v_history JSONB;
  v_ledger JSONB;
  v_rewards JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT * INTO v_cust FROM public.customers WHERE uid = p_customer_uid;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_history
  FROM (
    SELECT month_key, qualifying_orders_count, threshold_snapshot, is_qualified, coins_awarded
    FROM public.customer_monthly_qualifications
    WHERE customer_uid = p_customer_uid ORDER BY month_key DESC LIMIT 24
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_ledger
  FROM (
    SELECT delta_coins, reason, COALESCE(month_key, '') AS month_key, notes,
           to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.coin_ledger
    WHERE customer_uid = p_customer_uid ORDER BY created_at DESC LIMIT 50
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rewards
  FROM (
    SELECT reward_code, milestone_coins, discount_percent, max_deal_price_pkr, status,
           to_char(created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD') AS issued_label,
           to_char(redeemed_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD') AS redeemed_label
    FROM public.loyalty_rewards
    WHERE customer_uid = p_customer_uid ORDER BY created_at DESC
  ) t;

  RETURN jsonb_build_object(
    'customer_uid', p_customer_uid,
    'is_cod_verified', public._is_customer_cod_eligible(p_customer_uid),
    'cod_blocked', COALESCE(v_cust.cod_blocked, FALSE),
    'is_premium_customer', COALESCE(v_cust.is_premium_customer, FALSE),
    'total_coins', COALESCE(v_cust.total_coins, 0),
    'monthly_history', v_history,
    'coin_ledger', v_ledger,
    'rewards', v_rewards
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_get_customer_loyalty_detail(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_customer_loyalty_detail(UUID) TO authenticated;

-- ============================================================================
-- 4. PREPAID-FIRST ORDER FLOW, ADMIN APPROVAL & HARDENED COD ORDER RPC
-- ============================================================================

-- Note: No live payment gateway is integrated yet. place_prepaid_order creates
-- an order in AWAITING_PAYMENT and NEVER dispatches it to a merchant until a
-- trusted backend / Super Admin confirms payment via admin_verify_prepaid_payment
-- and then dispatches via admin_approve_and_dispatch_order.
DROP FUNCTION IF EXISTS public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT);
CREATE OR REPLACE FUNCTION public.validate_checkout(
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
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
  v_res JSONB;
  v_prep INT;
  v_reward_res JSONB;
  v_subtotal INT := 0;
  v_delivery INT := 0;
  v_promo_disc INT := 0;
  v_reward_disc INT := 0;
  v_total_disc INT := 0;
  v_final_total INT := 0;
BEGIN
  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'CANNOT_COMBINE_REWARD_AND_PROMO');
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RETURN v_res;
  END IF;

  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL THEN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION 'AUTH_REQUIRED';
    END IF;
    v_reward_res := public._validate_loyalty_reward(v_uid, p_reward_code, v_res -> 'items');
    v_reward_disc := COALESCE((v_reward_res ->> 'discount_pkr')::INT, 0);
  END IF;

  v_subtotal := (v_res ->> 'subtotal_pkr')::INT;
  v_delivery := (v_res ->> 'delivery_fee_pkr')::INT;
  v_promo_disc := COALESCE((v_res ->> 'discount_pkr')::INT, 0);
  v_total_disc := LEAST(v_promo_disc + v_reward_disc, v_subtotal);
  v_final_total := GREATEST(0, v_subtotal + v_delivery - v_total_disc);
  v_prep := COALESCE((v_res -> 'winner' ->> 'avg_prep_minutes')::INT, 25);

  -- Strip ALL merchant identity, supply cost & margin fields before returning!
  RETURN jsonb_build_object(
    'eligible', TRUE,
    'area_id', v_res ->> 'area_id',
    'area_name', v_res ->> 'area_name',
    'subtotal_pkr', v_subtotal,
    'delivery_fee_pkr', v_delivery,
    'discount_pkr', v_total_disc,
    'total_pkr', v_final_total,
    'estimated_delivery_label', (v_prep) || '-' || (v_prep + 10) || ' min',
    'item_count', (SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) FROM jsonb_array_elements(v_res -> 'items') e)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT, TEXT) TO authenticated;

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

  -- Prevent combining reward code with promo code unless explicitly allowed
  IF NULLIF(TRIM(COALESCE(p_reward_code, '')), '') IS NOT NULL
     AND NULLIF(TRIM(COALESCE(p_promo_code, '')), '') IS NOT NULL THEN
    RAISE EXCEPTION 'CANNOT_COMBINE_REWARD_AND_PROMO';
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'COVERAGE_UNAVAILABLE');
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

  -- Insert in AWAITING_PAYMENT — NOT dispatched to merchant yet!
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

  -- Atomically reserve loyalty reward if used (finalized to REDEEMED upon delivery; restored on cancel/reject)
  IF COALESCE((v_reward_res ->> 'applied')::BOOLEAN, FALSE) THEN
    UPDATE public.loyalty_rewards
    SET status = 'RESERVED', redeemed_order_id = v_order_id, redeemed_at = NULL
    WHERE id = (v_reward_res ->> 'reward_id')::UUID;
  END IF;

  -- Clear cart (note: customers.total_orders_count is incremented ONCE by 005 trigger!)
  DELETE FROM public.cart_items WHERE customer_id = v_uid;

  -- Notify customer and Super Admin ONLY (NEVER dispatch/notify merchant before payment verification & approval)
  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_uid, 'CUSTOMER', 'ORDER_UPDATE',
    'Order ' || v_order_code || ' Created — Awaiting Payment',
    'Pay Rs. ' || v_final_total || '. Your order will be sent to the partner kitchen after payment verification and approval.',
    v_order_id
  );

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  SELECT p.id, 'SUPER_ADMIN', 'SYSTEM',
         'Prepaid Order Awaiting Verification: ' || v_order_code,
         'Rs. ' || v_final_total || ' • ' || v_profile.full_name,
         v_order_id
  FROM public.profiles p
  WHERE p.role = 'SUPER_ADMIN' AND p.status = 'ACTIVE';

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

-- Hardened place_cod_order: STRICTLY restricted to Verified Customers (5 qualifying orders/month PKT)
-- Supports loyalty rewards (RESERVED until delivery) and avoids duplicate total_orders_count increment.
DROP FUNCTION IF EXISTS public.place_cod_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT);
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
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'COVERAGE_UNAVAILABLE');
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

  -- COD orders enter AWAITING_ADMIN_APPROVAL (dispatched to merchant upon approval)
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

  -- Atomically reserve loyalty reward if used (finalized on delivery; restored on cancel/reject)
  IF COALESCE((v_reward_res ->> 'applied')::BOOLEAN, FALSE) THEN
    UPDATE public.loyalty_rewards
    SET status = 'RESERVED', redeemed_order_id = v_order_id, redeemed_at = NULL
    WHERE id = (v_reward_res ->> 'reward_id')::UUID;
  END IF;

  -- Clear cart (total_orders_count incremented ONCE by 005 trigger trg_orders_increment_customer_count)
  DELETE FROM public.cart_items WHERE customer_id = v_uid;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_uid, 'CUSTOMER', 'ORDER_UPDATE',
    'COD Order ' || v_order_code || ' Placed — Pending Approval',
    'Your verified COD order is awaiting Super Admin approval before kitchen dispatch.',
    v_order_id
  );

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  SELECT p.id, 'SUPER_ADMIN', 'SYSTEM',
         'COD Order Awaiting Approval: ' || v_order_code,
         'Rs. ' || v_final_total || ' • ' || v_profile.full_name,
         v_order_id
  FROM public.profiles p
  WHERE p.role = 'SUPER_ADMIN' AND p.status = 'ACTIVE';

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

-- Super Admin step 1: verify prepaid payment (separate from order approval!)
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

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
    'Payment Verified: #' || v_order.order_code,
    'Your payment (Ref: ' || v_ref || ') is confirmed. Order is now queued for admin approval.',
    p_order_id
  );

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

-- Super Admin step 2: approve & dispatch order to selected eligible merchant
CREATE OR REPLACE FUNCTION public.admin_approve_and_dispatch_order(
  p_order_id UUID,
  p_notes TEXT DEFAULT 'Approved for merchant dispatch'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status <> 'AWAITING_ADMIN_APPROVAL' THEN
    RAISE EXCEPTION 'ORDER_NOT_AWAITING_APPROVAL';
  END IF;

  -- Strictly block dispatching unpaid/unverified prepaid orders!
  IF v_order.payment_method = 'PREPAID' AND v_order.payment_status <> 'PAYMENT_VERIFIED' THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;

  UPDATE public.orders SET
    status = 'PLACED',
    admin_approved_at = NOW(),
    admin_approved_by_uid = auth.uid(),
    status_history = status_history || jsonb_build_array(
      jsonb_build_object('status', 'ADMIN_APPROVED_DISPATCHED', 'by', 'SUPER_ADMIN', 'at', NOW())
    ),
    updated_at = NOW()
  WHERE id = p_order_id;

  -- NOW notify merchant and customer
  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  SELECT m.owner_uid, 'MERCHANT', 'NEW_ORDER',
         'Approved Order ' || v_order.order_code,
         v_order.item_count || ' items • Total Rs. ' || v_order.total_pkr,
         p_order_id
  FROM public.merchants m
  WHERE m.id = v_order.merchant_id AND m.owner_uid IS NOT NULL;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
    'Order Approved: #' || v_order.order_code,
    'Your order has been approved and sent to our partner kitchen.',
    p_order_id
  );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'APPROVE_DISPATCH_ORDER', 'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'payment_method', v_order.payment_method, 'payment_status', v_order.payment_status),
    jsonb_build_object('status', 'PLACED', 'merchant_id', v_order.merchant_id),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Approved for dispatch')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_approve_and_dispatch_order(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_approve_and_dispatch_order(UUID, TEXT) TO authenticated;

-- Harden dispatch_rider_offers: PREPAID orders MUST mask cash collection as 0 PKR in offers & alerts
CREATE OR REPLACE FUNCTION public.dispatch_rider_offers(
  p_order_id UUID,
  p_wave_number INT DEFAULT 1
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order RECORD;
  v_cfg JSONB;
  v_ttl_sec INT;
  v_max_waves INT;
  v_rider RECORD;
  v_count INT := 0;
  v_offer_id TEXT;
  v_cod_collect_pkr INT;
  v_alert_body TEXT;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS NOT NULL
     OR v_order.status IN ('AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','DELIVERED','CANCELLED','REJECTED') THEN
    RETURN jsonb_build_object('dispatched', 0, 'reason', 'ORDER_NOT_ELIGIBLE');
  END IF;

  SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'rider_dispatch';
  v_ttl_sec := COALESCE((v_cfg ->> 'offer_ttl_seconds')::INT, 45);
  v_max_waves := COALESCE((v_cfg ->> 'max_waves')::INT, 3);

  IF p_wave_number > v_max_waves THEN
    UPDATE public.orders SET status = 'NO_RIDER_AVAILABLE', updated_at = NOW() WHERE id = p_order_id;
    RETURN jsonb_build_object('dispatched', 0, 'status', 'NO_RIDER_AVAILABLE');
  END IF;

  v_cod_collect_pkr := CASE WHEN v_order.payment_method = 'COD' THEN v_order.total_pkr ELSE 0 END;
  v_alert_body := CASE
    WHEN v_order.payment_method = 'COD' THEN 'COD Rs. ' || v_order.total_pkr
    ELSE 'PREPAID (Paid) • Collect Rs. 0'
  END || ' • Accept within ' || v_ttl_sec || 's';

  -- Strictly isolate to riders belonging to v_order.merchant_id!
  FOR v_rider IN
    SELECT r.* FROM public.riders r
    WHERE r.merchant_id = v_order.merchant_id
      AND r.status = 'ACTIVE'
      AND r.is_online = TRUE
      AND r.is_available = TRUE
      AND r.active_order_id IS NULL
      AND (
        p_wave_number = v_max_waves OR NOT EXISTS (
          SELECT 1 FROM public.rider_offers ro
          WHERE ro.order_id = p_order_id AND ro.rider_id = r.id
            AND ro.status IN ('DECLINED','EXPIRED')
        )
      )
  LOOP
    v_offer_id := p_order_id::TEXT || '_' || p_wave_number || '_' || v_rider.id;
    INSERT INTO public.rider_offers (
      id, order_id, order_code, merchant_id, rider_id, rider_uid, wave_number,
      pickup_label, dropoff_area, dropoff_short_address, cod_amount_pkr,
      status, expires_at
    ) VALUES (
      v_offer_id, p_order_id, v_order.order_code, v_order.merchant_id,
      v_rider.id, v_rider.uid, p_wave_number,
      v_order.merchant_display_label,
      COALESCE(v_order.delivery_address_snapshot ->> 'area_name', ''),
      COALESCE(v_order.delivery_address_snapshot ->> 'full_address', ''),
      v_cod_collect_pkr, 'PENDING', NOW() + make_interval(secs => v_ttl_sec)
    )
    ON CONFLICT (id) DO NOTHING;

    IF v_rider.uid IS NOT NULL THEN
      INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id, related_offer_id)
      VALUES (v_rider.uid, 'RIDER', 'RIDER_OFFER', 'New Delivery: ' || v_order.order_code,
              v_alert_body, p_order_id, v_offer_id);
    END IF;
    v_count := v_count + 1;
  END LOOP;

  IF v_count = 0 THEN
    UPDATE public.orders SET status = 'NO_RIDER_AVAILABLE', updated_at = NOW() WHERE id = p_order_id;
    RETURN jsonb_build_object('dispatched', 0, 'status', 'NO_RIDER_AVAILABLE');
  END IF;

  UPDATE public.orders
  SET status = 'RIDER_OFFERED',
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', 'RIDER_OFFERED', 'wave', p_wave_number, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

  RETURN jsonb_build_object('dispatched', v_count, 'wave', p_wave_number, 'ttl_seconds', v_ttl_sec);
END;
$$;
REVOKE ALL ON FUNCTION public.dispatch_rider_offers(UUID, INT) FROM PUBLIC, anon, authenticated;

-- Harden merchant_order_action: block pre-dispatch orders, enforce state machine, restore reserved rewards on REJECT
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
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', v_next, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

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
-- 5. DELIVERY vs EXPLICIT COD COLLECTION (NO AUTO-COLLECTED ON DELIVERED!)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.rider_order_action(
  p_order_id UUID,
  p_action TEXT,
  p_cod_collected_pkr INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider_id TEXT := public.current_rider_id();
  v_order RECORD;
  v_act TEXT := UPPER(COALESCE(p_action, ''));
  v_next TEXT;
  v_allowed BOOLEAN := FALSE;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.rider_id IS DISTINCT FROM v_rider_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ORDER';
  END IF;

  v_next := CASE v_act
    WHEN 'PICKED_UP' THEN 'PICKED_UP'
    WHEN 'ON_THE_WAY' THEN 'ON_THE_WAY'
    WHEN 'DELIVERED' THEN 'DELIVERED'
    ELSE NULL
  END;
  IF v_next IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;

  v_allowed := CASE
    WHEN v_act = 'PICKED_UP' AND v_order.status = 'RIDER_ASSIGNED' THEN TRUE
    WHEN v_act = 'ON_THE_WAY' AND v_order.status = 'PICKED_UP' THEN TRUE
    WHEN v_act = 'DELIVERED' AND v_order.status = 'ON_THE_WAY' THEN TRUE
    ELSE FALSE
  END;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'INVALID_ORDER_TRANSITION: % -> %', v_order.status, v_next;
  END IF;

  -- CRITICAL: Marking DELIVERED must NEVER auto-mark COD as COLLECTED!
  -- Delivery completion and cash collection are strictly separate audited steps.
  UPDATE public.orders
  SET status = v_next,
      delivered_at = CASE WHEN v_next = 'DELIVERED' THEN NOW() ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object('status', v_next, 'at', NOW(), 'by_role', public.current_user_role())
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_next = 'DELIVERED' THEN
    UPDATE public.riders
      SET is_available = TRUE, active_order_id = NULL, last_seen_at = NOW(), updated_at = NOW()
      WHERE id = v_order.rider_id;
    UPDATE public.commission_records
      SET status = 'FINALIZED', finalized_at = NOW()
      WHERE order_id = p_order_id;

    -- Finalize any RESERVED loyalty reward on this order upon delivery
    UPDATE public.loyalty_rewards
      SET status = 'REDEEMED', redeemed_at = COALESCE(redeemed_at, NOW())
      WHERE redeemed_order_id = p_order_id AND status = 'RESERVED';

    -- For PREPAID orders already verified, evaluate monthly loyalty qualification right away
    IF v_order.payment_method = 'PREPAID' AND v_order.payment_status = 'PAYMENT_VERIFIED' THEN
      PERFORM public.evaluate_customer_monthly_qualification(
        v_order.customer_id,
        to_char(NOW() AT TIME ZONE 'Asia/Karachi', 'YYYY-MM')
      );
    END IF;
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (
    v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE',
    'Order ' || v_order.order_code || ': ' || REPLACE(v_next, '_', ' '),
    CASE v_next
      WHEN 'PICKED_UP' THEN 'Your rider picked up your sealed order.'
      WHEN 'ON_THE_WAY' THEN 'Your rider is on the way! Rider chat is now open.'
      WHEN 'DELIVERED' THEN 'Delivered safely. Rider chat is now closed. Enjoy your BFC meal!'
      ELSE 'Your order status has been updated.'
    END,
    v_order.id
  );

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'status', v_next,
    'payment_status', v_order.payment_status,
    'cod_collection_required', (v_next = 'DELIVERED' AND v_order.payment_method = 'COD' AND v_order.payment_status = 'PENDING')
  );
END;
$$;
GRANT EXECUTE ON FUNCTION public.rider_order_action(UUID, TEXT, INT) TO authenticated;

-- Explicit COD cash collection RPC (separate from DELIVERED!)
CREATE OR REPLACE FUNCTION public.rider_record_cod_collection(
  p_order_id UUID,
  p_amount_collected_pkr INT,
  p_outcome TEXT,
  p_notes TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rider_id TEXT := public.current_rider_id();
  v_order RECORD;
  v_pay RECORD;
  v_out TEXT := UPPER(TRIM(COALESCE(p_outcome, '')));
  v_new_pay_status TEXT;
  v_new_order_pay_status TEXT;
BEGIN
  IF v_out NOT IN ('FULL','PARTIAL','NONE','DISPUTED') THEN
    RAISE EXCEPTION 'INVALID_COLLECTION_OUTCOME';
  END IF;
  IF p_amount_collected_pkr < 0 THEN
    RAISE EXCEPTION 'INVALID_COD_AMOUNT';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.rider_id IS DISTINCT FROM v_rider_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ORDER';
  END IF;
  IF v_order.payment_method <> 'COD' THEN
    RAISE EXCEPTION 'NOT_A_COD_ORDER';
  END IF;
  IF v_order.status <> 'DELIVERED' THEN
    RAISE EXCEPTION 'ORDER_NOT_DELIVERED_YET';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_RECORD_NOT_FOUND'; END IF;

  -- Prevent duplicate finalized collection
  IF v_pay.status IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT') THEN
    RAISE EXCEPTION 'COD_ALREADY_COLLECTED';
  END IF;

  IF v_out = 'FULL' AND p_amount_collected_pkr <> v_pay.amount_expected_pkr THEN
    RAISE EXCEPTION 'FULL_AMOUNT_MISMATCH';
  END IF;
  IF v_out = 'PARTIAL' AND (p_amount_collected_pkr <= 0 OR p_amount_collected_pkr >= v_pay.amount_expected_pkr) THEN
    RAISE EXCEPTION 'INVALID_PARTIAL_AMOUNT';
  END IF;
  IF v_out = 'NONE' AND p_amount_collected_pkr <> 0 THEN
    RAISE EXCEPTION 'NONE_REQUIRES_ZERO_AMOUNT';
  END IF;

  v_new_pay_status := CASE v_out
    WHEN 'FULL' THEN 'COLLECTED_BY_RIDER'
    WHEN 'PARTIAL' THEN 'PARTIAL_COLLECTION'
    WHEN 'NONE' THEN 'FAILED_COLLECTION'
    ELSE 'DISPUTED'
  END;

  v_new_order_pay_status := CASE v_out
    WHEN 'FULL' THEN 'COLLECTED'
    WHEN 'PARTIAL' THEN 'PARTIAL'
    WHEN 'NONE' THEN 'FAILED'
    ELSE 'DISPUTED'
  END;

  UPDATE public.payments SET
    status = v_new_pay_status,
    amount_collected_pkr = p_amount_collected_pkr,
    collection_outcome = v_out,
    collection_notes = COALESCE(TRIM(p_notes), ''),
    collected_at = CASE WHEN v_out IN ('FULL','PARTIAL') THEN NOW() ELSE collected_at END,
    updated_at = NOW()
  WHERE id = v_pay.id;

  UPDATE public.orders SET
    payment_status = v_new_order_pay_status,
    updated_at = NOW()
  WHERE id = p_order_id;

  -- Evaluate monthly qualification only when cash is fully verified
  IF v_out = 'FULL' THEN
    PERFORM public.evaluate_customer_monthly_qualification(
      v_order.customer_id,
      to_char(COALESCE(v_order.delivered_at, NOW()) AT TIME ZONE 'Asia/Karachi', 'YYYY-MM')
    );
  ELSE
    INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
    SELECT p.id, p.role, 'SYSTEM',
           'COD ' || v_out || ' on ' || v_order.order_code,
           'Expected Rs. ' || v_pay.amount_expected_pkr || ', recorded Rs. ' || p_amount_collected_pkr || '.',
           p_order_id
    FROM public.profiles p
    WHERE p.role = 'SUPER_ADMIN' AND p.status = 'ACTIVE';
  END IF;

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'payment_status', v_new_pay_status,
    'amount_collected_pkr', p_amount_collected_pkr,
    'outcome', v_out
  );
END;
$$;
REVOKE ALL ON FUNCTION public.rider_record_cod_collection(UUID, INT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rider_record_cod_collection(UUID, INT, TEXT, TEXT) TO authenticated;

-- ============================================================================
-- 6. RIDER-ONLY ORDER CHAT RPCs (ACTIVE ON_THE_WAY ONLY)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_order_chat_messages(p_order_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_order RECORD;
  v_msgs JSONB;
  v_can_send BOOLEAN := FALSE;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;

  IF NOT (
    public.is_super_admin()
    OR v_order.customer_id = v_uid
    OR (v_order.rider_id IS NOT NULL AND v_order.rider_id = public.current_rider_id())
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN_ORDER_CHAT';
  END IF;

  v_can_send := (
    v_order.status = 'ON_THE_WAY'
    AND v_order.rider_id IS NOT NULL
    AND (v_order.customer_id = v_uid OR v_order.rider_id = public.current_rider_id())
  );

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_msgs
  FROM (
    SELECT id, sender_role, body,
           (sender_uid = v_uid) AS is_mine,
           to_char(created_at AT TIME ZONE 'Asia/Karachi', 'HH24:MI') AS sent_time
    FROM public.order_chat_messages
    WHERE order_id = p_order_id
    ORDER BY created_at ASC
    LIMIT 200
  ) t;

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'order_status', v_order.status,
    'chat_open', (v_order.status = 'ON_THE_WAY' AND v_order.rider_id IS NOT NULL),
    'can_send', v_can_send,
    'messages', v_msgs
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_order_chat_messages(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_order_chat_messages(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_order_chat_message(
  p_order_id UUID,
  p_body TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_body TEXT := TRIM(COALESCE(p_body, ''));
  v_order RECORD;
  v_role TEXT;
  v_msg_id UUID;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF char_length(v_body) < 1 OR char_length(v_body) > 1000 THEN
    RAISE EXCEPTION 'INVALID_MESSAGE_LENGTH';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;

  IF v_order.status <> 'ON_THE_WAY' OR v_order.rider_id IS NULL THEN
    RAISE EXCEPTION 'ORDER_CHAT_CLOSED';
  END IF;

  IF v_order.customer_id = v_uid THEN
    v_role := 'CUSTOMER';
  ELSIF v_order.rider_id = public.current_rider_id() THEN
    v_role := 'RIDER';
  ELSE
    RAISE EXCEPTION 'FORBIDDEN_ORDER_CHAT';
  END IF;

  INSERT INTO public.order_chat_messages (order_id, sender_uid, sender_role, body)
  VALUES (p_order_id, v_uid, v_role, v_body)
  RETURNING id INTO v_msg_id;

  RETURN jsonb_build_object(
    'id', v_msg_id,
    'order_id', p_order_id,
    'sender_role', v_role,
    'body', v_body,
    'sent_time', to_char(NOW() AT TIME ZONE 'Asia/Karachi', 'HH24:MI')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.send_order_chat_message(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_order_chat_message(UUID, TEXT) TO authenticated;

-- ============================================================================
-- 7. HARDENED ADMIN RPCs (AUDIT FIXES FROM PROMPT 08)
-- ============================================================================

-- 7a. Reassign rider: updates order_items.rider_id, blocks busy rider, expires pending rider_offers
CREATE OR REPLACE FUNCTION public.admin_reassign_order_rider(
  p_order_id UUID,
  p_rider_id TEXT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_order RECORD;
  v_rider RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status IN ('AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','DELIVERED','CANCELLED','REJECTED') THEN
    RAISE EXCEPTION 'ORDER_NOT_REASSIGNABLE';
  END IF;

  SELECT * INTO v_rider FROM public.riders WHERE id = p_rider_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RIDER_NOT_FOUND'; END IF;
  IF v_rider.status <> 'ACTIVE' THEN RAISE EXCEPTION 'RIDER_SUSPENDED'; END IF;
  IF v_rider.active_order_id IS NOT NULL AND v_rider.active_order_id <> p_order_id THEN
    RAISE EXCEPTION 'RIDER_BUSY_WITH_ANOTHER_ORDER';
  END IF;

  IF v_order.rider_id IS NOT NULL AND v_order.rider_id <> p_rider_id THEN
    UPDATE public.riders
    SET active_order_id = NULL, is_available = TRUE, updated_at = NOW()
    WHERE id = v_order.rider_id AND active_order_id = p_order_id;
  END IF;

  UPDATE public.riders
  SET active_order_id = p_order_id, is_available = FALSE, updated_at = NOW()
  WHERE id = p_rider_id;

  -- Expire any pending rider offers for this order so two riders cannot accept
  UPDATE public.rider_offers
  SET status = 'EXPIRED', responded_at = NOW()
  WHERE order_id = p_order_id AND status = 'PENDING';

  UPDATE public.orders
  SET rider_id = v_rider.id,
      rider_code = v_rider.rider_code,
      rider_name = v_rider.full_name,
      status = CASE WHEN status IN ('READY_FOR_PICKUP','RIDER_OFFERED','NO_RIDER_AVAILABLE') THEN 'RIDER_ASSIGNED' ELSE status END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object('status', 'RIDER_REASSIGNED', 'rider_code', v_rider.rider_code, 'reason', v_reason, 'at', NOW())
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  UPDATE public.order_items SET rider_id = v_rider.id WHERE order_id = p_order_id;
  UPDATE public.payments SET rider_id = v_rider.id, updated_at = NOW() WHERE order_id = p_order_id;

  IF v_rider.uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
    VALUES (v_rider.uid, 'RIDER', 'RIDER_OFFER', 'Order Assigned: #' || v_order.order_code, 'Assigned by Super Admin. Reason: ' || v_reason, p_order_id);
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Rider Updated for #' || v_order.order_code, 'Rider ' || v_rider.full_name || ' (' || v_rider.rider_code || ') is assigned to your order.', p_order_id);

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'REASSIGN_ORDER_RIDER', 'orders', p_order_id::TEXT,
    jsonb_build_object('rider_id', v_order.rider_id, 'order_code', v_order.order_code),
    jsonb_build_object('rider_id', v_rider.id, 'rider_code', v_rider.rider_code),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reassign_order_rider(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reassign_order_rider(UUID, TEXT, TEXT) TO authenticated;

-- 7b. Override order status: strictly blocks unpaid/unapproved dispatch & restores reserved rewards on cancel
CREATE OR REPLACE FUNCTION public.admin_update_order_status(
  p_order_id UUID,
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
  v_order RECORD;
  v_restored_id UUID;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN (
    'AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','PLACED','MERCHANT_ACCEPTED',
    'PREPARING','READY_FOR_PICKUP','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY',
    'DELIVERED','CANCELLED'
  ) THEN
    RAISE EXCEPTION 'INVALID_ORDER_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;

  IF v_order.status IN ('DELIVERED','CANCELLED','REJECTED') THEN
    RAISE EXCEPTION 'ORDER_ALREADY_FINAL';
  END IF;
  IF v_target IN ('AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL') THEN
    RAISE EXCEPTION 'INVALID_STATUS_TRANSITION';
  END IF;
  IF v_order.status = 'AWAITING_PAYMENT' AND v_target <> 'CANCELLED' THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;
  IF v_order.status = 'AWAITING_ADMIN_APPROVAL' AND v_target <> 'CANCELLED' THEN
    RAISE EXCEPTION 'ORDER_MUST_BE_APPROVED_FIRST';
  END IF;
  IF v_order.payment_method = 'PREPAID' AND v_target <> 'CANCELLED'
     AND v_order.payment_status NOT IN ('PAYMENT_VERIFIED','SETTLED') THEN
    RAISE EXCEPTION 'PREPAID_PAYMENT_NOT_VERIFIED';
  END IF;
  IF v_target IN ('RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY') AND v_order.rider_id IS NULL THEN
    RAISE EXCEPTION 'RIDER_REQUIRED_FOR_STATUS';
  END IF;

  UPDATE public.orders
  SET status = v_target,
      payment_status = CASE WHEN v_target = 'CANCELLED' THEN 'CANCELLED' ELSE payment_status END,
      delivered_at = CASE WHEN v_target = 'DELIVERED' THEN COALESCE(delivered_at, NOW()) ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(
        jsonb_build_object('status', v_target, 'by', 'SUPER_ADMIN', 'reason', v_reason, 'at', NOW())
      ),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_target IN ('CANCELLED', 'DELIVERED') THEN
    IF v_order.rider_id IS NOT NULL THEN
      UPDATE public.riders
      SET active_order_id = NULL, is_available = TRUE, updated_at = NOW()
      WHERE id = v_order.rider_id AND active_order_id = p_order_id;
    END IF;
    UPDATE public.rider_offers
    SET status = 'EXPIRED', responded_at = NOW()
    WHERE order_id = p_order_id AND status = 'PENDING';
  END IF;

  IF v_target = 'CANCELLED' THEN
    UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;
    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;

    UPDATE public.loyalty_rewards
    SET status = CASE WHEN expires_at IS NOT NULL AND expires_at < NOW() THEN 'EXPIRED' ELSE 'AVAILABLE' END,
        redeemed_order_id = NULL,
        redeemed_at = NULL
    WHERE redeemed_order_id = p_order_id AND status IN ('RESERVED', 'REDEEMED')
    RETURNING id INTO v_restored_id;

    IF v_restored_id IS NOT NULL THEN
      INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
      VALUES (
        auth.uid(), 'SUPER_ADMIN', 'RESTORE_LOYALTY_REWARD', 'loyalty_rewards', v_restored_id::TEXT,
        jsonb_build_object('order_id', p_order_id, 'trigger', 'ADMIN_CANCELLED'),
        'Restored loyalty reward on cancelled order: ' || v_reason
      );
    END IF;
  ELSIF v_target = 'DELIVERED' THEN
    UPDATE public.commission_records SET status = 'FINALIZED', finalized_at = COALESCE(finalized_at, NOW())
    WHERE order_id = p_order_id AND status = 'PROVISIONAL';

    UPDATE public.loyalty_rewards
    SET status = 'REDEEMED', redeemed_at = COALESCE(redeemed_at, NOW())
    WHERE redeemed_order_id = p_order_id AND status = 'RESERVED';

    -- Intentionally DO NOT auto-mark payments as COLLECTED_BY_RIDER!
    IF v_order.payment_method = 'PREPAID' AND v_order.payment_status = 'PAYMENT_VERIFIED' THEN
      PERFORM public.evaluate_customer_monthly_qualification(
        v_order.customer_id,
        to_char(COALESCE(v_order.delivered_at, NOW()) AT TIME ZONE 'Asia/Karachi', 'YYYY-MM')
      );
    END IF;
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Order #' || v_order.order_code || ' — ' || REPLACE(v_target, '_', ' '), v_reason, p_order_id);

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'ADMIN_ORDER_STATUS_' || v_target, 'orders', p_order_id::TEXT,
    jsonb_build_object('status', v_order.status, 'order_code', v_order.order_code),
    jsonb_build_object('status', v_target),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_order_status(UUID, TEXT, TEXT) TO authenticated;

-- 7c. Admin COD reconciliation: strict amount-vs-outcome validation + loyalty re-evaluation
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
  v_order RECORD;
  v_outcome TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF v_target NOT IN ('COLLECTED_BY_RIDER','PARTIAL_COLLECTION','FAILED_COLLECTION','SETTLED_WITH_MERCHANT','DISPUTED') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_STATUS';
  END IF;
  IF p_amount_collected_pkr < 0 THEN RAISE EXCEPTION 'INVALID_COD_AMOUNT'; END IF;
  IF char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_NOT_FOUND'; END IF;
  IF v_pay.method <> 'COD' THEN RAISE EXCEPTION 'NOT_A_COD_ORDER'; END IF;
  IF v_pay.status = 'CANCELLED' THEN RAISE EXCEPTION 'CANNOT_RECONCILE_CANCELLED_PAYMENT'; END IF;

  IF v_target IN ('COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT')
     AND p_amount_collected_pkr <> v_pay.amount_expected_pkr THEN
    RAISE EXCEPTION 'FULL_AMOUNT_MISMATCH';
  END IF;
  IF v_target = 'PARTIAL_COLLECTION'
     AND (p_amount_collected_pkr <= 0 OR p_amount_collected_pkr >= v_pay.amount_expected_pkr) THEN
    RAISE EXCEPTION 'INVALID_PARTIAL_AMOUNT';
  END IF;
  IF v_target = 'FAILED_COLLECTION' AND p_amount_collected_pkr <> 0 THEN
    RAISE EXCEPTION 'NONE_REQUIRES_ZERO_AMOUNT';
  END IF;

  v_outcome := CASE v_target
    WHEN 'COLLECTED_BY_RIDER' THEN 'FULL'
    WHEN 'SETTLED_WITH_MERCHANT' THEN 'FULL'
    WHEN 'PARTIAL_COLLECTION' THEN 'PARTIAL'
    WHEN 'FAILED_COLLECTION' THEN 'NONE'
    ELSE 'DISPUTED'
  END;

  SELECT * INTO v_order FROM public.orders WHERE id = v_pay.order_id FOR UPDATE;

  UPDATE public.payments SET
    status = v_target,
    amount_collected_pkr = p_amount_collected_pkr,
    collection_outcome = v_outcome,
    collected_at = CASE WHEN v_target IN ('COLLECTED_BY_RIDER','PARTIAL_COLLECTION','SETTLED_WITH_MERCHANT') THEN COALESCE(collected_at, NOW()) ELSE collected_at END,
    settled_at = CASE WHEN v_target = 'SETTLED_WITH_MERCHANT' THEN COALESCE(settled_at, NOW()) ELSE settled_at END,
    verified_by_uid = auth.uid(),
    verified_at = NOW(),
    collection_notes = v_reason,
    updated_at = NOW()
  WHERE id = p_payment_id;

  UPDATE public.orders SET
    payment_status = CASE
      WHEN v_target = 'SETTLED_WITH_MERCHANT' THEN 'SETTLED'
      WHEN v_target = 'COLLECTED_BY_RIDER' THEN 'COLLECTED'
      WHEN v_target = 'PARTIAL_COLLECTION' THEN 'PARTIAL'
      WHEN v_target = 'FAILED_COLLECTION' THEN 'FAILED'
      WHEN v_target = 'DISPUTED' THEN 'DISPUTED'
      ELSE payment_status
    END,
    updated_at = NOW()
  WHERE id = v_pay.order_id;

  IF v_order.status = 'DELIVERED' THEN
    PERFORM public.evaluate_customer_monthly_qualification(
      v_order.customer_id,
      to_char(COALESCE(v_order.delivered_at, NOW()) AT TIME ZONE 'Asia/Karachi', 'YYYY-MM')
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'RECONCILE_COD_' || v_target, 'payments', p_payment_id::TEXT,
    jsonb_build_object('status', v_pay.status, 'collected', v_pay.amount_collected_pkr),
    jsonb_build_object('status', v_target, 'collected', p_amount_collected_pkr, 'outcome', v_outcome),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reconcile_cod_payment(UUID, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reconcile_cod_payment(UUID, TEXT, INT, TEXT) TO authenticated;

-- 7d. Settlement batch integrity: link explicit order_ids via merchant_settlement_items
-- Excludes uncollected COD, disputed, cancelled, unfinalized, and actively-batched orders.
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
  v_gross BIGINT := 0;
  v_promo BIGINT := 0;
  v_net BIGINT := 0;
  v_count INT := 0;
  v_id UUID;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;

  SELECT
    COUNT(*)::INT,
    COALESCE(SUM(c.total_supply_cost_pkr), 0)::BIGINT,
    COALESCE(SUM(c.merchant_promo_share_pkr), 0)::BIGINT
  INTO v_count, v_gross, v_promo
  FROM public.commission_records c
  JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.merchant_id = p_merchant_id
    AND c.status = 'FINALIZED'
    AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED')
    AND NOT EXISTS (
      SELECT 1 FROM public.merchant_settlement_items si
      WHERE si.order_id = c.order_id AND si.is_reversed = FALSE
    );

  v_net := GREATEST(v_gross - v_promo, 0);
  IF v_count = 0 OR v_net = 0 THEN
    RAISE EXCEPTION 'NO_ELIGIBLE_COLLECTED_ORDERS';
  END IF;

  INSERT INTO public.merchant_settlements (
    merchant_id, period_label, gross_supply_pkr, promo_share_pkr, net_payout_pkr, status, notes, created_by_uid
  )
  VALUES (
    p_merchant_id, COALESCE(NULLIF(TRIM(p_period_label), ''), 'Settlement Batch'),
    v_gross, v_promo, v_net, 'PENDING', COALESCE(TRIM(p_notes), ''), auth.uid()
  )
  RETURNING id INTO v_id;

  INSERT INTO public.merchant_settlement_items (
    settlement_id, order_id, merchant_id, supply_cost_pkr, merchant_promo_share_pkr, net_order_payout_pkr
  )
  SELECT
    v_id, c.order_id, c.merchant_id,
    c.total_supply_cost_pkr, c.merchant_promo_share_pkr,
    GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)
  FROM public.commission_records c
  JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.merchant_id = p_merchant_id
    AND c.status = 'FINALIZED'
    AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED')
    AND NOT EXISTS (
      SELECT 1 FROM public.merchant_settlement_items si
      WHERE si.order_id = c.order_id AND si.is_reversed = FALSE
    );

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'CREATE_SETTLEMENT', 'merchant_settlements', v_id::TEXT,
    jsonb_build_object('merchant_id', p_merchant_id, 'order_count', v_count, 'net_payout_pkr', v_net),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Settlement batch created')
  );

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_create_merchant_settlement(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_merchant_settlement(TEXT, TEXT, TEXT) TO authenticated;

-- Prevent PAID -> APPROVED regression & only settle explicitly linked orders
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

  IF v_s.status = 'PAID' THEN
    RAISE EXCEPTION 'SETTLEMENT_ALREADY_PAID_USE_REVERSAL';
  END IF;
  IF v_s.status = 'REVERSED' THEN
    RAISE EXCEPTION 'SETTLEMENT_REVERSED';
  END IF;
  IF v_target = 'PAID' AND v_s.status <> 'APPROVED' THEN
    RAISE EXCEPTION 'SETTLEMENT_MUST_BE_APPROVED_FIRST';
  END IF;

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
    FROM public.merchant_settlement_items si
    WHERE si.settlement_id = p_settlement_id
      AND p.order_id = si.order_id
      AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED');

    UPDATE public.orders o SET payment_status = 'SETTLED', updated_at = NOW()
    FROM public.merchant_settlement_items si
    WHERE si.settlement_id = p_settlement_id
      AND o.id = si.order_id
      AND o.payment_status IN ('COLLECTED','PAYMENT_VERIFIED');
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'SETTLEMENT_' || v_target, 'merchant_settlements', p_settlement_id::TEXT,
    jsonb_build_object('status', v_s.status),
    jsonb_build_object('status', v_target, 'payment_ref', NULLIF(TRIM(p_payment_reference), '')),
    COALESCE(NULLIF(TRIM(p_notes), ''), 'Settlement status updated')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_settlement_status(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_settlement_status(UUID, TEXT, TEXT, TEXT) TO authenticated;

-- Audited reversal RPC (replaces silent PAID->APPROVED regression)
CREATE OR REPLACE FUNCTION public.admin_reverse_settlement(
  p_settlement_id UUID,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_s RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(v_reason) < 5 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_s FROM public.merchant_settlements WHERE id = p_settlement_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'SETTLEMENT_NOT_FOUND'; END IF;
  IF v_s.status = 'REVERSED' THEN RAISE EXCEPTION 'ALREADY_REVERSED'; END IF;

  IF v_s.status = 'PAID' THEN
    UPDATE public.payments p SET
      status = CASE WHEN p.method = 'PREPAID' THEN 'PREPAID_VERIFIED' ELSE 'COLLECTED_BY_RIDER' END,
      settled_at = NULL,
      updated_at = NOW()
    FROM public.merchant_settlement_items si
    WHERE si.settlement_id = p_settlement_id AND p.order_id = si.order_id AND p.status = 'SETTLED_WITH_MERCHANT';

    UPDATE public.orders o SET
      payment_status = CASE WHEN o.payment_method = 'PREPAID' THEN 'PAYMENT_VERIFIED' ELSE 'COLLECTED' END,
      updated_at = NOW()
    FROM public.merchant_settlement_items si
    WHERE si.settlement_id = p_settlement_id AND o.id = si.order_id AND o.payment_status = 'SETTLED';
  END IF;

  UPDATE public.merchant_settlement_items
  SET is_reversed = TRUE, reversed_at = NOW()
  WHERE settlement_id = p_settlement_id AND is_reversed = FALSE;

  UPDATE public.merchant_settlements
  SET status = 'REVERSED', notes = v_reason, updated_at = NOW()
  WHERE id = p_settlement_id;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN', 'REVERSE_SETTLEMENT', 'merchant_settlements', p_settlement_id::TEXT,
    jsonb_build_object('status', v_s.status, 'net_payout_pkr', v_s.net_payout_pkr),
    jsonb_build_object('status', 'REVERSED'),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_reverse_settlement(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reverse_settlement(UUID, TEXT) TO authenticated;

-- 7e. Supply price history: close prior active MERCHANT_SUPPLY_HISTORY marker before inserting new one
CREATE OR REPLACE FUNCTION public.admin_review_supply_price(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_approve BOOLEAN,
  p_reason TEXT DEFAULT ''
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mp RECORD;
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_owner_uid UUID;
  v_product_name TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF NOT p_approve AND char_length(v_reason) < 3 THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

  SELECT owner_uid INTO v_owner_uid FROM public.merchants WHERE id = p_merchant_id;
  SELECT name INTO v_product_name FROM public.products WHERE id = p_product_id;

  IF p_approve THEN
    UPDATE public.merchant_products SET
      approved_supply_standard_pkr = COALESCE(pending_supply_standard_pkr, approved_supply_standard_pkr),
      approved_supply_half_pkr = COALESCE(pending_supply_half_pkr, approved_supply_half_pkr),
      approved_supply_full_pkr = COALESCE(pending_supply_full_pkr, approved_supply_full_pkr),
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      has_pending_price_change = FALSE,
      rejection_reason = NULL,
      approval_status = 'APPROVED',
      approved_by_uid = auth.uid(),
      approved_at = NOW(),
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;

    -- Close previous active marker cleanly
    UPDATE public.price_lists
    SET is_active = FALSE, effective_to = NOW()
    WHERE type = 'MERCHANT_SUPPLY_HISTORY'
      AND merchant_id = p_merchant_id
      AND product_id = p_product_id
      AND is_active = TRUE;

    INSERT INTO public.price_lists (
      type, merchant_id, product_id,
      standard_price_pkr, half_price_pkr, full_price_pkr,
      effective_from, is_active, created_by_uid
    )
    VALUES (
      'MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
      COALESCE(v_mp.pending_supply_standard_pkr, v_mp.approved_supply_standard_pkr),
      COALESCE(v_mp.pending_supply_half_pkr, v_mp.approved_supply_half_pkr),
      COALESCE(v_mp.pending_supply_full_pkr, v_mp.approved_supply_full_pkr),
      NOW(), TRUE, auth.uid()
    );
  ELSE
    UPDATE public.merchant_products SET
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      has_pending_price_change = FALSE,
      rejection_reason = v_reason,
      approval_status = CASE WHEN approval_status = 'APPROVED' THEN 'APPROVED' ELSE 'REJECTED' END,
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;
  END IF;

  IF v_owner_uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, role, type, title, body)
    VALUES (
      v_owner_uid, 'MERCHANT', 'SYSTEM',
      CASE WHEN p_approve THEN 'Supply Price Approved' ELSE 'Supply Price Rejected' END,
      COALESCE(v_product_name, p_product_id) ||
        CASE WHEN p_approve THEN ' supply price approved by Super Admin.' ELSE ' rejected: ' || v_reason END
    );
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
    'merchant_products', p_merchant_id || ':' || p_product_id,
    jsonb_build_object('pending_std', v_mp.pending_supply_standard_pkr, 'pending_half', v_mp.pending_supply_half_pkr, 'pending_full', v_mp.pending_supply_full_pkr),
    jsonb_build_object('approved', p_approve),
    COALESCE(NULLIF(v_reason, ''), 'Reviewed by Super Admin')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_supply_price(TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

-- 7f. Minor fixes from Prompt 08 audit (IF NOT FOUND, role lookup, ordering, strict JSON)
-- Preserves p_customer_uid parameter name for compatibility with 011_bfc_finance_support_platform.sql & Android DTO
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

  UPDATE public.profiles SET status = v_target, updated_at = NOW()
  WHERE id = p_customer_uid AND role = 'CUSTOMER';
  IF NOT FOUND THEN RAISE EXCEPTION 'CUSTOMER_NOT_FOUND'; END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state, reason)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'SET_CUSTOMER_' || v_target, 'profiles', p_customer_uid::TEXT, jsonb_build_object('status', v_target), v_reason);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_customer_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_customer_status(UUID, TEXT, TEXT) TO authenticated;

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
  IF v_target NOT IN ('OPEN','IN_REVIEW','ESCALATED','RESOLVED','CLOSED','DISMISSED') THEN RAISE EXCEPTION 'INVALID_STATUS'; END IF;

  UPDATE public.complaints SET
    status = v_target,
    resolution_notes = NULLIF(TRIM(p_resolution_notes), ''),
    resolved_by_uid = CASE WHEN v_target IN ('RESOLVED','CLOSED','DISMISSED') THEN auth.uid() ELSE resolved_by_uid END,
    resolved_at = CASE WHEN v_target IN ('RESOLVED','CLOSED','DISMISSED') THEN COALESCE(resolved_at, NOW()) ELSE NULL END,
    updated_at = NOW()
  WHERE id = p_complaint_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'COMPLAINT_NOT_FOUND'; END IF;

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
  SELECT COALESCE(jsonb_agg(row_to_json(t) ORDER BY t.last_ts DESC), '[]'::jsonb) INTO v_rows
  FROM (
    SELECT * FROM (
      SELECT DISTINCT ON (sm.thread_uid)
        sm.thread_uid,
        COALESCE(p.full_name, 'User') AS user_name,
        COALESCE(p.email, '') AS user_email,
        COALESCE(p.role, 'CUSTOMER') AS user_role,
        sm.body AS last_message,
        (SELECT COUNT(*)::INT FROM public.support_messages u WHERE u.thread_uid = sm.thread_uid AND u.is_read_by_admin = FALSE AND u.sender_role <> 'SUPER_ADMIN') AS unread_count,
        EXISTS(SELECT 1 FROM public.support_messages f WHERE f.thread_uid = sm.thread_uid AND f.is_flagged_intent = TRUE) AS has_flag,
        sm.created_at AS last_ts,
        to_char(sm.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS last_at
      FROM public.support_messages sm
      LEFT JOIN public.profiles p ON p.id = sm.thread_uid
      ORDER BY sm.thread_uid, sm.created_at DESC
    ) sub
    ORDER BY sub.last_ts DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 100)
  ) t;
  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_support_threads(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_support_threads(INT) TO authenticated;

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
DECLARE
  v_role TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;
  IF char_length(TRIM(COALESCE(p_body, ''))) < 1 THEN RAISE EXCEPTION 'EMPTY_MESSAGE'; END IF;

  SELECT COALESCE(role, 'CUSTOMER') INTO v_role FROM public.profiles WHERE id = p_thread_uid;
  IF NOT FOUND THEN RAISE EXCEPTION 'RECIPIENT_NOT_FOUND'; END IF;

  INSERT INTO public.support_messages (thread_uid, sender_uid, sender_role, order_code, body, is_read_by_admin)
  VALUES (p_thread_uid, auth.uid(), 'SUPER_ADMIN', NULLIF(TRIM(p_order_code), ''), TRIM(p_body), TRUE);

  INSERT INTO public.notifications (recipient_uid, role, type, title, body)
  VALUES (p_thread_uid, v_role, 'SYSTEM', 'Support Reply', LEFT(TRIM(p_body), 140));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_send_support_reply(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_send_support_reply(UUID, TEXT, TEXT) TO authenticated;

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
    RAISE EXCEPTION 'INVALID_JSON_VALUE';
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

-- 7g. Align get_admin_dashboard_metrics with admin_get_finance_summary (include operational_expenses + consistent FINALIZED window)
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
  v_var_expenses_pkr BIGINT;
  v_op_expenses_pkr BIGINT;
  v_net_contrib_pkr BIGINT;
  v_net_bfc_profit_pkr BIGINT;
  v_outstanding_settlements_pkr BIGINT;
  v_daily_trends JSONB;
  v_top_merchants JSONB;
  v_top_products JSONB;
  v_rider_perf JSONB;
  v_recent_orders JSONB;
  v_recent_complaints JSONB;
BEGIN
  IF NOT public.is_super_admin() THEN RAISE EXCEPTION 'SUPER_ADMIN_ONLY'; END IF;

  v_start_date := (v_start AT TIME ZONE 'Asia/Karachi')::DATE;
  v_end_date := (v_end AT TIME ZONE 'Asia/Karachi')::DATE;
  IF (v_end_date - v_start_date) > 91 THEN v_start_date := v_end_date - 91; END IF;

  SELECT COUNT(*), COUNT(*) FILTER (WHERE is_active = TRUE), COUNT(*) FILTER (WHERE is_active = FALSE)
  INTO v_total_merchants, v_active_merchants, v_suspended_merchants FROM public.merchants;

  SELECT COUNT(*) INTO v_pending_applications FROM public.merchant_onboarding_requests WHERE status IN ('PENDING', 'UNDER_REVIEW');
  SELECT COUNT(*) INTO v_total_customers FROM public.profiles WHERE role = 'CUSTOMER';
  SELECT COUNT(*), COUNT(*) FILTER (WHERE status = 'ACTIVE' AND is_online = TRUE) INTO v_total_riders, v_active_riders FROM public.riders;
  SELECT COUNT(*) INTO v_pending_price_approvals FROM public.merchant_products WHERE has_pending_price_change = TRUE OR approval_status = 'PENDING';
  SELECT COUNT(*) INTO v_open_complaints FROM public.complaints WHERE status IN ('OPEN', 'IN_REVIEW', 'ESCALATED');

  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE status IN ('AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','PLACED')),
    COUNT(*) FILTER (WHERE status IN ('MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED','NO_RIDER_AVAILABLE')),
    COUNT(*) FILTER (WHERE status IN ('PICKED_UP','ON_THE_WAY')),
    COUNT(*) FILTER (WHERE status = 'DELIVERED'),
    COUNT(*) FILTER (WHERE status IN ('CANCELLED','REJECTED')),
    COALESCE(SUM(subtotal_pkr) FILTER (WHERE status NOT IN ('CANCELLED','REJECTED')), 0)
  INTO
    v_total_orders, v_new_orders, v_processing_orders, v_out_for_delivery_orders,
    v_delivered_orders, v_cancelled_orders, v_gmv_pkr
  FROM public.orders
  WHERE created_at >= v_start AND created_at <= v_end;

  -- Strictly consistent with admin_get_finance_summary: FINALIZED ledger + operational_expenses
  SELECT
    COALESCE(SUM(c.gross_product_contribution_pkr - c.bfc_promo_subsidy_pkr), 0),
    COALESCE(SUM(c.delivery_fee_collected_pkr), 0),
    COALESCE(SUM(c.merchant_delivery_expense_pkr + c.other_variable_cost_pkr), 0),
    COALESCE(SUM(c.net_expected_contribution_pkr), 0)
  INTO v_commission_revenue_pkr, v_delivery_revenue_pkr, v_var_expenses_pkr, v_net_contrib_pkr
  FROM public.commission_records c
  WHERE c.status = 'FINALIZED'
    AND COALESCE(c.finalized_at, c.created_at) BETWEEN v_start AND v_end;

  SELECT COALESCE(SUM(amount_pkr), 0)::BIGINT INTO v_op_expenses_pkr
  FROM public.operational_expenses
  WHERE expense_date BETWEEN v_start_date AND v_end_date;

  v_net_bfc_profit_pkr := v_net_contrib_pkr - v_op_expenses_pkr;

  SELECT COALESCE(SUM(GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)), 0)
  INTO v_outstanding_settlements_pkr
  FROM public.commission_records c
  JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.status = 'FINALIZED'
    AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED');

  SELECT COALESCE(jsonb_agg(row_to_json(t) ORDER BY t.day_date), '[]'::jsonb) INTO v_daily_trends
  FROM (
    SELECT
      d::DATE AS day_date,
      to_char(d::DATE, 'MM-DD') AS label,
      COUNT(o.id)::INT AS orders,
      COALESCE(SUM(o.subtotal_pkr) FILTER (WHERE o.status NOT IN ('CANCELLED','REJECTED')), 0)::BIGINT AS gmv_pkr,
      COALESCE(SUM(c.net_expected_contribution_pkr) FILTER (WHERE c.status = 'FINALIZED'), 0)::BIGINT AS profit_pkr
    FROM generate_series(v_start_date, v_end_date, INTERVAL '1 day') AS d
    LEFT JOIN public.orders o ON (o.created_at AT TIME ZONE 'Asia/Karachi')::DATE = d::DATE AND o.created_at BETWEEN v_start AND v_end
    LEFT JOIN public.commission_records c ON c.order_id = o.id
    GROUP BY d::DATE
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_top_merchants
  FROM (
    SELECT m.id AS merchant_id, m.name AS merchant_name, m.public_display_label,
           COUNT(o.id)::INT AS orders_count,
           COALESCE(SUM(o.subtotal_pkr), 0)::BIGINT AS gmv_pkr,
           COALESCE(SUM(c.net_expected_contribution_pkr) FILTER (WHERE c.status = 'FINALIZED'), 0)::BIGINT AS profit_pkr
    FROM public.merchants m
    LEFT JOIN public.orders o ON o.merchant_id = m.id AND o.status = 'DELIVERED' AND o.created_at BETWEEN v_start AND v_end
    LEFT JOIN public.commission_records c ON c.order_id = o.id
    GROUP BY m.id, m.name, m.public_display_label
    ORDER BY gmv_pkr DESC, orders_count DESC
    LIMIT 5
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_top_products
  FROM (
    SELECT oi.product_id, oi.product_name_snapshot AS product_name,
           SUM(oi.quantity)::INT AS qty_sold, SUM(oi.line_retail_total_pkr)::BIGINT AS revenue_pkr
    FROM public.order_items oi
    JOIN public.orders o ON o.id = oi.order_id
    WHERE o.status = 'DELIVERED' AND o.created_at BETWEEN v_start AND v_end
    GROUP BY oi.product_id, oi.product_name_snapshot
    ORDER BY qty_sold DESC, revenue_pkr DESC
    LIMIT 5
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rider_perf
  FROM (
    SELECT r.id AS rider_id, r.rider_code, r.full_name, r.is_online,
           COUNT(o.id) FILTER (WHERE o.status = 'DELIVERED')::INT AS delivered_count,
           COUNT(o.id) FILTER (WHERE o.status IN ('PICKED_UP','ON_THE_WAY','RIDER_ASSIGNED'))::INT AS active_count
    FROM public.riders r
    LEFT JOIN public.orders o ON o.rider_id = r.id AND o.created_at BETWEEN v_start AND v_end
    GROUP BY r.id, r.rider_code, r.full_name, r.is_online
    ORDER BY delivered_count DESC, active_count DESC
    LIMIT 5
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_recent_orders
  FROM (
    SELECT o.id AS order_uuid, o.order_code, o.customer_name, o.merchant_display_label,
           o.status, o.payment_status, o.total_pkr,
           to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.orders o ORDER BY o.created_at DESC LIMIT 8
  ) t;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_recent_complaints
  FROM (
    SELECT c.id, COALESCE(c.order_code, 'General') AS order_code, c.subject, c.severity, c.status,
           to_char(c.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label
    FROM public.complaints c ORDER BY c.created_at DESC LIMIT 5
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
    'operational_expenses_pkr', v_var_expenses_pkr + v_op_expenses_pkr,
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

-- 7h. Unify outstanding_settlement_pkr across Finance, Overview & Merchants + include payment_method in admin_list_orders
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
  v_start TIMESTAMPTZ := LEAST(p_start, p_end);
  v_end TIMESTAMPTZ := GREATEST(p_start, p_end);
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
    AND COALESCE(finalized_at, created_at) BETWEEN v_start AND v_end;

  SELECT COALESCE(SUM(amount_pkr), 0)::BIGINT INTO v_op_expenses
  FROM public.operational_expenses
  WHERE expense_date BETWEEN (v_start AT TIME ZONE 'Asia/Karachi')::DATE AND (v_end AT TIME ZONE 'Asia/Karachi')::DATE;

  SELECT
    COALESCE(SUM(CASE WHEN status <> 'CANCELLED' THEN amount_expected_pkr ELSE 0 END), 0)::BIGINT,
    COALESCE(SUM(CASE WHEN status = 'COLLECTED_BY_RIDER' THEN amount_collected_pkr ELSE 0 END), 0)::BIGINT,
    COALESCE(SUM(CASE WHEN status = 'SETTLED_WITH_MERCHANT' THEN amount_collected_pkr ELSE 0 END), 0)::BIGINT,
    COALESCE(SUM(CASE WHEN status = 'DISPUTED' THEN amount_expected_pkr ELSE 0 END), 0)::BIGINT
  INTO v_cod_expected, v_cod_held, v_cod_settled, v_cod_disputed
  FROM public.payments
  WHERE created_at BETWEEN v_start AND v_end;

  SELECT COALESCE(SUM(GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)), 0)::BIGINT
  INTO v_pending_settlements
  FROM public.commission_records c
  JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.status = 'FINALIZED'
    AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED');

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
      m.is_open_now,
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

CREATE OR REPLACE FUNCTION public.admin_set_merchant_status(
  p_merchant_id TEXT,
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
  v_old_status TEXT;
  v_active_orders INT;
  v_unsettled_pkr BIGINT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_target NOT IN ('ACTIVE','SUSPENDED','DEACTIVATED') THEN
    RAISE EXCEPTION 'INVALID_MERCHANT_STATUS';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT status INTO v_old_status FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_old_status IS NULL THEN RAISE EXCEPTION 'MERCHANT_NOT_FOUND'; END IF;

  IF v_target = 'DEACTIVATED' THEN
    SELECT COUNT(*)::INT INTO v_active_orders
    FROM public.orders
    WHERE merchant_id = p_merchant_id
      AND status IN ('AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY');

    SELECT COALESCE(SUM(GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)), 0)::BIGINT INTO v_unsettled_pkr
    FROM public.commission_records c
    JOIN public.payments p ON p.order_id = c.order_id
    WHERE c.merchant_id = p_merchant_id
      AND c.status = 'FINALIZED'
      AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED');

    IF v_active_orders > 0 THEN
      RAISE EXCEPTION 'MERCHANT_HAS_ACTIVE_ORDERS: % active order(s) must finish first', v_active_orders;
    END IF;
    IF v_unsettled_pkr > 0 THEN
      RAISE EXCEPTION 'MERCHANT_HAS_OUTSTANDING_SETTLEMENT: Rs. % unsettled', v_unsettled_pkr;
    END IF;
  END IF;

  UPDATE public.merchants SET
    status = v_target,
    is_active = (v_target = 'ACTIVE'),
    is_open_now = CASE WHEN v_target = 'ACTIVE' THEN is_open_now ELSE FALSE END,
    deactivated_reason = CASE WHEN v_target = 'ACTIVE' THEN NULL ELSE v_reason END,
    deactivated_at = CASE WHEN v_target = 'DEACTIVATED' THEN NOW() ELSE NULL END,
    updated_at = NOW()
  WHERE id = p_merchant_id;

  UPDATE public.profiles SET
    status = CASE WHEN v_target = 'ACTIVE' THEN 'ACTIVE' ELSE 'SUSPENDED' END,
    updated_at = NOW()
  WHERE merchant_id = p_merchant_id AND role = 'MERCHANT';

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason)
  VALUES (
    auth.uid(), 'SUPER_ADMIN',
    'SET_MERCHANT_STATUS_' || v_target,
    'merchants', p_merchant_id,
    jsonb_build_object('status', v_old_status),
    jsonb_build_object('status', v_target),
    v_reason
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_merchant_status(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_status(TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_orders(
  p_search TEXT DEFAULT NULL,
  p_status TEXT DEFAULT NULL,
  p_merchant_id TEXT DEFAULT NULL,
  p_area_id TEXT DEFAULT NULL,
  p_limit INT DEFAULT 30,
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
  v_merchant TEXT := NULLIF(TRIM(COALESCE(p_merchant_id, '')), '');
  v_area TEXT := NULLIF(TRIM(COALESCE(p_area_id, '')), '');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 30), 1), 100);
  v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      o.id AS order_uuid,
      o.order_code,
      o.customer_name,
      o.customer_phone,
      o.merchant_id,
      COALESCE(m.name, o.merchant_display_label) AS merchant_name,
      o.merchant_display_label,
      o.rider_id,
      o.rider_code,
      o.rider_name,
      o.area_id,
      COALESCE(da.name, o.area_id) AS area_name,
      COALESCE(o.delivery_address_snapshot->>'full_address', '') AS delivery_address,
      o.subtotal_pkr,
      o.delivery_fee_pkr,
      o.discount_pkr,
      o.total_pkr,
      o.payment_method,
      o.payment_status,
      o.status,
      o.item_count,
      to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'YYYY-MM-DD HH24:MI') AS created_label,
      COALESCE(
        (
          SELECT jsonb_agg(jsonb_build_object(
            'name', oi.product_name_snapshot,
            'size', oi.size_label_snapshot,
            'qty', oi.quantity,
            'total_pkr', oi.line_retail_total_pkr
          ))
          FROM public.order_items oi
          WHERE oi.order_id = o.id
        ),
        '[]'::jsonb
      ) AS items
    FROM public.orders o
    LEFT JOIN public.merchants m ON m.id = o.merchant_id
    LEFT JOIN public.delivery_areas da ON da.id = o.area_id
    WHERE (v_status IS NULL OR v_status = 'ALL' OR o.status = v_status)
      AND (v_merchant IS NULL OR v_merchant = 'ALL' OR o.merchant_id = v_merchant)
      AND (v_area IS NULL OR v_area = 'ALL' OR o.area_id = v_area)
      AND (
        v_search IS NULL
        OR o.order_code ILIKE '%' || v_search || '%'
        OR o.customer_name ILIKE '%' || v_search || '%'
        OR o.customer_phone ILIKE '%' || v_search || '%'
        OR COALESCE(o.rider_name, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY o.created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) t;

  RETURN v_rows;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_list_orders(TEXT, TEXT, TEXT, TEXT, INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_orders(TEXT, TEXT, TEXT, TEXT, INT, INT) TO authenticated;
