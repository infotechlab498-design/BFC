-- Super Admin can inspect the coverage cache used by checkout matching.
GRANT SELECT ON TABLE public.delivery_coverage_cache TO authenticated;

DROP POLICY IF EXISTS coverage_cache_admin_select ON public.delivery_coverage_cache;
CREATE POLICY coverage_cache_admin_select
  ON public.delivery_coverage_cache
  FOR SELECT
  TO authenticated
  USING (public.is_super_admin());
