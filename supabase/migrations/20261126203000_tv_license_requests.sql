-- Extra TV licenses: store owners request one at a time; platform master grants without a fixed lifetime cap.
CREATE TABLE IF NOT EXISTS public.store_tv_license_requests (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  requested_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  requested_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  license_id uuid REFERENCES public.store_tv_licenses(id) ON DELETE SET NULL,
  review_note text CHECK (review_note IS NULL OR length(review_note) <= 500)
);
CREATE UNIQUE INDEX IF NOT EXISTS store_tv_license_requests_one_pending_per_store
  ON public.store_tv_license_requests(store_id) WHERE status='pending';
CREATE INDEX IF NOT EXISTS store_tv_license_requests_status_time_idx
  ON public.store_tv_license_requests(status, requested_at DESC);

ALTER TABLE public.store_tv_license_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_tv_license_requests FROM PUBLIC, anon, authenticated;
CREATE POLICY store_tv_license_requests_read_own_or_master
  ON public.store_tv_license_requests FOR SELECT TO authenticated
  USING (
    public.is_platform_admin()
    OR EXISTS (
      SELECT 1 FROM public.store_members m
      WHERE m.store_id=store_tv_license_requests.store_id
        AND m.user_id=auth.uid() AND m.role IN ('owner','admin')
    )
  );
GRANT SELECT ON public.store_tv_license_requests TO authenticated;

CREATE OR REPLACE FUNCTION public.request_store_tv_license(p_store_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_request_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.store_members m
    WHERE m.store_id=p_store_id AND m.user_id=auth.uid() AND m.role IN ('owner','admin')
  ) THEN RAISE EXCEPTION 'Somente o dono ou administrador da loja pode solicitar licença.'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved'
  ) THEN RAISE EXCEPTION 'A loja precisa estar aprovada para solicitar licença de TV.'; END IF;
  INSERT INTO public.store_tv_license_requests(store_id,requested_by,status)
  VALUES(p_store_id,auth.uid(),'pending')
  ON CONFLICT (store_id) WHERE status='pending'
  DO UPDATE SET updated_at=now()
  RETURNING id INTO v_request_id;
  RETURN v_request_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.request_store_tv_license(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_store_tv_license(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.grant_store_tv_addon_license(p_store_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_license_id uuid;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso restrito ao Painel Mestre.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores WHERE id=p_store_id AND approval_status='approved') THEN
    RAISE EXCEPTION 'Selecione uma loja aprovada.';
  END IF;
  INSERT INTO public.store_tv_licenses(store_id,license_kind,status)
  VALUES(p_store_id,'addon','active') RETURNING id INTO v_license_id;
  RETURN v_license_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.grant_store_tv_addon_license(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_store_tv_addon_license(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.review_store_tv_license_request(p_request_id uuid,p_action text,p_note text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_request public.store_tv_license_requests%rowtype; v_license_id uuid;
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso restrito ao Painel Mestre.'; END IF;
  IF p_action IS NULL OR p_action NOT IN ('approve','reject') THEN RAISE EXCEPTION 'Ação inválida.'; END IF;
  IF p_note IS NOT NULL AND length(p_note)>500 THEN RAISE EXCEPTION 'A observação deve ter até 500 caracteres.'; END IF;
  SELECT * INTO v_request FROM public.store_tv_license_requests WHERE id=p_request_id FOR UPDATE;
  IF NOT FOUND OR v_request.status <> 'pending' THEN RAISE EXCEPTION 'A solicitação já foi analisada ou não existe.'; END IF;
  IF p_action='approve' THEN
    INSERT INTO public.store_tv_licenses(store_id,license_kind,status)
    VALUES(v_request.store_id,'addon','active') RETURNING id INTO v_license_id;
    UPDATE public.store_tv_license_requests SET status='approved',license_id=v_license_id,
      reviewed_at=now(),reviewed_by=auth.uid(),review_note=nullif(trim(p_note),''),updated_at=now()
    WHERE id=p_request_id;
    RETURN v_license_id;
  END IF;
  UPDATE public.store_tv_license_requests SET status='rejected',reviewed_at=now(),reviewed_by=auth.uid(),
    review_note=nullif(trim(p_note),''),updated_at=now() WHERE id=p_request_id;
  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public.review_store_tv_license_request(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_store_tv_license_request(uuid,text,text) TO authenticated;
