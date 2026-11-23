# Garçom — etapa 1

Convite aleatório, uso único, válido por 7 dias; acesso `waiter` restrito à loja. O responsável pode desativar o acesso. O garçom vê somente pedidos por mesa (não delivery/retirada), abre mesas respeitando reservas, lança produtos por unidade e vê a comanda, pagamento e autor de cada pedido. Cada item pode ser confirmado como entregue individualmente, com registro de usuário e horário. Pedidos guardam o autor; abertura e liberação da mesa registram auditoria. Pagamento e fechamento continuam protegidos: a mesa não é liberada enquanto existir pedido não cancelado sem pagamento confirmado. Nesta etapa, produto por peso não é lançável pelo painel do garçom.

Teste rollback em TEST: convite de uso único, ocultação de pedidos delivery e roster, mesa aberta, pedido atribuído, item entregue, fechamento bloqueado sem pagamento, fechamento permitido após pagamento e auditoria. Nenhum registro operacional de produção foi criado.

O ADM e o perfil de cozinha também podem confirmar a entrega do item no próprio painel de pedidos. O garçom vê a mesma confirmação na comanda. A tabela de auditoria guarda cada confirmação, e o item mostra nome do responsável e horário. A ação de cada item não encerra o pedido nem libera a mesa.

A tela do garçom também lista produtos por peso, permite escolher em passos de 100 g e mostra o equivalente em gramas e valor estimado. O preço final é calculado e validado pela cadeia de pedido pública existente (produto ponderado: 0,1–20 kg em passos de 0,1 kg; produto por unidade: quantidade inteira). Nenhuma alteração às funções de checkout é feita nesta etapa.

Na etapa de setores, cada produto pode ser atribuído a Cozinha, Bar ou Geral. Os novos itens do pedido guardam o setor configurado no momento da compra; o ADM mostra o setor em cada linha e pode imprimir a comanda completa ou um ticket separado por setor. Produtos antigos começam como Geral, sem alterar seu setor automaticamente.
