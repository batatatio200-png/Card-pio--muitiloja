# Cardápio multi-loja — arquivos SQL corrigidos

## Estado deste projeto

- As migrações 001 e 002 já haviam sido aplicadas neste projeto.
- As migrações 003 a 007 e `PATCH_update_order_payment_status.sql` foram aplicadas e verificadas no Supabase em 2026-10-18. **Não as execute novamente neste projeto.**
- Para este projeto existente, a única migração nova necessária para o QR Pix/cidade da taxa de adesão é `008_platform_pix_qr.sql`. Aplique-a uma vez no Supabase; ela ainda precisa ser aplicada.
- Este README e os arquivos SQL foram alinhados às versões que passaram no SQL Editor. O site continua sem publicação.
- Não substitua nem apague o `config.js` que já existe no repositório.

## Instalação em um projeto novo

Depois de aplicar as migrações 001 e 002 do esquema base, execute uma vez, nesta ordem:

1. `003_orders_tracking.sql`
2. `004_mercadopago_credentials.sql`
3. `005_platform_onboarding.sql`
4. `006_card_machine.sql`
5. `007_store_modes_tables.sql`
6. `008_platform_pix_qr.sql`

A 006 renomeia a função base de criação de pedidos e cria um wrapper; execute-a apenas uma vez. `PATCH_update_order_payment_status.sql` é uma correção para instalações que ainda tenham a função antiga; não reaplique no projeto atual, onde já foi executada.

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

- A taxa única de adesão permanece em 0 e os cadastros fechados até o dono configurar no painel mestre o valor fixo, a chave Pix aleatória da plataforma, o nome do titular e a cidade. Não há valor, chave, titular nem cidade predefinidos neste pacote.
- Depois da configuração, o lojista vê um QR Pix estático e um código copia-e-cola com o valor fixo da taxa de adesão, montados no navegador. O lojista pode tocar “Já paguei”, que apenas registra um aviso; o dono confere o recebimento no banco e aprova a loja manualmente. Não existe confirmação automática do pagamento.
- A chave e o valor da taxa de adesão da plataforma são separados dos pagamentos dos pedidos dos consumidores. A chave Pix da plataforma **não** é usada para cobrar pedidos.
- A configuração de credenciais Mercado Pago é individual por loja e a tabela nunca retorna o Access Token ao navegador. **A cobrança Pix real dos consumidores e a confirmação automática/webhook ainda não estão implementadas.** Até essa integração estar pronta e testada, não exiba Pix como método efetivo de pagamento do pedido.
- No checkout dos pedidos, a regra solicitada é: mostrar o total antes da escolha; oferecer Pix somente quando a loja tiver configurado e validado a própria conta Mercado Pago; caso contrário, oferecer dinheiro e cartão presencial na maquininha. Essa lógica de interface e a cobrança Pix ainda precisam ser implementadas e testadas.
- Cartão na maquininha é presencial e confirmado manualmente pela loja.
- Cada loja pode ativar delivery, retirada e/ou mesas; o banco limita a 20 mesas. Mesas ocupadas só são liberadas manualmente quando não há pedidos sem pagamento confirmado.
- A tela atual não tem “Esqueci a senha”; incluir e testar recuperação por e-mail antes da publicação.
- O site ainda não foi publicado. Teste o fluxo completo antes de publicar. Preserve o `config.js` existente no GitHub; ele não faz parte das alterações deste pacote.
