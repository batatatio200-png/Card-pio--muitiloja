-- Date-based public inquiry for lodging; owners register externally paid reservations.
create table if not exists public.store_lodging_settings(
 store_id uuid primary key references public.stores(id) on delete cascade,
 public_listing_enabled boolean not null default false,
 updated_at timestamptz not null default now()
);
create table if not exists public.store_lodging_reservations(
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id) on delete cascade,
 unit_id uuid not null,
 check_in date not null,
 check_out date not null,
 guest_count integer not null check(guest_count between 1 and 50),
 customer_name text not null check(length(trim(customer_name)) between 1 and 120),
 customer_phone text not null check(length(trim(customer_phone)) between 8 and 30),
 customer_email text,
 payment_reference text not null check(length(trim(payment_reference)) between 1 and 160),
 status text not null default 'confirmed' check(status in ('confirmed','cancelled')),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 foreign key(unit_id,store_id) references public.store_lodging_units(id,store_id),
 check(check_out>check_in),
 unique(id,store_id)
);
create index if not exists lodging_reservations_unit_dates_idx on public.store_lodging_reservations(unit_id,check_in,check_out) where status='confirmed';
alter table public.store_lodging_settings enable row level security;
alter table public.store_lodging_reservations enable row level security;
revoke all on public.store_lodging_settings,public.store_lodging_reservations from public,anon,authenticated;

create or replace function public.lodging_admin_get_setup(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality' and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma hospedagem aprovada.'; end if;
 return jsonb_build_object('public_listing_enabled',coalesce((select public_listing_enabled from public.store_lodging_settings where store_id=p_store_id),false));
end; $$;

create or replace function public.lodging_admin_set_public_listing(p_store_id uuid,p_enabled boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality' and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma hospedagem aprovada.'; end if;
 insert into public.store_lodging_settings(store_id,public_listing_enabled,updated_at) values(p_store_id,coalesce(p_enabled,false),now()) on conflict(store_id) do update set public_listing_enabled=excluded.public_listing_enabled,updated_at=now();
 return jsonb_build_object('saved',true,'public_listing_enabled',coalesce(p_enabled,false));
end; $$;

create or replace function public.lodging_admin_list_reservations(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality' and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma hospedagem aprovada.'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'unit_id',r.unit_id,'unit_name',u.name,'check_in',r.check_in,'check_out',r.check_out,'guest_count',r.guest_count,'customer_name',r.customer_name,'customer_phone',r.customer_phone,'customer_email',r.customer_email,'payment_reference',r.payment_reference) order by r.check_in) from public.store_lodging_reservations r join public.store_lodging_units u on u.id=r.unit_id and u.store_id=r.store_id where r.store_id=p_store_id and r.status='confirmed' and r.check_out>=current_date),'[]'::jsonb);
end; $$;

