-- Optional, owner-priced banner module for the lower/base catalog package.
-- No payment is collected here: grants remain pending until manual payment approval.
ALTER TABLE public.regional_package_templates
  ADD COLUMN IF NOT EXISTS store_banner_addon_price numeric(12,2);
ALTER TABLE public.regional_master_grants
  ADD COLUMN IF NOT EXISTS store_banner_addon_price_snapshot numeric(12,2),
  ADD COLUMN IF NOT EXISTS store_banner_addon_paid_at timestamptz,
  ADD COLUMN IF NOT EXISTS store_banner_addon_paid_by uuid REFERENCES auth.users(id);

ALTER TABLE public.regional_package_templates
  DROP CONSTRAINT IF EXISTS regional_package_templates_banner_addon_price_check;
ALTER TABLE public.regional_package_templates
  ADD CONSTRAINT regional_package_templates_banner_addon_price_check
  CHECK (store_banner_addon_price IS NULL OR (
    store_banner_addon_price BETWEEN 0 AND 99999999.99
    AND NOT ('store_banner'=ANY(capabilities))
  ));
ALTER TABLE public.regional_master_grants
  DROP CONSTRAINT IF EXISTS regional_master_grants_banner_addon_snapshot_check;
ALTER TABLE public.regional_master_grants
  ADD CONSTRAINT regional_master_grants_banner_addon_snapshot_check
  CHECK (
    (store_banner_addon_price_snapshot IS NULL AND store_banner_addon_paid_at IS NULL AND store_banner_addon_paid_by IS NULL)
    OR (store_banner_addon_price_snapshot BETWEEN 0 AND 99999999.99
      AND 'store_banner'=ANY(capabilities)
      AND store_banner_addon_paid_at IS NOT NULL AND store_banner_addon_paid_by IS NOT NULL)
  );

-- Extend existing owner-only package list without exposing package templates directly.
CREATE OR REPLACE FUNCTION public.owner_list_regional_package_templates_with_banner_addon()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base jsonb; v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Acesso restrito ao dono da plataforma.';
  END IF;
  v_base:=public.owner_list_regional_package_templates();
  SELECT COALESCE(jsonb_agg(item || jsonb_build_object(
    'store_banner_addon_price',p.store_banner_addon_price
  ) ORDER BY p.updated_at DESC),'[]'::jsonb)
  INTO v_result
  FROM jsonb_array_elements(COALESCE(v_base,'[]'::jsonb)) item
  JOIN public.regional_package_templates p ON p.id=(item->>'id')::uuid;
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.owner_list_regional_package_templates_with_banner_addon() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_list_regional_package_templates_with_banner_addon() TO authenticated;

