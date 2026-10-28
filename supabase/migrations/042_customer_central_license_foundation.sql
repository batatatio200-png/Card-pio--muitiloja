-- Buyer central and independent base/add-on licenses. Additive foundation only.
-- This migration does not modify existing store, order, menu, TV or partner policies.

CREATE TABLE IF NOT EXISTS public.customer_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  primary_user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE RESTRICT,
  display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 120),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.customer_account_stores (
  account_id uuid NOT NULL REFERENCES public.customer_accounts(id) ON DELETE CASCADE,
  store_id uuid NOT NULL UNIQUE REFERENCES public.stores(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, store_id)
);

CREATE TABLE IF NOT EXISTS public.customer_feature_licenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL REFERENCES public.customer_accounts(id) ON DELETE CASCADE,
  feature_key text NOT NULL CHECK (feature_key IN ('storefront', 'tv_screen', 'partners')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'revoked')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT customer_feature_license_identity_uq UNIQUE (id, account_id, feature_key)
);

-- One assignment equals one license unit. Several TV units can be assigned to one store.
CREATE TABLE IF NOT EXISTS public.customer_feature_license_assignments (
  license_id uuid PRIMARY KEY,
  account_id uuid NOT NULL,
  store_id uuid NOT NULL,
  feature_key text NOT NULL CHECK (feature_key IN ('storefront', 'tv_screen', 'partners')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT customer_feature_assignment_license_fk
    FOREIGN KEY (license_id, account_id, feature_key)
    REFERENCES public.customer_feature_licenses(id, account_id, feature_key) ON DELETE CASCADE,
  CONSTRAINT customer_feature_assignment_account_store_fk
    FOREIGN KEY (account_id, store_id)
    REFERENCES public.customer_account_stores(account_id, store_id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS customer_storefront_license_one_per_store_idx
  ON public.customer_feature_license_assignments(store_id) WHERE feature_key = 'storefront';
CREATE UNIQUE INDEX IF NOT EXISTS customer_partner_license_one_per_store_idx
  ON public.customer_feature_license_assignments(store_id) WHERE feature_key = 'partners';
CREATE INDEX IF NOT EXISTS customer_tv_licenses_per_store_idx
  ON public.customer_feature_license_assignments(store_id, feature_key) WHERE feature_key = 'tv_screen';
CREATE INDEX IF NOT EXISTS customer_feature_licenses_account_feature_idx
  ON public.customer_feature_licenses(account_id, feature_key, status);

-- Backfill one central per existing store owner and link their existing stores.
INSERT INTO public.customer_accounts (primary_user_id, display_name)
SELECT s.owner_user_id, min(s.name) FROM public.stores s GROUP BY s.owner_user_id
ON CONFLICT (primary_user_id) DO NOTHING;
INSERT INTO public.customer_account_stores (account_id, store_id)
SELECT a.id, s.id FROM public.stores s
JOIN public.customer_accounts a ON a.primary_user_id = s.owner_user_id
ON CONFLICT (store_id) DO NOTHING;

ALTER TABLE public.customer_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_account_stores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_feature_licenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_feature_license_assignments ENABLE ROW LEVEL SECURITY;

-- Platform master can administer central metadata and license inventory.
DROP POLICY IF EXISTS customer_accounts_platform_manage ON public.customer_accounts;
CREATE POLICY customer_accounts_platform_manage ON public.customer_accounts
  FOR ALL TO authenticated USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());
DROP POLICY IF EXISTS customer_account_stores_platform_manage ON public.customer_account_stores;
CREATE POLICY customer_account_stores_platform_manage ON public.customer_account_stores
  FOR ALL TO authenticated USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());
DROP POLICY IF EXISTS customer_feature_licenses_platform_manage ON public.customer_feature_licenses;
CREATE POLICY customer_feature_licenses_platform_manage ON public.customer_feature_licenses
  FOR ALL TO authenticated USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());
DROP POLICY IF EXISTS customer_feature_assignments_platform_manage ON public.customer_feature_license_assignments;
CREATE POLICY customer_feature_assignments_platform_manage ON public.customer_feature_license_assignments
  FOR ALL TO authenticated USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());

