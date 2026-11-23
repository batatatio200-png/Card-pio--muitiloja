create or replace function public.waiter_guest_mark_item_delivered(p_store_slug text,p_token text,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_item public.order_items%rowtype;v_order public.orders%rowtype;v_order_delivered boolean:=false;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 select * into v_item from public.order_items where id=p_item_id and store_id=v_store.id for update;
 if not found then raise exception 'Item não encontrado.';end if;
 select * into v_order from public.orders where id=v_item.order_id and store_id=v_store.id and fulfillment='table' and status<>'cancelled' for update;
 if not found then raise exception 'Item não pertence a um pedido de mesa ativo.';end if;
 if v_item.service_status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true,'order_delivered',v_order.status='delivered','actor',v_item.delivered_by_display_name,'delivered_at',v_item.delivered_at);end if;
 if v_order.status<>'ready' then raise exception 'A cozinha ainda não marcou este pedido como pronto. Aguarde a liberação antes de confirmar a entrega.';end if;
 update public.order_items set service_status='delivered',delivered_by=null,delivered_by_display_name=v_guest.display_name,delivered_at=now() where id=p_item_id and store_id=v_store.id;
 insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,guest_waiter_id,actor_display_name) values(v_store.id,v_item.order_id,p_item_id,'delivered',null,v_guest.id,v_guest.display_name);
 if not exists(select 1 from public.order_items where order_id=v_item.order_id and store_id=v_store.id and service_status<>'delivered') then
  update public.orders set status='delivered',waiter_handed_off_at=coalesce(waiter_handed_off_at,now()),waiter_handed_off_by_guest_id=v_guest.id,waiter_handed_off_by_user_id=null,waiter_handed_off_by_name=v_guest.display_name,updated_at=now() where id=v_item.order_id and store_id=v_store.id and status='ready';
  v_order_delivered:=found;
 end if;
 return jsonb_build_object('delivered',true,'already_delivered',false,'order_delivered',v_order_delivered,'actor',v_guest.display_name,'delivered_at',now());
end;$$;

create or replace function public.waiter_mark_item_delivered(p_store_id uuid,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_item public.order_items%rowtype;v_order public.orders%rowtype;v_actor_name text;v_order_delivered boolean:=false;
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.';end if;
 select i.* into v_item from public.order_items i where i.id=p_item_id and i.store_id=p_store_id for update;
 if not found then raise exception 'Item não encontrado nesta loja.';end if;
 select o.* into v_order from public.orders o where o.id=v_item.order_id and o.store_id=p_store_id and o.fulfillment='table' and o.status<>'cancelled' for update;
 if not found then raise exception 'Item não pertence a um pedido ativo de mesa.';end if;
 if v_item.service_status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true,'order_delivered',v_order.status='delivered','actor',v_item.delivered_by_display_name,'delivered_at',v_item.delivered_at);end if;
 if v_order.status<>'ready' then raise exception 'A cozinha ainda não marcou este pedido como pronto. Aguarde a liberação antes de confirmar a entrega.';end if;
 select coalesce(p.display_name,au.email,'Garçom') into v_actor_name from auth.users au left join public.store_waiter_profiles p on p.store_id=p_store_id and p.user_id=au.id and p.active where au.id=auth.uid();
 update public.order_items set service_status='delivered',delivered_by=auth.uid(),delivered_by_display_name=v_actor_name,delivered_at=now() where id=p_item_id and store_id=p_store_id;
 insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,actor_display_name) values(p_store_id,v_item.order_id,p_item_id,'delivered',auth.uid(),v_actor_name);
 if not exists(select 1 from public.order_items where order_id=v_item.order_id and store_id=p_store_id and service_status<>'delivered') then
  update public.orders set status='delivered',waiter_handed_off_at=coalesce(waiter_handed_off_at,now()),waiter_handed_off_by_user_id=auth.uid(),waiter_handed_off_by_guest_id=null,waiter_handed_off_by_name=v_actor_name,updated_at=now() where id=v_item.order_id and store_id=p_store_id and status='ready';
  v_order_delivered:=found;
 end if;
 return jsonb_build_object('delivered',true,'already_delivered',false,'order_delivered',v_order_delivered,'actor',v_actor_name,'delivered_at',now());
end;$$;

grant execute on function public.waiter_guest_mark_item_delivered(text,text,uuid) to anon,authenticated;
grant execute on function public.waiter_mark_item_delivered(uuid,uuid) to authenticated;
