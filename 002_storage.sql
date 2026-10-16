-- Migration 002: armazenamento público de logo e banner das lojas.
-- Use somente para imagens públicas da marca; não envie documentos ou dados privados.
-- O upload fica limitado a PNG/JPG/WEBP de até 5 MB.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'store-assets',
  'store-assets',
  true,
  5242880,
  array['image/png','image/jpeg','image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- As imagens deste bucket são públicas para aparecer nos cardápios.
create policy store_assets_public_read
on storage.objects for select to anon, authenticated
using (bucket_id = 'store-assets');

-- Cada loja só pode enviar, substituir ou apagar arquivos na pasta do seu próprio UUID.
-- O caminho criado pelo painel começa por <store_id>/, por exemplo <uuid>/logo-123.png.
create policy store_assets_admin_insert
on storage.objects for insert to authenticated
with check (
  bucket_id = 'store-assets'
  and public.is_store_admin((storage.foldername(name))[1]::uuid)
);

create policy store_assets_admin_update
on storage.objects for update to authenticated
using (
  bucket_id = 'store-assets'
  and public.is_store_admin((storage.foldername(name))[1]::uuid)
)
with check (
  bucket_id = 'store-assets'
  and public.is_store_admin((storage.foldername(name))[1]::uuid)
);

create policy store_assets_admin_delete
on storage.objects for delete to authenticated
using (
  bucket_id = 'store-assets'
  and public.is_store_admin((storage.foldername(name))[1]::uuid)
);
