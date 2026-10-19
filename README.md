# Cardápio multi-loja — pacote de implementação Pix Mercado Pago

## Situação deste projeto

- As migrações 001–008, `PATCH_update_order_payment_status.sql` e o reparo da função `get_store_setup_payment_info` já foram aplicados neste projeto. **Não os execute novamente.** A migração `009_mercadopago_pix_orders.sql` está preparada, mas ainda não foi aplicada.
- Tio Batata continua com `payment_pending`; o teste de transferência da taxa foi cancelado. Nenhuma taxa foi reportada ou aprovada, e a loja não está liberada para um teste real de pedido.
- O QR estático/copia-e-cola testado antes é somente da taxa fixa de adesão da plataforma. Ele não é o Pix de um pedido de cliente.
- A integração de cobrança de pedidos e o webhook ainda não foram implantados nem testados com Mercado Pago, banco ou pagamento real. Não considere a integração pronta para produção.
- O repositório GitHub deve continuar privado e o `config.js` já existente deve ser preservado. Este pacote não inclui `config.js` nem segredos.

## Fluxo de segurança implementado

1. O consumidor só vê Pix se a loja estiver aprovada/publicada e suas credenciais Mercado Pago tiverem passado pela validação de servidor.
2. O consumidor informa e-mail somente quando escolhe Pix. O servidor grava o pedido e calcula o total a partir dos produtos; o navegador não envia um total confiável para cobrança.
3. A Edge Function `create-pix-payment` relê o pedido/total no Supabase, usa a credencial individual daquela loja e uma chave de idempotência persistida por pedido. O QR e o copia-e-cola retornados vêm do Mercado Pago.
4. O webhook não confia no status do corpo recebido: consulta o pagamento na API autenticada do Mercado Pago e confere pagamento, loja/conta, referência, pedido, método Pix, moeda e valor antes de atualizar o estado.
5. O Access Token e a chave `service_role` ficam apenas no servidor. Nunca os cole no chat nem os coloque em HTML, GitHub ou arquivos do pacote.
6. `validate-mp-credentials` exige a sessão autenticada de Supabase e verifica que o usuário é owner/admin da loja. O token é lido e validado no servidor via `GET /users/me`; o token não é retornado. Salvar credenciais novamente limpa a validação anterior.

## Sequência segura de implantação no projeto atual

**Não execute a migração 009 isoladamente nem antes dos arquivos e das funções estarem prontos.** Ela revoga as permissões públicas das funções antigas de criação de pedido.

1. Mantenha o site de produção fechado/não publicado. Envie os arquivos do ZIP para o repositório privado. Não substitua nem remova o `config.js` do projeto.
2. Implante as três Edge Functions a partir da pasta `supabase/functions` deste pacote:
   - `create-pix-payment`
   - `mercadopago-webhook`
   - `validate-mp-credentials`

   Pelo Supabase CLI, no projeto correto, use `supabase functions deploy NOME_DA_FUNCAO --project-ref SEU_PROJECT_REF` para cada uma (substitua o project ref pelo do seu projeto; não compartilhe chaves). Pelo Dashboard, implante os mesmos diretórios como Edge Functions.
3. Na configuração do Supabase Functions, deixe `create-pix-payment` e `mercadopago-webhook` com `verify_jwt = false`: são endpoints públicos para o checkout e notificações do Mercado Pago. O webhook valida cada pagamento consultando a API autenticada do Mercado Pago; ele não confia no corpo do aviso.
4. Deixe `validate-mp-credentials` com `verify_jwt = true`. A configuração consta em `supabase/config.toml`. A função também valida a sessão com Supabase Auth e verifica a associação owner/admin da loja.
5. Confirme que o ambiente das funções tem `SUPABASE_URL` e `SUPABASE_SERVICE_ROLE_KEY` fornecidos pelo Supabase. A chave de serviço é usada somente dentro das Edge Functions; não a defina em `config.js`, HTML, GitHub Actions sem necessidade ou no navegador. Não é necessária uma chave Mercado Pago compartilhada: cada loja grava o seu próprio Access Token no armazenamento privado do Supabase.
6. Com produção ainda fechada, aplique **uma única vez** `009_mercadopago_pix_orders.sql` no SQL Editor. Não reaplique as migrações 001–008 nem o patch no projeto atual.
7. Publique os HTML atualizados (`web.html`, `track.html`, `admin.html`) junto com os arquivos estáticos do projeto, mantendo o `config.js` original intacto. Faça isso antes de reabrir o site: a migração fecha o caminho público antigo e o checkout atualizado passa pela nova validação.
8. No painel da loja, um owner/admin salva as credenciais daquela loja e toca **Validar conta Mercado Pago**. Se salvar uma credencial nova ou alterar qualquer dado, deve validá-la novamente. Sem validação, Pix fica indisponível.
9. Só então reabra a loja quando ela estiver aprovada e publicada. Faça um teste ponta a ponta controlado com credenciais válidas da própria loja, verificando criação, QR/copia-e-cola, pagamento e atualização via webhook. Ainda não há evidência de que esse teste tenha ocorrido.

## Instalação em um projeto novo

Depois de aplicar as migrações base 001 e 002, execute uma vez na ordem:

1. `003_orders_tracking.sql`
2. `004_mercadopago_credentials.sql`
3. `005_platform_onboarding.sql`
4. `006_card_machine.sql`
5. `007_store_modes_tables.sql`
6. `008_platform_pix_qr.sql`
7. Implante as Edge Functions acima e defina as opções `verify_jwt` conforme a seção anterior.
8. `009_mercadopago_pix_orders.sql`

A 006 renomeia a função-base de criação de pedidos; execute-a apenas uma vez. `PATCH_update_order_payment_status.sql` é uma correção para instalações com a função antiga; não reaplique no projeto atual.

## Taxa de adesão, pagamentos e limites

- A taxa única de adesão da plataforma é separada dos pagamentos de pedidos. O lojista avisa que pagou e o dono confere manualmente antes de aprovar. A chave Pix da plataforma nunca é usada para cobrar pedidos.
- Tio Batata continua pendente e sem pagamento da taxa reportado/aprovado. Portanto, hoje não é possível fazer um teste real de pedido nessa loja.
- Credenciais Mercado Pago são individuais por loja. Não copie uma credencial para outra loja nem use chave compartilhada.
- Cartão na maquininha é presencial e confirmado manualmente pela loja; dinheiro também permanece disponível.
- Cada loja pode habilitar delivery, retirada e/ou atendimento por mesa. A integração de pedidos Pix ainda depende de teste controlado antes da publicação.
