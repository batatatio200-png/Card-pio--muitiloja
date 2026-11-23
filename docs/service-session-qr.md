# QR fixo e acompanhamento de comanda avulsa

- O painel do garçom mostra o QR/link da sessão no cartão fixo de atendimento, com a mesma apresentação do QR das mesas; não abre modal que desaparece.
- O QR avulso abre o mesmo cardápio público existente: home/vitrine, parceiros e botão “Ver cardápio”. Apenas os pedidos enviados pelo QR carregam o token de comanda para associar o pedido ao garçom responsável.
- O titular do QR vê o resumo de pedidos da própria comanda, com itens, status de pagamento/preparo e links individuais para acompanhamento. Depois de enviar, pode acompanhar o pedido ou voltar ao cardápio completo e adicionar mais itens à mesma comanda.
- O RPC público só retorna resumo de pedidos e tracking tokens pertencentes à sessão cujo token está no QR; não devolve endereço/telefone ou dados de outra comanda.
- TEST rollback-only validou que o QR público carrega cliente/referência/produtos, lista um pedido da sessão com status, item e tracking token e não persiste fixture.
