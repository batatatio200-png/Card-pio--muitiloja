-- Owner-managed regional package templates. Additive only: legacy grants stay valid,
-- and this migration does not create/activate grants or change payment state.
create table if not exists public.regional_package_templates (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 80),
  description text not null default '' check (length(description) <= 500),
  capabilities text[] not null check (
    cardinality(capabilities) > 0
    and capabilities <@ array['catalog_store']::text[]
  ),
  default_store_license_quota integer not null check (default_store_license_quota >= 0),
  note text check (note is null or length(note) <= 500),
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.regional_package_templates enable row level security;
revoke all on public.regional_package_templates from public, anon, authenticated;

alter table public.regional_master_grants
  add column if not exists package_template_id uuid references public.regional_package_templates(id) on delete restrict,
  add column if not exists package_name_snapshot text;
alter table public.regional_master_grants
  drop constraint if exists regional_master_grants_package_snapshot_pair;
alter table public.regional_master_grants
  add constraint regional_master_grants_package_snapshot_pair
  check ((package_template_id is null and package_name_snapshot is null)
      or (package_template_id is not null and package_name_snapshot is not null));

create or replace function public.owner_list_regional_package_templates()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Acesso restrito ao dono da plataforma.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',p.id,'name',p.name,'description',p.description,'capabilities',p.capabilities,
    'default_store_license_quota',p.default_store_license_quota,'note',p.note,
    'is_active',p.is_active,'created_at',p.created_at,'updated_at',p.updated_at
  ) order by p.updated_at desc),'[]'::jsonb)
  into v_result from public.regional_package_templates p;
  return v_result;
end; $$;

