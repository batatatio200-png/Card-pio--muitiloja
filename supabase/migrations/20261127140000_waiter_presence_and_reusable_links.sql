-- Reusable direct waiter links (encrypted at rest) and online presence.
-- Existing waiter rows are preserved; legacy links are migrated only when an admin explicitly opens their new share card.
CREATE TABLE IF NOT EXISTS public.store_waiter_presence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  guest_waiter_id uuid REFERENCES public.store_guest_waiters(id) ON DELETE CASCADE,
  user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_waiter_presence_one_identity CHECK ((guest_waiter_id IS NOT NULL)::integer + (user_id IS NOT NULL)::integer = 1)
);
CREATE UNIQUE INDEX IF NOT EXISTS store_waiter_presence_guest_unique ON public.store_waiter_presence(guest_waiter_id) WHERE guest_waiter_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS store_waiter_presence_user_unique ON public.store_waiter_presence(store_id,user_id) WHERE user_id IS NOT NULL;
ALTER TABLE public.store_waiter_presence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_waiter_presence FROM PUBLIC,anon,authenticated;

ALTER TABLE public.store_guest_waiters ADD COLUMN IF NOT EXISTS token_encrypted bytea;

DO $waiter_link_encryption_secret$
BEGIN
  IF to_regclass('vault.decrypted_secrets') IS NULL THEN
    RAISE EXCEPTION 'Supabase Vault precisa estar habilitado para os links reutilizáveis dos garçons.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='waiter_invite_encryption_key') THEN
    PERFORM vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'waiter_invite_encryption_key','Encrypt reusable waiter invite URLs at rest.');
  END IF;
END;
$waiter_link_encryption_secret$;

