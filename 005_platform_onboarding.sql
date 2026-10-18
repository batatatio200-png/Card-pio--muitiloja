-- Migration 005: painel mestre, taxa única de adesão Pix e liberação manual de lojas.
-- Bootstrap do dono da plataforma está no README desta atualização.

create table if not exists public.platform_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.platform_admins enable row level security;
revoke all on public.platform_admins from anon, authenticated;

create table if not exists public.platform_settings (
  id boolean primary key default true check (id = true),
  registrations_open boolean not null default false,
  setup_fee numeric(10,2) not null default 0 check (setup_fee >= 0),
  setup_pix_key text,
  setup_pix_recipient text,
  updated_at timestamptz not null default now(),
  check (setup_fee = 0 or (nullif(trim(setup_pix_key),'') is not null and nullif(trim(setup_pix_recipient),'') is not null))
);
alter table public.platform_settings enable row level security;
revoke all on public.platform_settings from anon, authenticated;
insert into public.platform_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.store_onboarding_payments (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  amount numeric(10,2) not null check (amount >= 0),
  status text not null default 'reported' check (status in ('reported','confirmed','rejected')),
  reported_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create index if not exists idx_onboarding_payments_store_created
  on public.store_onboarding_payments(store_id, created_at desc);
alter table public.store_onboarding_payments enable row level security;
revoke all on public.store_onboarding_payments from anon, authenticated;

alter table public.stores
  add column if not exists approval_status text not null default 'approved';
update public.stores set approval_status = 'approved' where approval_status is null;
alter table public.stores
  add constraint stores_approval_status_check
  check (approval_status in ('payment_pending','payment_reported','approved','suspended'));

create or replace function public.is_platform_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $is_platform_admin$
  select exists (
    select 1 from public.platform_admins p
    where p.user_id = auth.uid()
  );
$is_platform_admin$;

create policy platform_admin_can_read_all_stores
on public.stores for select to authenticated
using (public.is_platform_admin());

create or replace function public.enforce_store_approval_fields()
returns trigger
language plpgsql
security definer
set search_path = ''
as $enforce_store_approval$
begin
  if tg_op = 'INSERT' and not public.is_platform_admin() then
    new.approval_status := 'payment_pending';
    new.is_published := false;
  elsif tg_op = 'UPDATE' then
    if new.approval_status is distinct from old.approval_status
       and not public.is_platform_admin() then
      raise exception 'Somente o dono da plataforma pode aprovar ou suspender lojas.';
    end if;
    if new.is_published = true and new.approval_status <> 'approved' then
      raise exception 'A loja precisa ser liberada pelo dono da plataforma antes de publicar.';
    end if;
  end if;
  return new;
end;
$enforce_store_approval$;

create trigger stores_enforce_approval
before insert or update on public.stores
for each row execute function public.enforce_store_approval_fields();

-- Enquanto a taxa estiver pendente, a loja pode acessar apenas o onboarding;
-- operações de edição de catálogo ficam bloqueadas pelo banco.
drop policy if exists categories_admin_manage on public.categories;
create policy categories_admin_manage on public.categories
for all to authenticated
using (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id = store_id and s.approval_status = 'approved')
)
with check (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id = store_id and s.approval_status = 'approved')
);

drop policy if exists products_admin_manage on public.products;
create policy products_admin_manage on public.products
for all to authenticated
using (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id = store_id and s.approval_status = 'approved')
)
with check (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id = store_id and s.approval_status = 'approved')
);

drop policy if exists promotions_admin_manage on public.promotions;
create policy promotions_admin_manage on public.promotions
for all to authenticated
using (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id = store_id and s.approval_status = 'approved')
)
with check (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id = store_id and s.approval_status = 'approved')
);

