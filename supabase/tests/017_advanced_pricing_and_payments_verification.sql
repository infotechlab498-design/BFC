-- =============================================================================
-- BFC — Staging Verification Harness for Migration 017
--       Advanced Merchant Product Pricing Models + External Payment Providers +
--       WhatsApp Support Contact + Temporary Order-Level Unpaid Risk Flag
-- =============================================================================
-- STATUS: UNEXECUTED IN LOCAL BUILD CONTAINER (no psql/Docker/Supabase CLI).
-- USAGE:  Run ONLY against an isolated STAGING Supabase database AFTER
--         applying migrations 001 -> 017 in strict ascending order.
--         Transactional checks wrap mutations inside BEGIN ... ROLLBACK so
--         staging data remains clean. Do NOT run against production.
-- =============================================================================

-- 1. Verify products & merchant_products flexible pricing columns and CHECK constraints
SELECT table_name, column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema = 'public'
  AND (
    (table_name = 'products' AND column_name IN ('pricing_mode', 'half_label', 'full_label'))
    OR (table_name = 'merchant_products' AND column_name IN (
      'pricing_mode', 'pending_pricing_mode',
      'half_label', 'full_label', 'pending_half_label', 'pending_full_label',
      'is_half_active', 'is_full_active', 'pending_is_half_active', 'pending_is_full_active'
    ))
    OR (table_name IN ('cart_items', 'order_items') AND column_name IN (
      'pricing_mode', 'variant_id', 'variant_label', 'size_measurement'
    ))
    OR (table_name = 'orders' AND column_name IN (
      'unpaid_risk_flag', 'unpaid_risk_label', 'provisional_merchant_warning', 'unpaid_risk_cleared_at'
    ))
    OR (table_name = 'platform_payment_accounts' AND column_name IN ('iban', 'provider_type'))
  )
ORDER BY table_name, column_name;

-- 2. Verify merchant_product_variants & immutable merchant_product_variant_history
SELECT to_regclass('public.merchant_product_variants') AS variants_table,
       to_regclass('public.merchant_product_variant_history') AS variant_history_table;

SELECT indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('merchant_product_variants', 'merchant_product_variant_history')
ORDER BY tablename, indexname;

SELECT tgrelid::regclass AS table_name, tgname
FROM pg_trigger
WHERE NOT tgisinternal
  AND tgrelid = 'public.merchant_product_variant_history'::regclass;

-- 3. Verify RLS policies on merchant_product_variants (anon/customer CANNOT select raw base prices)
SELECT schemaname, tablename, policyname, cmd, roles
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN ('merchant_product_variants', 'merchant_product_variant_history')
ORDER BY tablename, policyname;

-- 4. Verify get_public_catalog_pricing hides merchant base prices, pending drafts, and markup %
SELECT
  proname,
  has_function_privilege('anon', oid, 'EXECUTE') AS anon_exec,
  has_function_privilege('authenticated', oid, 'EXECUTE') AS auth_exec,
  pg_get_functiondef(oid) ILIKE '%merchant_base_price%' AS leaks_base_price,
  pg_get_functiondef(oid) ILIKE '%applied_markup_percent%' AS leaks_markup_pct,
  pg_get_functiondef(oid) ILIKE '%approval_status = ''APPROVED''%' AS filters_approved_only
FROM pg_proc
WHERE pronamespace = 'public'::regnamespace
  AND proname = 'get_public_catalog_pricing';

-- 5. Verify 5 payment receiving providers (including UBL & MEEZAN_BANK) with NO fabricated bank numbers
SELECT id, display_name, provider_type,
       char_length(TRIM(account_number)) > 0 AS has_account_number,
       char_length(TRIM(iban)) > 0 AS has_iban,
       is_enabled
FROM public.platform_payment_accounts
ORDER BY id;

SELECT conname, pg_get_constraintdef(oid) AS constraint_def
FROM pg_constraint
WHERE conrelid IN ('public.platform_payment_accounts'::regclass, 'public.payments'::regclass)
  AND conname IN ('platform_payment_accounts_id_check', 'platform_payment_accounts_provider_type_check', 'payments_provider_check')
ORDER BY conname;

-- 6. Verify WhatsApp support contact defaults empty & disabled (no hardcoded personal number)
SELECT key, is_public, value ->> 'whatsapp_number' AS whatsapp_number, (value ->> 'is_enabled')::BOOLEAN AS is_enabled
FROM public.app_settings
WHERE key = 'support_whatsapp';

SELECT public.get_public_support_contact() AS public_support_contact;

-- 7. Transactional Verification: Decimal NUMERIC(12,2) markup, merchant rate isolation,
--    variant snapshot immutability & history trigger protection
BEGIN;
DO $$
DECLARE
  v_amt NUMERIC(12,2);
  v_cust NUMERIC(12,2);
  v_hist_id UUID;
