-- Hierarchical sublicensing of catalog-store licenses. TEST/draft first; additive only.
-- A root regional client can reserve part of its quota for one-level child grants.
-- Child scope is always catalog_store and geography is inherited dynamically from
-- the root grant (no child-editable region row, no polygon/circle containment math).

ALTER TABLE public.regional_package_templates
  DROP CONSTRAINT IF EXISTS regional_package_templates_capabilities_check;
ALTER TABLE public.regional_package_templates
  ADD CONSTRAINT regional_package_templates_capabilities_check CHECK (
    cardinality(capabilities) > 0 AND capabilities <@ ARRAY[
      'catalog_store','store_banner','partner_directory','partner_ads','catalog_sublicense'
    ]::text[] AND 'catalog_store'=ANY(capabilities)
  );
ALTER TABLE public.regional_master_grants
  DROP CONSTRAINT IF EXISTS regional_master_grants_capabilities_allowlist;
ALTER TABLE public.regional_master_grants
  ADD CONSTRAINT regional_master_grants_capabilities_allowlist CHECK (
    capabilities <@ ARRAY['catalog_store','store_banner','partner_directory','partner_ads','catalog_sublicense']::text[]
  );
ALTER TABLE public.regional_master_grants
  ADD COLUMN IF NOT EXISTS parent_grant_id uuid REFERENCES public.regional_master_grants(id) ON DELETE RESTRICT;
CREATE INDEX IF NOT EXISTS regional_master_grants_parent_idx
  ON public.regional_master_grants(parent_grant_id,status);

-- The new flag is part of the immutable package/grant capability snapshot. Only
-- the platform owner can issue it; client RPCs never accept capabilities/modules.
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
     OR NOT (p_capabilities <@ ARRAY['catalog_store','store_banner','partner_directory','partner_ads','catalog_sublicense']::text[])
     OR NOT ('catalog_store'=ANY(p_capabilities)) THEN
    RAISE EXCEPTION 'Dados inválidos. Catálogo é obrigatório; sublicenciamento é uma autorização separada.';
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

CREATE OR REPLACE FUNCTION public.regional_parent_remaining(p_parent_grant_id uuid)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN g.id IS NULL THEN 0 ELSE greatest(0,g.store_license_quota-g.stores_consumed-COALESCE(c.reserved,0)) END
  FROM public.regional_master_grants g
  LEFT JOIN LATERAL (
    SELECT sum(CASE WHEN ch.status='revoked' THEN ch.stores_consumed ELSE ch.store_license_quota END)::integer AS reserved
    FROM public.regional_master_grants ch WHERE ch.parent_grant_id=g.id
  ) c ON true
  WHERE g.id=p_parent_grant_id AND g.parent_grant_id IS NULL
$$;
REVOKE ALL ON FUNCTION public.regional_parent_remaining(uuid) FROM PUBLIC,anon,authenticated;

-- Regional capability checks for descendants require both the child and root
-- grant live; a parent's suspension/revocation cannot leave child capabilities live.
CREATE OR REPLACE FUNCTION public.regional_has_capability(
  p_grant_id uuid,p_capability text,p_store_id uuid DEFAULT NULL
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.regional_master_grants g
    LEFT JOIN public.regional_master_grants p ON p.id=g.parent_grant_id
    WHERE g.id=p_grant_id AND g.regional_user_id=auth.uid() AND g.status='active'
      AND p_capability=ANY(g.capabilities)
      AND (g.parent_grant_id IS NULL OR (p.status='active' AND 'catalog_sublicense'=ANY(p.capabilities)))
      AND (p_store_id IS NULL OR EXISTS (
        SELECT 1 FROM public.regional_store_licenses l
        JOIN public.store_members m ON m.store_id=l.store_id AND m.user_id=auth.uid()
        WHERE l.grant_id=g.id AND l.store_id=p_store_id AND l.status='active'
      ))
  )
