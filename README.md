# Cardápio multi-loja — arquivos SQL corrigidos

## Estado deste projeto

- As migrações 001 e 002 já haviam sido aplicadas neste projeto.
- As migrações 003 a 008, `PATCH_update_order_payment_status.sql` e o reparo da função `get_store_setup_payment_info` foram aplicados em 2026-10-18. A migração 009 foi aplicada em 2026-10-19 e suas seis verificações deram `true`. A migração 010 foi aplicada em 2026-10-19. **Não execute novamente migrações já aplicadas neste projeto.**
- O campo de cidade Pix, o QR estático e o código copia-e-cola da taxa de adesão foram verificados na prévia. O pagamento não é confirmado automaticamente.
- O site de produção continua sem publicação; foram usadas prévias temporárias protegidas por senha para testes.
- Não substitua nem apague o `config.js` que já existe no repositório.

## Instalação em um projeto novo

Depois de aplicar as migrações 001 e 002 do esquema base, execute uma vez, nesta ordem:

1. `003_orders_tracking.sql`
2. `004_mercadopago_credentials.sql`
3. `005_platform_onboarding.sql`
4. `006_card_machine.sql`
5. `007_store_modes_tables.sql`
6. `008_platform_pix_qr.sql`
7. `009_mercadopago_pix_orders.sql`
8. `010_store_customization_categories.sql`
9. `011_table_cancelled_orders.sql`

A 006 renomeia a função base de criação de pedidos e cria um wrapper; execute-a apenas uma vez. `PATCH_update_order_payment_status.sql` é uma correção para instalações que ainda tenham a função antiga; não reaplique no projeto atual, onde já foi executada.

## Edge Functions Mercado Pago

- O código está em `supabase/functions/validate-mp-credentials`, `supabase/functions/create-pix-payment` e `supabase/functions/mercadopago-webhook`.
- Configure sem validação JWT somente `create-pix-payment` e `mercadopago-webhook`, conforme `supabase/config.toml`. A função de validação de credenciais exige a sessão autenticada do lojista. As cobranças e notificações são confirmadas consultando a API autenticada do Mercado Pago.
- O Access Token da loja é lido no servidor pela Edge Function. Não adicione tokens de lojas nem a chave `service_role` ao HTML ou ao GitHub.
- No projeto atual, mantenha o repositório privado e não faça lançamento para clientes ainda. As funções foram implantadas e as migrações 009 e 010 foram aplicadas. Antes do teste ponta a ponta, atualize os HTMLs na hospedagem de teste e use somente uma loja aprovada, publicada e com credenciais Mercado Pago próprias validadas.

## Acesso de dono mestre

1. Crie e confirme a conta de acesso no Supabase Auth.
2. No SQL Editor, substitua pelo e-mail usado na conta e execute:

```sql
insert into public.platform_admins (user_id)
select id from auth.users
where lower(email) = lower('SEU_EMAIL_DE_ACESSO')
on conflict do nothing;
```

A conta `batatatio200@gmail.com` foi adicionada como administradora mestre neste projeto.

## Configuração e limites desta versão

- A taxa única de adesão e os dados Pix da plataforma são configurados no painel mestre e ficam no Supabase, não no repositório. Mantenha os cadastros fechados até decidir abri-los.
- Depois da configuração, o lojista vê um QR Pix estático e um código copia-e-cola com o valor fixo da taxa de adesão, montados no navegador. O lojista pode tocar “Já paguei”, que apenas registra um aviso; o dono confere o recebimento no banco e aprova a loja manualmente. Não existe confirmação automática do pagamento.
- A chave e o valor da taxa de adesão da plataforma são separados dos pagamentos dos pedidos dos consumidores. A chave Pix da plataforma **não** é usada para cobrar pedidos.
- A configuração de credenciais Mercado Pago é individual por loja. O Access Token fica na tabela privada e é usado somente pelas Edge Functions; nunca o coloque no HTML, GitHub ou chat.
- A integração de pedidos Pix está preparada: e-mail do pagador, QR/copia-e-cola, função segura de criação de cobrança e webhook que consulta o pagamento autenticado na API do Mercado Pago antes de atualizar o pedido. As três Edge Functions estão implantadas, mas a cobrança e o webhook ainda não foram testados de ponta a ponta com uma conta Mercado Pago de loja.
- Neste projeto, a migração 009 já foi aplicada. O lojista salva as próprias credenciais e toca em “Validar conexão”; Pix só aparece após a validação e quando a loja estiver aprovada e publicada. O código da cobrança real ainda exige teste controlado antes de qualquer lançamento.
- No checkout, Pix fica oculto sem credenciais Mercado Pago da loja; dinheiro e cartão presencial continuam disponíveis. O e-mail do cliente é pedido apenas quando Pix é escolhido.
- Cartão na maquininha é presencial e confirmado manualmente pela loja.
- Cada loja pode ativar delivery, retirada e/ou mesas; o banco limita a 20 mesas. Mesas ocupadas só são liberadas manualmente quando não há pedidos sem pagamento confirmado. Pedidos cancelados não contam: cancelar o único pedido não cancelado da ocupação atual libera a mesa automaticamente (migração 011, ainda não aplicada neste projeto; mesas já ocupadas antes dela continuam com liberação manual).
- As tabelas `categories` e `products.category_id` já existiam; a migração 010 acrescenta descrição, cor e imagem de fundo por loja e a consulta pública segura de categorias. As telas atualizadas oferecem gestão de categorias, edição de produtos e filtros dinâmicos no cardápio.
- As telas de login do Painel Mestre e do Painel da Loja agora têm “Esqueci minha senha” e formulário para definir uma senha nova. O fluxo envia o link para o e-mail informado; o endereço de retorno precisa estar permitido nas configurações de redirecionamento do Supabase Auth. A recuperação por e-mail ainda precisa ser testada de ponta a ponta em uma URL estável.
- O site principal ainda não foi publicado. Teste o fluxo completo antes do lançamento. Preserve o `config.js` existente no GitHub; ele não faz parte das alterações deste pacote. As alterações atuais também não o substituem.
