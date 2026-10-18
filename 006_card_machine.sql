-- Migration 006: cartão presencial na maquininha levada pela loja.
-- Esta opção não faz cobrança online; a loja confirma manualmente após a transação.
alter table public.orders drop constraint if exists orders_payment_method_check;
alter table public.orders add constraint orders_payment_method_check
  check (payment_method in ('pix','cash','card_machine'));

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
as $order_create$
declare
  v_store public.stores%rowtype;
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty integer;
  v_subtotal numeric(10,2) := 0;
  v_order_id uuid;
  v_tracking_token uuid;
  v_order_number bigint;
begin
  if p_customer_name is null or length(trim(p_customer_name)) < 2 or length(trim(p_customer_name)) > 100 then
    raise exception 'Informe um nome válido.';
  end if;
  if p_customer_phone is null or length(regexp_replace(p_customer_phone, '[^0-9]', '', 'g')) < 8 then
    raise exception 'Informe um telefone válido.';
  end if;
  if p_fulfillment is null or p_fulfillment not in ('delivery','pickup','table') then
    raise exception 'Modo de recebimento inválido.';
  end if;
  if p_fulfillment = 'delivery' and (nullif(trim(p_address),'') is null or nullif(trim(p_neighborhood),'') is null) then
    raise exception 'Para delivery, informe endereço e bairro.';
  end if;
  if p_fulfillment = 'table' and nullif(trim(p_table_number),'') is null then
    raise exception 'Informe o número da mesa.';
  end if;
  if p_payment_method is null or p_payment_method not in ('pix','cash','card_machine') then
    raise exception 'Forma de pagamento inválida.';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'A lista de itens é inválida.';
  end if;
  if jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 20 then
    raise exception 'O pedido deve conter de 1 a 20 itens.';
  end if;

  select * into v_store
  from public.stores
  where slug = lower(trim(p_store_slug)) and is_published = true;
  if not found then
    raise exception 'Loja não encontrada ou cardápio não publicado.';
  end if;

  -- Valida cada produto e recalcula o subtotal com os preços do banco.
  for v_item in select value from jsonb_array_elements(p_items) as x(value)
  loop
    if nullif(v_item->>'product_id','') is null then
      raise exception 'Um produto do pedido não tem identificador.';
    end if;
    v_qty := (v_item->>'quantity')::integer;
    if v_qty is null or v_qty < 1 or v_qty > 20 then
      raise exception 'Quantidade inválida.';
    end if;
    select * into v_product
    from public.products
    where id = (v_item->>'product_id')::uuid
      and store_id = v_store.id
      and is_available = true;
    if not found then
      raise exception 'Um produto não está mais disponível.';
    end if;
    v_subtotal := v_subtotal + (v_product.price * v_qty);
  end loop;

  insert into public.orders (
    store_id, customer_name, customer_phone, status, payment_method,
    payment_status, fulfillment, address, address_complement, neighborhood,
    table_number, subtotal, delivery_fee, discount, total, customer_notes
  ) values (
    v_store.id, trim(p_customer_name), trim(p_customer_phone), 'new', p_payment_method,
    'pending', p_fulfillment, nullif(trim(p_address),''), nullif(trim(p_address_complement),''),
    nullif(trim(p_neighborhood),''), nullif(trim(p_table_number),''),
    v_subtotal, 0, 0, v_subtotal, nullif(trim(p_customer_notes),'')
  ) returning id, tracking_token, order_number
    into v_order_id, v_tracking_token, v_order_number;

  -- Guarda nome e preço do produto no momento do pedido.
  for v_item in select value from jsonb_array_elements(p_items) as x(value)
  loop
    v_qty := (v_item->>'quantity')::integer;
    select * into v_product
    from public.products
    where id = (v_item->>'product_id')::uuid and store_id = v_store.id;
    insert into public.order_items (
      store_id, order_id, product_id, product_name_snapshot,
      unit_price, quantity, line_total, notes
    ) values (
      v_store.id, v_order_id, v_product.id, v_product.name,
      v_product.price, v_qty, v_product.price * v_qty,
      nullif(trim(v_item->>'notes'),'')
    );
  end loop;

  return jsonb_build_object(
    'order_id', v_order_id,
    'order_number', v_order_number,
    'tracking_token', v_tracking_token,
    'total', v_subtotal,
    'payment_status', 'pending'
  );
end;
$order_create$;

