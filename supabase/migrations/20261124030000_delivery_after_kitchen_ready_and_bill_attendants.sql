create or replace function public.waiter_guest_mark_item_delivered(p_store_slug text,p_token text,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_item public.order_items%rowtype;v_order public.orders%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Link do garçom removido ou inválido.';end if;
 select * into v_item from public.order_items where id=p_item_id and store_id=v_store.id for update;
 if not found then raise exception 'Item não encontrado.';end if;
 select * into v_order from public.orders where id=v_item.order_id and store_id=v_store.id and fulfillment='table' and status<>'cancelled' for update;
 if not found then raise exception 'Item não pertence a um pedido de mesa ativo.';end if;
 if v_item.service_status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true,'actor',v_item.delivered_by_display_name,'delivered_at',v_item.delivered_at);end if;
 if v_order.status<>'ready' then raise exception 'A cozinha ainda não marcou este pedido como pronto. Aguarde a liberação antes de confirmar a entrega.';end if;
 update public.order_items set service_status='delivered',delivered_by=null,delivered_by_display_name=v_guest.display_name,delivered_at=now() where id=p_item_id and store_id=v_store.id;
 insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,guest_waiter_id,actor_display_name) values(v_store.id,v_item.order_id,p_item_id,'delivered',null,v_guest.id,v_guest.display_name);
 return jsonb_build_object('delivered',true,'already_delivered',false,'actor',v_guest.display_name,'delivered_at',now());
end;$$;
revoke all on function public.waiter_guest_mark_item_delivered(text,text,uuid) from public;
grant execute on function public.waiter_guest_mark_item_delivered(text,text,uuid) to anon,authenticated,service_role;

create or replace function public.waiter_mark_item_delivered(p_store_id uuid,p_item_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_item public.order_items%rowtype;v_order public.orders%rowtype;v_actor_name text;
begin
 if auth.uid() is null or not exists(select 1 from public.store_members m where m.store_id=p_store_id and m.user_id=auth.uid() and m.role='waiter') then raise exception 'Acesso restrito ao garçom desta loja.';end if;
 select i.* into v_item from public.order_items i where i.id=p_item_id and i.store_id=p_store_id for update;
 if not found then raise exception 'Item não encontrado nesta loja.';end if;
 select o.* into v_order from public.orders o where o.id=v_item.order_id and o.store_id=p_store_id and o.fulfillment='table' and o.status<>'cancelled' for update;
 if not found then raise exception 'Item não pertence a um pedido ativo de mesa.';end if;
 if v_item.service_status='delivered' then return jsonb_build_object('delivered',true,'already_delivered',true,'actor',v_item.delivered_by_display_name,'delivered_at',v_item.delivered_at);end if;
 if v_order.status<>'ready' then raise exception 'A cozinha ainda não marcou este pedido como pronto. Aguarde a liberação antes de confirmar a entrega.';end if;
 select coalesce(p.display_name,au.email,'Garçom') into v_actor_name from auth.users au left join public.store_waiter_profiles p on p.store_id=p_store_id and p.user_id=au.id and p.active where au.id=auth.uid();
 update public.order_items set service_status='delivered',delivered_by=auth.uid(),delivered_by_display_name=v_actor_name,delivered_at=now() where id=p_item_id and store_id=p_store_id;
 insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,actor_display_name) values(p_store_id,v_item.order_id,p_item_id,'delivered',auth.uid(),v_actor_name);
 return jsonb_build_object('delivered',true,'already_delivered',false,'actor',v_actor_name,'delivered_at',now());
end;$$;
revoke all on function public.waiter_mark_item_delivered(uuid,uuid) from public,anon;
grant execute on function public.waiter_mark_item_delivered(uuid,uuid) to authenticated,service_role;

create or replace function public.get_pending_table_bills(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o responsável da loja pode conferir comandas.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object(
  'id',b.id,'public_token',b.public_token,'table_id',b.table_id,'table_number',t.table_number,'amount',b.amount,
  'payment_method',b.payment_method,'status',b.status,'payment_source',b.payment_source,'pix_status',b.pix_status,
  'created_by_name',b.created_by_name,'created_at',b.created_at,'order_count',cardinality(b.order_ids),
  'order_ids',to_jsonb(b.order_ids),
  'included_orders',(select coalesce(jsonb_agg(jsonb_build_object(
    'id',o.id,'order_number',o.order_number,'total',o.total,'status',o.status,'payment_status',o.payment_status,
    'served_by',coalesce(nullif(o.created_by_display_name,''),nullif(o.assigned_waiter_name,''),
       (select nullif(oi.delivered_by_display_name,'') from public.order_items oi where oi.order_id=o.id and nullif(oi.delivered_by_display_name,'') is not null order by oi.delivered_at desc limit 1),
       case when o.sales_channel='table' then 'Cliente pelo QR da mesa' else 'Atendimento da loja' end),
    'sales_channel',o.sales_channel,
    'items',(select coalesce(jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity,'unit',i.quantity_unit,'total',i.line_total) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=b.store_id)
   ) order by o.created_at,o.order_number),'[]'::jsonb) from public.orders o where o.id=any(b.order_ids) and o.store_id=b.store_id),
  'order_numbers',(select jsonb_agg(o.order_number order by o.created_at) from public.orders o where o.id=any(b.order_ids) and o.store_id=b.store_id),
  'qr_code',b.qr_code,'qr_code_base64',b.qr_code_base64,'ticket_url',b.ticket_url,'expires_at',b.expires_at
 ) order by b.created_at) from public.table_bill_payments b join public.store_tables t on t.id=b.table_id and t.store_id=b.store_id where b.store_id=p_store_id and b.status='pending'),'[]'::jsonb);
end;$$;
revoke all on function public.get_pending_table_bills(uuid) from public,anon;
grant execute on function public.get_pending_table_bills(uuid) to authenticated,service_role;
