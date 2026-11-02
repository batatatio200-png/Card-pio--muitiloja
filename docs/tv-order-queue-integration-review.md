# Revisão — fila de pedidos na TV (rascunho isolado)

## Escopo
- A tela usa a RPC `get_tv_order_queue(slug)` e atualiza junto ao polling existente (a cada 10 segundos).
- A caixa mostra pedidos confirmados, em preparo e prontos, até que o status seja alterado para entregue, saiu para entrega ou cancelado; não expira automaticamente. O retorno é limitado a 20 pedidos, priorizando os prontos.
- Somente pedidos prontos mostram primeiro nome (máximo 30 caracteres, sem números) e número do pedido. Em preparo/confirmado, mostra apenas o número e estado. Não retorna telefone, endereço, itens, observações nem sobrenome.
- A fila só é entregue se a loja estiver publicada e `show_order_notifications` estiver ligado. O ADM já possui esse controle e o seletor de estado (`update_order_status`); nenhuma alteração na configuração da loja é feita.
- O aviso atual (`get_tv_order_notifications`) permanece intacto.

## Limites e testes
- Esta PR é somente uma etapa de revisão. A SQL é rascunho e **não foi aplicada**; portanto, o novo fluxo ainda não está ligado à produção.
- Não foram criados, alterados ou exibidos pedidos reais de teste. No último inventário havia só pedidos cancelados e um pedido novo pendente; não havia pedido pronto/em andamento para uma validação visual com dados do banco.
- Depois de aprovar o diff, aplicar a função com `apply_migration`, conferir advisors/permissões e revisar no preview privado. Validar com fixture isolada (sem inserir pedidos reais) que estados e nome são projetados corretamente; validar o preview antes de integrar `tv-screen.html` em produção.
- A TV é um display público: os primeiros nomes de pedidos prontos serão visíveis a quem veja a TV, como solicitado. A RPC limita a resposta à loja publicada, até vinte pedidos e primeiro nome, mas continua acessível pela chave pública da TV.
- O editor de composição livre continua laboratório local, sem persistência por terminal. Esta PR integra somente a fila no player existente; não conecta o editor de composição e suas caixas ao ADM/TV real.

- Testes realizados: fixture SQL somente leitura com dados sintéticos, incluindo outros estabelecimentos, estados e nomes, e fixture de navegador para marcar pronto, concluir, trocar loja e falha. O fluxo conectado ao banco/TV real continua não testado.
