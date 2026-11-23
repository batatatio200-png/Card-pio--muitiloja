-- Regional geography extension: owner may assign a radius or polygon boundary.
-- Existing regional grants without a boundary cannot create further stores until one is configured.

create table if not exists public.regional_master_regions (
  grant_id uuid primary key references public.regional_master_grants(id) on delete restrict,
  boundary_type text not null check (boundary_type in ('circle','polygon')),
  center_latitude double precision,
  center_longitude double precision,
  radius_meters integer,
  polygon_lat_lon jsonb,
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now(),
  check (
    (boundary_type='circle' and center_latitude between -90 and 90 and center_longitude between -180 and 180
      and radius_meters between 1 and 500000 and polygon_lat_lon is null)
    or
    (boundary_type='polygon' and center_latitude is null and center_longitude is null and radius_meters is null
      and jsonb_typeof(polygon_lat_lon)='array' and jsonb_array_length(polygon_lat_lon) between 3 and 100)
  )
);
alter table public.regional_master_regions enable row level security;
revoke all on public.regional_master_regions from public,anon,authenticated;

-- Keep an immutable server-side history of who changed a geographic boundary.
create table if not exists public.regional_master_region_audit (
  id bigint generated always as identity primary key,
  grant_id uuid not null references public.regional_master_grants(id) on delete restrict,
  actor_id uuid references auth.users(id),
  old_region jsonb,
  new_region jsonb not null,
  happened_at timestamptz not null default now()
);
alter table public.regional_master_region_audit enable row level security;
revoke all on public.regional_master_region_audit from public,anon,authenticated;

create or replace function public.audit_regional_region_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.regional_master_region_audit(grant_id,actor_id,old_region,new_region)
  values(new.grant_id,auth.uid(),case when tg_op='INSERT' then null else to_jsonb(old) end,to_jsonb(new));
  return new;
end; $$;
drop trigger if exists audit_regional_region_change on public.regional_master_regions;
create trigger audit_regional_region_change after insert or update on public.regional_master_regions
for each row execute function public.audit_regional_region_change();
revoke all on function public.audit_regional_region_change() from public,anon,authenticated;

create or replace function public.regional_point_inside_boundary(
  p_lat double precision,p_lon double precision,p_type text,
  p_center_lat double precision,p_center_lon double precision,p_radius_m integer,p_polygon jsonb
)
returns boolean language plpgsql immutable security definer set search_path = '' as $$
declare
  v_n integer; v_i integer; v_j integer; v_inside boolean := false;
  v_lat_i double precision; v_lon_i double precision; v_lat_j double precision; v_lon_j double precision;
  v_cross double precision; v_dlat double precision; v_dlon double precision;
  v_a double precision; v_distance double precision; v_lat1 double precision; v_lat2 double precision;
begin
  if p_lat is null or p_lon is null or p_lat not between -90 and 90 or p_lon not between -180 and 180 then return false; end if;
  if p_type='circle' then
    if p_center_lat is null or p_center_lon is null or p_radius_m is null then return false; end if;
    v_lat1 := radians(p_lat); v_lat2 := radians(p_center_lat);
    v_dlat := radians(p_center_lat-p_lat); v_dlon := radians(p_center_lon-p_lon);
    v_a := sin(v_dlat/2)^2 + cos(v_lat1)*cos(v_lat2)*sin(v_dlon/2)^2;
    v_distance := 6371000.0 * 2 * asin(sqrt(least(1.0,greatest(0.0,v_a))));
    return v_distance <= p_radius_m;
  elsif p_type='polygon' and jsonb_typeof(p_polygon)='array' then
    v_n := jsonb_array_length(p_polygon);
    if v_n < 3 or v_n > 100 then return false; end if;
    v_j := v_n-1;
    for v_i in 0..v_n-1 loop
      v_lat_i := (p_polygon -> v_i ->> 0)::double precision;
      v_lon_i := (p_polygon -> v_i ->> 1)::double precision;
      v_lat_j := (p_polygon -> v_j ->> 0)::double precision;
      v_lon_j := (p_polygon -> v_j ->> 1)::double precision;
      -- Treat points on an edge as inside (coordinates are [latitude, longitude]).
      v_cross := (p_lon-v_lon_i)*(v_lat_j-v_lat_i) - (p_lat-v_lat_i)*(v_lon_j-v_lon_i);
      if abs(v_cross) < 1e-10
        and p_lat between least(v_lat_i,v_lat_j)-1e-10 and greatest(v_lat_i,v_lat_j)+1e-10
        and p_lon between least(v_lon_i,v_lon_j)-1e-10 and greatest(v_lon_i,v_lon_j)+1e-10 then return true; end if;
      if ((v_lat_i > p_lat) <> (v_lat_j > p_lat))
        and p_lon < (v_lon_j-v_lon_i)*(p_lat-v_lat_i)/(v_lat_j-v_lat_i)+v_lon_i then
        v_inside := not v_inside;
      end if;
      v_j := v_i;
    end loop;
    return v_inside;
  end if;
  return false;