create or replace function public.owner_save_regional_package(
  p_package_id uuid, p_name text, p_description text, p_capabilities text[],
  p_default_store_license_quota integer, p_note text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode gerenciar pacotes.';
  end if;
  if p_name is null or length(trim(p_name)) not between 2 and 80
     or coalesce(length(p_description),0)>500 or coalesce(length(p_note),0)>500
     or p_default_store_license_quota is null or p_default_store_license_quota<0
     or p_capabilities is null or cardinality(p_capabilities)=0
     or cardinality(p_capabilities)<>(select count(distinct x) from unnest(p_capabilities) x)
     or not (p_capabilities <@ array['catalog_store']::text[]) then
    raise exception 'Dados inválidos: somente módulos já protegidos no servidor podem entrar no pacote.';
  end if;
  if p_package_id is null then
    insert into public.regional_package_templates
      (name,description,capabilities,default_store_license_quota,note,created_by,updated_by)
    values(trim(p_name),coalesce(trim(p_description),''),p_capabilities,p_default_store_license_quota,
      nullif(trim(p_note),''),auth.uid(),auth.uid()) returning id into v_id;
  else
    update public.regional_package_templates set name=trim(p_name),description=coalesce(trim(p_description),''),
      capabilities=p_capabilities,default_store_license_quota=p_default_store_license_quota,
      note=nullif(trim(p_note),''),updated_by=auth.uid(),updated_at=now()
    where id=p_package_id returning id into v_id;
    if v_id is null then raise exception 'Pacote não encontrado.'; end if;
  end if;
  return jsonb_build_object('package_id',v_id);
end; $$;

create or replace function public.owner_set_regional_package_active(p_package_id uuid,p_is_active boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode ativar ou desativar pacotes.';
  end if;
  if p_is_active is null then raise exception 'Informe se o pacote ficará ativo.'; end if;
  update public.regional_package_templates set is_active=p_is_active,updated_by=auth.uid(),updated_at=now()
    where id=p_package_id;
  if not found then raise exception 'Pacote não encontrado.'; end if;
  return jsonb_build_object('package_id',p_package_id,'is_active',p_is_active);
end; $$;

-- New RPC so the established create/update RPC signatures and behavior remain intact.
-- It snapshots the template name and capability list; later template edits do not
-- silently rewrite a client's existing grant. Geography/payment remain separate.
create or replace function public.owner_create_regional_grant_from_package(
  p_email text,p_package_id uuid,p_store_license_quota integer default null,p_note text default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user_id uuid; v_email text; v_id uuid; v_package public.regional_package_templates%rowtype; v_quota integer;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode criar uma delegação.';
  end if;
  if p_email is null or length(trim(p_email))<5 or length(trim(p_email))>320 then
    raise exception 'Informe o e-mail da conta que receberá a delegação.';
  end if;
  select * into v_package from public.regional_package_templates
    where id=p_package_id and is_active for share;
  if not found then raise exception 'Escolha um pacote ativo.'; end if;
  v_quota:=coalesce(p_store_license_quota,v_package.default_store_license_quota);
  if v_quota<0 then raise exception 'A quota precisa ser zero ou maior.'; end if;
  select u.id,lower(u.email) into v_user_id,v_email from auth.users u
    where lower(u.email)=lower(trim(p_email)) and u.email_confirmed_at is not null limit 1;
  if v_user_id is null then raise exception 'A conta ainda não existe ou não confirmou este e-mail. Nenhum convite foi enviado.'; end if;
  insert into public.regional_master_grants
    (regional_user_id,regional_email,capabilities,store_license_quota,created_by,note,package_template_id,package_name_snapshot)
  values(v_user_id,v_email,v_package.capabilities,v_quota,auth.uid(),nullif(trim(p_note),''),v_package.id,v_package.name)
  returning id into v_id;
  return jsonb_build_object('grant_id',v_id,'status','pending_payment','regional_email',v_email,
    'package_template_id',v_package.id,'package_name_snapshot',v_package.name);
end; $$;

create or replace function public.owner_assign_regional_package(
  p_grant_id uuid,p_package_id uuid,p_store_license_quota integer,p_note text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_package public.regional_package_templates%rowtype; v_used integer;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Somente o dono da plataforma pode alterar o pacote da delegação.';
  end if;
  select * into v_package from public.regional_package_templates
    where id=p_package_id and is_active for share;
  if not found then raise exception 'Escolha um pacote ativo.'; end if;
  if p_store_license_quota is null or p_store_license_quota<0 then raise exception 'Quota inválida.'; end if;
  select stores_consumed into v_used from public.regional_master_grants
    where id=p_grant_id and status<>'revoked' for update;
  if not found then raise exception 'Delegação inexistente ou revogada.'; end if;
  if p_store_license_quota<v_used then raise exception 'A quota não pode ficar abaixo das licenças já consumidas.'; end if;
  update public.regional_master_grants set package_template_id=v_package.id,
    package_name_snapshot=v_package.name,capabilities=v_package.capabilities,
    store_license_quota=p_store_license_quota,note=nullif(trim(p_note), '') where id=p_grant_id;
  return jsonb_build_object('grant_id',p_grant_id,'package_template_id',v_package.id,
    'package_name_snapshot',v_package.name,'store_license_quota',p_store_license_quota,'stores_consumed',v_used);
end; $$;

-- Same owner-only list RPC, extended with nullable template snapshot fields for legacy grants.
create or replace function public.owner_list_regional_grants()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.is_platform_admin() then
    raise exception 'Acesso restrito ao dono da plataforma.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',g.id,'email',g.regional_email,'capabilities',g.capabilities,
    'store_license_quota',g.store_license_quota,'stores_consumed',g.stores_consumed,
    'remaining',g.store_license_quota-g.stores_consumed,'status',g.status,
    'created_at',g.created_at,'payment_confirmed_at',g.payment_confirmed_at,'note',g.note,
    'package_template_id',g.package_template_id,'package_name_snapshot',g.package_name_snapshot,
    'region',case when r.grant_id is null then null else jsonb_build_object(
      'boundary_type',r.boundary_type,'center_latitude',r.center_latitude,
      'center_longitude',r.center_longitude,'radius_meters',r.radius_meters,
      'polygon_lat_lon',r.polygon_lat_lon) end
  ) order by g.created_at desc),'[]'::jsonb)
  into v_result from public.regional_master_grants g
  left join public.regional_master_regions r on r.grant_id=g.id;
  return v_result;
end; $$;

revoke all on function public.owner_list_regional_package_templates() from public,anon,authenticated;
revoke all on function public.owner_save_regional_package(uuid,text,text,text[],integer,text) from public,anon,authenticated;
revoke all on function public.owner_set_regional_package_active(uuid,boolean) from public,anon,authenticated;
revoke all on function public.owner_create_regional_grant_from_package(text,uuid,integer,text) from public,anon,authenticated;
revoke all on function public.owner_assign_regional_package(uuid,uuid,integer,text) from public,anon,authenticated;
revoke all on function public.owner_list_regional_grants() from public,anon,authenticated;
grant execute on function public.owner_list_regional_package_templates() to authenticated;
grant execute on function public.owner_save_regional_package(uuid,text,text,text[],integer,text) to authenticated;
grant execute on function public.owner_set_regional_package_active(uuid,boolean) to authenticated;
grant execute on function public.owner_create_regional_grant_from_package(text,uuid,integer,text) to authenticated;
grant execute on function public.owner_assign_regional_package(uuid,uuid,integer,text) to authenticated;
grant execute on function public.owner_list_regional_grants() to authenticated;
