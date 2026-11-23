create or replace function public.waiter_guest_context(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido. Peça um novo acesso ao responsável.';end if;
 return jsonb_build_object(
 'store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug,'table_origin',(select o.origin_key from public.store_qr_origins o where o.store_id=v_store.id and o.origin_key='loja' and o.is_active limit 1)),
 'waiter',jsonb_build_object('id',v_guest.id,'name',v_guest.display_name),
 'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),
 'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type,'weight_label',p.weight_label) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end;$$;