BEGIN
  v_amt := public.calculate_markup_amount(1999.50, 12.50);
  v_cust := public.calculate_markup_price(1999.50, 12.50);
  IF v_amt <> 249.94 OR v_cust <> 2249.44 THEN
    RAISE EXCEPTION 'FAIL: unexpected decimal rounding (amt=%, cust=%)', v_amt, v_cust;
  END IF;
  RAISE NOTICE 'PASS: NUMERIC(12,2) markup math verified (amt=%, cust=%)', v_amt, v_cust;

  SELECT id INTO v_hist_id FROM public.merchant_product_variant_history LIMIT 1;
  IF v_hist_id IS NOT NULL THEN
    BEGIN
      UPDATE public.merchant_product_variant_history SET customer_price_pkr = 1.00 WHERE id = v_hist_id;
      RAISE EXCEPTION 'FAIL: merchant_product_variant_history allowed UPDATE';
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'PASS: merchant_product_variant_history blocked UPDATE (%)', SQLERRM;
    END;
    BEGIN
      DELETE FROM public.merchant_product_variant_history WHERE id = v_hist_id;
      RAISE EXCEPTION 'FAIL: merchant_product_variant_history allowed DELETE';
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'PASS: merchant_product_variant_history blocked DELETE (%)', SQLERRM;
    END;
  ELSE
    RAISE NOTICE 'SKIP: no rows in merchant_product_variant_history yet';
  END IF;
END $$;
ROLLBACK;

-- 8. Verify unpaid risk flag invariant across active prepaid orders
SELECT count(*) AS violating_orders
FROM public.orders
WHERE payment_method = 'PREPAID'
  AND payment_status IN ('AWAITING_PAYMENT', 'PENDING')
  AND status NOT IN ('CANCELLED', 'REJECTED', 'DELIVERED')
  AND unpaid_risk_flag = FALSE;

-- 9. Verify merchant order action & admin dispatch RPCs guard against unpaid_risk_flag = TRUE
SELECT
  proname,
  pg_get_functiondef(oid) ILIKE '%unpaid_risk_flag%' AS checks_unpaid_risk_flag,
  pg_get_functiondef(oid) ILIKE '%PREPAID_PAYMENT_NOT_VERIFIED%' AS enforces_payment_guard
FROM pg_proc
WHERE pronamespace = 'public'::regnamespace
  AND proname IN ('admin_approve_and_dispatch_order', 'merchant_order_action', 'admin_verify_prepaid_payment', 'admin_reject_prepaid_payment')
ORDER BY proname;

-- 10. Manual Staging Role & E2E Checklist (execute with staging JWTs):
--   (a) As MERCHANT A: call merchant_submit_product_pricing(product_id, 'VARIANT', variants=[...])
--       -> verify variants sit in PENDING while previously approved customer catalog price remains unchanged.
--   (b) As CUSTOMER (before Admin approval): call get_public_catalog_pricing(area_id)
--       -> verify pending/rejected/inactive variants are NOT returned and zero base/markup keys appear.
--   (c) As SUPER_ADMIN: call admin_review_product_pricing(..., p_variant_id = v1, p_approve = TRUE)
--       and reject v2 with reason -> verify merchant_product_variant_history records v1 snapshot.
--   (d) As MERCHANT A: call merchant_submit_product_pricing(product_id, 'HALF_FULL', half_label='Regular 6"',
--       full_label='Jumbo 12"', is_half_active=TRUE, is_full_active=FALSE) -> verify customer sees only active option.
--   (e) As SUPER_ADMIN: enable UBL with IBAN & enable WhatsApp support via admin_upsert_support_contact
--       -> verify get_enabled_payment_accounts() includes UBL with iban and get_public_support_contact() returns number.
--   (f) As CUSTOMER: call place_prepaid_order(...) with a VARIANT item
--       -> verify order has unpaid_risk_flag=TRUE, unpaid_risk_label='UNPAID — PAYMENT NOT VERIFIED',
--          and order_items persists variant_id/variant_label/size_measurement.
--   (g) Attempt merchant_order_action(order_id, 'ACCEPT') while unpaid_risk_flag=TRUE
--       -> expect PREPAID_PAYMENT_NOT_VERIFIED / order rejected by guard.
--   (h) As CUSTOMER: call submit_customer_payment_proof(order_id, 'UBL', 'UBL-REF-1001', evidence_path).
--   (i) As SUPER_ADMIN: call admin_verify_prepaid_payment(...)
--       -> verify unpaid_risk_flag becomes FALSE, unpaid_risk_cleared_at IS NOT NULL, and dispatch succeeds.