$$;
REVOKE ALL ON FUNCTION public.regional_has_capability(uuid,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.regional_has_capability(uuid,text,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.cascade_regional_parent_status()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.parent_grant_id IS NULL AND NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.status='suspended' THEN
      UPDATE public.regional_master_grants SET status='suspended'
        WHERE parent_grant_id=NEW.id AND status='active';
    ELSIF NEW.status='revoked' THEN
      UPDATE public.regional_master_grants SET status='revoked',revoked_by=coalesce(revoked_by,NEW.revoked_by),
        revoked_at=coalesce(revoked_at,NEW.revoked_at,now())
        WHERE parent_grant_id=NEW.id AND status<>'revoked';
    ELSIF NEW.status='active' THEN
      -- Never auto-activate children; parent must manually reactivate paid grants.
      NULL;
    END IF;
  END IF;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS cascade_regional_parent_status ON public.regional_master_grants;
CREATE TRIGGER cascade_regional_parent_status AFTER UPDATE OF status ON public.regional_master_grants
FOR EACH ROW EXECUTE FUNCTION public.cascade_regional_parent_status();
REVOKE ALL ON FUNCTION public.cascade_regional_parent_status() FROM PUBLIC,anon,authenticated;

-- The partner's own Regional panel sees its reserved catalog quota and the
-- exact root boundary, but no parent identity or parent management controls.
CREATE OR REPLACE FUNCTION public.get_regional_master_scope()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre para consultar as delegações.'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id',g.id,'parent_grant_id',g.parent_grant_id,'capabilities',g.capabilities,
    'store_license_quota',g.store_license_quota,'stores_consumed',g.stores_consumed,
    'remaining',CASE WHEN g.parent_grant_id IS NULL THEN public.regional_parent_remaining(g.id)
      ELSE greatest(0,g.store_license_quota-g.stores_consumed) END,
    'region',CASE WHEN r.grant_id IS NULL THEN NULL ELSE jsonb_build_object(
      'boundary_type',r.boundary_type,'center_latitude',r.center_latitude,'center_longitude',r.center_longitude,
      'radius_meters',r.radius_meters,'polygon_lat_lon',r.polygon_lat_lon) END
  ) ORDER BY g.created_at),'[]'::jsonb) INTO v_result
  FROM public.regional_master_grants g
  LEFT JOIN public.regional_master_grants p ON p.id=g.parent_grant_id
  LEFT JOIN public.regional_master_regions r ON r.grant_id=coalesce(g.parent_grant_id,g.id)
  WHERE g.regional_user_id=auth.uid() AND g.status='active'
    AND (g.parent_grant_id IS NULL OR p.status='active');
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.get_regional_master_scope() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_regional_master_scope() TO authenticated;

CREATE OR REPLACE FUNCTION public.client_list_partner_store_grants()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso indisponível.'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'grant_id',g.id,'package_name',g.package_name_snapshot,'capabilities',g.capabilities,
    'store_license_quota',g.store_license_quota,'stores_consumed',g.stores_consumed,
    'remaining',public.regional_parent_remaining(g.id),'status',g.status,
    'children',COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'grant_id',c.id,'email',c.regional_email,'store_license_quota',c.store_license_quota,
      'stores_consumed',c.stores_consumed,'status',c.status,
      'payment_confirmed_at',c.payment_confirmed_at,'created_at',c.created_at
    ) ORDER BY c.created_at DESC) FROM public.regional_master_grants c WHERE c.parent_grant_id=g.id),'[]'::jsonb)
  ) ORDER BY g.created_at),'[]'::jsonb)
  INTO v_result
  FROM public.regional_master_grants g
  WHERE g.regional_user_id=auth.uid() AND g.parent_grant_id IS NULL
    AND 'catalog_sublicense'=ANY(g.capabilities);
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.client_list_partner_store_grants() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_list_partner_store_grants() TO authenticated;

