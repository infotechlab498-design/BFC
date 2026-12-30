-- Merchant Create New Deal module.
-- New deals tables are the source of truth for the Create Deal screen.
-- Each successful create is also mirrored into merchant_deals so the existing
-- merchant list, Super Admin approval, and customer deal catalog keep working.

CREATE TABLE IF NOT EXISTS public.deals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(trim(title)) >= 3),
  description TEXT,
  image_url TEXT,
  original_price NUMERIC(10,2) NOT NULL CHECK (original_price >= 0),
  deal_price NUMERIC(10,2) NOT NULL CHECK (deal_price > 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.deal_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  deal_id UUID NOT NULL REFERENCES public.deals(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES public.products(id),
  variant_label TEXT DEFAULT 'Regular',
  unit_price NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0),
  quantity INT NOT NULL CHECK (quantity > 0)
);

CREATE TABLE IF NOT EXISTS public.deal_delivery_areas (
  deal_id UUID NOT NULL REFERENCES public.deals(id) ON DELETE CASCADE,
  area_id TEXT NOT NULL REFERENCES public.delivery_areas(id),
  PRIMARY KEY (deal_id, area_id)
);

CREATE INDEX IF NOT EXISTS idx_deals_merchant
  ON public.deals (merchant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_deals_active
  ON public.deals (is_active, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_deal_items_deal
  ON public.deal_items (deal_id);
CREATE INDEX IF NOT EXISTS idx_deal_delivery_areas_area
  ON public.deal_delivery_areas (area_id);

CREATE OR REPLACE FUNCTION public.deals_touch_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_deals_touch_updated_at ON public.deals;
CREATE TRIGGER trg_deals_touch_updated_at
  BEFORE UPDATE ON public.deals
  FOR EACH ROW
  EXECUTE FUNCTION public.deals_touch_updated_at();

ALTER TABLE public.deals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deal_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deal_delivery_areas ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS deals_merchant_select_own ON public.deals;
CREATE POLICY deals_merchant_select_own
  ON public.deals
  FOR SELECT
  TO authenticated
  USING (
    merchant_id = public.current_merchant_id()
    OR public.is_super_admin()
  );

DROP POLICY IF EXISTS deals_customer_select_active ON public.deals;
CREATE POLICY deals_customer_select_active
  ON public.deals
  FOR SELECT
  TO anon, authenticated
  USING (is_active = TRUE);

DROP POLICY IF EXISTS deal_items_merchant_select_own ON public.deal_items;
CREATE POLICY deal_items_merchant_select_own
  ON public.deal_items
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.deals d
      WHERE d.id = deal_id
        AND (
          d.merchant_id = public.current_merchant_id()
          OR public.is_super_admin()
        )
    )
  );

DROP POLICY IF EXISTS deal_items_customer_select_active ON public.deal_items;
CREATE POLICY deal_items_customer_select_active
  ON public.deal_items
  FOR SELECT
  TO anon, authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.deals d
      WHERE d.id = deal_id
        AND d.is_active = TRUE
    )
  );

DROP POLICY IF EXISTS deal_areas_merchant_select_own ON public.deal_delivery_areas;
CREATE POLICY deal_areas_merchant_select_own
  ON public.deal_delivery_areas
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.deals d
      WHERE d.id = deal_id
        AND (
          d.merchant_id = public.current_merchant_id()
          OR public.is_super_admin()
        )
    )
  );

DROP POLICY IF EXISTS deal_areas_customer_select_active ON public.deal_delivery_areas;
CREATE POLICY deal_areas_customer_select_active
  ON public.deal_delivery_areas
  FOR SELECT
  TO anon, authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.deals d
      WHERE d.id = deal_id
        AND d.is_active = TRUE
    )
  );

