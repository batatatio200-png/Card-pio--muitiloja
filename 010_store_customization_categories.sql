-- Migration 010: personalização da página por loja e leitura pública segura de categorias.
-- categories e products.category_id já existem; esta migração não os recria.

alter table public.stores
  add column if not exists description text,
  add column if not exists background_color text not null default '#100e0d',
  add column if not exists background_path text;

create or replace function public.get_public_store_categories(p_store_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as '
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        ''id'', c.id,
        ''name'', c.name,
        ''sort_order'', c.sort_order
      )
      order by c.sort_order, c.name
    ),
    ''[]''::jsonb
  )
  from public.categories c
  join public.stores s on s.id = c.store_id
  where s.slug = p_store_slug
    and s.is_published = true
    and s.approval_status = ''approved''
    and c.is_active = true
';

revoke all on function public.get_public_store_categories(text) from public;
grant execute on function public.get_public_store_categories(text) to anon, authenticated;
