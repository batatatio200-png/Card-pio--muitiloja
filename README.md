# Atualização integrada: lojistas, pedidos, mesas e pagamentos

## Arquivos

- `003_orders_tracking.sql` — cópia histórica; essa migração já foi executada e não deve ser rodada novamente.
- `004_mercadopago_credentials.sql` — credenciais individuais de Mercado Pago por loja, sem acesso direto à tabela pelo navegador.
- `005_platform_onboarding.sql` — painel mestre, abertura/fechamento de cadastros, taxa Pix de adesão paga uma única vez e aviso de pagamento informado.
- `006_card_machine.sql` — pagamento presencial na maquininha levada pelo lojista.
- `007_store_modes_tables.sql` — cada loja escolhe delivery, retirada e/ou mesa; cadastro de 1 a 20 mesas, reserva automática e liberação manual após quitar as contas.
- `admin.html`, `platform-admin.html`, `web.html`, `track.html` — painéis, cardápio e acompanhamento atualizados. O painel da loja tem impressão estreita pelo diálogo de impressão do celular.

## Atualizar sem publicar

1. Envie/substitua os arquivos do pacote na raiz do repositório GitHub. Mantenha o `config.js` existente.
2. No Supabase SQL Editor, execute em consultas separadas, uma única vez e nesta ordem: `004_mercadopago_credentials.sql`, `005_platform_onboarding.sql`, `006_card_machine.sql`, `007_store_modes_tables.sql`. **Não execute a 003 novamente.**
3. Crie sua conta de acesso em `admin.html` e confirme o e-mail, se solicitado.
4. Autorize essa conta como dono mestre no SQL Editor, substituindo pelo e-mail usado para criar o acesso:

```sql
insert into public.platform_admins (user_id)
select id from auth.users
where lower(email) = lower('SEU_EMAIL_DE_ACESSO')
on conflict do nothing;
```

5. Entre em `platform-admin.html`, configure a taxa única, sua chave Pix/titular e abra os cadastros. O pedido do lojista aparece no painel quando ele toca “Já paguei”; confira o Pix no banco antes de confirmar e liberar.
6. Após a liberação, cada lojista escolhe os modos de atendimento, configura até 20 mesas e cadastra seus próprios dados do Mercado Pago.

## Limites desta versão

- A taxa fixa da plataforma é paga uma vez, via sua chave Pix, e conferida manualmente. Não é mensalidade nem Pix dos pedidos.
- Os campos de credenciais do Mercado Pago estão preparados, mas ainda falta validar os tokens e criar a cobrança Pix por loja com confirmação automática/webhook. Não inserir Access Tokens até a integração ser construída e testada.
- O pagamento por cartão é presencial: o lojista leva a maquininha e marca o pedido como pago após a transação.
- Mesas ficam ocupadas após pedido. A ação “Liberar mesa” só funciona quando não há pedidos sem pagamento confirmado. O Pix adiantado para pedidos dependerá da integração Mercado Pago.
- A impressão gera um recibo para o diálogo de impressão do celular; Bluetooth depende do app/protocolo aceito pela impressora. O site continua sem publicação e precisa ser testado.
