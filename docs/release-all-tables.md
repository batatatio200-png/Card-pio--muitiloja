# Liberar todas as mesas

O ADM continua liberando uma mesa por vez nos cartões de cada mesa. Novo botão `Liberar todas as mesas sem pendências` libera em uma transação todas as mesas ocupadas e ativas da loja, sem excluir pedidos nem reservas. O banco exige perfil owner/admin, loja aprovada com atendimento por mesa ativo, trava concorrência com operações de mesas, bloqueia se houver qualquer comanda pendente ou pedido não cancelado sem pagamento; em erro não libera nenhuma.

Validar em TEST em transação rollback-only. Em produção, após merge/deploy, aplicar migração e conferir HTML e estado, sem executar ação real de liberação sem o dono tocar no botão.