GRANT SELECT ON public.deals TO anon, authenticated;
GRANT SELECT ON public.deal_items TO anon, authenticated;
GRANT SELECT ON public.deal_delivery_areas TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_deal_item_unit_price(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_variant_label TEXT
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_label TEXT := LOWER(TRIM(COALESCE(p_variant_label, 'Regular')));
  v_price NUMERIC(12,2);
BEGIN
  SELECT COALESCE(v.pending_base_price_pkr, v.merchant_base_price_pkr)
    INTO v_price
  FROM public.merchant_product_variants v
  WHERE v.merchant_id = p_merchant_id
    AND v.product_id = p_product_id
    AND v.is_active = TRUE
    AND (
      LOWER(TRIM(v.display_name)) = v_label
      OR LOWER(TRIM(COALESCE(v.pending_display_name, ''))) = v_label
      OR LOWER(TRIM(COALESCE(v.size_measurement, ''))) = v_label
      OR LOWER(TRIM(COALESCE(v.pending_size_measurement, ''))) = v_label
    )
  ORDER BY v.sort_order, v.created_at
  LIMIT 1;

  IF v_price IS NOT NULL AND v_price > 0 THEN
    RETURN v_price;
  END IF;

  IF v_label IN ('half') THEN
    SELECT COALESCE(mp.pending_supply_half_pkr, mp.approved_supply_half_pkr, p.half_retail_price_pkr)
      INTO v_price
    FROM public.products p
    LEFT JOIN public.merchant_products mp
      ON mp.product_id = p.id AND mp.merchant_id = p_merchant_id
    WHERE p.id = p_product_id;
  ELSIF v_label IN ('full') THEN
    SELECT COALESCE(mp.pending_supply_full_pkr, mp.approved_supply_full_pkr, p.full_retail_price_pkr)
      INTO v_price
    FROM public.products p
    LEFT JOIN public.merchant_products mp
      ON mp.product_id = p.id AND mp.merchant_id = p_merchant_id
    WHERE p.id = p_product_id;
  END IF;

  IF v_price IS NOT NULL AND v_price > 0 THEN
    RETURN v_price;
  END IF;

  SELECT COALESCE(
           mp.pending_supply_standard_pkr,
           mp.approved_supply_standard_pkr,
           p.base_retail_price_pkr
         )
    INTO v_price
  FROM public.products p
  LEFT JOIN public.merchant_products mp
    ON mp.product_id = p.id AND mp.merchant_id = p_merchant_id
  WHERE p.id = p_product_id;

  RETURN COALESCE(v_price, 0);
END;
$$;

CREATE OR REPLACE FUNCTION public.merchant_create_deal(
  p_title TEXT,
  p_description TEXT,
  p_image_url TEXT,
  p_deal_price NUMERIC,
  p_items JSONB,
  p_area_ids TEXT[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant TEXT := public.merchant_require_active_kitchen();
  v_title TEXT := TRIM(COALESCE(p_title, ''));
  v_description TEXT := TRIM(COALESCE(p_description, ''));
  v_image TEXT := NULLIF(TRIM(COALESCE(p_image_url, '')), '');
  v_deal_price NUMERIC(10,2) := ROUND(COALESCE(p_deal_price, 0), 2);
  v_original NUMERIC(10,2) := 0;
  v_deal_id UUID;
  v_item JSONB;
  v_product_id TEXT;
  v_variant TEXT;
  v_qty INT;
  v_unit NUMERIC(10,2);
  v_area TEXT;
  v_legacy_id TEXT;
  v_size TEXT;
  v_areas TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF char_length(v_title) < 3 THEN
    RAISE EXCEPTION 'DEAL_TITLE_REQUIRED';
  END IF;
  IF v_deal_price IS NULL OR v_deal_price <= 0 THEN
    RAISE EXCEPTION 'INVALID_DEAL_PRICE';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) < 1 THEN
    RAISE EXCEPTION 'DEAL_ITEMS_REQUIRED';
  END IF;
  IF p_area_ids IS NULL OR COALESCE(array_length(p_area_ids, 1), 0) < 1 THEN
    RAISE EXCEPTION 'DEAL_AREAS_REQUIRED';
  END IF;
  IF v_image IS NOT NULL AND v_image !~ '^https://' THEN
    RAISE EXCEPTION 'DEAL_IMAGE_INVALID';
  END IF;

  FOREACH v_area IN ARRAY p_area_ids
  LOOP
    v_area := TRIM(COALESCE(v_area, ''));
    IF v_area = '' THEN
      CONTINUE;
    END IF;
    IF NOT EXISTS (
      SELECT 1
      FROM public.delivery_area_merchants dam
      WHERE dam.merchant_id = v_merchant
        AND dam.area_id = v_area
        AND dam.is_active = TRUE
    ) THEN
      RAISE EXCEPTION 'DEAL_AREA_NOT_COVERED';
    END IF;
    IF NOT (v_area = ANY (v_areas)) THEN
      v_areas := array_append(v_areas, v_area);
    END IF;
  END LOOP;

  IF COALESCE(array_length(v_areas, 1), 0) < 1 THEN
    RAISE EXCEPTION 'DEAL_AREAS_REQUIRED';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id := TRIM(COALESCE(v_item->>'product_id', ''));
    v_variant := COALESCE(NULLIF(TRIM(v_item->>'variant_label'), ''), 'Regular');
    v_qty := COALESCE((v_item->>'quantity')::INT, 0);
    IF v_product_id = '' OR v_qty < 1 THEN
      RAISE EXCEPTION 'DEAL_ITEM_INVALID';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.products p WHERE p.id = v_product_id) THEN
      RAISE EXCEPTION 'DEAL_PRODUCT_NOT_FOUND';
    END IF;
    IF NOT EXISTS (
      SELECT 1
      FROM public.merchant_products mp
      WHERE mp.merchant_id = v_merchant
        AND mp.product_id = v_product_id
    ) AND NOT EXISTS (
      SELECT 1
      FROM public.products p
      WHERE p.id = v_product_id
        AND p.owner_merchant_id = v_merchant
    ) THEN
      RAISE EXCEPTION 'DEAL_PRODUCT_NOT_OWNED';
    END IF;

    v_unit := ROUND(public.merchant_deal_item_unit_price(v_merchant, v_product_id, v_variant), 2);
    IF v_unit < 0 THEN
      RAISE EXCEPTION 'DEAL_ITEM_INVALID';
    END IF;
    v_original := v_original + (v_unit * v_qty);
  END LOOP;

  IF v_deal_price > v_original THEN
    RAISE EXCEPTION 'DEAL_PRICE_EXCEEDS_ORIGINAL';
  END IF;

  INSERT INTO public.deals (
    merchant_id, title, description, image_url, original_price, deal_price, is_active
  ) VALUES (
    v_merchant, v_title, NULLIF(v_description, ''), v_image, v_original, v_deal_price, FALSE
  )
  RETURNING id INTO v_deal_id;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id := TRIM(COALESCE(v_item->>'product_id', ''));
    v_variant := COALESCE(NULLIF(TRIM(v_item->>'variant_label'), ''), 'Regular');
    v_qty := COALESCE((v_item->>'quantity')::INT, 0);
    v_unit := ROUND(public.merchant_deal_item_unit_price(v_merchant, v_product_id, v_variant), 2);
    INSERT INTO public.deal_items (
      deal_id, product_id, variant_label, unit_price, quantity
    ) VALUES (
      v_deal_id, v_product_id, v_variant, v_unit, v_qty
    );
  END LOOP;

  FOREACH v_area IN ARRAY v_areas
  LOOP
    INSERT INTO public.deal_delivery_areas (deal_id, area_id)
    VALUES (v_deal_id, v_area);
  END LOOP;

  -- Keep the existing approval and customer catalog path working.
  v_legacy_id := v_deal_id::TEXT;
  INSERT INTO public.merchant_deals (
    id, merchant_id, title, description, cover_image_url, image_key, category_id,
    terms_and_conditions, merchant_deal_price_pkr, reference_items_total_pkr,
    starts_at, ends_at, approval_status, pending_submitted_at
  ) VALUES (
    v_legacy_id, v_merchant, v_title, COALESCE(v_description, ''), v_image,
    'DEAL_COMBO', 'DEALS',
    'Available while stock lasts in the selected delivery areas.',
    v_deal_price, v_original, NOW(), NOW() + INTERVAL '14 days',
    'PENDING', NOW()
  );

  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'merchant_deals'
      AND column_name = 'area_id'
  ) THEN
    UPDATE public.merchant_deals
    SET area_id = v_areas[1], updated_at = NOW()
    WHERE id = v_legacy_id;
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id := TRIM(COALESCE(v_item->>'product_id', ''));
    v_variant := UPPER(COALESCE(NULLIF(TRIM(v_item->>'variant_label'), ''), 'STANDARD'));
    v_qty := GREATEST(1, LEAST(50, COALESCE((v_item->>'quantity')::INT, 1)));
    v_size := CASE
      WHEN v_variant IN ('HALF') THEN 'HALF'
      WHEN v_variant IN ('FULL') THEN 'FULL'
      ELSE 'STANDARD'
    END;
    INSERT INTO public.merchant_deal_items (deal_id, product_id, size, quantity)
    VALUES (v_legacy_id, v_product_id, v_size, v_qty)
    ON CONFLICT (deal_id, product_id, size)
    DO UPDATE SET quantity = LEAST(50, public.merchant_deal_items.quantity + EXCLUDED.quantity);
  END LOOP;

  RETURN jsonb_build_object(
    'id', v_deal_id,
    'merchant_id', v_merchant,
    'title', v_title,
    'description', v_description,
    'image_url', v_image,
    'original_price', v_original,
    'deal_price', v_deal_price,
    'is_active', FALSE,
    'legacy_deal_id', v_legacy_id,
    'approval_status', 'PENDING',
    'area_ids', to_jsonb(v_areas)
  );
