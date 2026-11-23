-- Stage 1: capture each store's business model when the owner creates it.
-- This is metadata groundwork only; feature panels are enabled in follow-up stages.

alter table public.stores
  add column if not exists business_model text not null default 'catalog';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.stores'::regclass
      and conname = 'stores_business_model_check'
  ) then
    alter table public.stores
      add constraint stores_business_model_check
      check (business_model in ('catalog','catalog_appointments','salon','hospitality'));
  end if;
end $$;

create or replace function public.guard_store_business_model()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.business_model is distinct from old.business_model
     and not public.is_platform_admin() then
    raise exception 'A atuação principal não pode ser alterada pelo painel da loja.';
  end if;
  return new;
end;
$$;

drop trigger if exists stores_guard_business_model on public.stores;
create trigger stores_guard_business_model
before update of business_model on public.stores
for each row execute function public.guard_store_business_model();
revoke all on function public.guard_store_business_model() from public, anon, authenticated;

-- Preserve the old 3-argument endpoint for cached clients during rollout.
-- New clients must send the 4-argument version.
create or replace function public.request_store(
  p_name text,
  p_slug text,
  p_phone text,
  p_business_model text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_store_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Entre ou crie seu acesso antes de cadastrar uma loja.';
  end if;

  if not exists (
    select 1 from public.platform_settings p
    where p.id = true and p.registrations_open = true and p.setup_fee > 0
      and coalesce(length(trim(p.setup_pix_key)),0) > 0
      and coalesce(length(trim(p.setup_pix_recipient)),0) > 0
  ) then
    raise exception 'O cadastro ainda não está aberto ou configurado pelo dono da plataforma.';
  end if;

  if coalesce(length(trim(p_name)),0) = 0 or length(trim(p_name)) > 120 then
    raise exception 'Informe um nome válido para a loja.';
  end if;
  if p_slug is null or coalesce(length(trim(p_slug)),0) = 0 or length(trim(p_slug)) > 80
     or trim(p_slug) ~ '[^a-z0-9-]' or left(trim(p_slug),1) = '-'
     or right(trim(p_slug),1) = '-' or position('--' in trim(p_slug)) > 0 then
    raise exception 'Use letras minúsculas, números e hífens no endereço da loja.';
  end if;
  if p_business_model is null or p_business_model not in
     ('catalog','catalog_appointments','salon','hospitality') then
    raise exception 'Escolha uma atuação válida para a loja.';
  end if;

  insert into public.stores
    (name,slug,phone,owner_user_id,is_published,approval_status,business_model)
  values
    (trim(p_name),lower(trim(p_slug)),
     case when p_phone is null or length(trim(p_phone))=0 then null else trim(p_phone) end,
     auth.uid(),false,'payment_pending',p_business_model)
  returning id into v_store_id;

  insert into public.store_members(store_id,user_id,role)
  values(v_store_id,auth.uid(),'owner') on conflict do nothing;

  return jsonb_build_object('store_id',v_store_id,'approval_status','payment_pending',
    'business_model',p_business_model);
end;
$$;

revoke all on function public.request_store(text,text,text,text) from public, anon;
grant execute on function public.request_store(text,text,text,text) to authenticated;
