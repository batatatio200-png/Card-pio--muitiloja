-- Migration 006: cartão presencial na maquininha; pagamento permanece manual.
-- Executar uma única vez após 003. A transação renomeia a função base e cria o wrapper.

begin;

alter table public.orders
drop constraint if exists orders_payment_method_check;

alter table public.orders
add constraint orders_payment_method_check
check (payment_method in ('pix','cash','card_machine'));

alter function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb)
rename to create_public_order_before_card_machine;

create or replace function public.create_public_order(
  p_store_slug text,
  p_customer_name text,
  p_customer_phone text,
  p_fulfillment text,
  p_address text,
  p_address_complement text,
  p_neighborhood text,
  p_table_number text,
  p_payment_method text,
  p_customer_notes text,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as 'declare
  v_result jsonb;
  v_order_id uuid;
begin
  if p_payment_method = ''card_machine'' then
    v_result := public.create_public_order_before_card_machine(
      p_store_slug,
      p_customer_name,
      p_customer_phone,
      p_fulfillment,
      p_address,
      p_address_complement,
      p_neighborhood,
      p_table_number,
      ''cash'',
      p_customer_notes,
      p_items
    );

    v_order_id := (v_result->>''order_id'')::uuid;
    if v_order_id is null then
      raise exception ''Não foi possível localizar o pedido recém-criado.'';
    end if;

    update public.orders
    set payment_method = ''card_machine'',
        updated_at = now()
    where id = v_order_id;

    if not found then
      raise exception ''Não foi possível atualizar a forma de pagamento.'';
    end if;

    return v_result;
  end if;

  return public.create_public_order_before_card_machine(
    p_store_slug,
    p_customer_name,
    p_customer_phone,
    p_fulfillment,
    p_address,
    p_address_complement,
    p_neighborhood,
    p_table_number,
    p_payment_method,
    p_customer_notes,
    p_items
  );
end;';

revoke all on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) from public;
grant execute on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) to anon, authenticated;

commit;
