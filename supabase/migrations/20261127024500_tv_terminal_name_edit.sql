-- Allow a store administrator to rename a paired TV terminal without changing
-- its pairing, license, playlist assignment, activation state, or last-seen data.
CREATE OR REPLACE FUNCTION public.rename_store_tv_terminal(p_terminal_id uuid,p_terminal_name text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $function$
DECLARE v_store_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Entre com uma conta administradora da loja.';
  END IF;
  IF p_terminal_name IS NULL OR length(trim(p_terminal_name)) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'Informe um nome de 1 a 80 caracteres.';
  END IF;
  SELECT t.store_id INTO v_store_id
    FROM public.store_tv_terminals AS t
    WHERE t.id=p_terminal_id AND t.store_id IS NOT NULL
    FOR UPDATE;
  IF v_store_id IS NULL OR NOT public.is_store_admin(v_store_id) THEN
    RAISE EXCEPTION 'Terminal não encontrado ou acesso não autorizado.';
  END IF;
  UPDATE public.store_tv_terminals
    SET terminal_name=trim(p_terminal_name),updated_at=now()
    WHERE id=p_terminal_id AND store_id=v_store_id;
  RETURN p_terminal_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.rename_store_tv_terminal(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.rename_store_tv_terminal(uuid,text) TO authenticated;
