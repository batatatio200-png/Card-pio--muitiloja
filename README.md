# Atualização do painel: identidade visual por loja

Este pacote atualiza o `admin.html` para permitir que cada loja edite o nome, telefone comercial, logo principal, banner e promoção. O logo/banner enviado será armazenado no Supabase Storage, sob a pasta UUID da loja.

## Arquivos deste pacote

- `admin.html` — substitui o arquivo atual de mesmo nome no repositório.
- `002_storage.sql` — cria a bucket pública `store-assets` e políticas para cada loja gravar apenas na própria pasta.
- `README.md` — estas instruções.

## Aplicar em ordem

1. No Supabase SQL Editor, execute `002_storage.sql` uma única vez. A bucket é pública porque os arquivos são logos/banners para cardápios; não envie dados privados nela.
2. No GitHub, envie o novo `admin.html` e `002_storage.sql` para a raiz do repositório, confirmando a substituição de `admin.html`.
3. Quando o site estiver hospedado, entre pelo painel e teste alterar o nome e enviar logo/banner.

As imagens aceitas são PNG, JPG ou WEBP até 5 MB. O checkout e Pix continuam pendentes.
