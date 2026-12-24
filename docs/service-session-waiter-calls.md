# Chamar garçom pelo QR da comanda avulsa

Comandas avulsas usam o token público individual `waiter_service_sessions.public_token` em `?comanda=...`. O fluxo novo mantém esse token como credencial: toda leitura de estado e criação de chamado valida loja aprovada/publicada, atendimento habilitado, token, sessão aberta e prazo vigente. Chamados residem em tabela própria, nunca se confundem com `store_table_waiter_calls`; deduplicação única por comanda e cooldown de 30 s. Só equipe autorizada lista/baixa; o link de garçom precisa continuar válido.

O painel mostra o QR ao abrir/criar uma comanda ativa e deixa `Mostrar QR ao cliente`/detalhes acessíveis; abrir novamente e “Mostrar QR” também funcionam. QR permite acompanhar resumo existente e abrir pedido individual, além de chamar garçom.

Pedidos prontos: o ADM mostra “Liberar para o garçom” apenas para `fulfillment='table'`; a RPC `assign_ready_table_order` também exige mesa. Embora algumas rotinas de listagem já retornem registros com `service_session_id`, as RPCs de pickup/claim/handoff em `20261123230000` e `20261123230500` exigem `fulfillment='table'`. Ampliar só a atribuição criaria uma liberação que falha ao retirar/entregar, portanto isso fica fora deste PR seguro. Necessita proposta separada com ciclo completo de pedido avulso, revisão/testes.

O teste `tests/service_session_waiter_calls_full_rollback.sql` é TEST-only; não apontar para produção. A migration não deve ser aplicada em produção sem aprovação explícita de William.