-- Buyer can read their own central and linked stores. License inventory is platform-issued.
DROP POLICY IF EXISTS customer_accounts_owner_read ON public.customer_accounts;
CREATE POLICY customer_accounts_owner_read ON public.customer_accounts FOR SELECT TO authenticated
USING (primary_user_id = (SELECT auth.uid()));
DROP POLICY IF EXISTS customer_account_stores_owner_read ON public.customer_account_stores;
CREATE POLICY customer_account_stores_owner_read ON public.customer_account_stores FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_account_stores.account_id AND a.primary_user_id = (SELECT auth.uid())));
DROP POLICY IF EXISTS customer_account_stores_owner_link ON public.customer_account_stores;
CREATE POLICY customer_account_stores_owner_link ON public.customer_account_stores FOR INSERT TO authenticated
WITH CHECK (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_account_stores.account_id AND a.primary_user_id = (SELECT auth.uid()))
AND EXISTS (SELECT 1 FROM public.stores s
  WHERE s.id = customer_account_stores.store_id AND s.owner_user_id = (SELECT auth.uid())));
DROP POLICY IF EXISTS customer_account_stores_owner_unlink ON public.customer_account_stores;
CREATE POLICY customer_account_stores_owner_unlink ON public.customer_account_stores FOR DELETE TO authenticated
USING (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_account_stores.account_id AND a.primary_user_id = (SELECT auth.uid())));
DROP POLICY IF EXISTS customer_feature_licenses_owner_read ON public.customer_feature_licenses;
CREATE POLICY customer_feature_licenses_owner_read ON public.customer_feature_licenses FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_feature_licenses.account_id AND a.primary_user_id = (SELECT auth.uid())));
DROP POLICY IF EXISTS customer_feature_assignments_owner_read ON public.customer_feature_license_assignments;
CREATE POLICY customer_feature_assignments_owner_read ON public.customer_feature_license_assignments FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_feature_license_assignments.account_id AND a.primary_user_id = (SELECT auth.uid())));
DROP POLICY IF EXISTS customer_feature_assignments_owner_allocate ON public.customer_feature_license_assignments;
CREATE POLICY customer_feature_assignments_owner_allocate ON public.customer_feature_license_assignments FOR INSERT TO authenticated
WITH CHECK (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_feature_license_assignments.account_id AND a.primary_user_id = (SELECT auth.uid()))
AND EXISTS (SELECT 1 FROM public.customer_feature_licenses l
  WHERE l.id = customer_feature_license_assignments.license_id
    AND l.account_id = customer_feature_license_assignments.account_id
    AND l.feature_key = customer_feature_license_assignments.feature_key AND l.status = 'active')
AND EXISTS (SELECT 1 FROM public.customer_account_stores cs
  WHERE cs.account_id = customer_feature_license_assignments.account_id
    AND cs.store_id = customer_feature_license_assignments.store_id));
DROP POLICY IF EXISTS customer_feature_assignments_owner_deallocate ON public.customer_feature_license_assignments;
CREATE POLICY customer_feature_assignments_owner_deallocate ON public.customer_feature_license_assignments FOR DELETE TO authenticated
USING (EXISTS (SELECT 1 FROM public.customer_accounts a
  WHERE a.id = customer_feature_license_assignments.account_id AND a.primary_user_id = (SELECT auth.uid())));

GRANT SELECT ON public.customer_accounts, public.customer_account_stores,
  public.customer_feature_licenses, public.customer_feature_license_assignments TO authenticated;
GRANT INSERT, DELETE ON public.customer_account_stores,
  public.customer_feature_license_assignments TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.customer_feature_licenses TO authenticated;

COMMENT ON TABLE public.customer_accounts IS 'Buyer-owned central account for linked stores.';
COMMENT ON TABLE public.customer_account_stores IS 'Stores linked to a buyer central; each store belongs to at most one central.';
COMMENT ON TABLE public.customer_feature_licenses IS 'Base storefront and independent add-on license units; one tv_screen unit covers one display.';
COMMENT ON TABLE public.customer_feature_license_assignments IS 'Allocation of one buyer license unit to one linked store.';
