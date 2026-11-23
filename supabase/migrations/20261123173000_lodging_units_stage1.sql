-- Internal lodging units only. No availability, reservations, or payment.
create table if not exists public.store_lodging_units (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id) on delete cascade,
 name text not null check (length(trim(name)) between 1 and 100),
 description text check (length(description)<=1000),
 capacity integer not null check (capacity between 1 and 50),
 nightly_price_cents integer check (nightly_price_cents is null or nightly_price_cents>=0),
 deposit_cents integer check (deposit_cents is null or deposit_cents>=0),
 is_active boolean not null default true,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(id,store_id)
);
create index if not exists store_lodging_units_store_idx on public.store_lodging_units(store_id,is_active,name);
alter table public.store_lodging_units enable row level security;
revoke all on public.store_lodging_units from public,anon,authenticated;

create or replace function public.lodging_admin_list_units(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality' and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma hospedagem aprovada.'; end if;
 return coalesce((select jsonb_agg(to_jsonb(u) order by u.name) from public.store_lodging_units u where u.store_id=p_store_id),'[]'::jsonb);
end; $$;

create or replace function public.lodging_admin_save_unit(p_store_id uuid,p_unit_id uuid,p_name text,p_description text,p_capacity integer,p_nightly_price_cents integer,p_deposit_cents integer,p_is_active boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality' and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma hospedagem aprovada.'; end if;
 if p_name is null or length(trim(p_name)) not between 1 and 100 or length(coalesce(p_description,''))>1000 or p_capacity is null or p_capacity not between 1 and 50 or p_nightly_price_cents<0 or p_deposit_cents<0 or p_is_active is null then raise exception 'Dados da unidade inválidos.'; end if;
 if p_unit_id is null then
  insert into public.store_lodging_units(store_id,name,description,capacity,nightly_price_cents,deposit_cents,is_active) values(p_store_id,trim(p_name),nullif(trim(coalesce(p_description,'')),''),p_capacity,p_nightly_price_cents,p_deposit_cents,p_is_active) returning id into v_id;
 else
  update public.store_lodging_units set name=trim(p_name),description=nullif(trim(coalesce(p_description,'')),''),capacity=p_capacity,nightly_price_cents=p_nightly_price_cents,deposit_cents=p_deposit_cents,is_active=p_is_active,updated_at=now() where id=p_unit_id and store_id=p_store_id returning id into v_id;
  if v_id is null then raise exception 'Unidade não encontrada nesta hospedagem.'; end if;
 end if;
 return v_id;
end; $$;
revoke all on function public.lodging_admin_list_units(uuid) from public,anon;
revoke all on function public.lodging_admin_save_unit(uuid,uuid,text,text,integer,integer,integer,boolean) from public,anon;
grant execute on function public.lodging_admin_list_units(uuid) to authenticated;
grant execute on function public.lodging_admin_save_unit(uuid,uuid,text,text,integer,integer,integer,boolean) to authenticated;
