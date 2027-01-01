-- Super Admin can delete a merchant from Command Center.
-- Kitchens with order, payment, review, or settlement history are retired
-- (DEACTIVATED) so those records stay intact. Unused kitchens are removed.
-- Active orders and unsettled merchant balances block the delete.

CREATE OR REPLACE FUNCTION public.admin_delete_merchant(
  p_merchant_id TEXT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id TEXT := TRIM(COALESCE(p_merchant_id, ''));
  v_reason TEXT := TRIM(COALESCE(p_reason, ''));
  v_merchant public.merchants%ROWTYPE;
  v_active_orders INT := 0;
  v_unsettled_pkr BIGINT := 0;
  v_has_history BOOLEAN := FALSE;
  v_mode TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;
  IF v_id = '' THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  IF char_length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_merchant
  FROM public.merchants
  WHERE id = v_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;

  SELECT COUNT(*)::INT INTO v_active_orders
  FROM public.orders
  WHERE merchant_id = v_id
    AND status IN (
      'AWAITING_PAYMENT','AWAITING_ADMIN_APPROVAL','PLACED','MERCHANT_ACCEPTED',
      'PREPARING','READY_FOR_PICKUP','RIDER_OFFERED','RIDER_ASSIGNED',
      'PICKED_UP','ON_THE_WAY'
    );
  IF v_active_orders > 0 THEN
    RAISE EXCEPTION 'MERCHANT_HAS_ACTIVE_ORDERS: % active order(s) must finish first', v_active_orders;
  END IF;

  SELECT COALESCE(SUM(GREATEST(c.total_supply_cost_pkr - c.merchant_promo_share_pkr, 0)), 0)::BIGINT
  INTO v_unsettled_pkr
  FROM public.commission_records c
  JOIN public.payments p ON p.order_id = c.order_id
  WHERE c.merchant_id = v_id
    AND c.status = 'FINALIZED'
    AND p.status IN ('COLLECTED_BY_RIDER','PREPAID_VERIFIED');
  IF v_unsettled_pkr > 0 THEN
    RAISE EXCEPTION 'MERCHANT_HAS_OUTSTANDING_SETTLEMENT: Rs. % unsettled', v_unsettled_pkr;
  END IF;

  v_has_history :=
    EXISTS (SELECT 1 FROM public.orders WHERE merchant_id = v_id)
    OR (
      EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'orders'
          AND column_name = 'reassigned_from_merchant_id'
      )
      AND EXISTS (SELECT 1 FROM public.orders WHERE reassigned_from_merchant_id = v_id)
    )
    OR EXISTS (SELECT 1 FROM public.rider_offers WHERE merchant_id = v_id)
    OR EXISTS (SELECT 1 FROM public.commission_records WHERE merchant_id = v_id)
    OR EXISTS (
      SELECT 1
      FROM public.riders r
      JOIN public.orders o ON o.rider_id = r.id
      WHERE r.merchant_id = v_id
    )
    OR EXISTS (
      SELECT 1
      FROM public.riders r
      JOIN public.rider_offers ro ON ro.rider_id = r.id
      WHERE r.merchant_id = v_id
    )
    OR (
      to_regclass('public.merchant_settlements') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_settlements WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.merchant_settlement_items') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_settlement_items WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.customer_reviews') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.customer_reviews WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.merchant_improvement_instructions') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_improvement_instructions WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.merchant_improvement_responses') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_improvement_responses WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.merchant_platform_charge_history') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_platform_charge_history WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.merchant_deals') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_deals WHERE merchant_id = v_id)
    )
    OR (
      to_regclass('public.merchant_deal_history') IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.merchant_deal_history WHERE merchant_id = v_id)
    );

  UPDATE public.products
  SET is_active = FALSE,
      is_available = FALSE,
      updated_at = NOW()
  WHERE owner_merchant_id = v_id;

  IF to_regclass('public.merchant_products') IS NOT NULL THEN
    UPDATE public.merchant_products
    SET is_available = FALSE,
        updated_at = NOW()
    WHERE merchant_id = v_id;
  END IF;

  IF to_regclass('public.ops_catalog_sheet') IS NOT NULL THEN
    UPDATE public.ops_catalog_sheet
    SET is_active = FALSE,
        updated_at = NOW()
    WHERE merchant_id = v_id;
  END IF;

  UPDATE public.delivery_area_merchants
  SET is_active = FALSE
  WHERE merchant_id = v_id;

  IF to_regclass('public.merchant_delivery_areas') IS NOT NULL THEN
    UPDATE public.merchant_delivery_areas
    SET is_active = FALSE,
        updated_at = NOW()
    WHERE merchant_id = v_id;
  END IF;

  IF to_regclass('public.deals') IS NOT NULL THEN
    UPDATE public.deals
    SET is_active = FALSE,
        updated_at = NOW()
    WHERE merchant_id = v_id;
  END IF;

  IF to_regclass('public.merchant_deals') IS NOT NULL THEN
    UPDATE public.merchant_deals
    SET is_paused = TRUE,
        is_suspended = TRUE,
        updated_at = NOW()
    WHERE merchant_id = v_id;
  END IF;

  UPDATE public.riders
  SET status = 'SUSPENDED',
      is_online = FALSE,
      is_available = FALSE,
      updated_at = NOW()
  WHERE merchant_id = v_id;

  UPDATE public.profiles
  SET status = 'SUSPENDED',
      updated_at = NOW()
  WHERE merchant_id = v_id
    AND role IN ('MERCHANT', 'RIDER');

  IF v_has_history THEN
    UPDATE public.merchants
    SET status = 'DEACTIVATED',
        is_active = FALSE,
        is_open_now = FALSE,
        accepting_orders = FALSE,
        deactivated_reason = v_reason,
        deactivated_at = NOW(),
        updated_at = NOW()
    WHERE id = v_id;
    v_mode := 'ARCHIVED';
  ELSE
    BEGIN
      DELETE FROM public.merchants WHERE id = v_id;
      v_mode := 'REMOVED';
    EXCEPTION
      WHEN foreign_key_violation THEN
        UPDATE public.merchants
        SET status = 'DEACTIVATED',
            is_active = FALSE,
            is_open_now = FALSE,
            accepting_orders = FALSE,
            deactivated_reason = v_reason,
            deactivated_at = NOW(),
            updated_at = NOW()
        WHERE id = v_id;
        v_mode := 'ARCHIVED';
      WHEN OTHERS THEN
        IF SQLERRM LIKE '%FINANCIAL_HISTORY_IMMUTABLE%' THEN
          UPDATE public.merchants
          SET status = 'DEACTIVATED',
              is_active = FALSE,
              is_open_now = FALSE,
              accepting_orders = FALSE,
              deactivated_reason = v_reason,
              deactivated_at = NOW(),
              updated_at = NOW()
          WHERE id = v_id;
          v_mode := 'ARCHIVED';
        ELSE
          RAISE;
        END IF;
    END;
  END IF;

  INSERT INTO public.audit_logs (
    actor_uid, actor_role, action, target_table, target_id, before_state, after_state, reason
  ) VALUES (
    auth.uid(),
    'SUPER_ADMIN',
    'DELETE_MERCHANT',
    'merchants',
    v_id,
    jsonb_build_object(
      'status', v_merchant.status,
      'name', v_merchant.name,
      'is_active', v_merchant.is_active
    ),
    jsonb_build_object('mode', v_mode, 'deleted', TRUE),
    v_reason
  );

  RETURN jsonb_build_object(
    'merchant_id', v_id,
    'mode', v_mode,
    'deleted', TRUE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_merchant(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_merchant(TEXT, TEXT) TO authenticated;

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
    WHERE (
        (v_status IS NULL OR v_status = 'ALL') AND m.status <> 'DEACTIVATED'
        OR (v_status IS NOT NULL AND v_status <> 'ALL' AND m.status = v_status)
      )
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

NOTIFY pgrst, 'reload schema';
