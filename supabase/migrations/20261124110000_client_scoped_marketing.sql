-- Client-owned marketing modules for regional package customers.
-- Additive: package capabilities are extended; no package, grant, store or payment is created.

ALTER TABLE public.regional_package_templates
  DROP CONSTRAINT IF EXISTS regional_package_templates_capabilities_check;
ALTER TABLE public.regional_package_templates
  ADD CONSTRAINT regional_package_templates_capabilities_check CHECK (
    cardinality(capabilities) > 0 AND capabilities <@ ARRAY[
      'catalog_store','store_banner','partner_directory','partner_ads'
    ]::text[]
  );
ALTER TABLE public.regional_master_grants
  DROP CONSTRAINT IF EXISTS regional_master_grants_capabilities_allowlist;
ALTER TABLE public.regional_master_grants
  ADD CONSTRAINT regional_master_grants_capabilities_allowlist CHECK (
    capabilities <@ ARRAY['catalog_store','store_banner','partner_directory','partner_ads']::text[]
  );

-- Extend the owner-only package editor without changing the established RPC shape.
CREATE OR REPLACE FUNCTION public.owner_save_regional_package(
  p_package_id uuid,p_name text,p_description text,p_capabilities text[],
  p_default_store_license_quota integer,p_note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Somente o dono da plataforma pode gerenciar pacotes.';
  END IF;
  IF p_name IS NULL OR length(trim(p_name)) NOT BETWEEN 2 AND 80
     OR coalesce(length(p_description),0)>500 OR coalesce(length(p_note),0)>500
     OR p_default_store_license_quota IS NULL OR p_default_store_license_quota<0
     OR p_capabilities IS NULL OR cardinality(p_capabilities)=0
     OR cardinality(p_capabilities)<>(SELECT count(DISTINCT x) FROM unnest(p_capabilities) x)
     OR NOT (p_capabilities <@ ARRAY['catalog_store','store_banner','partner_directory','partner_ads']::text[])
     OR NOT ('catalog_store'=ANY(p_capabilities)) THEN
    RAISE EXCEPTION 'Dados inválidos. Catálogo é obrigatório; os demais módulos disponíveis são banners e parceiros.';
  END IF;
  IF p_package_id IS NULL THEN
    INSERT INTO public.regional_package_templates
      (name,description,capabilities,default_store_license_quota,note,created_by,updated_by)
    VALUES(trim(p_name),coalesce(trim(p_description),''),p_capabilities,p_default_store_license_quota,
      nullif(trim(p_note),''),auth.uid(),auth.uid()) RETURNING id INTO v_id;
  ELSE
    UPDATE public.regional_package_templates SET name=trim(p_name),description=coalesce(trim(p_description),''),
      capabilities=p_capabilities,default_store_license_quota=p_default_store_license_quota,
      note=nullif(trim(p_note),''),updated_by=auth.uid(),updated_at=now()
    WHERE id=p_package_id RETURNING id INTO v_id;
    IF v_id IS NULL THEN RAISE EXCEPTION 'Pacote não encontrado.'; END IF;
  END IF;
  RETURN jsonb_build_object('package_id',v_id);
END; $$;
REVOKE ALL ON FUNCTION public.owner_save_regional_package(uuid,text,text,text[],integer,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_save_regional_package(uuid,text,text,text[],integer,text) TO authenticated;

-- Keep package creation and assignment separately auditable and bound to the
-- active template's authoritative capability set (implemented in migration 065).
-- Existing owner_create_regional_grant_from_package and owner_assign_regional_package
-- remain the only RPCs that can snapshot/change a packaged capability set.

-- Only the authenticated store owner can use a marketing capability. Delegated
-- accounts must have an active, manually activated grant and an active license
-- for this exact store; direct/non-delegated stores keep their historic cards.
CREATE OR REPLACE FUNCTION public.store_has_marketing_capability(p_store_id uuid, p_capability text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_is_owner boolean; v_has_any_grant boolean;
BEGIN
  IF auth.uid() IS NULL OR p_store_id IS NULL OR p_capability NOT IN ('store_banner','partner_directory','partner_ads') THEN
    RETURN false;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM public.store_members m
    WHERE m.store_id=p_store_id AND m.user_id=auth.uid() AND m.role='owner'
  ) INTO v_is_owner;
  IF NOT v_is_owner THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM public.regional_store_licenses l WHERE l.store_id=p_store_id) THEN
    RETURN EXISTS (
      SELECT 1 FROM public.regional_store_licenses l
      JOIN public.regional_master_grants g ON g.id=l.grant_id
      WHERE l.store_id=p_store_id AND l.status='active'
        AND g.regional_user_id=auth.uid() AND g.status='active'
        AND p_capability=ANY(g.capabilities)
    );
  END IF;
  SELECT EXISTS (SELECT 1 FROM public.regional_master_grants g WHERE g.regional_user_id=auth.uid())
    INTO v_has_any_grant;
  RETURN NOT v_has_any_grant;
END; $$;
REVOKE ALL ON FUNCTION public.store_has_marketing_capability(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.store_has_marketing_capability(uuid,text) TO authenticated;

-- Public rendering is gated too: old direct stores without a regional license
-- retain prior behavior; a delegated store must have the capability in its live
-- manually activated package grant and an active store license.
CREATE OR REPLACE FUNCTION public.store_public_marketing_enabled(p_store_id uuid,p_capability text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p_store_id IS NOT NULL AND p_capability IN ('store_banner','partner_ads')
    AND EXISTS (
      SELECT 1 FROM public.stores s JOIN public.storefront_cards c ON c.store_id=s.id
      WHERE s.id=p_store_id AND s.is_published=true AND c.is_active=true
        AND (CASE WHEN c.kind='partnership' THEN 'partner_ads' ELSE 'store_banner' END)=p_capability
    ) AND (
    (
      NOT EXISTS (SELECT 1 FROM public.regional_store_licenses l WHERE l.store_id=p_store_id)
      AND NOT EXISTS (
        SELECT 1 FROM public.store_members m
        JOIN public.regional_master_grants g ON g.regional_user_id=m.user_id
        WHERE m.store_id=p_store_id AND m.role='owner'
      )
    ) OR EXISTS (
      SELECT 1 FROM public.regional_store_licenses l
      JOIN public.regional_master_grants g ON g.id=l.grant_id
      WHERE l.store_id=p_store_id AND l.status='active' AND g.status='active'
        AND p_capability=ANY(g.capabilities)
    )
  )
$$;
REVOKE ALL ON FUNCTION public.store_public_marketing_enabled(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.store_public_marketing_enabled(uuid,text) TO anon,authenticated;

-- Existing public storefront cards are the live banner/ad inventory. Restrict
-- both display and management by row kind; no frontend-only gates are trusted.
DROP POLICY IF EXISTS storefront_cards_public_read ON public.storefront_cards;
CREATE POLICY storefront_cards_public_read ON public.storefront_cards
FOR SELECT TO anon,authenticated
USING (
  is_active AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=storefront_cards.store_id AND s.is_published=true)
  AND public.store_public_marketing_enabled(storefront_cards.store_id,
    CASE WHEN storefront_cards.kind='partnership' THEN 'partner_ads' ELSE 'store_banner' END)
);
DROP POLICY IF EXISTS storefront_cards_admin_manage ON public.storefront_cards;
CREATE POLICY storefront_cards_admin_manage ON public.storefront_cards
FOR ALL TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.stores s WHERE s.id=storefront_cards.store_id AND s.approval_status='approved')
  AND public.store_has_marketing_capability(storefront_cards.store_id,
    CASE WHEN storefront_cards.kind='partnership' THEN 'partner_ads' ELSE 'store_banner' END)
)
WITH CHECK (
  EXISTS (SELECT 1 FROM public.stores s WHERE s.id=storefront_cards.store_id AND s.approval_status='approved')
  AND public.store_has_marketing_capability(storefront_cards.store_id,
    CASE WHEN storefront_cards.kind='partnership' THEN 'partner_ads' ELSE 'store_banner' END)
);

-- Private, tenant-owned partner directory; never exposed to anon or other stores.
CREATE TABLE IF NOT EXISTS public.store_client_partners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 100),
  category text NOT NULL DEFAULT 'outro' CHECK (category IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro')),
  description text NOT NULL DEFAULT '' CHECK (length(description)<=500),
  city text NOT NULL DEFAULT '' CHECK (length(city)<=100),
  neighborhood text NOT NULL DEFAULT '' CHECK (length(neighborhood)<=100),
  contact_url text CHECK (contact_url IS NULL OR contact_url ~ '^https://'),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS store_client_partners_tenant_idx ON public.store_client_partners(store_id,created_at DESC);
ALTER TABLE public.store_client_partners ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_client_partners FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.store_client_partners TO authenticated;
DROP POLICY IF EXISTS store_client_partners_owner_manage ON public.store_client_partners;
CREATE POLICY store_client_partners_owner_manage ON public.store_client_partners
FOR ALL TO authenticated
USING (
  public.store_has_marketing_capability(store_id,'partner_directory')
  AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_client_partners.store_id AND s.approval_status='approved')
)
WITH CHECK (
  public.store_has_marketing_capability(store_id,'partner_directory')
  AND EXISTS (SELECT 1 FROM public.stores s WHERE s.id=store_client_partners.store_id AND s.approval_status='approved')
);