create or replace function public.lodging_admin_record_paid_reservation(p_store_id uuid,p_unit_id uuid,p_check_in date,p_check_out date,p_guest_count integer,p_customer_name text,p_customer_phone text,p_customer_email text,p_payment_reference text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_unit public.store_lodging_units%rowtype;v_id uuid;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality' and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma hospedagem aprovada.'; end if;
 if p_check_in is null or p_check_out is null or p_check_in<current_date or p_check_out<=p_check_in or p_check_out-p_check_in>90 or p_check_in>current_date+365 then raise exception 'Período inválido: informe entrada futura e de 1 a 90 noites.'; end if;
 if length(trim(coalesce(p_customer_name,''))) not between 1 and 120 or length(trim(coalesce(p_customer_phone,''))) not between 8 and 30 or length(trim(coalesce(p_payment_reference,''))) not between 1 and 160 or (p_customer_email is not null and length(trim(p_customer_email))>254) then raise exception 'Dados do cliente ou referência do sinal inválidos.'; end if;
 select * into v_unit from public.store_lodging_units where id=p_unit_id and store_id=p_store_id and is_active and deposit_cents>0;
 if not found then raise exception 'A unidade precisa estar ativa e ter um sinal positivo configurado.'; end if;
 if p_guest_count not between 1 and v_unit.capacity then raise exception 'Quantidade de hóspedes superior à capacidade da unidade.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_unit_id::text,0));
 if exists(select 1 from public.store_lodging_reservations where unit_id=p_unit_id and status='confirmed' and daterange(check_in,check_out,'[)') && daterange(p_check_in,p_check_out,'[)')) then raise exception 'A unidade já está reservada em parte desse período.'; end if;
 insert into public.store_lodging_reservations(store_id,unit_id,check_in,check_out,guest_count,customer_name,customer_phone,customer_email,payment_reference,created_by)
 values(p_store_id,p_unit_id,p_check_in,p_check_out,p_guest_count,trim(p_customer_name),trim(p_customer_phone),nullif(trim(coalesce(p_customer_email,'')),''),trim(p_payment_reference),auth.uid()) returning id into v_id;
 return v_id;
end; $$;

create or replace function public.lodging_admin_cancel_reservation(p_store_id uuid,p_reservation_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model='hospitality') then raise exception 'Acesso restrito ao administrador de uma hospedagem.'; end if;
 update public.store_lodging_reservations set status='cancelled',updated_at=now() where id=p_reservation_id and store_id=p_store_id and status='confirmed';
 if not found then raise exception 'Reserva não encontrada ou já cancelada.'; end if;
 return jsonb_build_object('cancelled',true);
end; $$;

create or replace function public.lodging_public_search(p_slug text,p_check_in date,p_check_out date,p_guest_count integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_result jsonb;
begin
 select * into v_store from public.stores where slug=lower(trim(p_slug)) and approval_status='approved' and business_model='hospitality' limit 1;
 if not found then raise exception 'Hospedagem não encontrada.'; end if;
 if not exists(select 1 from public.store_lodging_settings where store_id=v_store.id and public_listing_enabled) then raise exception 'A consulta pública desta hospedagem ainda não está ativa.'; end if;
 if p_check_in is null or p_check_out is null or p_guest_count is null or p_check_in<current_date or p_check_out<=p_check_in or p_check_out-p_check_in>90 or p_check_in>current_date+365 or p_guest_count not between 1 and 50 then raise exception 'Informe datas e quantidade de hóspedes válidas.'; end if;
 select jsonb_build_object('store',jsonb_build_object('name',v_store.name,'slug',v_store.slug,'phone',v_store.phone),'check_in',p_check_in,'check_out',p_check_out,'guest_count',p_guest_count,'units',coalesce(jsonb_agg(jsonb_build_object('id',u.id,'name',u.name,'description',u.description,'capacity',u.capacity,'nightly_price_cents',u.nightly_price_cents,'deposit_cents',u.deposit_cents) order by u.name) filter(where u.id is not null),'[]'::jsonb)) into v_result
 from public.store_lodging_units u where u.store_id=v_store.id and u.is_active and u.capacity>=p_guest_count
 and not exists(select 1 from public.store_lodging_reservations r where r.unit_id=u.id and r.status='confirmed' and daterange(r.check_in,r.check_out,'[)') && daterange(p_check_in,p_check_out,'[)'));
 return v_result;
end; $$;

revoke all on function public.lodging_admin_get_setup(uuid) from public,anon;
revoke all on function public.lodging_admin_set_public_listing(uuid,boolean) from public,anon;
revoke all on function public.lodging_admin_list_reservations(uuid) from public,anon;
revoke all on function public.lodging_admin_record_paid_reservation(uuid,uuid,date,date,integer,text,text,text,text) from public,anon;
revoke all on function public.lodging_admin_cancel_reservation(uuid,uuid) from public,anon;
revoke all on function public.lodging_public_search(text,date,date,integer) from public;
grant execute on function public.lodging_admin_get_setup(uuid) to authenticated;
grant execute on function public.lodging_admin_set_public_listing(uuid,boolean) to authenticated;
grant execute on function public.lodging_admin_list_reservations(uuid) to authenticated;
grant execute on function public.lodging_admin_record_paid_reservation(uuid,uuid,date,date,integer,text,text,text,text) to authenticated;
grant execute on function public.lodging_admin_cancel_reservation(uuid,uuid) to authenticated;
grant execute on function public.lodging_public_search(text,date,date,integer) to anon,authenticated;
