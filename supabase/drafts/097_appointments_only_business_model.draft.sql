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
      (p_module='appointment' AND s.business_model IN ('salon','catalog_appointments','appointments'))
      OR (p_module='stay' AND s.business_model='hospitality')
    )
  )
$$;
REVOKE ALL ON FUNCTION public.booking_store_module_enabled(uuid,text) FROM PUBLIC,anon,authenticated;

COMMIT;
