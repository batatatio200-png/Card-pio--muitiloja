-- 097: add a first-class appointments-only tenant model to the central app.
-- DRAFT ONLY. Review + apply exclusively in the isolated TEST project first.
-- Do not convert to production migration or publish until runtime isolation and
-- booking conflict tests pass and the user explicitly approves that stage.

BEGIN;

ALTER TABLE public.stores DROP CONSTRAINT IF EXISTS stores_business_model_check;
ALTER TABLE public.stores ADD CONSTRAINT stores_business_model_check
  CHECK (business_model IN ('catalog','catalog_appointments','salon','appointments','hospitality'));

-- Keep the established owner onboarding, platform registration gate, one-time
-- setup payment state, validation and membership creation. Add only the new model.
CREATE OR REPLACE FUNCTION public.request_store(
  p_name text,
  p_slug text,
  p_phone text,
  p_business_model text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_store_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Entre ou crie seu acesso antes de cadastrar um estabelecimento.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.platform_settings p
    WHERE p.id = true AND p.registrations_open = true AND p.setup_fee > 0
      AND coalesce(length(trim(p.setup_pix_key)),0) > 0
      AND coalesce(length(trim(p.setup_pix_recipient)),0) > 0
  ) THEN
    RAISE EXCEPTION 'O cadastro ainda não está aberto ou configurado pelo dono da plataforma.';
  END IF;

  IF coalesce(length(trim(p_name)),0) = 0 OR length(trim(p_name)) > 120 THEN
    RAISE EXCEPTION 'Informe um nome válido para o estabelecimento.';
  END IF;
  IF p_slug IS NULL OR coalesce(length(trim(p_slug)),0) = 0 OR length(trim(p_slug)) > 80
     OR trim(p_slug) ~ '[^a-z0-9-]' OR left(trim(p_slug),1) = '-'
     OR right(trim(p_slug),1) = '-' OR position('--' in trim(p_slug)) > 0 THEN
    RAISE EXCEPTION 'Use letras minúsculas, números e hífens no identificador do estabelecimento.';
  END IF;
  IF p_business_model IS NULL OR p_business_model NOT IN
     ('catalog','catalog_appointments','salon','appointments','hospitality') THEN
    RAISE EXCEPTION 'Escolha uma atuação válida para o estabelecimento.';
  END IF;

  INSERT INTO public.stores
    (name,slug,phone,owner_user_id,is_published,approval_status,business_model)
  VALUES
    (trim(p_name),lower(trim(p_slug)),
     CASE WHEN p_phone IS NULL OR length(trim(p_phone))=0 THEN NULL ELSE trim(p_phone) END,
     auth.uid(),false,'payment_pending',p_business_model)
  RETURNING id INTO v_store_id;

  INSERT INTO public.store_members(store_id,user_id,role)
  VALUES(v_store_id,auth.uid(),'owner') ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('store_id',v_store_id,'approval_status','payment_pending',
    'business_model',p_business_model);
END;
$$;
REVOKE ALL ON FUNCTION public.request_store(text,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.request_store(text,text,text,text) TO authenticated;

-- A booking-only store has no publishable catalog. Keep all publication writes
-- blocked at the database trigger, not merely hidden in the user interface.
CREATE OR REPLACE FUNCTION public.guard_store_publication_by_business_model()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.is_published AND NEW.business_model IN ('salon','appointments','hospitality') THEN
    RAISE EXCEPTION 'Este modelo não publica catálogo. Use o módulo de agenda próprio.';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_store_publication_by_business_model() FROM PUBLIC,anon,authenticated;

-- The unified booking core remains tenant-scoped. Standalone appointments is
-- appointment-only: it must not inherit the stay/hospitality module.
CREATE OR REPLACE FUNCTION public.booking_store_module_enabled(p_store_id uuid,p_module text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.stores s
    WHERE s.id=p_store_id AND (
      (p_module='appointment' AND (s.business_model IN ('salon','catalog_appointments') OR (s.business_model='appointments' AND s.approval_status='approved')))
      OR (p_module='stay' AND s.business_model='hospitality')
    )
  )
$$;
REVOKE ALL ON FUNCTION public.booking_store_module_enabled(uuid,text) FROM PUBLIC,anon,authenticated;

-- Extend the existing upsert and enforce approved standalone tenant through the module gate.
CREATE OR REPLACE FUNCTION public.booking_admin_save_service(
 p_store_id uuid,p_service_id uuid,p_name text,p_description text,p_booking_kind text,
 p_duration_minutes integer,p_price_cents integer,p_deposit_cents integer,p_is_active boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_id uuid; v_model text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao administrador da loja.'; END IF;
 SELECT business_model INTO v_model FROM public.stores WHERE id=p_store_id;
 IF NOT ((p_booking_kind='appointment' AND v_model IN ('salon','catalog_appointments','appointments')) OR (p_booking_kind='stay' AND v_model='hospitality')) OR NOT public.booking_store_module_enabled(p_store_id,p_booking_kind) THEN RAISE EXCEPTION 'Este tipo de agendamento não está habilitado para o ramo da loja.'; END IF;
 IF length(trim(coalesce(p_name,''))) NOT BETWEEN 1 AND 120 OR length(coalesce(p_description,''))>1000
   OR p_booking_kind NOT IN ('appointment','stay')
   OR (p_booking_kind='appointment' AND p_duration_minutes NOT BETWEEN 5 AND 1440)
   OR (p_booking_kind='stay' AND p_duration_minutes IS NOT NULL)
   OR (p_price_cents IS NOT NULL AND p_price_cents<0) OR (p_deposit_cents IS NOT NULL AND p_deposit_cents<0)
   OR (p_price_cents IS NOT NULL AND p_deposit_cents IS NOT NULL AND p_deposit_cents>p_price_cents) THEN RAISE EXCEPTION 'Dados do serviço inválidos.'; END IF;
 IF p_service_id IS NULL THEN
   INSERT INTO public.booking_services(store_id,name,description,booking_kind,duration_minutes,price_cents,deposit_cents,is_active)
   VALUES(p_store_id,trim(p_name),nullif(trim(coalesce(p_description,'')),''),p_booking_kind,p_duration_minutes,p_price_cents,p_deposit_cents,coalesce(p_is_active,true)) RETURNING id INTO v_id;
 ELSE
   UPDATE public.booking_services SET name=trim(p_name),description=nullif(trim(coalesce(p_description,'')),''),booking_kind=p_booking_kind,
   duration_minutes=p_duration_minutes,price_cents=p_price_cents,deposit_cents=p_deposit_cents,is_active=coalesce(p_is_active,false),updated_at=now()
   WHERE id=p_service_id AND store_id=p_store_id RETURNING id INTO v_id;
   IF v_id IS NULL THEN RAISE EXCEPTION 'Serviço não encontrado nesta loja.'; END IF;
 END IF;
 RETURN v_id;
END; $$;
REVOKE ALL ON FUNCTION public.booking_admin_save_service(uuid,uuid,text,text,text,integer,integer,integer,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.booking_admin_save_service(uuid,uuid,text,text,text,integer,integer,integer,boolean) TO authenticated;

COMMIT;
