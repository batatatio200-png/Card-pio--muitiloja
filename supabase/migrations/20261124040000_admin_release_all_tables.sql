create or replace function public.release_all_store_tables(p_store_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
 v_released integer;
 v_available integer;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) then
  raise exception 'Somente o ADM da loja pode liberar todas as mesas.';
 end if;
 if not exists(select 1 from public.stores s where s.id=p_store_id and s.approval_status='approved' and s.table_service_enabled) then
  raise exception 'A loja precisa estar aprovada e com atendimento por mesa ativo.';
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_store_id::text,0));
 if exists(select 1 from public.table_bill_payments b where b.store_id=p_store_id and b.status='pending') then
  raise exception 'Há uma conta aguardando conferência do ADM. Nenhuma mesa foi liberada.';
 end if;
 if exists(
  select 1 from public.store_tables t join public.orders o on o.store_id=t.store_id and o.table_id=t.id
  where t.store_id=p_store_id and t.is_active and t.status='occupied'
    and o.status<>'cancelled' and o.payment_status<>'paid'
 ) then
  raise exception 'Há pedido sem pagamento confirmado em uma ou mais mesas. Nenhuma mesa foi liberada.';
 end if;
 update public.store_tables set status='available',occupied_since=null
 where store_id=p_store_id and is_active and status='occupied';
 get diagnostics v_released=row_count;
 select count(*) into v_available from public.store_tables where store_id=p_store_id and is_active and status='available';
 return jsonb_build_object('released_count',v_released,'available_count',v_available,'all_clear',true);
end;
$$;
revoke all on function public.release_all_store_tables(uuid) from public,anon;
grant execute on function public.release_all_store_tables(uuid) to authenticated,service_role;
