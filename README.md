# Atualização: pedidos, status e acompanhamento

## Arquivos

- `003_orders_tracking.sql` — tabelas de pedidos/itens e funções seguras para criar pedido, consultar status e atualizar status/previsão.
- `web.html` — cardápio com checkout para delivery, retirada ou mesa; envia pedido ao banco.
- `admin.html` — painel para acompanhar pedidos e atualizar status/ETA.
- `track.html` — página pública de acompanhamento usando token do pedido.

## Aplicar em ordem

1. No Supabase SQL Editor, execute `003_orders_tracking.sql` uma única vez. Ele só acrescenta tabelas, políticas e funções; não apaga registros.
2. No repositório, substitua `web.html` e `admin.html` pelos arquivos deste pacote; adicione `track.html` e `003_orders_tracking.sql` à raiz.
3. Teste com uma loja publicada e produtos disponíveis.

## Limitações desta etapa

A função valida disponibilidade e calcula preços no banco. Delivery fee permanece zero. Pix é registrado como pendente, sem gerar cobrança; a integração do provedor e o webhook virão depois. A tela de caixa também ainda não foi conectada.
