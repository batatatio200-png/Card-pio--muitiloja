# Garçom — etapa 1

Convite aleatório, uso único, válido por 7 dias; acesso `waiter` restrito à loja. O responsável pode desativar o acesso. O garçom vê somente pedidos por mesa (não delivery/retirada), abre mesas respeitando reservas, lança produtos por unidade e vê a comanda, pagamento e autor de cada pedido. Cada item pode ser confirmado como entregue individualmente, com registro de usuário e horário. Pedidos guardam o autor; abertura e liberação da mesa registram auditoria. Pagamento e fechamento continuam protegidos: a mesa não é liberada enquanto existir pedido não cancelado sem pagamento confirmado. Nesta etapa, produto por peso não é lançável pelo painel do garçom.

Teste rollback em TEST: convite de uso único, ocultação de pedidos delivery e roster, mesa aberta, pedido atribuído, item entregue, fechamento bloqueado sem pagamento, fechamento permitido após pagamento e auditoria. Nenhum registro operacional de produção foi criado.

O ADM e o perfil de cozinha também podem confirmar a entrega do item no próprio painel de pedidos. O garçom vê a mesma confirmação na comanda. A tabela de auditoria guarda cada confirmação, e o item mostra nome do responsável e horário. A ação de cada item não encerra o pedido nem libera a mesa.
