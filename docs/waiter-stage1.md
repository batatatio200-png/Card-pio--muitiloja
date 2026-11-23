# Garçom — etapa 1

Convite aleatório de uso único, válido por 7 dias; acesso `waiter` restrito à loja. O responsável informa o nome do garçom ao criar o convite, e esse nome fica associado ao perfil após a ativação. O responsável também pode desativar o acesso. O garçom vê pedidos por mesa (não delivery/retirada), abre mesas respeitando reservas, lança produtos por unidade ou peso e vê comanda, pagamento e autor de cada pedido. Garçom, ADM ou cozinha podem confirmar a entrega de cada item, registrando usuário e horário, sem encerrar a comanda. A mesa não é liberada enquanto houver pedido não cancelado sem pagamento confirmado.

Teste rollback em TEST: convite de uso único, ocultação de pedidos delivery e roster, mesa aberta, pedido atribuído, item entregue, fechamento bloqueado sem pagamento, fechamento permitido após pagamento e auditoria. Nenhum registro operacional de produção foi criado.

O ADM e o perfil de cozinha também podem confirmar a entrega do item no próprio painel de pedidos. O garçom vê a mesma confirmação na comanda. A tabela de auditoria guarda cada confirmação, e o item mostra nome do responsável e horário. A ação de cada item não encerra o pedido nem libera a mesa.

A tela do garçom também lista produtos por peso, permite escolher em passos de 100 g e mostra o equivalente em gramas e valor estimado. O preço final é calculado e validado pela cadeia de pedido pública existente (produto ponderado: 0,1–20 kg em passos de 0,1 kg; produto por unidade: quantidade inteira). Nenhuma alteração às funções de checkout é feita nesta etapa.

Na etapa de setores, cada produto pode ser atribuído a Cozinha, Bar ou Geral. Os novos itens do pedido guardam o setor configurado no momento da compra; o ADM mostra o setor em cada linha e pode imprimir a comanda completa ou um ticket separado por setor. Produtos antigos começam como Geral, sem alterar seu setor automaticamente.

O responsável informa o nome do garçom ao criar o convite; o servidor o grava no convite e aplica esse nome ao perfil quando a pessoa ativa o acesso. O nome enviado pela conta que aceita o convite não substitui o nome atribuído pelo responsável.

O acesso do garçom é um link secreto individual, abre direto sem login e pode ser revogado pelo ADM. Remover acesso não apaga pedidos, autoria, entregas nem auditoria; o garçom fica listado como removido. Compartilhe o link só com a pessoa, pois quem o possuir pode operar as mesas até a revogação.

## Liberação de pedido pronto para o garçom

Para pedidos de mesa, o ADM marca o pedido como pronto e escolhe um garçom ativo da loja para liberá-lo. O pedido aparece na fila pessoal do garçom; outro garçom não pode confirmar a retirada. A fila atualiza automaticamente enquanto o painel está aberto. O responsável confirma primeiro a retirada e depois a entrega. Na entrega, o servidor marca os itens pendentes como entregues, registra o nome/hora do garçom em cada item e atualiza o pedido para entregue. A confirmação é idempotente. Não altera pedidos existentes; só novas atribuições feitas pelo ADM.

Teste rollback em TEST: visibilidade só para o garçom designado, bloqueio de outro garçom, confirmação de retirada e entrega, auditoria de itens e repetição idempotente.


### Liberação aberta para os garçons

O ADM pode escolher “Todos os garçons — quem pegar primeiro”. O pedido aparece para todos os garçons ativos. O botão “Pegar pedido” faz uma reivindicação atômica no servidor: somente o primeiro fica associado ao pedido e confirma a retirada; para os demais desaparece na próxima atualização. O garçom atribuído confirma a entrega depois. A liberação individual anterior continua disponível.