CREATE OR REPLACE FUNCTION public.client_create_partner_store_grant(
  p_parent_grant_id uuid,p_email text,p_store_license_quota integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_parent public.regional_master_grants%rowtype; v_child_user uuid; v_email text; v_id uuid; v_remaining integer;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso indisponível.'; END IF;
  IF p_parent_grant_id IS NULL OR p_email IS NULL OR length(trim(p_email)) NOT BETWEEN 5 AND 320
     OR p_store_license_quota IS NULL OR p_store_license_quota < 1 THEN
    RAISE EXCEPTION 'Informe um e-mail de conta existente e uma quota positiva.';
  END IF;
  SELECT * INTO v_parent FROM public.regional_master_grants
    WHERE id=p_parent_grant_id AND regional_user_id=auth.uid() AND parent_grant_id IS NULL FOR UPDATE;
  IF NOT FOUND OR v_parent.status<>'active'
     OR NOT ('catalog_store'=ANY(v_parent.capabilities))
     OR NOT ('catalog_sublicense'=ANY(v_parent.capabilities)) THEN
    RAISE EXCEPTION 'A licença principal ativa não autoriza distribuir licenças.';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regional_master_regions r WHERE r.grant_id=v_parent.id) THEN
    RAISE EXCEPTION 'A região autorizada da licença principal não está definida.';
  END IF;
  SELECT u.id,lower(u.email) INTO v_child_user,v_email FROM auth.users u
    WHERE lower(u.email)=lower(trim(p_email)) AND u.email_confirmed_at IS NOT NULL LIMIT 1;
  IF v_child_user IS NULL THEN RAISE EXCEPTION 'A conta ainda não existe ou não confirmou este e-mail. Nenhum convite foi enviado.'; END IF;
  IF v_child_user=auth.uid() OR EXISTS(SELECT 1 FROM public.regional_master_grants g WHERE g.regional_user_id=v_child_user) THEN
    RAISE EXCEPTION 'A conta informada já possui uma licença regional ou é a própria conta distribuidora.';
  END IF;
  v_remaining:=public.regional_parent_remaining(v_parent.id);
  IF p_store_license_quota>v_remaining THEN
    RAISE EXCEPTION 'Quota excede o saldo disponível (% licenças).',v_remaining;
  END IF;
  INSERT INTO public.regional_master_grants
    (regional_user_id,regional_email,capabilities,store_license_quota,stores_consumed,status,created_by,
     package_template_id,package_name_snapshot,parent_grant_id,note)
  VALUES(v_child_user,v_email,ARRAY['catalog_store']::text[],p_store_license_quota,0,'pending_payment',auth.uid(),
     v_parent.package_template_id,v_parent.package_name_snapshot,v_parent.id,'Distribuição pelo cliente regional; aguarda confirmação manual do distribuidor.')
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('grant_id',v_id,'status','pending_payment','regional_email',v_email,
    'store_license_quota',p_store_license_quota,'capabilities',ARRAY['catalog_store']::text[],'region_inherited',true);
