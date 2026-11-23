-- Enforce the launch boundary while salon and lodging modules are incomplete.
create or replace function public.guard_store_publication_by_business_model()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.is_published and new.business_model in ('salon','hospitality') then
    raise exception 'Este modelo de loja ainda não está liberado para publicação pública.';
  end if;
  return new;
end;
$$;

drop trigger if exists stores_guard_business_model_publication on public.stores;
create trigger stores_guard_business_model_publication
before insert or update of is_published, business_model on public.stores
for each row execute function public.guard_store_publication_by_business_model();
revoke all on function public.guard_store_publication_by_business_model() from public, anon, authenticated;

drop policy if exists categories_admin_manage on public.categories;
create policy categories_admin_manage on public.categories
for all to authenticated
using (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id=store_id and s.approval_status='approved'
    and s.business_model in ('catalog','catalog_appointments'))
)
with check (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id=store_id and s.approval_status='approved'
    and s.business_model in ('catalog','catalog_appointments'))
);

drop policy if exists products_admin_manage on public.products;
create policy products_admin_manage on public.products
for all to authenticated
using (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id=store_id and s.approval_status='approved'
    and s.business_model in ('catalog','catalog_appointments'))
)
with check (
  public.is_store_admin(store_id)
  and exists (select 1 from public.stores s where s.id=store_id and s.approval_status='approved'
    and s.business_model in ('catalog','catalog_appointments'))
);
