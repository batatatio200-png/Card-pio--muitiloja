# Comanda avulsa — correção de abertura e horário da cozinha

- O painel do garçom mostra erros dentro da janela de abertura (não escondidos atrás do modal), reabilita o botão após falhas e abre imediatamente a janela do QR/link quando a comanda é criada.
- Comanda nova só pode ser aberta enquanto `stores.is_open=true`; não há mais corte arbitrário às 18h. Sessão expira à meia-noite no horário de São Paulo, ou o garçom pode encerrá-la antes.
- O cliente pode acrescentar pedidos no QR enquanto a loja está aberta. Quando a loja é marcada fechada, a comanda existente continua acessível até expirar/ser encerrada, mas o QR mostra apenas itens autorizados pelo lojista para venda após fechar. O ADM libera individualmente esses itens em Produtos, por exemplo água e cerveja; todos começam bloqueados (`false`).
- O servidor confirma a situação atual da loja e a permissão de cada item nos dois caminhos (QR do cliente e lançamento do garçom). Quando a loja está fechada, item não liberado é rejeitado; a proteção global para pedidos fora da comanda permanece.
- A flag não foi habilitada para nenhum produto da loja real. O dono pode escolher os itens após ver o controle novo; nenhum pedido ou alteração operacional real foi feito.
- `test.sql` é rollback-only e usa somente a loja/product IDs sintéticos do ambiente TEST. Testa abertura após 18h enquanto loja aberta, bloqueio de nova comanda quando fechada, lista pós-fechamento, rejeição de comida, aceitação de água liberada pelos dois caminhos, e nenhum dado persiste.
