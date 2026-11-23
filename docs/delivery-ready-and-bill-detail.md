# Gate de entrega e detalhes da conta no ADM

A confirmação de entrega de item por um garçom só é permitida quando a cozinha/ADM já colocou o pedido no estado `ready`. A API valida isso, não apenas o botão: um chamado direto ou tela antiga recebe erro; ao marcar pronto, a confirmação volta a ficar disponível e registra autor/hora. Pedidos cancelados permanecem bloqueados.

Na lista de comandas pendentes do ADM, cada conta agora mostra cada pedido incluído, seu total, o nome do garçom/atendente responsável (ou indicação de cliente QR), itens e subtotais. O ADM pode abrir a conta cliente em separado e continua sendo o único perfil que dá baixa como pago.

Validado em transação rollback-only na própria loja: tentou-se marcar item antes de pronto (recusado), depois de pronto (aceito); fechamento fictício da conta e inspeção do retorno do ADM mostraram order_number, served_by e items; nada foi salvo nem cobrado.