END; $$;
REVOKE ALL ON FUNCTION public.client_create_partner_store_grant(uuid,text,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_create_partner_store_grant(uuid,text,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.client_confirm_partner_store_payment(p_child_grant_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_child public.regional_master_grants%rowtype; v_parent public.regional_master_grants%rowtype;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso indisponível.'; END IF;
  SELECT * INTO v_child FROM public.regional_master_grants
    WHERE id=p_child_grant_id AND parent_grant_id IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Licença do parceiro não encontrada.'; END IF;
  SELECT * INTO v_parent FROM public.regional_master_grants
    WHERE id=v_child.parent_grant_id AND regional_user_id=auth.uid() AND parent_grant_id IS NULL FOR UPDATE;
  IF NOT FOUND OR v_parent.status<>'active' OR NOT ('catalog_sublicense'=ANY(v_parent.capabilities)) THEN
    RAISE EXCEPTION 'A licença principal ativa não autoriza esta confirmação.';
  END IF;
  SELECT * INTO v_child FROM public.regional_master_grants WHERE id=p_child_grant_id AND parent_grant_id=v_parent.id FOR UPDATE;
  IF NOT FOUND OR v_child.status<>'pending_payment' OR v_child.capabilities IS DISTINCT FROM ARRAY['catalog_store']::text[] THEN
    RAISE EXCEPTION 'Somente uma licença pendente de distribuidor pode ser ativada.';
  END IF;
  UPDATE public.regional_master_grants SET status='active',payment_confirmed_by=auth.uid(),payment_confirmed_at=now()
    WHERE id=v_child.id;
  RETURN jsonb_build_object('grant_id',v_child.id,'status','active','activated_by_parent',true);
END; $$;
REVOKE ALL ON FUNCTION public.client_confirm_partner_store_payment(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_confirm_partner_store_payment(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.client_set_partner_store_grant_status(p_child_grant_id uuid,p_status text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_child public.regional_master_grants%rowtype; v_parent public.regional_master_grants%rowtype;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() OR p_status NOT IN ('active','suspended','revoked') THEN
    RAISE EXCEPTION 'Ação indisponível.';
  END IF;
  SELECT * INTO v_child FROM public.regional_master_grants
    WHERE id=p_child_grant_id AND parent_grant_id IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Licença do parceiro não encontrada.'; END IF;
  SELECT * INTO v_parent FROM public.regional_master_grants
    WHERE id=v_child.parent_grant_id AND regional_user_id=auth.uid() AND parent_grant_id IS NULL FOR UPDATE;
  IF NOT FOUND OR v_parent.status<>'active' OR NOT ('catalog_sublicense'=ANY(v_parent.capabilities)) THEN
    RAISE EXCEPTION 'A licença principal ativa não autoriza esta alteração.';
  END IF;
  SELECT * INTO v_child FROM public.regional_master_grants WHERE id=p_child_grant_id AND parent_grant_id=v_parent.id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Licença do parceiro não encontrada.'; END IF;
  IF v_child.status='revoked' THEN RAISE EXCEPTION 'Uma licença revogada não pode ser reativada.'; END IF;
  IF p_status='suspended' AND v_child.status<>'active' THEN RAISE EXCEPTION 'Somente licença ativa pode ser suspensa.'; END IF;
  IF p_status='active' AND (v_child.status<>'suspended' OR v_child.payment_confirmed_at IS NULL) THEN
    RAISE EXCEPTION 'Somente licença suspensa com pagamento já confirmado pode ser reativada.';
  END IF;
  IF p_status='suspended' AND v_child.status='suspended' THEN RAISE EXCEPTION 'A licença já está suspensa.'; END IF;
  UPDATE public.regional_master_grants SET status=p_status,
    revoked_by=CASE WHEN p_status='revoked' THEN auth.uid() ELSE revoked_by END,
    revoked_at=CASE WHEN p_status='revoked' THEN now() ELSE revoked_at END WHERE id=v_child.id;
  RETURN jsonb_build_object('grant_id',v_child.id,'status',p_status);
END; $$;
REVOKE ALL ON FUNCTION public.client_set_partner_store_grant_status(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_set_partner_store_grant_status(uuid,text) TO authenticated;

-- Owner-only management endpoints cannot accidentally mutate child packages or
-- quotas. Parent clients use the narrowly scoped RPCs above.
CREATE OR REPLACE FUNCTION public.owner_update_regional_grant(
  p_grant_id uuid,p_capabilities text[],p_store_license_quota integer,p_note text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_row public.regional_master_grants%rowtype; v_reserved integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o dono da plataforma pode alterar o escopo.'; END IF;
  IF p_store_license_quota IS NULL OR p_store_license_quota<0 OR p_capabilities IS NULL THEN RAISE EXCEPTION 'Escopo ou quota inválida.'; END IF;
  SELECT * INTO v_row FROM public.regional_master_grants WHERE id=p_grant_id AND status<>'revoked' FOR UPDATE;
  IF NOT FOUND OR v_row.parent_grant_id IS NOT NULL THEN RAISE EXCEPTION 'Delegação principal inexistente, revogada ou não editável por esta ação.'; END IF;
  IF p_capabilities IS DISTINCT FROM v_row.capabilities THEN RAISE EXCEPTION 'As capacidades só podem ser alteradas ao atribuir um pacote ativo.'; END IF;
  SELECT COALESCE(sum(CASE WHEN status='revoked' THEN stores_consumed ELSE store_license_quota END),0)::integer
    INTO v_reserved FROM public.regional_master_grants WHERE parent_grant_id=v_row.id;
  IF p_store_license_quota<v_row.stores_consumed+v_reserved THEN RAISE EXCEPTION 'A quota não pode ficar abaixo de licenças usadas e quotas reservadas.'; END IF;
  UPDATE public.regional_master_grants SET store_license_quota=p_store_license_quota,note=nullif(trim(p_note),'') WHERE id=p_grant_id;
  RETURN jsonb_build_object('grant_id',p_grant_id,'store_license_quota',p_store_license_quota,
    'stores_consumed',v_row.stores_consumed,'child_quota_reserved',v_reserved);
END; $$;
REVOKE ALL ON FUNCTION public.owner_update_regional_grant(uuid,text[],integer,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_update_regional_grant(uuid,text[],integer,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_assign_regional_package(
  p_grant_id uuid,p_package_id uuid,p_store_license_quota integer,p_note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_package public.regional_package_templates%rowtype; v_row public.regional_master_grants%rowtype; v_reserved integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o dono da plataforma pode alterar o pacote da delegação.'; END IF;
  SELECT * INTO v_package FROM public.regional_package_templates WHERE id=p_package_id AND is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Escolha um pacote ativo.'; END IF;
  IF p_store_license_quota IS NULL OR p_store_license_quota<0 THEN RAISE EXCEPTION 'Quota inválida.'; END IF;
  SELECT * INTO v_row FROM public.regional_master_grants WHERE id=p_grant_id AND status<>'revoked' FOR UPDATE;
  IF NOT FOUND OR v_row.parent_grant_id IS NOT NULL THEN RAISE EXCEPTION 'Delegação principal inexistente, revogada ou não editável por esta ação.'; END IF;
  SELECT COALESCE(sum(CASE WHEN status='revoked' THEN stores_consumed ELSE store_license_quota END),0)::integer
    INTO v_reserved FROM public.regional_master_grants WHERE parent_grant_id=v_row.id;
  IF p_store_license_quota<v_row.stores_consumed+v_reserved THEN RAISE EXCEPTION 'A quota não pode ficar abaixo de licenças usadas e quotas reservadas.'; END IF;
  IF v_reserved>0 AND NOT ('catalog_sublicense'=ANY(v_package.capabilities)) THEN
    RAISE EXCEPTION 'Não é possível remover sublicenciamento enquanto houver quota de parceiro reservada ou consumida.';
  END IF;
  UPDATE public.regional_master_grants SET package_template_id=v_package.id,package_name_snapshot=v_package.name,
    capabilities=v_package.capabilities,store_license_quota=p_store_license_quota,note=nullif(trim(p_note),'')
    WHERE id=p_grant_id;
  RETURN jsonb_build_object('grant_id',p_grant_id,'package_template_id',v_package.id,
    'package_name_snapshot',v_package.name,'store_license_quota',p_store_license_quota,'stores_consumed',v_row.stores_consumed);
END; $$;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package(uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_assign_regional_package(uuid,uuid,integer,text) TO authenticated;

-- Child rows are never activated by the platform's root-grant activation control.
CREATE OR REPLACE FUNCTION public.owner_activate_regional_grant(p_grant_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_row public.regional_master_grants%rowtype;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o dono da plataforma pode confirmar e ativar a delegação.'; END IF;
  SELECT * INTO v_row FROM public.regional_master_grants WHERE id=p_grant_id FOR UPDATE;
  IF NOT FOUND OR v_row.parent_grant_id IS NOT NULL THEN RAISE EXCEPTION 'Delegação principal não encontrada.'; END IF;
  IF v_row.status NOT IN ('pending_payment','suspended') THEN RAISE EXCEPTION 'Somente uma delegação principal pendente ou suspensa pode ser ativada.'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regional_master_regions WHERE grant_id=p_grant_id) THEN RAISE EXCEPTION 'Defina primeiro a região autorizada desta delegação.'; END IF;
  IF v_row.status='suspended' AND v_row.payment_confirmed_at IS NULL THEN RAISE EXCEPTION 'Confirmação manual de pagamento ausente.'; END IF;
  UPDATE public.regional_master_grants SET status='active',payment_confirmed_by=coalesce(payment_confirmed_by,auth.uid()),
    payment_confirmed_at=coalesce(payment_confirmed_at,now()) WHERE id=p_grant_id;
  RETURN jsonb_build_object('grant_id',p_grant_id,'status','active');
END; $$;
REVOKE ALL ON FUNCTION public.owner_activate_regional_grant(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_activate_regional_grant(uuid) TO authenticated;

-- Child region rows cannot be forged/edited. Parent boundary edits must continue
-- to contain every descendant store; all children inherit this exact root boundary.
CREATE OR REPLACE FUNCTION public.guard_regional_region_for_sublicenses()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_parent uuid;
BEGIN
  IF EXISTS(SELECT 1 FROM public.regional_master_grants WHERE id=NEW.grant_id AND parent_grant_id IS NOT NULL) THEN
    RAISE EXCEPTION 'A licença do parceiro herda a região da licença principal e não aceita uma região própria.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.regional_store_licenses l
    JOIN public.regional_master_grants g ON g.id=l.grant_id
    LEFT JOIN public.store_locations s ON s.store_id=l.store_id
    WHERE (g.id=NEW.grant_id OR g.parent_grant_id=NEW.grant_id)
      AND NOT public.regional_point_inside_boundary(s.latitude::double precision,s.longitude::double precision,
        NEW.boundary_type,NEW.center_latitude,NEW.center_longitude,NEW.radius_meters,NEW.polygon_lat_lon)
  ) THEN RAISE EXCEPTION 'A região não pode excluir lojas desta licença ou de seus parceiros.'; END IF;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS guard_regional_region_for_sublicenses ON public.regional_master_regions;
CREATE TRIGGER guard_regional_region_for_sublicenses BEFORE INSERT OR UPDATE ON public.regional_master_regions
FOR EACH ROW EXECUTE FUNCTION public.guard_regional_region_for_sublicenses();
REVOKE ALL ON FUNCTION public.guard_regional_region_for_sublicenses() FROM PUBLIC,anon,authenticated;

-- Direct SQL/store insert paths still require the exact delegated RPC grant.
CREATE OR REPLACE FUNCTION public.guard_regional_store_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_grant uuid; v_authorized boolean;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RETURN NEW; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regional_master_grants g WHERE g.regional_user_id=auth.uid()) THEN RETURN NEW; END IF;
  BEGIN v_grant:=nullif(current_setting('app.regional_store_create',true),'')::uuid;
  EXCEPTION WHEN OTHERS THEN v_grant:=NULL; END;
  SELECT EXISTS(SELECT 1 FROM public.regional_master_grants g
    LEFT JOIN public.regional_master_grants p ON p.id=g.parent_grant_id
    WHERE g.id=v_grant AND g.regional_user_id=auth.uid() AND g.status='active'
      AND 'catalog_store'=ANY(g.capabilities) AND g.stores_consumed<=g.store_license_quota
      AND (g.parent_grant_id IS NULL OR (p.status='active' AND 'catalog_sublicense'=ANY(p.capabilities))))
    INTO v_authorized;
  IF NOT coalesce(v_authorized,false) THEN RAISE EXCEPTION 'Conta com licença regional: cadastre lojas somente pelo fluxo autorizado e dentro da quota.'; END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.guard_regional_store_insert() FROM PUBLIC,anon,authenticated;

-- Atomic store creation: root licenses reserve child quotas before using a slot;
-- child creation locks root then child, uses only catalog_store, and inherits the
-- exact parent boundary. The parent lock serializes all quota allocations.
DROP FUNCTION IF EXISTS public.regional_master_create_store(uuid,text,text,text,double precision,double precision);
CREATE OR REPLACE FUNCTION public.regional_master_create_store(
  p_grant_id uuid,p_name text,p_slug text,p_phone text,p_latitude double precision,p_longitude double precision
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_grant public.regional_master_grants%rowtype; v_root public.regional_master_grants%rowtype;
  v_region public.regional_master_regions%rowtype; v_store_id uuid; v_remaining integer;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Entre em uma conta licenciada para cadastrar loja.'; END IF;
  SELECT * INTO v_grant FROM public.regional_master_grants WHERE id=p_grant_id AND regional_user_id=auth.uid();
  IF NOT FOUND OR v_grant.status<>'active' OR NOT ('catalog_store'=ANY(v_grant.capabilities)) THEN
    RAISE EXCEPTION 'Licença ativa de catálogo não encontrada.';
  END IF;
  IF v_grant.parent_grant_id IS NULL THEN
    SELECT * INTO v_root FROM public.regional_master_grants WHERE id=v_grant.id AND status='active' FOR UPDATE;
    v_grant:=v_root;
    v_remaining:=public.regional_parent_remaining(v_root.id);
    IF v_remaining<1 THEN RAISE EXCEPTION 'Quota de lojas esgotada ou reservada para parceiros.'; END IF;
    SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root.id;
  ELSE
    -- Lock root first, then child: serialize with parent allocation/status changes.
    SELECT * INTO v_root FROM public.regional_master_grants WHERE id=v_grant.parent_grant_id FOR UPDATE;
    IF NOT FOUND OR v_root.status<>'active' OR NOT ('catalog_sublicense'=ANY(v_root.capabilities)) THEN
      RAISE EXCEPTION 'A licença principal está indisponível.';
    END IF;
    SELECT * INTO v_grant FROM public.regional_master_grants WHERE id=p_grant_id AND regional_user_id=auth.uid() FOR UPDATE;
    IF NOT FOUND OR v_grant.status<>'active' OR v_grant.parent_grant_id<>v_root.id
       OR v_grant.capabilities IS DISTINCT FROM ARRAY['catalog_store']::text[]
       OR v_grant.stores_consumed>=v_grant.store_license_quota THEN
      RAISE EXCEPTION 'Quota da licença de parceiro esgotada ou licença inativa.';
    END IF;
    SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root.id;
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'A região da licença principal ainda não foi delimitada.'; END IF;
  IF NOT public.regional_point_inside_boundary(p_latitude,p_longitude,v_region.boundary_type,v_region.center_latitude,
      v_region.center_longitude,v_region.radius_meters,v_region.polygon_lat_lon) THEN
    RAISE EXCEPTION 'O ponto informado fica fora da região autorizada da licença principal.';
  END IF;
  IF coalesce(length(trim(p_name)),0)=0 OR length(trim(p_name))>120 THEN RAISE EXCEPTION 'Informe um nome válido para a loja.'; END IF;
  IF p_slug IS NULL OR coalesce(length(trim(p_slug)),0)=0 OR length(trim(p_slug))>80 OR trim(p_slug) ~ '[^a-z0-9-]'
     OR left(trim(p_slug),1)='-' OR right(trim(p_slug),1)='-' OR position('--' in trim(p_slug))>0 THEN
    RAISE EXCEPTION 'Use letras minúsculas, números e hífens no endereço.';
  END IF;
  UPDATE public.regional_master_grants SET stores_consumed=stores_consumed+1 WHERE id=v_grant.id;
  PERFORM set_config('app.regional_store_create',v_grant.id::text,true);
  INSERT INTO public.stores(name,slug,phone,owner_user_id,is_published,approval_status)
    VALUES(trim(p_name),lower(trim(p_slug)),nullif(trim(p_phone),''),auth.uid(),false,'payment_pending') RETURNING id INTO v_store_id;
  INSERT INTO public.regional_store_licenses(grant_id,store_id,license_kind,status)
    VALUES(v_grant.id,v_store_id,'base_store','pending_store_approval');
  INSERT INTO public.store_locations(store_id,latitude,longitude) VALUES(v_store_id,p_latitude,p_longitude);
  RETURN jsonb_build_object('store_id',v_store_id,'license_status','pending_store_approval',
    'stores_consumed',v_grant.stores_consumed+1,'remaining',greatest(0,v_grant.store_license_quota-v_grant.stores_consumed-1),
    'parent_grant_id',v_grant.parent_grant_id);
END; $$;
REVOKE ALL ON FUNCTION public.regional_master_create_store(uuid,text,text,text,double precision,double precision) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.regional_master_create_store(uuid,text,text,text,double precision,double precision) TO authenticated;

-- The existing location trigger resolves the root grant's immutable live region,
-- so neither direct writes nor later moves can escape a parent boundary.
CREATE OR REPLACE FUNCTION public.guard_regional_store_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_grant_id uuid; v_root_id uuid; v_region public.regional_master_regions%rowtype;
BEGIN
  SELECT l.grant_id INTO v_grant_id FROM public.regional_store_licenses l WHERE l.store_id=NEW.store_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  SELECT coalesce(g.parent_grant_id,g.id) INTO v_root_id FROM public.regional_master_grants g WHERE g.id=v_grant_id;
  IF v_root_id IS NULL THEN RAISE EXCEPTION 'Licença regional inexistente.'; END IF;
  PERFORM 1 FROM public.regional_master_grants WHERE id=v_root_id FOR SHARE;
  SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Licença regional sem região principal configurada.'; END IF;
  IF NOT public.regional_point_inside_boundary(NEW.latitude::double precision,NEW.longitude::double precision,
      v_region.boundary_type,v_region.center_latitude,v_region.center_longitude,v_region.radius_meters,v_region.polygon_lat_lon) THEN
    RAISE EXCEPTION 'A localização da loja precisa permanecer dentro da região licenciada principal.';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.guard_regional_store_location() FROM PUBLIC,anon,authenticated;

-- Keep audit records append-only even for accidental privileged DML paths.
CREATE OR REPLACE FUNCTION public.reject_regional_grant_audit_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN RAISE EXCEPTION 'O histórico de licenças é somente de acréscimo.'; END; $$;
DROP TRIGGER IF EXISTS regional_grant_audit_no_mutation ON public.regional_master_grant_audit;
CREATE TRIGGER regional_grant_audit_no_mutation BEFORE UPDATE OR DELETE ON public.regional_master_grant_audit
FOR EACH ROW EXECUTE FUNCTION public.reject_regional_grant_audit_mutation();
REVOKE ALL ON FUNCTION public.reject_regional_grant_audit_mutation() FROM PUBLIC,anon,authenticated;
