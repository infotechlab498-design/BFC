-- ============================================================================
-- BFC (BFCpak.com) — Migration 005: updated_at Triggers, Customer Stats &
-- Supabase Storage Buckets + RLS Policies
-- Run AFTER 004_bfc_merchant_rider_rpcs.sql.
-- ============================================================================

-- 1. Attach public.set_updated_at() trigger to all mutable tables
DO $$
DECLARE
  v_table TEXT;
  v_tables TEXT[] := ARRAY[
    'merchants', 'merchant_private_configs', 'riders', 'profiles', 'customers',
    'product_categories', 'products', 'delivery_areas', 'merchant_products',
    'special_offers', 'addresses', 'carts', 'cart_items', 'orders',
    'payments', 'app_settings', 'merchant_onboarding_requests'
  ];
BEGIN
  FOREACH v_table IN ARRAY v_tables
  LOOP
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = v_table AND column_name = 'updated_at'
    ) THEN
      EXECUTE format('DROP TRIGGER IF EXISTS trg_%I_updated_at ON public.%I;', v_table, v_table);
      EXECUTE format(
        'CREATE TRIGGER trg_%I_updated_at BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();',
        v_table, v_table
      );
    END IF;
  END LOOP;
END $$;

-- 2. Maintain customers.total_orders_count automatically on new orders
CREATE OR REPLACE FUNCTION public.increment_customer_order_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.customers (uid, last_area_id, total_orders_count)
  VALUES (NEW.customer_id, NEW.area_id, 1)
  ON CONFLICT (uid) DO UPDATE SET
    last_area_id = EXCLUDED.last_area_id,
    total_orders_count = public.customers.total_orders_count + 1,
    updated_at = NOW();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_orders_increment_customer_count ON public.orders;
CREATE TRIGGER trg_orders_increment_customer_count
  AFTER INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.increment_customer_order_count();

-- 3. Storage Buckets & RLS Policies (Supabase Storage)
INSERT INTO storage.buckets (id, name, public)
VALUES
  ('product-images', 'product-images', TRUE),
  ('merchant-assets', 'merchant-assets', TRUE),
  ('rider-avatars', 'rider-avatars', FALSE)
ON CONFLICT (id) DO NOTHING;

-- Public read for catalog & merchant imagery; admin-only write
DROP POLICY IF EXISTS "bfc_product_images_read" ON storage.objects;
CREATE POLICY "bfc_product_images_read" ON storage.objects
  FOR SELECT USING (bucket_id IN ('product-images', 'merchant-assets'));

DROP POLICY IF EXISTS "bfc_product_images_admin_write" ON storage.objects;
CREATE POLICY "bfc_product_images_admin_write" ON storage.objects
  FOR ALL USING (bucket_id IN ('product-images', 'merchant-assets') AND public.is_super_admin())
  WITH CHECK (bucket_id IN ('product-images', 'merchant-assets') AND public.is_super_admin());

-- Rider avatars scoped to owner UID folder (rider-avatars/<uid>/...) or admin
DROP POLICY IF EXISTS "bfc_rider_avatars_own_rw" ON storage.objects;
CREATE POLICY "bfc_rider_avatars_own_rw" ON storage.objects
  FOR ALL USING (
    bucket_id = 'rider-avatars'
    AND (auth.uid()::TEXT = (storage.foldername(name))[1] OR public.is_super_admin())
  )
  WITH CHECK (
    bucket_id = 'rider-avatars'
    AND (auth.uid()::TEXT = (storage.foldername(name))[1] OR public.is_super_admin())
  );
