-- Patch para o projeto Supabase já migrado: substitui a versão que usava SELECT INTO.
-- Execute uma única vez; não altera pedidos existentes.
create or replace function public.update_order_payment_status(
  p_order_id uuid,
  p_payment_status text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as 'begin
  if auth.uid() is null then
    raise exception ''É necessário entrar no painel.'';
  end if;
  if p_payment_status is null or p_payment_status not in (''paid'',''failed'',''refunded'') then
    raise exception ''Status de pagamento inválido.'';
  end if;

  update public.orders o
  set payment_status = p_payment_status,
      updated_at = now()
  where o.id = p_order_id
    and exists (
      select 1 from public.store_members m
      where m.store_id = o.store_id
        and m.user_id = auth.uid()
        and m.role in (''owner'',''admin'',''cashier'')
    );

  if not found then
    raise exception ''Pedido não encontrado ou sem permissão.'';
  end if;
  return true;
end;';

revoke all on function public.update_order_payment_status(uuid,text) from public;
grant execute on function public.update_order_payment_status(uuid,text) to authenticated;
