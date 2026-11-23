-- Allow the store ADM/kitchen and waiter to confirm table item handoff; audit actor.
alter table public.order_items add column if not exists delivered_by_display_name text;
create table if not exists public.order_item_delivery_audit(
 id uuid primary key default gen_random_uuid(),store_id uuid not null references public.stores(id) on delete cascade,
 order_id uuid not null references public.orders(id) on delete cascade,
 order_item_id uuid not null references public.order_items(id) on delete cascade,
 action text not null check(action='delivered'),actor_user_id uuid not null references auth.users(id),
 actor_display_name text not null,created_at timestamptz not null default now()
);
alter table public.order_item_delivery_audit enable row level security;
revoke all on public.order_item_delivery_audit from public,anon,authenticated;

create or replace function public.mark_table_order_item_delivered(p_store_id uuid,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_item public.order_items%rowtype;v_order public.orders%rowtype;v_actor_name text;
begin
 if auth.uid() is null then raise exception 'Entre no painel antes de confirmar a entrega.'; end if;
 if not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role in ('owner','admin','kitchen','waiter')) then raise exception 'Sem permissão para confirmar a entrega nesta loja.'; end if;
 select i.* into v_item from public.order_items i where i.id=p_item_id and i.store_id=p_store_id for update;
 if not found then raise exception 'Item não encontrado nesta loja.'; end if;
 select o.* into v_order from public.orders o where o.id=v_item.order_id and o.store_id=p_store_id and o.fulfillment='table' and o.status<>'cancelled' for update;
 if not found then raise exception 'Item não pertence a um pedido ativo de mesa.'; end if;
 if v_item.service_status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true,'actor',v_item.delivered_by_display_name,'delivered_at',v_item.delivered_at); end if;
 select coalesce(p.display_name,au.email,'Equipe') into v_actor_name from auth.users au left join public.store_waiter_profiles p on p.store_id=p_store_id and p.user_id=au.id and p.active where au.id=auth.uid();
 update public.order_items set service_status='delivered',delivered_by=auth.uid(),delivered_by_display_name=v_actor_name,delivered_at=now() where id=p_item_id and store_id=p_store_id;
 insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,actor_display_name) values(p_store_id,v_item.order_id,p_item_id,'delivered',auth.uid(),v_actor_name);
 return jsonb_build_object('delivered',true,'already_delivered',false,'actor',v_actor_name,'delivered_at',now());
end; $$;

-- The waiter-facing comanda shows the same delivery actor/status as the ADM.
create or replace function public.waiter_table_orders(p_store_id uuid,p_table_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m join public.store_waiter_profiles p on p.store_id=m.store_id and p.user_id=m.user_id and p.active where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.'; end if;
 if not exists(select 1 from public.store_tables where id=p_table_id and store_id=p_store_id) then raise exception 'Mesa não encontrada.'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'created_at',o.created_at,'created_by',coalesce(o.created_by_display_name,'Pedido do cliente'),'payment_status',o.payment_status,'payment_method',o.payment_method,'status',o.status,'total',o.total,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'notes',i.notes,'service_status',i.service_status,'delivered_by_display_name',i.delivered_by_display_name,'delivered_at',i.delivered_at) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o where o.store_id=p_store_id and o.table_id=p_table_id),'[]'::jsonb);
end; $$;
revoke all on function public.mark_table_order_item_delivered(uuid,uuid) from public,anon;
grant execute on function public.mark_table_order_item_delivered(uuid,uuid) to authenticated;
