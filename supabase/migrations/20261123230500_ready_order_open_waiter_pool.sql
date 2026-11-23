alter table public.orders add column waiter_pool_released_at timestamptz;

create or replace function public.assign_ready_table_order(p_order_id uuid,p_guest_waiter_id uuid default null,p_user_id uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;v_name text;
begin
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or auth.uid() is null or not public.is_store_admin(v_order.store_id) then raise exception 'Pedido não encontrado ou sem permissão.';end if;
 if v_order.fulfillment<>'table' or v_order.status<>'ready' then raise exception 'Só é possível liberar um pedido de mesa marcado como pronto.';end if;
 if v_order.waiter_picked_up_at is not null then raise exception 'O garçom já confirmou a retirada; não é possível trocar a atribuição.';end if;
 if p_guest_waiter_id is null and p_user_id is null then
  update public.orders set assigned_waiter_guest_id=null,assigned_waiter_user_id=null,assigned_waiter_name=null,waiter_pool_released_at=now(),waiter_picked_up_at=null,waiter_picked_up_by_user_id=null,waiter_picked_up_by_guest_id=null,waiter_picked_up_by_name=null,waiter_handed_off_at=null,waiter_handed_off_by_user_id=null,waiter_handed_off_by_guest_id=null,waiter_handed_off_by_name=null,updated_at=now() where id=p_order_id;
  return jsonb_build_object('order_id',p_order_id,'released_to_all',true);
 end if;
 if (p_guest_waiter_id is null)=(p_user_id is null) then raise exception 'Escolha um garçom ativo ou libere para todos.';end if;
 if p_guest_waiter_id is not null then
  select display_name into v_name from public.store_guest_waiters where id=p_guest_waiter_id and store_id=v_order.store_id and revoked_at is null;
  if v_name is null then raise exception 'Link do garçom indisponível ou removido.';end if;
 else
  select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=v_order.store_id and p.user_id=p_user_id and p.active;
  if v_name is null then raise exception 'Garçom indisponível ou desativado.';end if;
 end if;
 update public.orders set assigned_waiter_guest_id=p_guest_waiter_id,assigned_waiter_user_id=p_user_id,assigned_waiter_name=v_name,waiter_pool_released_at=null,waiter_picked_up_at=null,waiter_picked_up_by_user_id=null,waiter_picked_up_by_guest_id=null,waiter_picked_up_by_name=null,waiter_handed_off_at=null,waiter_handed_off_by_user_id=null,waiter_handed_off_by_guest_id=null,waiter_handed_off_by_name=null,updated_at=now() where id=p_order_id;
 return jsonb_build_object('order_id',p_order_id,'assigned_waiter_name',v_name,'released_to_all',false);
end;$$;

create or replace function public.waiter_guest_assigned_ready_orders(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'table_number',o.table_number,'status',o.status,'created_at',o.created_at,'customer_name',o.customer_name,'total',o.total,'payment_status',o.payment_status,'assigned_waiter_name',o.assigned_waiter_name,'available_to_all',o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null,'picked_up_at',o.waiter_picked_up_at,'picked_up_by_name',o.waiter_picked_up_by_name,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)) order by o.created_at desc) from public.orders o where o.store_id=v_store.id and o.fulfillment='table' and o.status='ready' and o.waiter_handed_off_at is null and ((o.assigned_waiter_guest_id=v_guest.id) or (o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null))),'[]'::jsonb);
end;$$;

create or replace function public.waiter_assigned_ready_orders(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_name text;
begin
 if auth.uid() is null then raise exception 'Entre para consultar pedidos liberados.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'table_number',o.table_number,'status',o.status,'created_at',o.created_at,'customer_name',o.customer_name,'total',o.total,'payment_status',o.payment_status,'assigned_waiter_name',o.assigned_waiter_name,'available_to_all',o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null,'picked_up_at',o.waiter_picked_up_at,'picked_up_by_name',o.waiter_picked_up_by_name,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o where o.store_id=p_store_id and o.fulfillment='table' and o.status='ready' and o.waiter_handed_off_at is null and ((o.assigned_waiter_user_id=auth.uid()) or (o.waiter_pool_released_at is not null and o.assigned_waiter_guest_id is null and o.assigned_waiter_user_id is null))),'[]'::jsonb);
end;$$;

create or replace function public.waiter_guest_claim_ready_order(p_store_slug text,p_token text,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_order public.orders%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=v_store.id and fulfillment='table' for update;
 if not found or v_order.status<>'ready' or v_order.waiter_handed_off_at is not null then raise exception 'Pedido pronto não encontrado.';end if;
 if v_order.assigned_waiter_guest_id=v_guest.id and v_order.waiter_picked_up_at is not null then return jsonb_build_object('claimed',true,'already_claimed',true,'waiter_name',v_guest.display_name,'picked_up_at',v_order.waiter_picked_up_at);end if;
 if v_order.waiter_pool_released_at is null or v_order.assigned_waiter_guest_id is not null or v_order.assigned_waiter_user_id is not null then raise exception 'Outro garçom já pegou este pedido ou ele não está aberto para todos.';end if;
 update public.orders set assigned_waiter_guest_id=v_guest.id,assigned_waiter_user_id=null,assigned_waiter_name=v_guest.display_name,waiter_pool_released_at=null,waiter_picked_up_at=now(),waiter_picked_up_by_user_id=null,waiter_picked_up_by_guest_id=v_guest.id,waiter_picked_up_by_name=v_guest.display_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('claimed',true,'already_claimed',false,'waiter_name',v_guest.display_name,'picked_up_at',now());
end;$$;
revoke all on function public.waiter_guest_claim_ready_order(text,text,uuid) from public;
grant execute on function public.waiter_guest_claim_ready_order(text,text,uuid) to anon,authenticated,service_role;

create or replace function public.waiter_claim_ready_order(p_store_id uuid,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;v_name text;
begin
 if auth.uid() is null then raise exception 'Entre para pegar o pedido.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=p_store_id and fulfillment='table' for update;
 if not found or v_order.status<>'ready' or v_order.waiter_handed_off_at is not null then raise exception 'Pedido pronto não encontrado.';end if;
 if v_order.assigned_waiter_user_id=auth.uid() and v_order.waiter_picked_up_at is not null then return jsonb_build_object('claimed',true,'already_claimed',true,'waiter_name',v_name,'picked_up_at',v_order.waiter_picked_up_at);end if;
 if v_order.waiter_pool_released_at is null or v_order.assigned_waiter_guest_id is not null or v_order.assigned_waiter_user_id is not null then raise exception 'Outro garçom já pegou este pedido ou ele não está aberto para todos.';end if;
 update public.orders set assigned_waiter_guest_id=null,assigned_waiter_user_id=auth.uid(),assigned_waiter_name=v_name,waiter_pool_released_at=null,waiter_picked_up_at=now(),waiter_picked_up_by_user_id=auth.uid(),waiter_picked_up_by_guest_id=null,waiter_picked_up_by_name=v_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('claimed',true,'already_claimed',false,'waiter_name',v_name,'picked_up_at',now());
end;$$;
revoke all on function public.waiter_claim_ready_order(uuid,uuid) from public,anon;
grant execute on function public.waiter_claim_ready_order(uuid,uuid) to authenticated,service_role;
