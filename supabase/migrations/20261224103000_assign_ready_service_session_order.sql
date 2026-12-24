-- Parallel to assign_ready_table_order: standalone sessions only; never broadens table-order RPC.
CREATE OR REPLACE FUNCTION public.assign_ready_service_session_order(
  p_order_id uuid,
  p_guest_waiter_id uuid DEFAULT NULL,
  p_user_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_order public.orders%rowtype;
  v_name text;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR NOT public.is_store_admin(v_order.store_id) THEN
    RAISE EXCEPTION 'Pedido não encontrado ou sem permissão.';
  END IF;
  IF v_order.service_session_id IS NULL OR v_order.status <> 'ready' OR v_order.payment_status <> 'paid' THEN
    RAISE EXCEPTION 'Só é possível liberar uma comanda avulsa paga e marcada como pronta.';
  END IF;
  IF v_order.waiter_picked_up_at IS NOT NULL THEN
    RAISE EXCEPTION 'O garçom já confirmou a retirada; não é possível trocar a atribuição.';
  END IF;
  IF (p_guest_waiter_id IS NULL) = (p_user_id IS NULL) THEN
    RAISE EXCEPTION 'Escolha exatamente um garçom ativo.';
  END IF;
  IF p_guest_waiter_id IS NOT NULL THEN
    SELECT display_name INTO v_name FROM public.store_guest_waiters
      WHERE id = p_guest_waiter_id AND store_id = v_order.store_id AND revoked_at IS NULL;
    IF v_name IS NULL THEN RAISE EXCEPTION 'Link do garçom indisponível ou removido.'; END IF;
  ELSE
    SELECT p.display_name INTO v_name
      FROM public.store_waiter_profiles p
      JOIN public.store_members m ON m.store_id = p.store_id AND m.user_id = p.user_id AND m.role = 'waiter'
      WHERE p.store_id = v_order.store_id AND p.user_id = p_user_id AND p.active;
    IF v_name IS NULL THEN RAISE EXCEPTION 'Garçom indisponível ou desativado.'; END IF;
  END IF;
  UPDATE public.orders SET assigned_waiter_guest_id = p_guest_waiter_id,
    assigned_waiter_user_id = p_user_id, assigned_waiter_name = v_name,
    waiter_pool_released_at = NULL, waiter_picked_up_at = NULL,
    waiter_picked_up_by_user_id = NULL, waiter_picked_up_by_guest_id = NULL,
    waiter_picked_up_by_name = NULL, waiter_handed_off_at = NULL,
    waiter_handed_off_by_user_id = NULL, waiter_handed_off_by_guest_id = NULL,
    waiter_handed_off_by_name = NULL, updated_at = now()
    WHERE id = p_order_id;
  RETURN jsonb_build_object('order_id', p_order_id, 'assigned_waiter_name', v_name, 'released_to_all', false);
END;
$function$;
REVOKE ALL ON FUNCTION public.assign_ready_service_session_order(uuid, uuid, uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.assign_ready_service_session_order(uuid, uuid, uuid) TO authenticated, service_role;
