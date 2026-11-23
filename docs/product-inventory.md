# Estoque de produtos (primeira etapa)

No cadastro, o lojista pode ativar o controle de estoque e informar um saldo de abertura — unidades para produtos unitários ou kg para venda por peso. O saldo inicial, cada reposição, vendas e estornos ficam no histórico com data e hora. Depois de ativar, o ADM usa **Repor estoque** para lançar a quantidade que entrou; o registro não sobrescreve saldo anterior.

A baixa acontece no servidor de forma transacional nos pedidos do checkout público e do garçom, com trava que impede duas vendas simultâneas de ultrapassarem o saldo. Quantidade insuficiente cancela o pedido inteiro; pedido cancelado devolve estoque e gera registro de estorno. Peso conserva casas decimais em kg. Produtos existentes não passam a ser rastreados automaticamente: o ADM liga o controle e informa o saldo físico atual.

Esta entrega é só controle de estoque e histórico no ADM. O PDV/tela própria de balcão e relatório comparativo balcão/mesa/garçons continuam como próxima etapa; nenhuma venda real foi criada para testar.