CREATE OR REPLACE FUNCTION public.create_waiter_guest_access(p_store_id uuid,p_display_name text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_token text; v_name text; v_key text;
BEGIN
  v_name:=trim(coalesce(p_display_name,''));
  IF length(v_name) NOT BETWEEN 2 AND 80 THEN RAISE EXCEPTION 'Informe o nome do garçom (2 a 80 caracteres).'; END IF;
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Somente o responsável da loja pode criar acesso de garçom.'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id AND approval_status='approved' AND table_service_enabled) THEN RAISE EXCEPTION 'A loja precisa estar aprovada e aceitar atendimento por mesa.'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,51741));
  IF EXISTS(SELECT 1 FROM public.store_guest_waiters WHERE store_id=p_store_id AND lower(trim(display_name))=lower(v_name))
     OR EXISTS(SELECT 1 FROM public.store_waiter_profiles WHERE store_id=p_store_id AND lower(trim(display_name))=lower(v_name)) THEN
    RAISE EXCEPTION 'Já existe um cadastro de garçom com esse nome, ativo ou removido. Abra o cadastro existente para ver o status, reativar ou compartilhar o link.';
  END IF;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name='waiter_invite_encryption_key' LIMIT 1;
  IF v_key IS NULL THEN RAISE EXCEPTION 'Não foi possível acessar a chave protegida dos links de garçons.'; END IF;
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.store_guest_waiters(store_id,display_name,token_hash,token_encrypted,created_by)
  VALUES(p_store_id,v_name,extensions.digest(v_token,'sha256'),extensions.pgp_sym_encrypt(v_token,v_key),auth.uid());
  RETURN v_token;
END;
$function$;
REVOKE ALL ON FUNCTION public.create_waiter_guest_access(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_waiter_guest_access(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_guest_get_share_link(p_store_id uuid,p_waiter_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_guest public.store_guest_waiters%rowtype; v_key text; v_token text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao responsável da loja.'; END IF;
  SELECT * INTO v_guest FROM public.store_guest_waiters WHERE id=p_waiter_id AND store_id=p_store_id AND revoked_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Garçom ativo não encontrado. Acesso removido não pode ser reaberto por este link.'; END IF;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name='waiter_invite_encryption_key' LIMIT 1;
  IF v_key IS NULL THEN RAISE EXCEPTION 'Não foi possível acessar a chave protegida dos links de garçons.'; END IF;
  IF v_guest.token_encrypted IS NULL THEN
    -- Old links were stored only as hashes. Replace the token on the same waiter row only after the admin explicitly requests its reusable share link.
    v_token:=encode(extensions.gen_random_bytes(32),'hex');
    UPDATE public.store_guest_waiters
      SET token_hash=extensions.digest(v_token,'sha256'),token_encrypted=extensions.pgp_sym_encrypt(v_token,v_key)
      WHERE id=v_guest.id AND store_id=p_store_id;
  ELSE
    v_token:=extensions.pgp_sym_decrypt(v_guest.token_encrypted,v_key);
  END IF;
  RETURN jsonb_build_object('waiter_id',v_guest.id,'display_name',v_guest.display_name,'token',v_token,'store_slug',(SELECT slug FROM public.stores WHERE id=p_store_id));
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_guest_get_share_link(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_guest_get_share_link(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_guest_admin_list(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao responsável da loja.'; END IF;
  RETURN jsonb_build_object(
    'waiters',COALESCE((
      SELECT jsonb_agg(x.obj ORDER BY x.name)
      FROM (
        SELECT p.display_name name,jsonb_build_object(
          'waiter_id',p.id,'display_name',p.display_name,'active',(p.revoked_at IS NULL),'created_at',p.created_at,'access_type','link',
          'last_seen_at',pr.last_seen_at,'online',(p.revoked_at IS NULL AND pr.last_seen_at>=now()-interval '2 minutes'),
          'share_ready',(p.token_encrypted IS NOT NULL)
        ) obj
        FROM public.store_guest_waiters p
        LEFT JOIN public.store_waiter_presence pr ON pr.store_id=p.store_id AND pr.guest_waiter_id=p.id
        WHERE p.store_id=p_store_id
        UNION ALL
        SELECT p.display_name name,jsonb_build_object(
          'user_id',p.user_id,'display_name',p.display_name,'phone',p.phone,'active',p.active,'created_at',p.created_at,'access_type','account',
          'last_seen_at',pr.last_seen_at,'online',(p.active IS TRUE AND pr.last_seen_at>=now()-interval '2 minutes'),'share_ready',false
        ) obj
        FROM public.store_waiter_profiles p
        LEFT JOIN public.store_waiter_presence pr ON pr.store_id=p.store_id AND pr.user_id=p.user_id
        WHERE p.store_id=p_store_id
      ) x
    ),'[]'::jsonb),
    'audit',COALESCE((SELECT jsonb_agg(jsonb_build_object('table_number',a.table_number,'action',a.action,'actor_name',a.actor_name,'created_at',a.created_at) ORDER BY a.created_at DESC)
      FROM (SELECT * FROM public.store_table_audit WHERE store_id=p_store_id ORDER BY created_at DESC LIMIT 100) a),'[]'::jsonb)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_guest_admin_list(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_guest_admin_list(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.revoke_waiter_guest_access(p_store_id uuid,p_waiter_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao responsável da loja.'; END IF;
  UPDATE public.store_guest_waiters SET revoked_at=now(),revoked_by=auth.uid(),token_encrypted=NULL
    WHERE id=p_waiter_id AND store_id=p_store_id AND revoked_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Garçom já removido ou não encontrado.'; END IF;
  RETURN jsonb_build_object('revoked',true);
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_waiter_guest_access(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.revoke_waiter_guest_access(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_guest_reactivate(p_store_id uuid,p_waiter_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_guest public.store_guest_waiters%rowtype; v_key text; v_token text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao responsável da loja.'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,51741));
  SELECT * INTO v_guest FROM public.store_guest_waiters WHERE id=p_waiter_id AND store_id=p_store_id AND revoked_at IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cadastro removido não encontrado.'; END IF;
  IF EXISTS(SELECT 1 FROM public.store_guest_waiters WHERE store_id=p_store_id AND id<>p_waiter_id AND revoked_at IS NULL AND lower(trim(display_name))=lower(v_guest.display_name))
     OR EXISTS(SELECT 1 FROM public.store_waiter_profiles WHERE store_id=p_store_id AND active IS TRUE AND lower(trim(display_name))=lower(v_guest.display_name)) THEN
    RAISE EXCEPTION 'Já existe outro garçom ativo com esse nome.';
  END IF;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name='waiter_invite_encryption_key' LIMIT 1;
  IF v_key IS NULL THEN RAISE EXCEPTION 'Não foi possível acessar a chave protegida dos links de garçons.'; END IF;
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  UPDATE public.store_guest_waiters SET revoked_at=NULL,revoked_by=NULL,token_hash=extensions.digest(v_token,'sha256'),token_encrypted=extensions.pgp_sym_encrypt(v_token,v_key)
    WHERE id=p_waiter_id AND store_id=p_store_id;
  RETURN jsonb_build_object('waiter_id',v_guest.id,'display_name',v_guest.display_name,'token',v_token,'store_slug',(SELECT slug FROM public.stores WHERE id=p_store_id));
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_guest_reactivate(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_guest_reactivate(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_admin_rename(p_store_id uuid,p_waiter_id uuid,p_access_type text,p_display_name text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_name text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao responsável da loja.'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,51741));
  v_name:=trim(coalesce(p_display_name,''));
  IF length(v_name) NOT BETWEEN 2 AND 80 THEN RAISE EXCEPTION 'Informe um nome de 2 a 80 caracteres.'; END IF;
  IF p_access_type NOT IN ('link','account') THEN RAISE EXCEPTION 'Tipo de cadastro inválido.'; END IF;
  IF p_access_type='link' THEN
    IF EXISTS(SELECT 1 FROM public.store_guest_waiters WHERE store_id=p_store_id AND revoked_at IS NULL AND id<>p_waiter_id AND lower(trim(display_name))=lower(v_name))
       OR EXISTS(SELECT 1 FROM public.store_waiter_profiles WHERE store_id=p_store_id AND active IS TRUE AND lower(trim(display_name))=lower(v_name)) THEN
      RAISE EXCEPTION 'Já existe outro garçom ativo com esse nome.';
    END IF;
    UPDATE public.store_guest_waiters SET display_name=v_name WHERE id=p_waiter_id AND store_id=p_store_id;
  ELSE
    IF EXISTS(SELECT 1 FROM public.store_waiter_profiles WHERE store_id=p_store_id AND active IS TRUE AND user_id<>p_waiter_id AND lower(trim(display_name))=lower(v_name))
       OR EXISTS(SELECT 1 FROM public.store_guest_waiters WHERE store_id=p_store_id AND revoked_at IS NULL AND lower(trim(display_name))=lower(v_name)) THEN
      RAISE EXCEPTION 'Já existe outro garçom ativo com esse nome.';
    END IF;
    UPDATE public.store_waiter_profiles SET display_name=v_name WHERE store_id=p_store_id AND user_id=p_waiter_id;
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'Garçom não encontrado.'; END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_admin_rename(uuid,uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_admin_rename(uuid,uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_account_reactivate(p_store_id uuid,p_user_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_name text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Acesso restrito ao responsável da loja.'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,51741));
  SELECT display_name INTO v_name FROM public.store_waiter_profiles WHERE store_id=p_store_id AND user_id=p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cadastro de garçom não encontrado.'; END IF;
  IF EXISTS(SELECT 1 FROM public.store_guest_waiters WHERE store_id=p_store_id AND revoked_at IS NULL AND lower(trim(display_name))=lower(trim(v_name)))
     OR EXISTS(SELECT 1 FROM public.store_waiter_profiles WHERE store_id=p_store_id AND user_id<>p_user_id AND active IS TRUE AND lower(trim(display_name))=lower(trim(v_name))) THEN
    RAISE EXCEPTION 'Já existe outro garçom ativo com esse nome.';
  END IF;
  IF EXISTS(SELECT 1 FROM public.store_members WHERE store_id=p_store_id AND user_id=p_user_id AND role<>'waiter') THEN
    RAISE EXCEPTION 'Esta conta já possui outro papel ativo na loja e não pode ser reativada como garçom.';
  END IF;
  UPDATE public.store_waiter_profiles SET active=true WHERE store_id=p_store_id AND user_id=p_user_id;
  IF NOT EXISTS(SELECT 1 FROM public.store_members WHERE store_id=p_store_id AND user_id=p_user_id AND role='waiter') THEN
    INSERT INTO public.store_members(store_id,user_id,role) VALUES(p_store_id,p_user_id,'waiter');
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_account_reactivate(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_account_reactivate(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_guest_presence_heartbeat(p_store_slug text,p_token text)
RETURNS timestamptz LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_store public.stores%rowtype; v_guest public.store_guest_waiters%rowtype; v_seen timestamptz:=now();
BEGIN
  SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(p_store_slug)) AND approval_status='approved' AND table_service_enabled AND is_published;
  IF NOT FOUND THEN RAISE EXCEPTION 'Loja não encontrada ou sem atendimento por mesa.'; END IF;
  SELECT * INTO v_guest FROM public.store_guest_waiters WHERE store_id=v_store.id AND token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND revoked_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Link do garçom removido ou inválido.'; END IF;
  INSERT INTO public.store_waiter_presence(store_id,guest_waiter_id,last_seen_at) VALUES(v_store.id,v_guest.id,v_seen)
    ON CONFLICT(guest_waiter_id) WHERE guest_waiter_id IS NOT NULL DO UPDATE SET last_seen_at=EXCLUDED.last_seen_at,store_id=EXCLUDED.store_id;
  RETURN v_seen;
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_guest_presence_heartbeat(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.waiter_guest_presence_heartbeat(text,text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.waiter_account_presence_heartbeat(p_store_slug text)
RETURNS timestamptz LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_store public.stores%rowtype; v_seen timestamptz:=now();
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre com a conta do garçom.'; END IF;
  SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(p_store_slug)) AND approval_status='approved' AND table_service_enabled AND is_published;
  IF NOT FOUND THEN RAISE EXCEPTION 'Loja não encontrada ou sem atendimento por mesa.'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.store_waiter_profiles p JOIN public.store_members m ON m.store_id=p.store_id AND m.user_id=p.user_id AND m.role='waiter' WHERE p.store_id=v_store.id AND p.user_id=auth.uid() AND p.active IS TRUE) THEN
    RAISE EXCEPTION 'Esta conta não está ativa como garçom desta loja.';
  END IF;
  INSERT INTO public.store_waiter_presence(store_id,user_id,last_seen_at) VALUES(v_store.id,auth.uid(),v_seen)
    ON CONFLICT(store_id,user_id) WHERE user_id IS NOT NULL DO UPDATE SET last_seen_at=EXCLUDED.last_seen_at;
  RETURN v_seen;
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_account_presence_heartbeat(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_account_presence_heartbeat(text) TO authenticated;
