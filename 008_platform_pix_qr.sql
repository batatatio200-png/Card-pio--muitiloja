-- Migration 008: chave/cidade Pix para gerar QR e copia-e-cola da taxa de adesão.
-- É um QR estático com valor fixo; o pagamento continua sendo conferido manualmente.

alter table public.platform_settings
  add column if not exists setup_pix_city text;

alter table public.platform_settings
  drop constraint if exists platform_settings_check;
alter table public.platform_settings
  drop constraint if exists platform_settings_pix_complete;
alter table public.platform_settings
  add constraint platform_settings_pix_complete
  check (
    setup_fee = 0 or (
      coalesce(length(trim(setup_pix_key)),0) > 0
      and coalesce(length(trim(setup_pix_recipient)),0) > 0
      and coalesce(length(trim(setup_pix_city)),0) > 0
    )
  );

create or replace function public.get_platform_settings()
returns jsonb
language sql
stable
security definer
set search_path = ''
as 'select case
  when auth.uid() is null or not public.is_platform_admin()
    then null::jsonb
  else coalesce(
    (
      select jsonb_build_object(
        ''registrations_open'', s.registrations_open,
        ''setup_fee'', s.setup_fee,
        ''setup_pix_key'', s.setup_pix_key,
        ''setup_pix_recipient'', s.setup_pix_recipient,
        ''setup_pix_city'', s.setup_pix_city
      )
      from public.platform_settings s
      where s.id = true
    ),
    ''{}''::jsonb
  )
end';

revoke all on function public.get_platform_settings() from public;
grant execute on function public.get_platform_settings() to authenticated;

create or replace function public.save_platform_settings(
  p_registrations_open boolean,
  p_setup_fee numeric,
  p_setup_pix_key text,
  p_setup_pix_recipient text,
  p_setup_pix_city text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as 'begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception ''Somente o dono da plataforma pode alterar estas configurações.'';
  end if;
  if p_setup_fee is null or p_setup_fee < 0 then
    raise exception ''Informe uma taxa válida.'';
  end if;
  if p_setup_fee > 0 and (
    coalesce(length(trim(p_setup_pix_key)),0) = 0
    or coalesce(length(trim(p_setup_pix_recipient)),0) = 0
    or coalesce(length(trim(p_setup_pix_city)),0) = 0
  ) then
    raise exception ''Informe a chave Pix, o titular e a cidade para gerar o QR Code.'';
  end if;

  update public.platform_settings
  set registrations_open = coalesce(p_registrations_open,false),
      setup_fee = p_setup_fee,
      setup_pix_key = case
        when p_setup_pix_key is null or length(trim(p_setup_pix_key)) = 0
          then null else trim(p_setup_pix_key)
      end,
      setup_pix_recipient = case
        when p_setup_pix_recipient is null or length(trim(p_setup_pix_recipient)) = 0
          then null else trim(p_setup_pix_recipient)
      end,
      setup_pix_city = case
        when p_setup_pix_city is null or length(trim(p_setup_pix_city)) = 0
          then null else trim(p_setup_pix_city)
      end,
      updated_at = now()
  where id = true;

  if not found then
    raise exception ''Configurações da plataforma não encontradas.'';
  end if;
  return true;
end;';

revoke all on function public.save_platform_settings(boolean,numeric,text,text,text) from public;
grant execute on function public.save_platform_settings(boolean,numeric,text,text,text) to authenticated;
revoke all on function public.save_platform_settings(boolean,numeric,text,text) from public, anon, authenticated;

create or replace function public.get_store_setup_payment_info(p_store_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as 'select case
  when auth.uid() is null or not exists (
    select 1 from public.store_members m
    where m.store_id = p_store_id
      and m.user_id = auth.uid()
      and m.role in (''owner'',''admin'')
  ) then null::jsonb
  else jsonb_build_object(
    ''setup_fee'', coalesce(
      (select s.setup_fee from public.platform_settings s where s.id = true), 0
    ),
    ''pix_key'', (
      select s.setup_pix_key from public.platform_settings s where s.id = true
    ),
    ''pix_recipient'', (
      select s.setup_pix_recipient from public.platform_settings s where s.id = true
    ),
    ''pix_city'', (
      select s.setup_pix_city from public.platform_settings s where s.id = true
    ),
    ''approval_status'', (
      select s.approval_status from public.stores s where s.id = p_store_id
    ),
    ''payment_status'', (
      select p.status
      from public.store_onboarding_payments p
      where p.store_id = p_store_id
      order by p.created_at desc
      limit 1
    )
  )
end';

revoke all on function public.get_store_setup_payment_info(uuid) from public;
grant execute on function public.get_store_setup_payment_info(uuid) to authenticated;
