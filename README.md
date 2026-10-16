# Cardápio MultiLoja — arquivos para GitHub

Todos os arquivos desta pasta ficam na raiz do repositório para facilitar o envio pelo celular.

- `index.html`: página inicial com atalhos.
- `web.html`: cardápio público conectado ao Supabase.
- `admin.html`: login e painel para criar loja e cadastrar produtos.
- `config.js`: URL e chave Publishable pública do Supabase. Não coloque chave Secret/service_role.
- `001_core.sql`: migração inicial já aplicada no projeto Supabase.
- `frango.jpg`, `carne.jpg`, `brocolis.jpg`, `escarola.jpg`: imagens de referência.

A versão ainda não recebe pedidos, atualiza status, controla caixa ou cobra Pix. O checkout real vem depois.

Para testar, publique os arquivos em uma hospedagem HTTPS. Crie uma conta pelo `admin.html`, confirme o e-mail se solicitado, cadastre uma loja e produtos, publique-a e abra `web.html?loja=seu-slug`.
