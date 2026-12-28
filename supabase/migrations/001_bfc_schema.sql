-- ============================================================================
-- BFC (BFCpak.com) — Supabase PostgreSQL Production Schema, RLS & Atomic RPCs
-- Project Ref: cweyhahqcggeeujvxbwd
-- Market: Pakistan (PKR whole integers) | MVP Payment: Cash on Delivery (COD)
--
-- HOW TO RUN:
--   1. Open Supabase Dashboard -> SQL Editor -> New Query
--   2. Paste and execute this entire file once.
--   3. Then execute 002_bfc_seed.sql to load demo PKR catalog, areas & merchants.
--
-- SECURITY GUARANTEES:
--   * RLS is enabled on EVERY table with deny-by-default posture.
--   * Customers NEVER read merchant supply prices, delivery expenses, or margins.
--   * Clients NEVER self-assign roles (trigger always sets 'CUSTOMER').
--   * All order creation, pricing, merchant selection & rider acceptance happen
--     inside atomic SECURITY DEFINER RPCs with SET search_path = public.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. ENUMS (Implemented via TEXT + CHECK for easy Supabase migration evolution)
-- ----------------------------------------------------------------------------

-- 2. UTILITY: updated_at trigger & Haversine distance (no PostGIS required)
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.haversine_km(
  lat1 DOUBLE PRECISION,
  lon1 DOUBLE PRECISION,
  lat2 DOUBLE PRECISION,
  lon2 DOUBLE PRECISION
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT 6371.0 * 2.0 * ASIN(
    SQRT(
      POWER(SIN(RADIANS((lat2 - lat1) / 2.0)), 2) +
      COS(RADIANS(lat1)) * COS(RADIANS(lat2)) *
      POWER(SIN(RADIANS((lon2 - lon1) / 2.0)), 2)
    )
  );
$$;

-- ----------------------------------------------------------------------------
-- 3. CORE IDENTITY & ROLE TABLES
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.merchants (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  public_display_label TEXT NOT NULL,
  owner_uid UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  address TEXT NOT NULL,
  lat DOUBLE PRECISION NOT NULL,
  lng DOUBLE PRECISION NOT NULL,
  max_delivery_radius_km DOUBLE PRECISION NOT NULL DEFAULT 8.0,
  avg_prep_minutes INT NOT NULL DEFAULT 25,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  is_open_now BOOLEAN NOT NULL DEFAULT TRUE,
  opening_hours JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- STRICTLY INTERNAL commercial parameters (NEVER readable by customers/riders)
CREATE TABLE IF NOT EXISTS public.merchant_private_configs (
  merchant_id TEXT PRIMARY KEY REFERENCES public.merchants(id) ON DELETE CASCADE,
  contact_phone TEXT NOT NULL,
  base_delivery_expense_pkr INT NOT NULL DEFAULT 60 CHECK (base_delivery_expense_pkr >= 0),
  extra_per_km_expense_pkr INT NOT NULL DEFAULT 15 CHECK (extra_per_km_expense_pkr >= 0),
  variable_ops_cost_pkr INT NOT NULL DEFAULT 10 CHECK (variable_ops_cost_pkr >= 0),
  cod_risk_bps INT NOT NULL DEFAULT 0 CHECK (cod_risk_bps BETWEEN 0 AND 1000),
  reliability_score DOUBLE PRECISION NOT NULL DEFAULT 90.0 CHECK (reliability_score BETWEEN 0 AND 100),
  priority_weight INT NOT NULL DEFAULT 1,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.riders (
  id TEXT PRIMARY KEY,
  uid UUID UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  rider_code TEXT NOT NULL UNIQUE,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  vehicle_type TEXT NOT NULL DEFAULT 'BIKE' CHECK (vehicle_type IN ('BIKE','BICYCLE','CAR')),
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','SUSPENDED')),
  is_online BOOLEAN NOT NULL DEFAULT FALSE,
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  active_order_id UUID,
  max_concurrent_orders INT NOT NULL DEFAULT 1 CHECK (max_concurrent_orders >= 1),
  last_seen_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_riders_merchant_eligible
  ON public.riders (merchant_id, status, is_online, is_available);

CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'CUSTOMER'
    CHECK (role IN ('CUSTOMER','MERCHANT','RIDER','SUPER_ADMIN')),
  merchant_id TEXT REFERENCES public.merchants(id) ON DELETE SET NULL,
  rider_id TEXT REFERENCES public.riders(id) ON DELETE SET NULL,
  full_name TEXT NOT NULL DEFAULT 'BFC Customer',
  email TEXT,
  phone TEXT,
  photo_url TEXT,
  fcm_tokens TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','SUSPENDED')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_profiles_role ON public.profiles(role);
CREATE INDEX IF NOT EXISTS idx_profiles_merchant ON public.profiles(merchant_id);

CREATE TABLE IF NOT EXISTS public.customers (
  uid UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  default_address_id UUID,
  last_area_id TEXT,
  total_orders_count INT NOT NULL DEFAULT 0,
  cod_trust_score INT NOT NULL DEFAULT 100,
  cod_blocked BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ----------------------------------------------------------------------------
-- 4. ROLE HELPER FUNCTIONS (Used inside RLS policies & RPC guards)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role FROM public.profiles WHERE id = auth.uid() AND status = 'ACTIVE';
$$;

CREATE OR REPLACE FUNCTION public.current_merchant_id()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT merchant_id FROM public.profiles WHERE id = auth.uid() AND status = 'ACTIVE';
$$;

CREATE OR REPLACE FUNCTION public.current_rider_id()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT rider_id FROM public.profiles WHERE id = auth.uid() AND status = 'ACTIVE';
$$;

CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'SUPER_ADMIN' AND status = 'ACTIVE'
  );
$$;

-- Auto-create CUSTOMER profile on auth.users signup (clients can never pick role)
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, role, full_name, email, phone)
  VALUES (
    NEW.id,
    'CUSTOMER',
    COALESCE(NULLIF(TRIM(NEW.raw_user_meta_data ->> 'full_name'), ''), split_part(COALESCE(NEW.email, 'customer'), '@', 1)),
    NEW.email,
    NEW.raw_user_meta_data ->> 'phone'
  )
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.customers (uid)
  VALUES (NEW.id)
  ON CONFLICT (uid) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ----------------------------------------------------------------------------
-- 5. CATALOG, PRICING, AREAS & SPECIAL OFFERS
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.product_categories (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  subtitle TEXT NOT NULL DEFAULT '',
  image_key TEXT NOT NULL,
  image_url TEXT,
  sort_order INT NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  item_count INT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Public retail catalogue — STRICTLY ZERO supply price or margin columns!
CREATE TABLE IF NOT EXISTS public.products (
  id TEXT PRIMARY KEY,
  category_id TEXT NOT NULL REFERENCES public.product_categories(id),
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  image_key TEXT NOT NULL,
  image_url TEXT,
  base_retail_price_pkr INT NOT NULL CHECK (base_retail_price_pkr >= 0),
  original_retail_price_pkr INT CHECK (original_retail_price_pkr IS NULL OR original_retail_price_pkr >= 0),
  half_retail_price_pkr INT CHECK (half_retail_price_pkr IS NULL OR half_retail_price_pkr >= 0),
  full_retail_price_pkr INT CHECK (full_retail_price_pkr IS NULL OR full_retail_price_pkr >= 0),
  rating DOUBLE PRECISION NOT NULL DEFAULT 4.7 CHECK (rating BETWEEN 0 AND 5),
  prep_minutes_label TEXT NOT NULL DEFAULT '20-25 min',
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  is_popular BOOLEAN NOT NULL DEFAULT FALSE,
  is_best_seller BOOLEAN NOT NULL DEFAULT FALSE,
  is_recommended BOOLEAN NOT NULL DEFAULT FALSE,
  badge_label TEXT,
  spice_level INT NOT NULL DEFAULT 0 CHECK (spice_level BETWEEN 0 AND 2),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  sort_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_products_category_active
  ON public.products (is_active, category_id, sort_order);

CREATE TABLE IF NOT EXISTS public.delivery_areas (
  id TEXT PRIMARY KEY,
  city TEXT NOT NULL,
  name TEXT NOT NULL,
  display_label TEXT NOT NULL,
  center_lat DOUBLE PRECISION NOT NULL,
  center_lng DOUBLE PRECISION NOT NULL,
  radius_km DOUBLE PRECISION NOT NULL DEFAULT 7.0,
  delivery_fee_pkr INT NOT NULL DEFAULT 100 CHECK (delivery_fee_pkr >= 0),
  free_delivery_threshold_pkr INT NOT NULL DEFAULT 1500 CHECK (free_delivery_threshold_pkr >= 0),
  min_order_pkr INT NOT NULL DEFAULT 0 CHECK (min_order_pkr >= 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  sort_order INT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Private merchant <-> area mapping (customers cannot enumerate partner kitchens)
CREATE TABLE IF NOT EXISTS public.delivery_area_merchants (
  area_id TEXT NOT NULL REFERENCES public.delivery_areas(id) ON DELETE CASCADE,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  PRIMARY KEY (area_id, merchant_id)
);

-- Optional area-specific retail price overrides (public read for active areas)
CREATE TABLE IF NOT EXISTS public.price_lists (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  type TEXT NOT NULL CHECK (type IN ('AREA_RETAIL_OVERRIDE','MERCHANT_SUPPLY_HISTORY')),
  area_id TEXT REFERENCES public.delivery_areas(id) ON DELETE CASCADE,
  merchant_id TEXT REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  standard_price_pkr INT CHECK (standard_price_pkr IS NULL OR standard_price_pkr >= 0),
  half_price_pkr INT CHECK (half_price_pkr IS NULL OR half_price_pkr >= 0),
  full_price_pkr INT CHECK (full_price_pkr IS NULL OR full_price_pkr >= 0),
  effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  effective_to TIMESTAMPTZ,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by_uid UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_price_lists_area_prod
  ON public.price_lists (type, area_id, product_id, is_active);

-- STRICTLY INTERNAL merchant supply prices & availability
CREATE TABLE IF NOT EXISTS public.merchant_products (
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  is_out_of_stock_today BOOLEAN NOT NULL DEFAULT FALSE,
  approved_supply_standard_pkr INT CHECK (approved_supply_standard_pkr IS NULL OR approved_supply_standard_pkr >= 0),
  approved_supply_half_pkr INT CHECK (approved_supply_half_pkr IS NULL OR approved_supply_half_pkr >= 0),
  approved_supply_full_pkr INT CHECK (approved_supply_full_pkr IS NULL OR approved_supply_full_pkr >= 0),
  pending_supply_standard_pkr INT,
  pending_supply_half_pkr INT,
  pending_supply_full_pkr INT,
  approval_status TEXT NOT NULL DEFAULT 'APPROVED'
    CHECK (approval_status IN ('APPROVED','PENDING','REJECTED')),
  approved_by_uid UUID REFERENCES auth.users(id),
  approved_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (merchant_id, product_id)
);
CREATE INDEX IF NOT EXISTS idx_merchant_products_approval
  ON public.merchant_products (approval_status, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.special_offers (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  highlight_badge TEXT NOT NULL,
  subtitle TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  image_key TEXT NOT NULL,
  banner_image_key TEXT NOT NULL,
  banner_image_url TEXT,
  original_price_pkr INT NOT NULL CHECK (original_price_pkr >= 0),
  discounted_price_pkr INT NOT NULL CHECK (discounted_price_pkr >= 0),
  expiry_label TEXT NOT NULL DEFAULT 'Limited time',
  promo_code TEXT NOT NULL,
  included_items TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  min_order_pkr INT NOT NULL DEFAULT 0,
  linked_product_id TEXT REFERENCES public.products(id) ON DELETE SET NULL,
  area_ids TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  starts_at TIMESTAMPTZ NOT NULL DEFAULT NOW() - INTERVAL '1 day',
  ends_at TIMESTAMPTZ NOT NULL DEFAULT NOW() + INTERVAL '90 days',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  sort_order INT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- STRICTLY INTERNAL discount funding split (never visible to customers)
CREATE TABLE IF NOT EXISTS public.special_offer_funding (
  offer_id TEXT PRIMARY KEY REFERENCES public.special_offers(id) ON DELETE CASCADE,
  bfc_funding_percent DOUBLE PRECISION NOT NULL DEFAULT 100.0 CHECK (bfc_funding_percent BETWEEN 0 AND 100),
  merchant_funding_percent DOUBLE PRECISION NOT NULL DEFAULT 0.0 CHECK (merchant_funding_percent BETWEEN 0 AND 100),
  CHECK (ABS((bfc_funding_percent + merchant_funding_percent) - 100.0) < 0.01)
);

-- ----------------------------------------------------------------------------
-- 6. CUSTOMER ADDRESSES, CARTS, ORDERS, ITEMS, DISPATCH & LEDGER
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.addresses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  label TEXT NOT NULL DEFAULT 'Home',
  full_address TEXT NOT NULL,
  landmark TEXT,
  area_id TEXT REFERENCES public.delivery_areas(id) ON DELETE SET NULL,
  area_name TEXT NOT NULL,
  lat DOUBLE PRECISION NOT NULL,
  lng DOUBLE PRECISION NOT NULL,
  is_gps_confirmed BOOLEAN NOT NULL DEFAULT FALSE,
  is_default BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_addresses_customer ON public.addresses(customer_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.carts (
  customer_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  area_id TEXT REFERENCES public.delivery_areas(id) ON DELETE SET NULL,
  applied_offer_id TEXT REFERENCES public.special_offers(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.cart_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_key TEXT NOT NULL,
  product_id TEXT NOT NULL,
  size TEXT NOT NULL CHECK (size IN ('HALF','FULL','STANDARD')),
  quantity INT NOT NULL CHECK (quantity BETWEEN 1 AND 50),
  is_offer_bundle BOOLEAN NOT NULL DEFAULT FALSE,
  offer_id TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (customer_id, item_key)
);

CREATE SEQUENCE IF NOT EXISTS public.bfc_order_code_seq START WITH 1025 INCREMENT BY 1;

CREATE TABLE IF NOT EXISTS public.orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_code TEXT NOT NULL UNIQUE,
  idempotency_key TEXT NOT NULL UNIQUE,
  customer_id UUID NOT NULL REFERENCES auth.users(id),
  customer_name TEXT NOT NULL,
  customer_phone TEXT NOT NULL,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id),
  merchant_display_label TEXT NOT NULL,
  rider_id TEXT REFERENCES public.riders(id),
  rider_code TEXT,
  rider_name TEXT,
  area_id TEXT NOT NULL REFERENCES public.delivery_areas(id),
  delivery_address_snapshot JSONB NOT NULL,
  delivery_instructions TEXT NOT NULL DEFAULT '',
  payment_method TEXT NOT NULL DEFAULT 'COD' CHECK (payment_method IN ('COD')),
  payment_status TEXT NOT NULL DEFAULT 'PENDING'
    CHECK (payment_status IN ('PENDING','COLLECTED','SETTLED','CANCELLED')),
  subtotal_pkr INT NOT NULL CHECK (subtotal_pkr >= 0),
  delivery_fee_pkr INT NOT NULL CHECK (delivery_fee_pkr >= 0),
  discount_pkr INT NOT NULL DEFAULT 0 CHECK (discount_pkr >= 0),
  total_pkr INT NOT NULL CHECK (total_pkr >= 0),
  applied_promo_code TEXT,
  status TEXT NOT NULL DEFAULT 'PLACED' CHECK (status IN (
    'PLACED','MERCHANT_ACCEPTED','PREPARING','READY_FOR_PICKUP',
    'RIDER_OFFERED','RIDER_ASSIGNED','PICKED_UP','ON_THE_WAY',
    'DELIVERED','CANCELLED','REJECTED','NO_RIDER_AVAILABLE'
  )),
  status_history JSONB NOT NULL DEFAULT '[]'::jsonb,
  estimated_delivery_label TEXT NOT NULL DEFAULT '25-35 min',
  item_count INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  delivered_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_orders_customer ON public.orders(customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_merchant ON public.orders(merchant_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_rider ON public.orders(rider_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.order_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  customer_id UUID NOT NULL,
  merchant_id TEXT NOT NULL,
  rider_id TEXT,
  product_id TEXT NOT NULL,
  product_name_snapshot TEXT NOT NULL,
  image_key_snapshot TEXT NOT NULL,
  size TEXT NOT NULL CHECK (size IN ('HALF','FULL','STANDARD')),
  size_label_snapshot TEXT NOT NULL,
  quantity INT NOT NULL CHECK (quantity > 0),
  unit_retail_price_pkr INT NOT NULL CHECK (unit_retail_price_pkr >= 0),
  line_retail_total_pkr INT NOT NULL CHECK (line_retail_total_pkr >= 0),
  is_offer_bundle BOOLEAN NOT NULL DEFAULT FALSE,
  offer_id TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_order_items_order ON public.order_items(order_id);

CREATE TABLE IF NOT EXISTS public.rider_offers (
  id TEXT PRIMARY KEY,
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  order_code TEXT NOT NULL,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id),
  rider_id TEXT NOT NULL REFERENCES public.riders(id),
  rider_uid UUID REFERENCES auth.users(id),
  wave_number INT NOT NULL DEFAULT 1,
  pickup_label TEXT NOT NULL,
  dropoff_area TEXT NOT NULL,
  dropoff_short_address TEXT NOT NULL,
  cod_amount_pkr INT NOT NULL CHECK (cod_amount_pkr >= 0),
  status TEXT NOT NULL DEFAULT 'PENDING'
    CHECK (status IN ('PENDING','ACCEPTED','EXPIRED','DECLINED','SUPERSEDED')),
  expires_at TIMESTAMPTZ NOT NULL,
  responded_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_rider_offers_rider_pending
  ON public.rider_offers(rider_uid, status, expires_at);
CREATE INDEX IF NOT EXISTS idx_rider_offers_order_wave
  ON public.rider_offers(order_id, wave_number, status);

CREATE TABLE IF NOT EXISTS public.payments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE CASCADE,
  order_code TEXT NOT NULL,
  customer_id UUID NOT NULL,
  merchant_id TEXT NOT NULL,
  rider_id TEXT,
  method TEXT NOT NULL DEFAULT 'COD',
  amount_expected_pkr INT NOT NULL CHECK (amount_expected_pkr >= 0),
  amount_collected_pkr INT NOT NULL DEFAULT 0 CHECK (amount_collected_pkr >= 0),
  status TEXT NOT NULL DEFAULT 'PENDING'
    CHECK (status IN ('PENDING','COLLECTED_BY_RIDER','SETTLED_WITH_MERCHANT','DISPUTED','CANCELLED')),
  collected_at TIMESTAMPTZ,
  settled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- STRICTLY INTERNAL: Super Admin financial & merchant-selection audit ledger
CREATE TABLE IF NOT EXISTS public.commission_records (
  order_id UUID PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  order_code TEXT NOT NULL,
  merchant_id TEXT NOT NULL REFERENCES public.merchants(id),
  area_id TEXT NOT NULL,
  retail_subtotal_pkr INT NOT NULL,
  total_supply_cost_pkr INT NOT NULL,
  gross_product_contribution_pkr INT NOT NULL,
  delivery_fee_collected_pkr INT NOT NULL,
  merchant_delivery_expense_pkr INT NOT NULL,
  promo_discount_pkr INT NOT NULL,
  bfc_promo_subsidy_pkr INT NOT NULL,
  merchant_promo_share_pkr INT NOT NULL,
  other_variable_cost_pkr INT NOT NULL,
  net_expected_contribution_pkr INT NOT NULL,
  selection_rule_version TEXT NOT NULL,
  runner_up_merchant_id TEXT,
  runner_up_contribution_pkr INT,
  status TEXT NOT NULL DEFAULT 'PROVISIONAL'
    CHECK (status IN ('PROVISIONAL','FINALIZED','CANCELLED')),
  item_cost_breakdown JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  finalized_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_uid UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'CUSTOMER',
  type TEXT NOT NULL CHECK (type IN ('ORDER_UPDATE','NEW_ORDER','RIDER_OFFER','OFFER_PROMO','SYSTEM')),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  related_order_id UUID,
  related_offer_id TEXT,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '45 days')
);
CREATE INDEX IF NOT EXISTS idx_notifications_recipient
  ON public.notifications(recipient_uid, created_at DESC);

CREATE TABLE IF NOT EXISTS public.app_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL,
  is_public BOOLEAN NOT NULL DEFAULT FALSE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_uid UUID,
  actor_role TEXT,
  action TEXT NOT NULL,
  target_table TEXT NOT NULL,
  target_id TEXT NOT NULL,
  before_state JSONB,
  after_state JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ----------------------------------------------------------------------------
-- 7. ENABLE ROW LEVEL SECURITY ON EVERY TABLE (Zero-Trust Deny by Default)
-- ----------------------------------------------------------------------------
ALTER TABLE public.merchants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_private_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.riders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_areas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_area_merchants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.price_lists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.special_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.special_offer_funding ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.carts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cart_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rider_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.commission_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

-- Public catalogue read policies (guest browsing without login!)
CREATE POLICY "public_read_active_categories" ON public.product_categories
  FOR SELECT USING (is_active = TRUE OR public.is_super_admin());
CREATE POLICY "admin_manage_categories" ON public.product_categories
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "public_read_active_products" ON public.products
  FOR SELECT USING (is_active = TRUE OR public.is_super_admin());
CREATE POLICY "admin_manage_products" ON public.products
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "public_read_active_areas" ON public.delivery_areas
  FOR SELECT USING (is_active = TRUE OR public.is_super_admin());
CREATE POLICY "admin_manage_areas" ON public.delivery_areas
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "public_read_active_offers" ON public.special_offers
  FOR SELECT USING ((is_active = TRUE AND NOW() BETWEEN starts_at AND ends_at) OR public.is_super_admin());
CREATE POLICY "admin_manage_offers" ON public.special_offers
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "read_public_price_lists" ON public.price_lists
  FOR SELECT USING (
    (type = 'AREA_RETAIL_OVERRIDE' AND is_active = TRUE)
    OR (type = 'MERCHANT_SUPPLY_HISTORY' AND merchant_id = public.current_merchant_id())
    OR public.is_super_admin()
  );
CREATE POLICY "admin_manage_price_lists" ON public.price_lists
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "read_public_app_settings" ON public.app_settings
  FOR SELECT USING (is_public = TRUE OR public.is_super_admin());
CREATE POLICY "admin_manage_app_settings" ON public.app_settings
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- Strict INTERNAL tables (Customers DENIED completely!)
CREATE POLICY "admin_manage_merchants" ON public.merchants
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());
CREATE POLICY "merchant_read_own" ON public.merchants
  FOR SELECT USING (id = public.current_merchant_id());

CREATE POLICY "admin_manage_merchant_private" ON public.merchant_private_configs
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "admin_manage_area_merchants" ON public.delivery_area_merchants
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "admin_manage_offer_funding" ON public.special_offer_funding
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

CREATE POLICY "admin_manage_merchant_products" ON public.merchant_products
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());
CREATE POLICY "merchant_read_own_products" ON public.merchant_products
  FOR SELECT USING (merchant_id = public.current_merchant_id());

CREATE POLICY "admin_read_commission" ON public.commission_records
  FOR SELECT USING (public.is_super_admin());

CREATE POLICY "admin_read_audit_logs" ON public.audit_logs
  FOR SELECT USING (public.is_super_admin());

-- Identity & profiles (users can NEVER escalate role/merchant_id/rider_id)
CREATE POLICY "profile_select_own_or_admin" ON public.profiles
  FOR SELECT USING (id = auth.uid() OR public.is_super_admin());
CREATE POLICY "profile_update_safe_own" ON public.profiles
  FOR UPDATE USING (id = auth.uid())
  WITH CHECK (
    id = auth.uid()
    AND role = (SELECT p.role FROM public.profiles p WHERE p.id = auth.uid())
    AND merchant_id IS NOT DISTINCT FROM (SELECT p.merchant_id FROM public.profiles p WHERE p.id = auth.uid())
    AND rider_id IS NOT DISTINCT FROM (SELECT p.rider_id FROM public.profiles p WHERE p.id = auth.uid())
    AND status = (SELECT p.status FROM public.profiles p WHERE p.id = auth.uid())
  );

CREATE POLICY "customer_read_own" ON public.customers
  FOR SELECT USING (uid = auth.uid() OR public.is_super_admin());

-- Riders isolation
CREATE POLICY "rider_read_scoped" ON public.riders
  FOR SELECT USING (
    uid = auth.uid()
    OR merchant_id = public.current_merchant_id()
    OR public.is_super_admin()
  );
CREATE POLICY "admin_manage_riders" ON public.riders
  FOR ALL USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- Addresses & carts (strict owner isolation)
CREATE POLICY "addresses_owner_all" ON public.addresses
  FOR ALL USING (customer_id = auth.uid() OR public.is_super_admin())
  WITH CHECK (customer_id = auth.uid() OR public.is_super_admin());

CREATE POLICY "carts_owner_all" ON public.carts
  FOR ALL USING (customer_id = auth.uid())
  WITH CHECK (customer_id = auth.uid());

CREATE POLICY "cart_items_owner_all" ON public.cart_items
  FOR ALL USING (customer_id = auth.uid())
  WITH CHECK (customer_id = auth.uid());

-- Orders & order_items (read-only from client; writes exclusively via RPC)
CREATE POLICY "orders_read_scoped" ON public.orders
  FOR SELECT USING (
    customer_id = auth.uid()
    OR merchant_id = public.current_merchant_id()
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

CREATE POLICY "order_items_read_scoped" ON public.order_items
  FOR SELECT USING (
    customer_id = auth.uid()
    OR merchant_id = public.current_merchant_id()
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

-- Rider offers (only owning rider or owning merchant or admin; customers denied)
CREATE POLICY "rider_offers_read_scoped" ON public.rider_offers
  FOR SELECT USING (
    rider_uid = auth.uid()
    OR merchant_id = public.current_merchant_id()
    OR public.is_super_admin()
  );

CREATE POLICY "payments_read_scoped" ON public.payments
  FOR SELECT USING (
    customer_id = auth.uid()
    OR merchant_id = public.current_merchant_id()
    OR rider_id = public.current_rider_id()
    OR public.is_super_admin()
  );

CREATE POLICY "notifications_read_own" ON public.notifications
  FOR SELECT USING (recipient_uid = auth.uid() OR public.is_super_admin());
CREATE POLICY "notifications_mark_read_own" ON public.notifications
  FOR UPDATE USING (recipient_uid = auth.uid())
  WITH CHECK (recipient_uid = auth.uid());

-- ----------------------------------------------------------------------------
-- 8. INTERNAL MERCHANT SELECTION ENGINE (Expected BFC Contribution)
-- ----------------------------------------------------------------------------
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

      -- Check area-specific retail override if active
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

  -- Evaluate optional promo code funding split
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

  -- Evaluate every active open merchant covering this area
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
    WHERE dam.area_id = p_area_id
      AND dam.is_active = TRUE
      AND m.is_active = TRUE
      AND m.is_open_now = TRUE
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
        -- If offer bundle without linked SKU, conservatively allow only when merchant covers area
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
    RETURN jsonb_build_object('eligible', FALSE, 'reason', 'NO_ELIGIBLE_MERCHANT');
  END IF;

  -- Sort by Expected Contribution DESC, then Distance ASC, Reliability DESC, Priority DESC, Active Orders ASC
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

-- Revoke direct client execution on internal helper containing supply prices!
REVOKE ALL ON FUNCTION public._select_best_merchant(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 9. PUBLIC CUSTOMER RPCs (Zero supply cost or merchant margin exposure!)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.validate_checkout(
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
  v_res JSONB;
  v_prep INT;
BEGIN
  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RETURN v_res;
  END IF;

  v_prep := COALESCE((v_res -> 'winner' ->> 'avg_prep_minutes')::INT, 25);

  -- Strip ALL merchant identity, supply cost & margin fields before returning!
  RETURN jsonb_build_object(
    'eligible', TRUE,
    'area_id', v_res ->> 'area_id',
    'area_name', v_res ->> 'area_name',
    'subtotal_pkr', (v_res ->> 'subtotal_pkr')::INT,
    'delivery_fee_pkr', (v_res ->> 'delivery_fee_pkr')::INT,
    'discount_pkr', (v_res ->> 'discount_pkr')::INT,
    'total_pkr', (v_res ->> 'total_pkr')::INT,
    'estimated_delivery_label', (v_prep) || '-' || (v_prep + 10) || ' min',
    'item_count', (SELECT COALESCE(SUM((e ->> 'quantity')::INT), 0) FROM jsonb_array_elements(v_res -> 'items') e)
  );
END;
$$;
GRANT EXECUTE ON FUNCTION public.validate_checkout(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, JSONB, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.place_cod_order(
  p_idempotency_key TEXT,
  p_area_id TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_full_address TEXT,
  p_contact_phone TEXT,
  p_instructions TEXT DEFAULT '',
  p_items JSONB DEFAULT '[]'::jsonb,
  p_promo_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_profile RECORD;
  v_existing RECORD;
  v_res JSONB;
  v_winner JSONB;
  v_runner JSONB;
  v_order_id UUID;
  v_order_code TEXT;
  v_prep INT;
  v_item JSONB;
  v_item_count INT := 0;
  v_seq BIGINT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  IF COALESCE(TRIM(p_idempotency_key), '') = '' THEN
    RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED';
  END IF;

  -- Idempotency guard: duplicate tap returns the existing order safely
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
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACCOUNT_INACTIVE';
  END IF;

  IF EXISTS (SELECT 1 FROM public.customers WHERE uid = v_uid AND cod_blocked = TRUE) THEN
    RAISE EXCEPTION 'COD_UNAVAILABLE_FOR_ACCOUNT';
  END IF;

  v_res := public._select_best_merchant(p_area_id, p_lat, p_lng, p_items, p_promo_code);
  IF NOT COALESCE((v_res ->> 'eligible')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_res ->> 'reason', 'COVERAGE_UNAVAILABLE');
  END IF;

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
    applied_promo_code, status, status_history, estimated_delivery_label, item_count
  ) VALUES (
    v_order_code, p_idempotency_key, v_uid, v_profile.full_name,
    COALESCE(NULLIF(TRIM(p_contact_phone), ''), COALESCE(v_profile.phone, '')),
    v_winner ->> 'merchant_id', v_winner ->> 'public_display_label',
    v_res ->> 'area_id',
    jsonb_build_object('full_address', p_full_address, 'area_name', v_res ->> 'area_name', 'lat', p_lat, 'lng', p_lng),
    COALESCE(p_instructions, ''), 'COD', 'PENDING',
    (v_res ->> 'subtotal_pkr')::INT, (v_res ->> 'delivery_fee_pkr')::INT,
    (v_res ->> 'discount_pkr')::INT, (v_res ->> 'total_pkr')::INT,
    NULLIF(TRIM(COALESCE(p_promo_code, '')), ''), 'PLACED',
    jsonb_build_array(jsonb_build_object('status', 'PLACED', 'at', NOW())),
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
    (v_res ->> 'total_pkr')::INT, 'PENDING'
  );

  -- Internal commission ledger (INVISIBLE to customer & rider!)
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
    (v_res ->> 'subtotal_pkr')::INT, (v_winner ->> 'supply_total_pkr')::INT,
    (v_res ->> 'subtotal_pkr')::INT - (v_winner ->> 'supply_total_pkr')::INT,
    (v_res ->> 'delivery_fee_pkr')::INT, (v_winner ->> 'delivery_expense_pkr')::INT,
    (v_res ->> 'discount_pkr')::INT, (v_res ->> 'bfc_subsidy_pkr')::INT,
    (v_res ->> 'merchant_promo_share_pkr')::INT,
    (v_winner ->> 'variable_cost_pkr')::INT,
    (v_winner ->> 'net_contribution_pkr')::INT,
    v_res ->> 'rule_version',
    CASE WHEN v_runner IS NOT NULL THEN v_runner ->> 'merchant_id' ELSE NULL END,
    CASE WHEN v_runner IS NOT NULL THEN (v_runner ->> 'net_contribution_pkr')::INT ELSE NULL END,
    'PROVISIONAL',
    v_winner -> 'breakdown'
  );

  -- Clear customer cart & increment counter
  DELETE FROM public.cart_items WHERE customer_id = v_uid;
  UPDATE public.customers SET total_orders_count = total_orders_count + 1, updated_at = NOW() WHERE uid = v_uid;

  -- In-app notifications (customer + owning merchant owner if linked)
  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_uid, 'CUSTOMER', 'ORDER_UPDATE', 'Order ' || v_order_code || ' Placed!',
          'Your COD order (' || v_res ->> 'area_name' || ') has been sent to our partner kitchen.', v_order_id);

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  SELECT m.owner_uid, 'MERCHANT', 'NEW_ORDER', 'New Order ' || v_order_code,
         v_item_count || ' items • Total Rs. ' || (v_res ->> 'total_pkr'), v_order_id
  FROM public.merchants m
  WHERE m.id = v_winner ->> 'merchant_id' AND m.owner_uid IS NOT NULL;

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_code', v_order_code,
    'status', 'PLACED',
    'subtotal_pkr', (v_res ->> 'subtotal_pkr')::INT,
    'delivery_fee_pkr', (v_res ->> 'delivery_fee_pkr')::INT,
    'discount_pkr', (v_res ->> 'discount_pkr')::INT,
    'total_pkr', (v_res ->> 'total_pkr')::INT,
    'merchant_display_label', v_winner ->> 'public_display_label',
    'estimated_delivery_label', v_prep || '-' || (v_prep + 10) || ' min',
    'duplicate', FALSE
  );
END;
$$;
GRANT EXECUTE ON FUNCTION public.place_cod_order(TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TEXT, TEXT, JSONB, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.merge_guest_cart(p_items JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_item JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  INSERT INTO public.carts (customer_id) VALUES (v_uid) ON CONFLICT (customer_id) DO NOTHING;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb))
  LOOP
    INSERT INTO public.cart_items (customer_id, item_key, product_id, size, quantity, is_offer_bundle, offer_id)
    VALUES (
      v_uid,
      v_item ->> 'key',
      v_item ->> 'product_id',
      COALESCE(UPPER(v_item ->> 'size'), 'STANDARD'),
      GREATEST(1, LEAST(50, COALESCE((v_item ->> 'quantity')::INT, 1))),
      COALESCE((v_item ->> 'is_offer_bundle')::BOOLEAN, FALSE),
      NULLIF(v_item ->> 'offer_id', '')
    )
    ON CONFLICT (customer_id, item_key) DO UPDATE
      SET quantity = LEAST(50, public.cart_items.quantity + EXCLUDED.quantity),
          updated_at = NOW();
  END LOOP;
END;
$$;
GRANT EXECUTE ON FUNCTION public.merge_guest_cart(JSONB) TO authenticated;

-- ----------------------------------------------------------------------------
-- 10. MERCHANT & ATOMIC RIDER DISPATCH RPCs
-- ----------------------------------------------------------------------------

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
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS NOT NULL THEN
    RETURN jsonb_build_object('dispatched', 0, 'reason', 'ORDER_NOT_ELIGIBLE');
  END IF;

  SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'rider_dispatch';
  v_ttl_sec := COALESCE((v_cfg ->> 'offer_ttl_seconds')::INT, 45);
  v_max_waves := COALESCE((v_cfg ->> 'max_waves')::INT, 3);

  IF p_wave_number > v_max_waves THEN
    UPDATE public.orders SET status = 'NO_RIDER_AVAILABLE', updated_at = NOW() WHERE id = p_order_id;
    RETURN jsonb_build_object('dispatched', 0, 'status', 'NO_RIDER_AVAILABLE');
  END IF;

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
      v_order.total_pkr, 'PENDING', NOW() + make_interval(secs => v_ttl_sec)
    )
    ON CONFLICT (id) DO NOTHING;

    IF v_rider.uid IS NOT NULL THEN
      INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id, related_offer_id)
      VALUES (v_rider.uid, 'RIDER', 'RIDER_OFFER', 'New Delivery: ' || v_order.order_code,
              'COD Rs. ' || v_order.total_pkr || ' • Accept within ' || v_ttl_sec || 's', p_order_id, v_offer_id);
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

-- ATOMIC FIRST-VALID-ACCEPTANCE WINS (row-level FOR UPDATE lock!)
CREATE OR REPLACE FUNCTION public.accept_rider_offer(p_offer_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_offer RECORD;
  v_order RECORD;
  v_rider RECORD;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_offer FROM public.rider_offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'OFFER_NOT_FOUND';
  END IF;

  IF v_offer.rider_uid IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'FORBIDDEN_OFFER';
  END IF;

  IF v_offer.status <> 'PENDING' OR v_offer.expires_at <= NOW() THEN
    RAISE EXCEPTION 'OFFER_EXPIRED_OR_CLOSED';
  END IF;

  -- Lock order row so two concurrent riders serialize cleanly!
  SELECT * INTO v_order FROM public.orders WHERE id = v_offer.order_id FOR UPDATE;
  IF v_order.rider_id IS NOT NULL OR v_order.status NOT IN ('RIDER_OFFERED','READY_FOR_PICKUP') THEN
    RAISE EXCEPTION 'ALREADY_ASSIGNED';
  END IF;

  -- Lock rider row & enforce cross-merchant isolation
  SELECT * INTO v_rider FROM public.riders WHERE id = v_offer.rider_id FOR UPDATE;
  IF v_rider.merchant_id <> v_order.merchant_id THEN
    RAISE EXCEPTION 'CROSS_MERCHANT_DENIED';
  END IF;
  IF v_rider.status <> 'ACTIVE' OR NOT v_rider.is_online OR NOT v_rider.is_available OR v_rider.active_order_id IS NOT NULL THEN
    RAISE EXCEPTION 'RIDER_UNAVAILABLE';
  END IF;

  UPDATE public.rider_offers SET status = 'ACCEPTED', responded_at = NOW() WHERE id = p_offer_id;
  UPDATE public.rider_offers SET status = 'SUPERSEDED', responded_at = NOW()
    WHERE order_id = v_order.id AND id <> p_offer_id AND status = 'PENDING';

  UPDATE public.riders
    SET is_available = FALSE, active_order_id = v_order.id, updated_at = NOW()
    WHERE id = v_rider.id;

  UPDATE public.orders
    SET rider_id = v_rider.id, rider_code = v_rider.rider_code, rider_name = v_rider.full_name,
        status = 'RIDER_ASSIGNED',
        status_history = status_history || jsonb_build_array(jsonb_build_object('status', 'RIDER_ASSIGNED', 'rider', v_rider.rider_code, 'at', NOW())),
        updated_at = NOW()
    WHERE id = v_order.id;

  UPDATE public.order_items SET rider_id = v_rider.id WHERE order_id = v_order.id;
  UPDATE public.payments SET rider_id = v_rider.id, updated_at = NOW() WHERE order_id = v_order.id;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Rider Assigned!',
          v_rider.full_name || ' (' || v_rider.rider_code || ') will deliver order ' || v_order.order_code, v_order.id);

  RETURN jsonb_build_object('accepted', TRUE, 'order_id', v_order.id, 'order_code', v_order.order_code);
END;
$$;
GRANT EXECUTE ON FUNCTION public.accept_rider_offer(TEXT) TO authenticated;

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
  v_next TEXT;
BEGIN
  IF NOT public.is_super_admin() AND (public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL) THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.merchant_id <> v_merchant_id) THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  v_next := CASE UPPER(p_action)
    WHEN 'ACCEPT' THEN 'MERCHANT_ACCEPTED'
    WHEN 'START_PREPARING' THEN 'PREPARING'
    WHEN 'MARK_READY' THEN 'READY_FOR_PICKUP'
    WHEN 'REJECT' THEN 'REJECTED'
    ELSE NULL
  END;
  IF v_next IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;

  UPDATE public.orders
  SET status = v_next,
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', v_next, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_next = 'REJECTED' THEN
    UPDATE public.commission_records SET status = 'CANCELLED' WHERE order_id = p_order_id;
    UPDATE public.payments SET status = 'CANCELLED', updated_at = NOW() WHERE order_id = p_order_id;
  END IF;

  IF v_next = 'READY_FOR_PICKUP' THEN
    RETURN public.dispatch_rider_offers(p_order_id, 1);
  END IF;

  RETURN jsonb_build_object('order_id', p_order_id, 'status', v_next);
END;
$$;
GRANT EXECUTE ON FUNCTION public.merchant_order_action(UUID, TEXT) TO authenticated;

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
  v_next TEXT;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR (NOT public.is_super_admin() AND v_order.rider_id IS DISTINCT FROM v_rider_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ORDER';
  END IF;

  v_next := CASE UPPER(p_action)
    WHEN 'PICKED_UP' THEN 'PICKED_UP'
    WHEN 'ON_THE_WAY' THEN 'ON_THE_WAY'
    WHEN 'DELIVERED' THEN 'DELIVERED'
    ELSE NULL
  END;
  IF v_next IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;

  UPDATE public.orders
  SET status = v_next,
      payment_status = CASE WHEN v_next = 'DELIVERED' THEN 'COLLECTED' ELSE payment_status END,
      delivered_at = CASE WHEN v_next = 'DELIVERED' THEN NOW() ELSE delivered_at END,
      status_history = status_history || jsonb_build_array(jsonb_build_object('status', v_next, 'at', NOW())),
      updated_at = NOW()
  WHERE id = p_order_id;

  IF v_next = 'DELIVERED' THEN
    UPDATE public.payments
      SET status = 'COLLECTED_BY_RIDER',
          amount_collected_pkr = COALESCE(p_cod_collected_pkr, v_order.total_pkr),
          collected_at = NOW(),
          updated_at = NOW()
      WHERE order_id = p_order_id;
    UPDATE public.riders
      SET is_available = TRUE, active_order_id = NULL, updated_at = NOW()
      WHERE id = v_order.rider_id;
    UPDATE public.commission_records
      SET status = 'FINALIZED', finalized_at = NOW()
      WHERE order_id = p_order_id;
  END IF;

  INSERT INTO public.notifications (recipient_uid, role, type, title, body, related_order_id)
  VALUES (v_order.customer_id, 'CUSTOMER', 'ORDER_UPDATE', 'Order ' || v_order.order_code || ': ' || REPLACE(v_next, '_', ' '),
          'Your order status has been updated.', v_order.id);

  RETURN jsonb_build_object('order_id', p_order_id, 'status', v_next);
END;
$$;
GRANT EXECUTE ON FUNCTION public.rider_order_action(UUID, TEXT, INT) TO authenticated;

-- Admin-only role assignment (zero self-escalation possible!)
CREATE OR REPLACE FUNCTION public.assign_user_role(
  p_target_uid UUID,
  p_role TEXT,
  p_merchant_id TEXT DEFAULT NULL,
  p_rider_id TEXT DEFAULT NULL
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
  IF p_role NOT IN ('CUSTOMER','MERCHANT','RIDER','SUPER_ADMIN') THEN
    RAISE EXCEPTION 'INVALID_ROLE';
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state)
  VALUES (auth.uid(), 'SUPER_ADMIN', 'ASSIGN_ROLE', 'profiles', p_target_uid::TEXT,
          jsonb_build_object('role', p_role, 'merchant_id', p_merchant_id, 'rider_id', p_rider_id));

  UPDATE public.profiles
  SET role = p_role, merchant_id = p_merchant_id, rider_id = p_rider_id, updated_at = NOW()
  WHERE id = p_target_uid;
END;
$$;
GRANT EXECUTE ON FUNCTION public.assign_user_role(UUID, TEXT, TEXT, TEXT) TO authenticated;

-- Sweep expired rider offers (schedule via pg_cron or Supabase Edge Function every 30s)
CREATE OR REPLACE FUNCTION public.expire_rider_offers()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rec RECORD;
  v_expired INT := 0;
BEGIN
  FOR v_rec IN
    SELECT DISTINCT order_id, wave_number
    FROM public.rider_offers
    WHERE status = 'PENDING' AND expires_at <= NOW()
  LOOP
    UPDATE public.rider_offers SET status = 'EXPIRED', responded_at = NOW()
      WHERE order_id = v_rec.order_id AND wave_number = v_rec.wave_number AND status = 'PENDING' AND expires_at <= NOW();
    GET DIAGNOSTICS v_expired = ROW_COUNT;

    IF NOT EXISTS (SELECT 1 FROM public.rider_offers WHERE order_id = v_rec.order_id AND status = 'PENDING') THEN
      PERFORM public.dispatch_rider_offers(v_rec.order_id, v_rec.wave_number + 1);
    END IF;
  END LOOP;
  RETURN v_expired;
END;
$$;
REVOKE ALL ON FUNCTION public.expire_rider_offers() FROM PUBLIC, anon, authenticated;

-- Supply price submission (Merchant) & approval (Super Admin)
CREATE OR REPLACE FUNCTION public.submit_merchant_supply_price(
  p_product_id TEXT,
  p_standard_pkr INT DEFAULT NULL,
  p_half_pkr INT DEFAULT NULL,
  p_full_pkr INT DEFAULT NULL,
  p_out_of_stock BOOLEAN DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_merchant_id TEXT := public.current_merchant_id();
BEGIN
  IF public.current_user_role() <> 'MERCHANT' OR v_merchant_id IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_ONLY';
  END IF;

  INSERT INTO public.merchant_products (
    merchant_id, product_id, pending_supply_standard_pkr, pending_supply_half_pkr,
    pending_supply_full_pkr, is_out_of_stock_today, approval_status
  ) VALUES (
    v_merchant_id, p_product_id, p_standard_pkr, p_half_pkr,
    p_full_pkr, COALESCE(p_out_of_stock, FALSE),
    CASE WHEN p_standard_pkr IS NOT NULL OR p_half_pkr IS NOT NULL OR p_full_pkr IS NOT NULL THEN 'PENDING' ELSE 'APPROVED' END
  )
  ON CONFLICT (merchant_id, product_id) DO UPDATE SET
    pending_supply_standard_pkr = COALESCE(EXCLUDED.pending_supply_standard_pkr, public.merchant_products.pending_supply_standard_pkr),
    pending_supply_half_pkr = COALESCE(EXCLUDED.pending_supply_half_pkr, public.merchant_products.pending_supply_half_pkr),
    pending_supply_full_pkr = COALESCE(EXCLUDED.pending_supply_full_pkr, public.merchant_products.pending_supply_full_pkr),
    is_out_of_stock_today = COALESCE(p_out_of_stock, public.merchant_products.is_out_of_stock_today),
    approval_status = CASE WHEN p_standard_pkr IS NOT NULL OR p_half_pkr IS NOT NULL OR p_full_pkr IS NOT NULL THEN 'PENDING' ELSE public.merchant_products.approval_status END,
    updated_at = NOW();
END;
$$;
GRANT EXECUTE ON FUNCTION public.submit_merchant_supply_price(TEXT, INT, INT, INT, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.approve_merchant_supply_price(
  p_merchant_id TEXT,
  p_product_id TEXT,
  p_approve BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mp RECORD;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ONLY';
  END IF;

  SELECT * INTO v_mp FROM public.merchant_products
  WHERE merchant_id = p_merchant_id AND product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;

  IF p_approve THEN
    UPDATE public.merchant_products SET
      approved_supply_standard_pkr = COALESCE(pending_supply_standard_pkr, approved_supply_standard_pkr),
      approved_supply_half_pkr = COALESCE(pending_supply_half_pkr, approved_supply_half_pkr),
      approved_supply_full_pkr = COALESCE(pending_supply_full_pkr, approved_supply_full_pkr),
      pending_supply_standard_pkr = NULL,
      pending_supply_half_pkr = NULL,
      pending_supply_full_pkr = NULL,
      approval_status = 'APPROVED',
      approved_by_uid = auth.uid(),
      approved_at = NOW(),
      updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;

    INSERT INTO public.price_lists (type, merchant_id, product_id, standard_price_pkr, half_price_pkr, full_price_pkr, created_by_uid)
    VALUES ('MERCHANT_SUPPLY_HISTORY', p_merchant_id, p_product_id,
            COALESCE(v_mp.pending_supply_standard_pkr, v_mp.approved_supply_standard_pkr),
            COALESCE(v_mp.pending_supply_half_pkr, v_mp.approved_supply_half_pkr),
            COALESCE(v_mp.pending_supply_full_pkr, v_mp.approved_supply_full_pkr), auth.uid());
  ELSE
    UPDATE public.merchant_products SET approval_status = 'REJECTED', updated_at = NOW()
    WHERE merchant_id = p_merchant_id AND product_id = p_product_id;
  END IF;

  INSERT INTO public.audit_logs (actor_uid, actor_role, action, target_table, target_id, after_state)
  VALUES (auth.uid(), 'SUPER_ADMIN', CASE WHEN p_approve THEN 'APPROVE_SUPPLY_PRICE' ELSE 'REJECT_SUPPLY_PRICE' END,
          'merchant_products', p_merchant_id || '_' || p_product_id,
          jsonb_build_object('approved', p_approve));
END;
$$;
GRANT EXECUTE ON FUNCTION public.approve_merchant_supply_price(TEXT, TEXT, BOOLEAN) TO authenticated;