create or replace function public.request_store(
  p_name text,
  p_slug text,
  p_phone text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $request_store$
declare
  v_store_id uuid;
  v_open boolean;
  v_fee numeric(10,2);
  v_pix_key text;
  v_pix_recipient text;
begin
  if auth.uid() is null then
    raise exception 'Entre ou crie seu acesso antes de cadastrar uma loja.';
  end if;
  select registrations_open,setup_fee,setup_pix_key,setup_pix_recipient
    into v_open,v_fee,v_pix_key,v_pix_recipient
  from public.platform_settings where id = true;
  if coalesce(v_open,false) is not true then
    raise exception 'O cadastro de novas lojas está fechado no momento.';
  end if;
  if coalesce(v_fee,0) <= 0 or nullif(trim(v_pix_key),'') is null
     or nullif(trim(v_pix_recipient),'') is null then
    raise exception 'O cadastro ainda não foi configurado pelo dono da plataforma.';
  end if;
  if nullif(trim(p_name),'') is null or length(trim(p_name)) > 120 then
    raise exception 'Informe um nome válido para a loja.';
  end if;
  if nullif(trim(p_slug),'') is null or length(trim(p_slug)) > 80
     or lower(trim(p_slug)) !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
    raise exception 'Informe um endereço curto usando letras, números e hífens.';
  end if;
  insert into public.stores (
    name, slug, phone, owner_user_id, is_published, approval_status
  ) values (
    trim(p_name), lower(trim(p_slug)), nullif(trim(p_phone),''), auth.uid(), false, 'payment_pending'
  ) returning id into v_store_id;
  insert into public.store_members (store_id,user_id,role)
  values (v_store_id,auth.uid(),'owner')
  on conflict do nothing;
  return jsonb_build_object('store_id',v_store_id,'approval_status','payment_pending');
end;
$request_store$;

create or replace function public.get_store_setup_payment_info(p_store_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $get_setup_payment_info$
declare
  v_fee numeric(10,2);
  v_key text;
  v_recipient text;
  v_status text;
  v_payment_status text;
begin
  if auth.uid() is null or not exists (
    select 1 from public.store_members m
    where m.store_id = p_store_id and m.user_id = auth.uid()
      and m.role in ('owner','admin')
  ) then
    raise exception 'Sem permissão para consultar esta loja.';
  end if;
  select setup_fee, setup_pix_key, setup_pix_recipient
    into v_fee, v_key, v_recipient
  from public.platform_settings where id = true;
  select approval_status into v_status from public.stores where id = p_store_id;
  select status into v_payment_status
  from public.store_onboarding_payments
  where store_id = p_store_id
  order by created_at desc limit 1;
  return jsonb_build_object(
    'setup_fee', coalesce(v_fee,0),
    'pix_key', v_key,
    'pix_recipient', v_recipient,
    'approval_status', v_status,
    'payment_status', v_payment_status
  );
end;
$get_setup_payment_info$;

create or replace function public.report_store_setup_payment(p_store_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $report_setup_payment$
declare
  v_fee numeric(10,2);
  v_store_status text;
  v_payment_id uuid;
  v_existing_status text;
begin
  if auth.uid() is null or not exists (
    select 1 from public.store_members m
    where m.store_id = p_store_id and m.user_id = auth.uid()
      and m.role in ('owner','admin')
  ) then
    raise exception 'Sem permissão para informar pagamento desta loja.';
  end if;
  select approval_status into v_store_status
  from public.stores where id = p_store_id;
  if v_store_status is null then
    raise exception 'Loja não encontrada.';
  end if;
  if v_store_status = 'approved' then
    raise exception 'Esta loja já foi liberada.';
  end if;
  select status, id into v_existing_status, v_payment_id
  from public.store_onboarding_payments
  where store_id = p_store_id and status in ('reported','confirmed')
  order by created_at desc limit 1;
  if v_existing_status = 'reported' then
    return jsonb_build_object('reported',true,'payment_id',v_payment_id,'already_reported',true);
  end if;
  if v_existing_status = 'confirmed' then
    raise exception 'A taxa desta loja já foi confirmada.';
  end if;
  select setup_fee into v_fee from public.platform_settings where id = true;
  if coalesce(v_fee,0) <= 0 then
    raise exception 'A taxa de adesão ainda não foi configurada pelo dono da plataforma.';
  end if;
  insert into public.store_onboarding_payments(store_id,amount,status)
  values (p_store_id,v_fee,'reported') returning id into v_payment_id;
  update public.stores set approval_status = 'payment_reported' where id = p_store_id;
  return jsonb_build_object('reported',true,'payment_id',v_payment_id,'already_reported',false);
end;
$report_setup_payment$;

create or replace function public.get_platform_settings()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $get_platform_settings$
declare
  v_settings public.platform_settings%rowtype;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode acessar estas configurações.';
  end if;
  select * into v_settings from public.platform_settings where id = true;
  return jsonb_build_object(
    'registrations_open',v_settings.registrations_open,
    'setup_fee',v_settings.setup_fee,
    'setup_pix_key',v_settings.setup_pix_key,
    'setup_pix_recipient',v_settings.setup_pix_recipient
  );
end;
$get_platform_settings$;

create or replace function public.save_platform_settings(
  p_registrations_open boolean,
  p_setup_fee numeric,
  p_setup_pix_key text,
  p_setup_pix_recipient text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $save_platform_settings$
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode alterar estas configurações.';
  end if;
  if p_setup_fee is null or p_setup_fee < 0 then
    raise exception 'Informe uma taxa válida.';
  end if;
  if p_setup_fee > 0 and (
    nullif(trim(p_setup_pix_key),'') is null or nullif(trim(p_setup_pix_recipient),'') is null
  ) then
    raise exception 'Informe a chave Pix e o titular para cobrar a taxa de adesão.';
  end if;
  update public.platform_settings
  set registrations_open = coalesce(p_registrations_open,false),
      setup_fee = p_setup_fee,
      setup_pix_key = nullif(trim(p_setup_pix_key),''),
      setup_pix_recipient = nullif(trim(p_setup_pix_recipient),''),
      updated_at = now()
  where id = true;
  return true;
end;
$save_platform_settings$;

create or replace function public.get_platform_admin_queue()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $get_platform_queue$
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode ver os cadastros.';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'store_id',s.id,
      'store_name',s.name,
      'slug',s.slug,
      'approval_status',s.approval_status,
      'owner_email',u.email,
      'payment_id',p.id,
      'payment_status',p.status,
      'payment_amount',p.amount,
      'reported_at',p.reported_at
    ) order by p.reported_at desc nulls last, s.created_at desc),'[]'::jsonb)
    from public.stores s
    left join auth.users u on u.id = s.owner_user_id
    left join lateral (
      select x.id,x.status,x.amount,x.reported_at
      from public.store_onboarding_payments x
      where x.store_id = s.id
      order by x.created_at desc limit 1
    ) p on true
    where s.approval_status <> 'approved'
  );