-- Update package data and its independent optional module price atomically.
CREATE OR REPLACE FUNCTION public.owner_save_regional_package_with_banner_addon(
  p_package_id uuid,p_name text,p_description text,p_capabilities text[],
  p_default_store_license_quota integer,p_note text,p_store_banner_addon_price numeric
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb; v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Somente o dono da plataforma pode gerenciar pacotes.';
  END IF;
  IF p_store_banner_addon_price IS NOT NULL AND
     (p_store_banner_addon_price<0 OR p_store_banner_addon_price>99999999.99 OR p_store_banner_addon_price<>round(p_store_banner_addon_price,2)) THEN
    RAISE EXCEPTION 'Preço adicional inválido.';
  END IF;
  IF p_store_banner_addon_price IS NOT NULL AND p_capabilities @> ARRAY['store_banner']::text[] THEN
    RAISE EXCEPTION 'Banners incluídos no pacote-base não podem também ter preço adicional.';
  END IF;
  -- Clear the old optional amount first so an owner can safely switch between
  -- a bundled banner module and an optional paid add-on under the table CHECK.
  IF p_package_id IS NOT NULL THEN
    UPDATE public.regional_package_templates SET store_banner_addon_price=NULL
      WHERE id=p_package_id;
  END IF;
  v_result:=public.owner_save_regional_package(
    p_package_id,p_name,p_description,p_capabilities,p_default_store_license_quota,p_note
  );
  v_id:=(v_result->>'package_id')::uuid;
  UPDATE public.regional_package_templates SET store_banner_addon_price=p_store_banner_addon_price,
    updated_by=auth.uid(),updated_at=now() WHERE id=v_id;
  RETURN v_result || jsonb_build_object('store_banner_addon_price',p_store_banner_addon_price);
END; $$;
REVOKE ALL ON FUNCTION public.owner_save_regional_package_with_banner_addon(uuid,text,text,text[],integer,text,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_save_regional_package_with_banner_addon(uuid,text,text,text[],integer,text,numeric) TO authenticated;

-- Keep the established assignment RPC compatible while clearing an old optional
-- price snapshot whenever a new package is assigned without selecting the add-on.
CREATE OR REPLACE FUNCTION public.owner_assign_regional_package(
  p_grant_id uuid,p_package_id uuid,p_store_license_quota integer,p_note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_package public.regional_package_templates%rowtype; v_row public.regional_master_grants%rowtype; v_reserved integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Somente o dono da plataforma pode alterar o pacote da delegação.';
  END IF;
  SELECT * INTO v_package FROM public.regional_package_templates WHERE id=p_package_id AND is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Escolha um pacote ativo.'; END IF;
  IF p_store_license_quota IS NULL OR p_store_license_quota<0 THEN RAISE EXCEPTION 'Quota inválida.'; END IF;
  SELECT * INTO v_row FROM public.regional_master_grants WHERE id=p_grant_id AND status<>'revoked' FOR UPDATE;
  IF NOT FOUND OR v_row.parent_grant_id IS NOT NULL THEN
    RAISE EXCEPTION 'Delegação principal inexistente, revogada ou não editável por esta ação.';
  END IF;
  SELECT COALESCE(sum(CASE WHEN status='revoked' THEN stores_consumed ELSE store_license_quota END),0)::integer
    INTO v_reserved FROM public.regional_master_grants WHERE parent_grant_id=v_row.id;
  IF p_store_license_quota<v_row.stores_consumed+v_reserved THEN
    RAISE EXCEPTION 'A quota não pode ficar abaixo de licenças usadas e quotas reservadas.';
  END IF;
  IF v_reserved>0 AND NOT ('catalog_sublicense'=ANY(v_package.capabilities)) THEN
    RAISE EXCEPTION 'Não é possível remover sublicenciamento enquanto houver quota de parceiro reservada ou consumida.';
  END IF;
  UPDATE public.regional_master_grants SET package_template_id=v_package.id,
    package_name_snapshot=v_package.name,capabilities=v_package.capabilities,
    store_license_quota=p_store_license_quota,store_banner_addon_price_snapshot=NULL,store_banner_addon_paid_at=NULL,store_banner_addon_paid_by=NULL,
    note=nullif(trim(p_note),'') WHERE id=p_grant_id;
  RETURN jsonb_build_object('grant_id',p_grant_id,'package_template_id',v_package.id,
    'package_name_snapshot',v_package.name,'store_license_quota',p_store_license_quota,'stores_consumed',v_row.stores_consumed);
END; $$;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package(uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_assign_regional_package(uuid,uuid,integer,text) TO authenticated;

-- Create a pending root grant; optional banner access is explicit, server-checked,
-- and its price is snapshotted for later manual payment confirmation/audit.
CREATE OR REPLACE FUNCTION public.owner_create_regional_grant_from_package_with_banner_addon(
  p_email text,p_package_id uuid,p_store_license_quota integer,p_note text,
  p_include_store_banner_addon boolean,p_addon_payment_received boolean
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_package public.regional_package_templates%rowtype; v_result jsonb; v_id uuid;
  v_caps text[]; v_price numeric(12,2);
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Somente o dono da plataforma pode criar uma delegação.';
  END IF;
  IF p_include_store_banner_addon IS NULL OR p_addon_payment_received IS NULL THEN RAISE EXCEPTION 'Informe se o cliente comprou o adicional e se o recebimento foi conferido.'; END IF;
  IF p_include_store_banner_addon AND NOT p_addon_payment_received THEN RAISE EXCEPTION 'Confirme o recebimento manual do adicional antes de liberá-lo.'; END IF;
  SELECT * INTO v_package FROM public.regional_package_templates WHERE id=p_package_id AND is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Escolha um pacote ativo.'; END IF;
  IF p_include_store_banner_addon AND (
    v_package.store_banner_addon_price IS NULL OR 'store_banner'=ANY(v_package.capabilities)
  ) THEN RAISE EXCEPTION 'Este pacote não oferece banners como adicional opcional.'; END IF;
  v_result:=public.owner_create_regional_grant_from_package(p_email,p_package_id,p_store_license_quota,p_note);
  v_id:=(v_result->>'grant_id')::uuid;
  v_caps:=v_package.capabilities;
  v_price:=NULL;
  IF p_include_store_banner_addon THEN
    v_caps:=array_append(v_caps,'store_banner');
    v_price:=v_package.store_banner_addon_price;
  END IF;
  UPDATE public.regional_master_grants SET capabilities=v_caps,store_banner_addon_price_snapshot=v_price,
    store_banner_addon_paid_at=CASE WHEN p_include_store_banner_addon THEN now() ELSE NULL END,
    store_banner_addon_paid_by=CASE WHEN p_include_store_banner_addon THEN auth.uid() ELSE NULL END
    WHERE id=v_id;
  RETURN v_result || jsonb_build_object('capabilities',v_caps,'store_banner_addon_price_snapshot',v_price);
END; $$;
REVOKE ALL ON FUNCTION public.owner_create_regional_grant_from_package_with_banner_addon(text,uuid,integer,text,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_create_regional_grant_from_package_with_banner_addon(text,uuid,integer,text,boolean,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_create_regional_grant_from_package_with_banner_addon(text,uuid,integer,text,boolean,boolean) TO authenticated;

-- Reassign a root grant while retaining the existing quota and child-reservation
-- protections, then snapshot the selected optional module if the owner confirms it.
CREATE OR REPLACE FUNCTION public.owner_assign_regional_package_with_banner_addon(
  p_grant_id uuid,p_package_id uuid,p_store_license_quota integer,p_note text,
  p_include_store_banner_addon boolean,p_addon_payment_received boolean
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_package public.regional_package_templates%rowtype; v_result jsonb;
  v_caps text[]; v_price numeric(12,2);
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Somente o dono da plataforma pode alterar o pacote da delegação.';
  END IF;
  IF p_include_store_banner_addon IS NULL OR p_addon_payment_received IS NULL THEN RAISE EXCEPTION 'Informe se o cliente comprou o adicional e se o recebimento foi conferido.'; END IF;
  IF p_include_store_banner_addon AND NOT p_addon_payment_received THEN RAISE EXCEPTION 'Confirme o recebimento manual do adicional antes de liberá-lo.'; END IF;
  SELECT * INTO v_package FROM public.regional_package_templates WHERE id=p_package_id AND is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Escolha um pacote ativo.'; END IF;
  IF p_include_store_banner_addon AND (
    v_package.store_banner_addon_price IS NULL OR 'store_banner'=ANY(v_package.capabilities)
  ) THEN RAISE EXCEPTION 'Este pacote não oferece banners como adicional opcional.'; END IF;
  v_result:=public.owner_assign_regional_package(p_grant_id,p_package_id,p_store_license_quota,p_note);
  v_caps:=v_package.capabilities;
  v_price:=NULL;
  IF p_include_store_banner_addon THEN
    v_caps:=array_append(v_caps,'store_banner');
    v_price:=v_package.store_banner_addon_price;
  END IF;
  UPDATE public.regional_master_grants SET capabilities=v_caps,store_banner_addon_price_snapshot=v_price,
    store_banner_addon_paid_at=CASE WHEN p_include_store_banner_addon THEN now() ELSE NULL END,
    store_banner_addon_paid_by=CASE WHEN p_include_store_banner_addon THEN auth.uid() ELSE NULL END
    WHERE id=p_grant_id;
  RETURN v_result || jsonb_build_object('capabilities',v_caps,'store_banner_addon_price_snapshot',v_price);
END; $$;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package_with_banner_addon(uuid,uuid,integer,text,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package_with_banner_addon(uuid,uuid,integer,text,boolean,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_assign_regional_package_with_banner_addon(uuid,uuid,integer,text,boolean,boolean) TO authenticated;

-- Extend the existing owner grant list with the per-client price snapshot.
CREATE OR REPLACE FUNCTION public.owner_list_regional_grants_with_banner_addon()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base jsonb; v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Acesso restrito ao dono da plataforma.';
  END IF;
  v_base:=public.owner_list_regional_grants();
  SELECT COALESCE(jsonb_agg(item || jsonb_build_object(
    'store_banner_addon_price_snapshot',g.store_banner_addon_price_snapshot,
    'store_banner_addon_paid_at',g.store_banner_addon_paid_at,
    'store_banner_addon_paid_by',g.store_banner_addon_paid_by
  ) ORDER BY g.created_at DESC),'[]'::jsonb)
  INTO v_result
  FROM jsonb_array_elements(COALESCE(v_base,'[]'::jsonb)) item
  JOIN public.regional_master_grants g ON g.id=(item->>'id')::uuid;
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.owner_list_regional_grants_with_banner_addon() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_list_regional_grants_with_banner_addon() TO authenticated;