END;
$$;

-- Keep customer visibility aligned with the existing Super Admin deal review.
CREATE OR REPLACE FUNCTION public.sync_deals_module_from_merchant_deal()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.id ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    UPDATE public.deals
    SET
      title = NEW.title,
      description = NEW.description,
      image_url = COALESCE(NEW.cover_image_url, image_url),
      deal_price = NEW.merchant_deal_price_pkr,
      is_active = (
        NEW.approval_status = 'APPROVED'
        AND COALESCE(NEW.is_paused, FALSE) = FALSE
        AND COALESCE(NEW.is_suspended, FALSE) = FALSE
      ),
      updated_at = NOW()
    WHERE id = NEW.id::UUID
      AND merchant_id = NEW.merchant_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_deals_module_from_merchant_deal ON public.merchant_deals;
CREATE TRIGGER trg_sync_deals_module_from_merchant_deal
  AFTER UPDATE OF approval_status, is_paused, is_suspended, title, description,
    cover_image_url, merchant_deal_price_pkr
  ON public.merchant_deals
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_deals_module_from_merchant_deal();

REVOKE ALL ON FUNCTION public.merchant_deal_item_unit_price(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.sync_deals_module_from_merchant_deal() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.merchant_create_deal(TEXT, TEXT, TEXT, NUMERIC, JSONB, TEXT[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_create_deal(TEXT, TEXT, TEXT, NUMERIC, JSONB, TEXT[]) TO authenticated;

NOTIFY pgrst, 'reload schema';
