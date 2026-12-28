-- =============================================================================
-- BFC — Staging Verification Harness for Migration 016 (Audit Hardening)
-- =============================================================================
-- STATUS: UNEXECUTED IN LOCAL BUILD CONTAINER (no psql/Docker/Supabase CLI).
-- USAGE:  Run ONLY against an isolated STAGING Supabase database AFTER
--         applying migrations 001 -> 016 in strict ascending order.
--         Every test block rolls back automatically (ROLLBACK;) so staging
--         data stays clean. Do NOT run against production.
-- =============================================================================

-- 1. Verify merged notification CHECK constraints include 013 + 014 + 015 + ORDER_PLACED
SELECT conname, pg_get_constraintdef(oid) AS constraint_def
FROM pg_constraint
WHERE conrelid = 'public.notifications'::regclass
  AND conname IN ('notifications_type_check', 'notifications_category_check');

-- 2. Verify REFUND_PENDING is permitted on orders & payments
SELECT conname, pg_get_constraintdef(oid) AS constraint_def
FROM pg_constraint
WHERE conname IN ('orders_payment_status_check', 'payments_status_check');

-- 3. Verify partial unique indexes preventing duplicate prepaid TIDs
SELECT indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND indexname IN (
    'idx_payments_unique_verified_txn_ref',
    'idx_payments_unique_active_submitted_ref'
  );

-- 4. Verify immutability triggers on all 5 Phase 15 history tables
SELECT tgrelid::regclass AS table_name, tgname
FROM pg_trigger
WHERE NOT tgisinternal
  AND tgname LIKE '%history_immutable%'
ORDER BY 1, 2;

-- 5. Verify internal charge helper is NOT executable by anon/authenticated
SELECT proname,
       has_function_privilege('anon', oid, 'EXECUTE') AS anon_exec,
       has_function_privilege('authenticated', oid, 'EXECUTE') AS auth_exec
FROM pg_proc
WHERE pronamespace = 'public'::regnamespace
  AND proname = '_get_effective_merchant_platform_charge_percent_internal';

-- 6. Verify direct client UPDATE/DELETE/TRUNCATE revoked on audit & history tables
SELECT table_name,
       has_table_privilege('authenticated', 'public.' || table_name, 'UPDATE') AS auth_update,
       has_table_privilege('authenticated', 'public.' || table_name, 'DELETE') AS auth_delete,
       has_table_privilege('authenticated', 'public.' || table_name, 'TRUNCATE') AS auth_truncate
FROM (VALUES
  ('audit_logs'),
  ('price_history'),
  ('customer_review_status_history'),
  ('platform_pricing_history'),
  ('merchant_deal_history'),
  ('delivery_pricing_history'),
  ('platform_payment_account_history'),
  ('merchant_platform_charge_history')
) AS t(table_name);

-- 7. Verify no direct Super Admin write bypass policies remain on governed tables
SELECT schemaname, tablename, policyname, cmd
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN (
    'platform_payment_accounts',
    'merchant_platform_charges',
    'customer_reviews',
    'customer_review_internal_notes',
    'merchant_improvement_instructions'
  )
ORDER BY tablename, policyname;

-- 8. Verify get_public_deal_detail does NOT return raw merchant_id
SELECT pg_get_functiondef(oid) LIKE '%''merchant_id''%' AS exposes_merchant_id
FROM pg_proc
WHERE pronamespace = 'public'::regnamespace
  AND proname = 'get_public_deal_detail';

-- 9. Verify merchant_list_my_improvement_instructions does NOT return order_code
SELECT pg_get_functiondef(oid) LIKE '%order_code%' AS exposes_order_code
FROM pg_proc
WHERE pronamespace = 'public'::regnamespace
  AND proname = 'merchant_list_my_improvement_instructions';

-- 10. Transactional smoke test: immutability trigger rejects history UPDATE/DELETE
BEGIN;
DO $$
DECLARE
  v_sample_id UUID;
BEGIN
  SELECT id INTO v_sample_id FROM public.platform_pricing_history LIMIT 1;
  IF v_sample_id IS NOT NULL THEN
    BEGIN
      UPDATE public.platform_pricing_history SET reason = 'tamper' WHERE id = v_sample_id;
      RAISE EXCEPTION 'FAIL: platform_pricing_history allowed UPDATE';
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'PASS: platform_pricing_history blocked UPDATE (%)', SQLERRM;
    END;
  ELSE
    RAISE NOTICE 'SKIP: no rows in platform_pricing_history yet';
  END IF;
END $$;
ROLLBACK;

-- 11. Manual Staging Role Tests (run with real staging JWTs via Supabase SDK / psql SET ROLE):
--   (a) As CUSTOMER A: call get_effective_merchant_platform_charge_percent(merchant_id) -> expect FORBIDDEN_MERCHANT_CHARGE_ACCESS.
--   (b) As MERCHANT A: call get_effective_merchant_platform_charge_percent(merchant_b_id) -> expect FORBIDDEN_MERCHANT_CHARGE_ACCESS.
--   (c) As CUSTOMER A: submit_customer_payment_proof with evidence_path = '<customer_b_uid>/slip.jpg' -> expect INVALID_EVIDENCE_PATH.
--   (d) As CUSTOMER A: submit_customer_payment_proof with duplicate TID used on Order 1 for Order 2 -> expect DUPLICATE_PAYMENT_REFERENCE.
--   (e) As SUPER_ADMIN: call admin_upsert_merchant_platform_charge twice with same effective_from -> verify old row deactivated cleanly without overlap error.
--   (f) Concurrent checkout of last-stock merchant deal by two sessions -> exactly 1 succeeds, 1 receives DEAL_OUT_OF_STOCK.
--   (g) Cancel verified prepaid order -> verify payment_status = 'REFUND_PENDING', refunded_at IS NULL, deal stock restored exactly once even on repeated cancel calls.
--   (h) Admin review status transition CLOSED -> NEW -> expect INVALID_REVIEW_STATUS_TRANSITION.
--   (i) Merchant calls merchant_list_my_improvement_instructions -> verify JSON keys exclude order_code.
--   (j) Admin calls admin_get_financial_breakdown -> verify refund_pending_pkr present and cancelled commissions excluded.