end; $$;
revoke all on function public.regional_point_inside_boundary(double precision,double precision,text,double precision,double precision,integer,jsonb) from public,anon,authenticated;

create or replace function public.owner_set_regional_region(
  p_grant_id uuid,p_boundary_type text,p_center_latitude double precision default null,
  p_center_longitude double precision default null,p_radius_meters integer default null,p_polygon_lat_lon jsonb default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_row public.regional_master_grants%rowtype; v_point jsonb; v_idx integer; v_j integer; v_next integer; v_jnext integer;
  v_lat double precision; v_lon double precision; v_lat_next double precision; v_lon_next double precision;
  v_area double precision := 0; v_n integer;
begin
  if auth.uid() is null or not public.is_platform_admin() then raise exception 'Somente o dono da plataforma pode configurar a região.'; end if;
  select * into v_row from public.regional_master_grants where id=p_grant_id for update;
  if not found or v_row.status='revoked' then raise exception 'Delegação inexistente ou revogada.'; end if;
  if p_boundary_type='circle' then
    if p_center_latitude is null or p_center_latitude not between -90 and 90
      or p_center_longitude is null or p_center_longitude not between -180 and 180
      or p_radius_meters is null or p_radius_meters not between 1 and 500000 then
      raise exception 'Centro ou raio inválido.';
    end if;
    p_polygon_lat_lon := null;
  elsif p_boundary_type='polygon' then
    if p_polygon_lat_lon is null or jsonb_typeof(p_polygon_lat_lon)<>'array'
      or jsonb_array_length(p_polygon_lat_lon) not between 3 and 100 then raise exception 'Desenhe uma área com 3 a 100 pontos.'; end if;
    for v_idx in 0..jsonb_array_length(p_polygon_lat_lon)-1 loop
      v_point := p_polygon_lat_lon -> v_idx;
      if jsonb_typeof(v_point)<>'array' or jsonb_array_length(v_point)<>2 then raise exception 'Cada ponto deve conter latitude e longitude.'; end if;
      begin v_lat := (v_point->>0)::double precision; v_lon := (v_point->>1)::double precision;
      exception when others then raise exception 'Coordenadas inválidas no ponto %.',v_idx+1; end;
      if v_lat is null or v_lon is null or v_lat not between -90 and 90 or v_lon not between -180 and 180 then raise exception 'Coordenadas fora do mapa.'; end if;
    end loop;
    -- Refuse duplicate points, zero-area and self-intersecting shapes: ambiguity
    -- in an invalid polygon could otherwise grant an unintended area.
    v_n := jsonb_array_length(p_polygon_lat_lon);
    for v_idx in 0..v_n-1 loop
      v_next := (v_idx+1) % v_n;
      v_lat := (p_polygon_lat_lon->v_idx->>0)::double precision;
      v_lon := (p_polygon_lat_lon->v_idx->>1)::double precision;
      v_lat_next := (p_polygon_lat_lon->v_next->>0)::double precision;
      v_lon_next := (p_polygon_lat_lon->v_next->>1)::double precision;
      if abs(v_lon-v_lon_next)>180 then raise exception 'A área não pode cruzar o limite internacional de longitude.'; end if;
      v_area := v_area + v_lon*v_lat_next-v_lon_next*v_lat;
      for v_j in (v_idx+1)..v_n-1 loop
        if (p_polygon_lat_lon->v_idx) = (p_polygon_lat_lon->v_j) then raise exception 'Não repita pontos no desenho.'; end if;
        v_jnext := (v_j+1) % v_n;
        if v_j <> v_next and v_jnext <> v_idx and
          pg_catalog.lseg(pg_catalog.point(v_lon,v_lat),pg_catalog.point(v_lon_next,v_lat_next)) ?#
          pg_catalog.lseg(pg_catalog.point((p_polygon_lat_lon->v_j->>1)::double precision,(p_polygon_lat_lon->v_j->>0)::double precision),
                          pg_catalog.point((p_polygon_lat_lon->v_jnext->>1)::double precision,(p_polygon_lat_lon->v_jnext->>0)::double precision))
        then raise exception 'As linhas da região não podem se cruzar.'; end if;
      end loop;
    end loop;
    if abs(v_area)<1e-12 then raise exception 'O desenho deve formar uma área válida.'; end if;
    p_center_latitude := null; p_center_longitude := null; p_radius_meters := null;
  else raise exception 'Escolha raio ou área desenhada no mapa.';
  end if;
  insert into public.regional_master_regions(grant_id,boundary_type,center_latitude,center_longitude,radius_meters,polygon_lat_lon,updated_by,updated_at)
  values(p_grant_id,p_boundary_type,p_center_latitude,p_center_longitude,p_radius_meters,p_polygon_lat_lon,auth.uid(),now())
  on conflict(grant_id) do update set boundary_type=excluded.boundary_type,center_latitude=excluded.center_latitude,
    center_longitude=excluded.center_longitude,radius_meters=excluded.radius_meters,polygon_lat_lon=excluded.polygon_lat_lon,
    updated_by=auth.uid(),updated_at=now();
  -- Do not let a boundary edit silently strand an existing delegated store outside the region.
  if exists (
    select 1 from public.regional_store_licenses l left join public.store_locations s on s.store_id=l.store_id
    where l.grant_id=p_grant_id and not public.regional_point_inside_boundary(s.latitude::double precision,s.longitude::double precision,
      p_boundary_type,p_center_latitude,p_center_longitude,p_radius_meters,p_polygon_lat_lon)
  ) then raise exception 'A região não pode excluir uma loja regional já cadastrada.'; end if;
  return jsonb_build_object('grant_id',p_grant_id,'boundary_type',p_boundary_type,'saved',true);
end; $$;
revoke all on function public.owner_set_regional_region(uuid,text,double precision,double precision,integer,jsonb) from public,anon;
grant execute on function public.owner_set_regional_region(uuid,text,double precision,double precision,integer,jsonb) to authenticated;

-- Require a boundary before a grant can be activated or reactivated.
create or replace function public.owner_activate_regional_grant(p_grant_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
  if auth.uid() is null or not public.is_platform_admin() then raise exception 'Somente o dono da plataforma pode confirmar e ativar a delegação.'; end if;
  select status into v_status from public.regional_master_grants where id=p_grant_id for update;
  if not found then raise exception 'Delegação não encontrada.'; end if;
  if v_status not in ('pending_payment','suspended') then raise exception 'Somente uma delegação pendente ou suspensa pode ser ativada.'; end if;
  if not exists(select 1 from public.regional_master_regions where grant_id=p_grant_id) then raise exception 'Defina primeiro a região autorizada desta delegação.'; end if;
  if v_status='suspended' and not exists(select 1 from public.regional_master_grants where id=p_grant_id and payment_confirmed_at is not null) then
    raise exception 'Confirmação manual de pagamento ausente.';
  end if;
  update public.regional_master_grants set status='active',
    payment_confirmed_by=case when payment_confirmed_at is null then auth.uid() else payment_confirmed_by end,
    payment_confirmed_at=coalesce(payment_confirmed_at,now()) where id=p_grant_id;
  return jsonb_build_object('grant_id',p_grant_id,'status','active');
end; $$;
revoke all on function public.owner_activate_regional_grant(uuid) from public,anon,authenticated;
grant execute on function public.owner_activate_regional_grant(uuid) to authenticated;

create or replace function public.owner_list_regional_grants()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.is_platform_admin() then raise exception 'Acesso restrito ao dono da plataforma.'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',g.id,'email',g.regional_email,'capabilities',g.capabilities,'store_license_quota',g.store_license_quota,
    'stores_consumed',g.stores_consumed,'remaining',g.store_license_quota-g.stores_consumed,'status',g.status,
    'created_at',g.created_at,'payment_confirmed_at',g.payment_confirmed_at,'note',g.note,
    'region',case when r.grant_id is null then null else jsonb_build_object('boundary_type',r.boundary_type,
      'center_latitude',r.center_latitude,'center_longitude',r.center_longitude,'radius_meters',r.radius_meters,
      'polygon_lat_lon',r.polygon_lat_lon) end
  ) order by g.created_at desc),'[]'::jsonb) into v_result
  from public.regional_master_grants g left join public.regional_master_regions r on r.grant_id=g.id;
  return v_result;
