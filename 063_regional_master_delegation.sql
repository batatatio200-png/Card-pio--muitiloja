-- Additive scoped Regional Master foundation. Apply only after isolated TEST review.
-- No grants/users/licenses are pre-created. Existing TV licenses remain separate.

create table if not exists public.regional_master_grants (
  id uuid primary key default gen_random_uuid(),
  regional_user_id uuid not null references auth.users(id) on delete restrict,
  regional_email text not null,
  capabilities text[] not null default '{}',
  store_license_quota integer not null check (store_license_quota >= 0),
  stores_consumed integer not null default 0 check (stores_consumed >= 0),
  status text not null default 'pending_payment'
    check (status in ('pending_payment','active','suspended','revoked')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  payment_confirmed_by uuid references auth.users(id),
  payment_confirmed_at timestamptz,
  revoked_by uuid references auth.users(id),
  revoked_at timestamptz,
  note text,
  constraint regional_master_grants_quota_not_overdrawn
    check (stores_consumed <= store_license_quota),
  constraint regional_master_grants_capabilities_allowlist
    check (capabilities <@ array['catalog_store']::text[])
);
create index if not exists regional_master_grants_user_status_idx
  on public.regional_master_grants(regional_user_id,status);
alter table public.regional_master_grants enable row level security;
revoke all on public.regional_master_grants from public, anon, authenticated;

-- Exactly one base card-menu license reservation per delegated store. This is
-- deliberately not a TV/device license and is never backfilled for old stores.
create table if not exists public.regional_store_licenses (
  id uuid primary key default gen_random_uuid(),
  grant_id uuid not null references public.regional_master_grants(id) on delete restrict,
  store_id uuid not null unique references public.stores(id) on delete cascade,
  license_kind text not null default 'base_store' check (license_kind = 'base_store'),
  status text not null default 'pending_store_approval'
    check (status in ('pending_store_approval','active','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists regional_store_licenses_grant_idx
  on public.regional_store_licenses(grant_id);
alter table public.regional_store_licenses enable row level security;
revoke all on public.regional_store_licenses from public, anon, authenticated;

create table if not exists public.regional_master_grant_audit (
  id bigint generated always as identity primary key,
  grant_id uuid not null references public.regional_master_grants(id) on delete restrict,
  actor_id uuid references auth.users(id),
  action text not null check (action in ('created','updated')),
  old_record jsonb,
  new_record jsonb not null,
  happened_at timestamptz not null default now()
);
create index if not exists regional_master_grant_audit_grant_idx
  on public.regional_master_grant_audit(grant_id,happened_at desc);
alter table public.regional_master_grant_audit enable row level security;
revoke all on public.regional_master_grant_audit from public,anon,authenticated;

create or replace function public.audit_regional_master_grant()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.regional_master_grant_audit(grant_id,actor_id,action,old_record,new_record)
  values(new.id,auth.uid(),case when tg_op='INSERT' then 'created' else 'updated' end,
    case when tg_op='INSERT' then null else to_jsonb(old) end,to_jsonb(new));
  return new;
end;
$$;
drop trigger if exists audit_regional_master_grant on public.regional_master_grants;
create trigger audit_regional_master_grant after insert or update on public.regional_master_grants
for each row execute function public.audit_regional_master_grant();
revoke all on function public.audit_regional_master_grant() from public,anon,authenticated;

create or replace function public.owner_create_regional_grant(
  p_email text,
  p_capabilities text[],
  p_store_license_quota integer,
  p_note text default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_user_id uuid; v_email text; v_id uuid;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode criar uma delegação.';
  end if;
  if p_email is null or length(trim(p_email)) < 5 or length(trim(p_email)) > 320 then
    raise exception 'Informe o e-mail da conta que receberá a delegação.';
  end if;
  if p_store_license_quota is null or p_store_license_quota < 0 then
    raise exception 'A quantidade de licenças-base precisa ser zero ou maior.';
  end if;
  if p_capabilities is null or cardinality(p_capabilities) = 0
     or cardinality(p_capabilities) <> (select count(distinct x) from unnest(p_capabilities) x)
     or not (p_capabilities <@ array['catalog_store']::text[]) then
    raise exception 'Escopo inválido. Selecione somente módulos autorizados disponíveis.';
  end if;
  select u.id, lower(u.email) into v_user_id,v_email
  from auth.users u
  where lower(u.email) = lower(trim(p_email)) and u.email_confirmed_at is not null
  limit 1;
  if v_user_id is null then
    raise exception 'A conta ainda não existe ou não confirmou este e-mail. Nenhum convite foi enviado.';
  end if;
  insert into public.regional_master_grants
    (regional_user_id,regional_email,capabilities,store_license_quota,created_by,note)
  values (v_user_id,v_email,p_capabilities,p_store_license_quota,auth.uid(),nullif(trim(p_note),''))
  returning id into v_id;
  return jsonb_build_object('grant_id',v_id,'status','pending_payment','regional_email',v_email);
end;
$$;

create or replace function public.owner_list_regional_grants()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Acesso restrito ao dono da plataforma.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',g.id,'email',g.regional_email,'capabilities',g.capabilities,
    'store_license_quota',g.store_license_quota,'stores_consumed',g.stores_consumed,
    'remaining',g.store_license_quota-g.stores_consumed,'status',g.status,
    'created_at',g.created_at,'payment_confirmed_at',g.payment_confirmed_at,
    'note',g.note
  ) order by g.created_at desc),'[]'::jsonb)
  into v_result from public.regional_master_grants g;
  return v_result;
end;
$$;

create or replace function public.owner_activate_regional_grant(p_grant_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_status text;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode confirmar e ativar a delegação.';
  end if;
  select status into v_status from public.regional_master_grants
    where id=p_grant_id for update;
  if not found then raise exception 'Delegação não encontrada.'; end if;
  if v_status not in ('pending_payment','suspended') then raise exception 'Somente uma delegação pendente ou suspensa pode ser ativada.'; end if;
  if v_status='suspended' and not exists(select 1 from public.regional_master_grants g
      where g.id=p_grant_id and g.payment_confirmed_at is not null) then
    raise exception 'Confirmação manual de pagamento ausente.';
  end if;
  update public.regional_master_grants set status='active',
    payment_confirmed_by=case when payment_confirmed_at is null then auth.uid() else payment_confirmed_by end,
    payment_confirmed_at=coalesce(payment_confirmed_at,now()) where id=p_grant_id;
  return jsonb_build_object('grant_id',p_grant_id,'status','active');
end;
$$;

create or replace function public.owner_update_regional_grant(
  p_grant_id uuid,p_capabilities text[],p_store_license_quota integer,p_note text default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_used integer;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode alterar o escopo.';
  end if;
  if p_store_license_quota is null or p_store_license_quota < 0
     or p_capabilities is null or cardinality(p_capabilities)=0
     or cardinality(p_capabilities) <> (select count(distinct x) from unnest(p_capabilities) x)
     or not (p_capabilities <@ array['catalog_store']::text[]) then
    raise exception 'Escopo ou quota inválida.';
  end if;
  select stores_consumed into v_used from public.regional_master_grants
    where id=p_grant_id and status <> 'revoked' for update;
  if not found then raise exception 'Delegação inexistente ou revogada.'; end if;
  if p_store_license_quota < v_used then raise exception 'A quota não pode ficar abaixo das licenças já consumidas.'; end if;
  update public.regional_master_grants set capabilities=p_capabilities,
    store_license_quota=p_store_license_quota,note=nullif(trim(p_note),'')
    where id=p_grant_id;
  return jsonb_build_object('grant_id',p_grant_id,'store_license_quota',p_store_license_quota,'stores_consumed',v_used);
end;
$$;

create or replace function public.owner_set_regional_grant_status(p_grant_id uuid,p_status text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_old text;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode suspender ou revogar uma delegação.';
  end if;
  if p_status not in ('suspended','revoked') then raise exception 'Ação de status inválida.'; end if;
  select status into v_old from public.regional_master_grants where id=p_grant_id for update;
  if not found then raise exception 'Delegação não encontrada.'; end if;
  if v_old='revoked' then raise exception 'Uma delegação revogada não pode ser reativada.'; end if;
  update public.regional_master_grants set status=p_status,
    revoked_by=case when p_status='revoked' then auth.uid() else revoked_by end,
    revoked_at=case when p_status='revoked' then now() else revoked_at end
    where id=p_grant_id;
  return jsonb_build_object('grant_id',p_grant_id,'status',p_status);
end;
$$;

create or replace function public.get_regional_master_scope()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_result jsonb;
begin
  if auth.uid() is null then raise exception 'Entre para consultar as delegações.'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',g.id,'capabilities',g.capabilities,'store_license_quota',g.store_license_quota,
    'stores_consumed',g.stores_consumed,'remaining',g.store_license_quota-g.stores_consumed
  ) order by g.created_at),'[]'::jsonb)
  into v_result from public.regional_master_grants g
  where g.regional_user_id=auth.uid() and g.status='active';
  return v_result;
end;
$$;

create or replace function public.regional_has_capability(
  p_grant_id uuid,p_capability text,p_store_id uuid default null
)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select 1 from public.regional_master_grants g
    where g.id=p_grant_id and g.regional_user_id=auth.uid() and g.status='active'
      and p_capability=any(g.capabilities)
      and (p_store_id is null or exists (
        select 1 from public.regional_store_licenses l
        join public.store_members m on m.store_id=l.store_id and m.user_id=auth.uid()
        where l.grant_id=g.id and l.store_id=p_store_id
      ))
  );
$$;

-- Prevent a delegated account from bypassing the quota with direct INSERT or
-- the public request_store() path. Only the owner-guarded RPC sets the local GUC.
create or replace function public.guard_regional_store_insert()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_grant uuid; v_authorized boolean;
begin
  if auth.uid() is null or public.is_platform_admin() then return new; end if;
  -- Any account that has ever been delegated stays on the controlled path,
  -- including after suspension or revocation; otherwise revoking a grant would
  -- let the same identity bypass license accounting through direct INSERT.
  if not exists (select 1 from public.regional_master_grants g
    where g.regional_user_id=auth.uid()) then
    return new;
  end if;
  begin v_grant := nullif(current_setting('app.regional_store_create',true),'')::uuid;
  exception when others then v_grant := null; end;
  select exists(select 1 from public.regional_master_grants g
    where g.id=v_grant and g.regional_user_id=auth.uid() and g.status='active'
      and 'catalog_store'=any(g.capabilities)
      and g.stores_consumed <= g.store_license_quota) into v_authorized;
  if not coalesce(v_authorized,false) then
    raise exception 'Conta com delegação regional: cadastre lojas pelo painel Regional, respeitando a quota licenciada.';
  end if;
  return new;
end;
$$;
drop trigger if exists guard_regional_store_insert on public.stores;
create trigger guard_regional_store_insert before insert on public.stores
for each row execute function public.guard_regional_store_insert();
revoke all on function public.guard_regional_store_insert() from public,anon,authenticated;

create or replace function public.regional_master_create_store(
  p_grant_id uuid,p_name text,p_slug text,p_phone text default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_grant public.regional_master_grants%rowtype; v_store_id uuid;
begin
  if auth.uid() is null then raise exception 'Entre para cadastrar uma loja.'; end if;
  select * into v_grant from public.regional_master_grants
    where id=p_grant_id and regional_user_id=auth.uid() for update;
  if not found or v_grant.status <> 'active' then raise exception 'Delegação ativa não encontrada.'; end if;
  if not ('catalog_store'=any(v_grant.capabilities)) then raise exception 'Este módulo não foi autorizado.'; end if;
  if v_grant.stores_consumed >= v_grant.store_license_quota then raise exception 'Quota de licenças-base esgotada.'; end if;
  if coalesce(length(trim(p_name)),0)=0 or length(trim(p_name))>120 then raise exception 'Informe um nome válido para a loja.'; end if;
  if p_slug is null or coalesce(length(trim(p_slug)),0)=0 or length(trim(p_slug))>80
     or trim(p_slug) ~ '[^a-z0-9-]' or left(trim(p_slug),1)='-' or right(trim(p_slug),1)='-'
     or position('--' in trim(p_slug))>0 then raise exception 'Use letras minúsculas, números e hífens no endereço.'; end if;
  update public.regional_master_grants set stores_consumed=stores_consumed+1 where id=v_grant.id;
  perform set_config('app.regional_store_create',v_grant.id::text,true);
  insert into public.stores(name,slug,phone,owner_user_id,is_published,approval_status)
  values(trim(p_name),lower(trim(p_slug)),nullif(trim(p_phone),''),auth.uid(),false,'payment_pending')
  returning id into v_store_id;
  insert into public.regional_store_licenses(grant_id,store_id,license_kind,status)
  values(v_grant.id,v_store_id,'base_store','pending_store_approval');
  return jsonb_build_object('store_id',v_store_id,'license_status','pending_store_approval',
    'stores_consumed',v_grant.stores_consumed+1,'remaining',v_grant.store_license_quota-v_grant.stores_consumed-1);
end;
$$;

create or replace function public.sync_regional_store_license_status()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.approval_status is distinct from old.approval_status then
    update public.regional_store_licenses set status=case
      when new.approval_status='approved' then 'active'
      when new.approval_status='suspended' then 'suspended'
      else 'pending_store_approval' end,updated_at=now()
    where store_id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists sync_regional_store_license_status on public.stores;
create trigger sync_regional_store_license_status after update of approval_status on public.stores
for each row execute function public.sync_regional_store_license_status();
revoke all on function public.sync_regional_store_license_status() from public,anon,authenticated;

revoke all on function public.owner_create_regional_grant(text,text[],integer,text) from public,anon,authenticated;
revoke all on function public.owner_list_regional_grants() from public,anon,authenticated;
revoke all on function public.owner_activate_regional_grant(uuid) from public,anon,authenticated;
revoke all on function public.owner_update_regional_grant(uuid,text[],integer,text) from public,anon,authenticated;
revoke all on function public.owner_set_regional_grant_status(uuid,text) from public,anon,authenticated;
revoke all on function public.get_regional_master_scope() from public,anon;
revoke all on function public.regional_has_capability(uuid,text,uuid) from public,anon;
revoke all on function public.regional_master_create_store(uuid,text,text,text) from public,anon;
grant execute on function public.owner_create_regional_grant(text,text[],integer,text) to authenticated;
grant execute on function public.owner_list_regional_grants() to authenticated;
grant execute on function public.owner_activate_regional_grant(uuid) to authenticated;
grant execute on function public.owner_update_regional_grant(uuid,text[],integer,text) to authenticated;
grant execute on function public.owner_set_regional_grant_status(uuid,text) to authenticated;
grant execute on function public.get_regional_master_scope() to authenticated;
grant execute on function public.regional_has_capability(uuid,text,uuid) to authenticated;
grant execute on function public.regional_master_create_store(uuid,text,text,text) to authenticated;