-- Region owner gets only their stores and the capability snapshot on their
-- active, manually activated package grant. No IDs are trusted from the UI.
CREATE OR REPLACE FUNCTION public.client_list_marketing_stores()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre para consultar as lojas.'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'store_id',s.id,'store_name',s.name,'slug',s.slug,
    'capabilities',g.capabilities
  ) ORDER BY s.name),'[]'::jsonb)
  INTO v_result
  FROM public.regional_store_licenses l
  JOIN public.regional_master_grants g ON g.id=l.grant_id
  JOIN public.stores s ON s.id=l.store_id
  JOIN public.store_members m ON m.store_id=s.id AND m.user_id=auth.uid() AND m.role='owner'
  WHERE g.regional_user_id=auth.uid() AND g.status='active' AND l.status='active'
    AND g.capabilities && ARRAY['store_banner','partner_directory','partner_ads']::text[];
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.client_list_marketing_stores() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_list_marketing_stores() TO authenticated;

-- Tighten the owner quota-update RPC: package-grant modules are immutable through
-- this legacy quota endpoint; only the package assignment RPC may change them.
CREATE OR REPLACE FUNCTION public.owner_update_regional_grant(
  p_grant_id uuid,p_capabilities text[],p_store_license_quota integer,p_note text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_used integer; v_current text[]; v_template uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Somente o dono da plataforma pode alterar o escopo.';
  END IF;
  IF p_store_license_quota IS NULL OR p_store_license_quota<0 OR p_capabilities IS NULL THEN
    RAISE EXCEPTION 'Escopo ou quota inválida.';
  END IF;
  SELECT stores_consumed,capabilities,package_template_id INTO v_used,v_current,v_template
  FROM public.regional_master_grants WHERE id=p_grant_id AND status<>'revoked' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delegação inexistente ou revogada.'; END IF;
  IF p_store_license_quota<v_used THEN RAISE EXCEPTION 'A quota não pode ficar abaixo das licenças já consumidas.'; END IF;
  IF p_capabilities IS DISTINCT FROM v_current THEN
    RAISE EXCEPTION 'As capacidades só podem ser alteradas ao atribuir um pacote ativo.';
  END IF;
  UPDATE public.regional_master_grants SET store_license_quota=p_store_license_quota,
    note=nullif(trim(p_note), '') WHERE id=p_grant_id;
  RETURN jsonb_build_object('grant_id',p_grant_id,'store_license_quota',p_store_license_quota,'stores_consumed',v_used,
    'package_template_id',v_template,'capabilities',v_current);
END; $$;
REVOKE ALL ON FUNCTION public.owner_update_regional_grant(uuid,text[],integer,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_update_regional_grant(uuid,text[],integer,text) TO authenticated;