end; $$;
revoke all on function public.owner_list_regional_grants() from public,anon,authenticated;
grant execute on function public.owner_list_regional_grants() to authenticated;

create or replace function public.get_regional_master_scope()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  if auth.uid() is null then raise exception 'Entre para consultar as delegações.'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',g.id,'capabilities',g.capabilities,'store_license_quota',g.store_license_quota,
    'stores_consumed',g.stores_consumed,'remaining',g.store_license_quota-g.stores_consumed,
    'region',case when r.grant_id is null then null else jsonb_build_object('boundary_type',r.boundary_type,
      'center_latitude',r.center_latitude,'center_longitude',r.center_longitude,'radius_meters',r.radius_meters,
      'polygon_lat_lon',r.polygon_lat_lon) end
  ) order by g.created_at),'[]'::jsonb) into v_result
  from public.regional_master_grants g left join public.regional_master_regions r on r.grant_id=g.id
  where g.regional_user_id=auth.uid() and g.status='active';
  return v_result;
end; $$;
revoke all on function public.get_regional_master_scope() from public,anon;
grant execute on function public.get_regional_master_scope() to authenticated;

-- Replace the legacy no-location RPC. New regional stores must submit a point inside
-- the owner's region; owner approval remains required before publication.
drop function if exists public.regional_master_create_store(uuid,text,text,text);
create or replace function public.regional_master_create_store(
  p_grant_id uuid,p_name text,p_slug text,p_phone text,p_latitude double precision,p_longitude double precision
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_grant public.regional_master_grants%rowtype; v_region public.regional_master_regions%rowtype; v_store_id uuid;
begin
  if auth.uid() is null then raise exception 'Entre para cadastrar uma loja.'; end if;
  select * into v_grant from public.regional_master_grants where id=p_grant_id and regional_user_id=auth.uid() for update;
  if not found or v_grant.status<>'active' then raise exception 'Delegação ativa não encontrada.'; end if;
  if not ('catalog_store'=any(v_grant.capabilities)) then raise exception 'Este módulo não foi autorizado.'; end if;
  if v_grant.stores_consumed>=v_grant.store_license_quota then raise exception 'Quota de licenças-base esgotada.'; end if;
  select * into v_region from public.regional_master_regions where grant_id=v_grant.id;
  if not found then raise exception 'O dono ainda não delimitou a região desta delegação.'; end if;
  if not public.regional_point_inside_boundary(p_latitude,p_longitude,v_region.boundary_type,v_region.center_latitude,
      v_region.center_longitude,v_region.radius_meters,v_region.polygon_lat_lon) then
    raise exception 'O ponto informado fica fora da região autorizada.';
  end if;
  if coalesce(length(trim(p_name)),0)=0 or length(trim(p_name))>120 then raise exception 'Informe um nome válido para a loja.'; end if;
  if p_slug is null or coalesce(length(trim(p_slug)),0)=0 or length(trim(p_slug))>80 or trim(p_slug) ~ '[^a-z0-9-]'
     or left(trim(p_slug),1)='-' or right(trim(p_slug),1)='-' or position('--' in trim(p_slug))>0 then
    raise exception 'Use letras minúsculas, números e hífens no endereço.';
  end if;
  update public.regional_master_grants set stores_consumed=stores_consumed+1 where id=v_grant.id;
  perform set_config('app.regional_store_create',v_grant.id::text,true);
  insert into public.stores(name,slug,phone,owner_user_id,is_published,approval_status)
  values(trim(p_name),lower(trim(p_slug)),nullif(trim(p_phone),''),auth.uid(),false,'payment_pending') returning id into v_store_id;
  insert into public.regional_store_licenses(grant_id,store_id,license_kind,status)
  values(v_grant.id,v_store_id,'base_store','pending_store_approval');
  insert into public.store_locations(store_id,latitude,longitude) values(v_store_id,p_latitude,p_longitude);
  return jsonb_build_object('store_id',v_store_id,'license_status','pending_store_approval',
    'stores_consumed',v_grant.stores_consumed+1,'remaining',v_grant.store_license_quota-v_grant.stores_consumed-1);
end; $$;
revoke all on function public.regional_master_create_store(uuid,text,text,text,double precision,double precision) from public,anon;
grant execute on function public.regional_master_create_store(uuid,text,text,text,double precision,double precision) to authenticated;

create or replace function public.guard_regional_store_location()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_grant_id uuid; v_region public.regional_master_regions%rowtype;
begin
  select l.grant_id into v_grant_id from public.regional_store_licenses l where l.store_id=new.store_id;
  if not found then return new; end if;
  -- Serialize location changes with owner edits to the region boundary.
  perform 1 from public.regional_master_grants where id=v_grant_id for share;
  select * into v_region from public.regional_master_regions where grant_id=v_grant_id;
  if not found then raise exception 'Loja regional sem limite geográfico configurado.'; end if;
  if not public.regional_point_inside_boundary(new.latitude::double precision,new.longitude::double precision,
      v_region.boundary_type,v_region.center_latitude,v_region.center_longitude,v_region.radius_meters,v_region.polygon_lat_lon) then
    raise exception 'A localização da loja precisa permanecer dentro da região licenciada.';
  end if;
  return new;
end; $$;
drop trigger if exists guard_regional_store_location on public.store_locations;
create trigger guard_regional_store_location before insert or update of latitude,longitude,store_id on public.store_locations
for each row execute function public.guard_regional_store_location();
revoke all on function public.guard_regional_store_location() from public,anon,authenticated;
