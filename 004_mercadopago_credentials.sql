-- Migration 004: credenciais Mercado Pago independentes por loja.
-- A tabela é privada: nenhum usuário anon/authenticated tem acesso direto.
-- As credenciais são gravadas/lidas somente por funções SECURITY DEFINER
-- que validam se o usuário é owner/admin da loja. Nunca pôr Access Token no HTML/GitHub.

create table if not exists public.store_payment_credentials (
  store_id uuid primary key references public.stores(id) on delete cascade,
  provider text not null default 'mercado_pago'
    check (provider = 'mercado_pago'),
  public_key text not null,
  access_token text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (length(trim(public_key)) between 8 and 300),
  check (length(trim(access_token)) between 20 and 1000)
);

alter table public.store_payment_credentials enable row level security;
revoke all on public.store_payment_credentials from anon, authenticated;

create or replace function public.save_mercadopago_credentials(
  p_store_id uuid,
  p_public_key text,
  p_access_token text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $save_mp_credentials$
begin
  if auth.uid() is null then
    raise exception 'Entre no painel da loja para salvar as credenciais.';
  end if;
  if nullif(trim(p_public_key),'') is null or length(trim(p_public_key)) < 8 then
    raise exception 'Informe uma Public Key válida.';
  end if;
  if nullif(trim(p_access_token),'') is null or length(trim(p_access_token)) < 20 then
    raise exception 'Informe o Access Token da conta Mercado Pago.';
  end if;
  if not exists (
    select 1 from public.store_members m
    where m.store_id = p_store_id
      and m.user_id = auth.uid()
      and m.role in ('owner','admin')
  ) then
    raise exception 'Sem permissão para configurar pagamentos nesta loja.';
  end if;

  insert into public.store_payment_credentials (
    store_id, provider, public_key, access_token, updated_at
  ) values (
    p_store_id, 'mercado_pago', trim(p_public_key), trim(p_access_token), now()
  )
  on conflict (store_id) do update
  set provider = excluded.provider,
      public_key = excluded.public_key,
      access_token = excluded.access_token,
      updated_at = now();

  return jsonb_build_object('saved', true);
end;
$save_mp_credentials$;

create or replace function public.get_mercadopago_connection_status(p_store_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $get_mp_status$
declare
  v_public_key text;
  v_updated_at timestamptz;
begin
  if auth.uid() is null or not exists (
    select 1 from public.store_members m
    where m.store_id = p_store_id
      and m.user_id = auth.uid()
      and m.role in ('owner','admin')
  ) then
    raise exception 'Sem permissão para consultar as configurações desta loja.';
  end if;

  select public_key, updated_at
  into v_public_key, v_updated_at
  from public.store_payment_credentials
  where store_id = p_store_id;

  if not found then
    return jsonb_build_object('configured', false);
  end if;

  -- O Access Token nunca é retornado ao navegador.
  return jsonb_build_object(
    'configured', true,
    'public_key', v_public_key,
    'updated_at', v_updated_at
  );
end;
$get_mp_status$;

create or replace function public.update_order_payment_status(
  p_order_id uuid,
  p_payment_status text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $update_payment$
declare
  v_store_id uuid;
begin
  if auth.uid() is null then
    raise exception 'É necessário entrar no painel.';
  end if;
  if p_payment_status is null or p_payment_status not in ('paid','failed','refunded') then
    raise exception 'Status de pagamento inválido.';
  end if;
  select store_id into v_store_id
  from public.orders where id = p_order_id;
  if v_store_id is null then
    raise exception 'Pedido não encontrado.';
  end if;
  if not exists (
    select 1 from public.store_members m
    where m.store_id = v_store_id
      and m.user_id = auth.uid()
      and m.role in ('owner','admin','cashier')
  ) then
    raise exception 'Sem permissão para atualizar o pagamento deste pedido.';
  end if;
  update public.orders
  set payment_status = p_payment_status, updated_at = now()
  where id = p_order_id;
  return true;
end;
$update_payment$;

revoke all on function public.save_mercadopago_credentials(uuid,text,text) from public;
revoke all on function public.get_mercadopago_connection_status(uuid) from public;
revoke all on function public.update_order_payment_status(uuid,text) from public;
grant execute on function public.save_mercadopago_credentials(uuid,text,text) to authenticated;
grant execute on function public.get_mercadopago_connection_status(uuid) to authenticated;
grant execute on function public.update_order_payment_status(uuid,text) to authenticated;
