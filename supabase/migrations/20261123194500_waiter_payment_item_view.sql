
create or replace function public.waiter_create_table_order(p_store_id uuid,p_table_id uuid,p_items jsonb,p_notes text,p_payment_method text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_profile public.store_waiter_profiles%rowtype;v_table public.store_tables%rowtype;v_store public.stores%rowtype;v_result jsonb;v_order_id uuid;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.'; end if;
 select p.* into v_profile from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if not found then raise exception 'Garçom não autorizado nesta loja.'; end if;
 select * into v_store from public.stores where id=p_store_id and is_published and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'Loja não publicada ou sem atendimento por mesa.'; end if;
 select * into v_table from public.store_tables where id=p_table_id and store_id=p_store_id and is_active and status='occupied' and occupied_since is not null;
 if not found then raise exception 'Abra primeiro uma mesa disponível no painel do garçom.'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'Escolha de 1 a 20 produtos.'; end if;
 if p_payment_method not in ('cash','card_machine') or p_payment_method is null then raise exception 'Escolha dinheiro ou cartão presencial; Pix será pelo checkout do cliente.'; end if;
 v_result:=public.create_public_order(v_store.slug,'Mesa '||v_table.table_number||' — '||v_profile.display_name,v_profile.phone,'table'::text,null::text,null::text,null::text,v_table.table_number::text,p_payment_method,left('Pedido lançado pelo garçom '||v_profile.display_name||case when nullif(trim(coalesce(p_notes,'')),'') is null then '' else ': '||trim(p_notes) end,500),p_items);
 v_order_id:=(v_result->>'order_id')::uuid;
 update public.orders set created_by_user_id=auth.uid(),created_by_display_name=v_profile.display_name,table_id=p_table_id where id=v_order_id and store_id=p_store_id;
 if not found then raise exception 'Pedido criado sem registrar a autoria; operação cancelada.'; end if;
 return v_result||jsonb_build_object('table_number',v_table.table_number,'created_by',v_profile.display_name);
end; $$;

create or replace function public.waiter_table_orders(p_store_id uuid,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m join public.store_waiter_profiles p on p.store_id=m.store_id and p.user_id=m.user_id and p.active where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.'; end if;
 if not exists(select 1 from public.store_tables where id=p_table_id and store_id=p_store_id) then raise exception 'Mesa não encontrada.'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'created_at',o.created_at,'created_by',coalesce(o.created_by_display_name,'Pedido do cliente'),'payment_status',o.payment_status,'payment_method',o.payment_method,'status',o.status,'total',o.total,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'notes',i.notes,'service_status',i.service_status) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o where o.store_id=p_store_id and o.table_id=p_table_id),'[]'::jsonb);
end; $$;

revoke all on function public.waiter_create_table_order(uuid,uuid,jsonb,text,text) from public,anon;
grant execute on function public.waiter_create_table_order(uuid,uuid,jsonb,text,text) to authenticated;