end;
$get_platform_queue$;

create or replace function public.decide_store_setup_payment(
  p_payment_id uuid,
  p_decision text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $decide_setup_payment$
declare
  v_store_id uuid;
  v_payment_status text;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode decidir a liberação.';
  end if;
  if p_decision is null or p_decision not in ('confirmed','rejected') then
    raise exception 'Decisão inválida.';
  end if;
  select store_id,status into v_store_id,v_payment_status
  from public.store_onboarding_payments where id = p_payment_id;
  if v_store_id is null then
    raise exception 'Aviso de pagamento não encontrado.';
  end if;
  if v_payment_status <> 'reported' then
    raise exception 'Este aviso já foi processado.';
  end if;
  update public.store_onboarding_payments
  set status = p_decision, decided_at = now(), decided_by = auth.uid()
  where id = p_payment_id;
  if p_decision = 'confirmed' then
    update public.stores set approval_status = 'approved', is_published = false
    where id = v_store_id;
  else
    update public.stores set approval_status = 'payment_pending'
    where id = v_store_id;
  end if;
  return true;
end;
$decide_setup_payment$;

revoke all on function public.is_platform_admin() from public;
revoke all on function public.request_store(text,text,text) from public;
revoke all on function public.get_store_setup_payment_info(uuid) from public;
revoke all on function public.report_store_setup_payment(uuid) from public;
revoke all on function public.get_platform_settings() from public;
revoke all on function public.save_platform_settings(boolean,numeric,text,text) from public;
revoke all on function public.get_platform_admin_queue() from public;
revoke all on function public.decide_store_setup_payment(uuid,text) from public;
grant execute on function public.is_platform_admin() to authenticated;
grant execute on function public.request_store(text,text,text) to authenticated;
grant execute on function public.get_store_setup_payment_info(uuid) to authenticated;
grant execute on function public.report_store_setup_payment(uuid) to authenticated;
grant execute on function public.get_platform_settings() to authenticated;
grant execute on function public.save_platform_settings(boolean,numeric,text,text) to authenticated;
grant execute on function public.get_platform_admin_queue() to authenticated;
grant execute on function public.decide_store_setup_payment(uuid,text) to authenticated;
