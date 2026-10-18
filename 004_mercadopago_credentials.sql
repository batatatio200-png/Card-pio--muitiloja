-- Migration 004: credenciais Mercado Pago independentes por loja.
-- A tabela é privada; nunca exponha o Access Token no HTML/GitHub.

create table if not exists public.store_payment_credentials (
  store_id uuid primary key references public.stores(id) on delete cascade,
  provider text not null default 'mercado_pago',
  public_key text not null,
  access_token text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.store_payment_credentials enable row level security;
revoke all on public.store_payment_credentials from anon, authenticated;

alter table public.store_payment_credentials
  drop constraint if exists store_payment_credentials_provider_valid;
alter table public.store_payment_credentials
  add constraint store_payment_credentials_provider_valid
  check (provider = 'mercado_pago');
alter table public.store_payment_credentials
  drop constraint if exists store_payment_credentials_public_key_len;
alter table public.store_payment_credentials
  add constraint store_payment_credentials_public_key_len
  check (length(trim(public_key)) between 8 and 300);
alter table public.store_payment_credentials
  drop constraint if exists store_payment_credentials_access_token_len;
alter table public.store_payment_credentials
  add constraint store_payment_credentials_access_token_len
  check (length(trim(access_token)) between 20 and 1000);

create or replace function public.save_mercadopago_credentials(
  p_store_id uuid,
  p_public_key text,
  p_access_token text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as 'begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception ''Sem permissão para configurar esta loja.'';
  end if;
  if p_public_key is null or length(trim(p_public_key)) < 8 then
    raise exception ''Informe uma Public Key válida.'';
  end if;
  if p_access_token is null or length(trim(p_access_token)) < 20 then
    raise exception ''Informe o Access Token da loja.'';
  end if;

  insert into public.store_payment_credentials
    (store_id, provider, public_key, access_token, updated_at)
  values
    (p_store_id, ''mercado_pago'', trim(p_public_key), trim(p_access_token), now())
  on conflict (store_id) do update
  set provider = excluded.provider,
      public_key = excluded.public_key,
      access_token = excluded.access_token,
      updated_at = now();

  return jsonb_build_object(''saved'', true);
end;';

create or replace function public.get_mercadopago_connection_status(p_store_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as 'select case
  when auth.uid() is null or not public.is_store_admin(p_store_id)
    then null::jsonb
  else coalesce(
    (
      select jsonb_build_object(
        ''configured'', true,
        ''public_key'', c.public_key,
        ''updated_at'', c.updated_at
      )
      from public.store_payment_credentials c
      where c.store_id = p_store_id
    ),
    jsonb_build_object(''configured'', false)
  )
end';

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
