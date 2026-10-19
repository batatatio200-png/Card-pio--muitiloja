-- Migration 009: cobrança Pix por pedido usando a conta Mercado Pago de cada loja.
-- Aplique somente depois de publicar o checkout atualizado e implantar as Edge Functions.

alter table public.orders
  add column if not exists customer_email text;

alter table public.store_payment_credentials
  add column if not exists verified_at timestamptz,
  add column if not exists verified_mp_user_id text;

-- Cada novo salvamento invalida a validação anterior. Nenhum token é retornado.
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
    (store_id, provider, public_key, access_token, verified_at, verified_mp_user_id, updated_at)
  values
    (p_store_id, ''mercado_pago'', trim(p_public_key), trim(p_access_token), null, null, now())
  on conflict (store_id) do update
  set provider = excluded.provider,
      public_key = excluded.public_key,
      access_token = excluded.access_token,
      verified_at = null,
      verified_mp_user_id = null,
      updated_at = now();

  return jsonb_build_object(''saved'', true, ''validated'', false);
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
        ''validated'', c.verified_at is not null,
        ''verified_at'', c.verified_at,
        ''public_key'', c.public_key,
        ''updated_at'', c.updated_at
      )
      from public.store_payment_credentials c
      where c.store_id = p_store_id
    ),
    jsonb_build_object(''configured'', false, ''validated'', false)
  )
end';

create table if not exists public.order_pix_payments (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  order_id uuid not null unique references public.orders(id) on delete cascade,
  provider text not null default 'mercado_pago',
  provider_payment_id text unique,
  idempotency_key uuid not null unique default gen_random_uuid(),
  status text not null default 'creating'
    check (status in ('creating','pending','approved','failed','cancelled','refunded','error')),
  amount numeric(10,2) not null check (amount > 0),
  qr_code text,
  qr_code_base64 text,
  ticket_url text,
  expires_at timestamptz,
  provider_status text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (provider = 'mercado_pago')
);

alter table public.order_pix_payments enable row level security;
revoke all on public.order_pix_payments from public, anon, authenticated;
grant select, insert, update on public.order_pix_payments to service_role;
grant select, update on public.orders to service_role;
grant select on public.stores, public.store_members to service_role;
grant select, update on public.store_payment_credentials to service_role;

create or replace function public.get_public_store_payment_options(p_store_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as 'select jsonb_build_object(
  ''pix_enabled'', exists (
    select 1
    from public.stores s
    join public.store_payment_credentials c on c.store_id = s.id
    where s.slug = lower(trim(p_store_slug))
      and s.is_published = true
      and s.approval_status = ''approved''
      and c.provider = ''mercado_pago''
      and c.verified_at is not null
  ),
  ''cash_enabled'', true,
  ''card_machine_enabled'', true
)';

revoke all on function public.get_public_store_payment_options(text) from public;
grant execute on function public.get_public_store_payment_options(text) to anon, authenticated;

create or replace function public.create_public_order_with_email(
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
  p_customer_email text,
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
  if p_customer_email is not null and length(trim(p_customer_email)) > 254 then
    raise exception ''E-mail muito longo.'';
  end if;
  if p_payment_method = ''pix'' then
    if p_customer_email is null
       or length(trim(p_customer_email)) < 5
       or position(''@'' in trim(p_customer_email)) < 2
       or position(''@'' in split_part(trim(p_customer_email), ''@'', 2)) > 0
       or position(''.'' in split_part(trim(p_customer_email), ''@'', 2)) = 0 then
      raise exception ''Informe um e-mail válido para pagar com Pix.'';
    end if;
    if not exists (
      select 1
      from public.stores s
      join public.store_payment_credentials c on c.store_id = s.id
      where s.slug = lower(trim(p_store_slug))
        and s.is_published = true
        and s.approval_status = ''approved''
        and c.provider = ''mercado_pago''
        and c.verified_at is not null
    ) then
      raise exception ''Pix não está habilitado para esta loja.'';
    end if;
  end if;

  v_result := public.create_public_order(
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

  v_order_id := (v_result->>''order_id'')::uuid;
  if v_order_id is null then
    raise exception ''Não foi possível localizar o pedido recém-criado.'';
  end if;
  if p_payment_method = ''pix'' and coalesce((v_result->>''total'')::numeric, 0) <= 0 then
    raise exception ''O total precisa ser maior que zero para pagar com Pix.'';
  end if;

  update public.orders
  set customer_email = case
        when p_payment_method <> ''pix'' or p_customer_email is null or length(trim(p_customer_email)) = 0
          then null else lower(trim(p_customer_email))
      end,
      updated_at = now()
  where id = v_order_id;

  if not found then
    raise exception ''Não foi possível salvar o e-mail do pedido.'';
  end if;
  return v_result;
end;';

revoke all on function public.create_public_order_with_email(text,text,text,text,text,text,text,text,text,text,text,jsonb) from public;
grant execute on function public.create_public_order_with_email(text,text,text,text,text,text,text,text,text,text,text,jsonb) to anon, authenticated;

-- Bloqueia chamadas diretas antigas que não passam pelas validações deste wrapper.
revoke all on function public.create_public_order(text,text,text,text,text,text,text,text,text,text,jsonb) from public, anon, authenticated;
revoke all on function public.create_public_order_before_card_machine(text,text,text,text,text,text,text,text,text,text,jsonb) from public, anon, authenticated;

create or replace function public.get_public_order_status(p_token uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as 'select jsonb_build_object(
  ''order_number'', o.order_number,
  ''store_name'', s.name,
  ''status'', o.status,
  ''fulfillment'', o.fulfillment,
  ''eta_minutes'', o.eta_minutes,
  ''created_at'', o.created_at,
  ''payment_method'', o.payment_method,
  ''payment_status'', o.payment_status,
  ''pix_qr_code'', case
    when o.payment_method = ''pix'' and o.payment_status = ''pending'' then p.qr_code else null
  end,
  ''pix_qr_code_base64'', case
    when o.payment_method = ''pix'' and o.payment_status = ''pending'' then p.qr_code_base64 else null
  end,
  ''pix_ticket_url'', case
    when o.payment_method = ''pix'' and o.payment_status = ''pending'' then p.ticket_url else null
  end,
  ''pix_expires_at'', case
    when o.payment_method = ''pix'' and o.payment_status = ''pending'' then p.expires_at else null
  end
)
from public.orders o
join public.stores s on s.id = o.store_id
left join public.order_pix_payments p on p.order_id = o.id
where o.tracking_token = p_token';

revoke all on function public.get_public_order_status(uuid) from public;
grant execute on function public.get_public_order_status(uuid) to anon, authenticated;
