# Balcão, estoque e vendas por canal

O ADM/dono/caixa usa a tela Balcão (PDV), escolhe produtos, quantidades, vê o total e seleciona dinheiro, cartão na maquininha ou Pix recebido no caixa/maquininha. O botão Finalizar exige confirmação, cria uma venda paga, salva quem a operou e atualiza o relatório. O cadastro do pedido usa itens e preços atuais do servidor; o estoque compartilha as mesmas travas e movimentações do catálogo e das mesas/garçons.

A página Vendas agora resume as vendas pagas separadas em Balcão, Mesa via QR, Garçons e Online delivery/retirada. Mantém o histórico e filtros existentes. Uma venda de balcão é marcada em canal próprio, não finge ser retirada normal.

No painel do garçom, ao lançar os itens pode-se enviar e continuar acrescentando depois, ou enviar e iniciar imediatamente o fechamento da comanda inteira. O fechamento mantém a cobrança e baixa do ADM já implementadas.

Verificação Supabase TEST rollback: inicializa saldo fictício, repõe, vende via PDV/pedido público/garçom, verifica os canais, bloqueia venda acima do estoque e repõe o saldo ao cancelar pedido. Transação toda revertida; nenhum pedido real foi criado.
