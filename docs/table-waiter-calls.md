# Chamar garçom pelo QR da mesa — primeira etapa

## Comportamento
- O botão “Chamar garçom” aparece somente no cardápio aberto por um QR/link válido com `mesa=N`; o QR permanente continua usando o mesmo destino `web.html?loja=...&mesa=N` (e `origem=...` quando configurada).
- O cliente toca uma vez e recebe confirmação; só pode haver um chamado pendente por mesa. Depois de um chamado atendido há uma pausa de 30 segundos antes de aceitar outro chamado daquela mesa.
- Garçons de link direto e integrantes autenticados owner/admin/cashier/garçom com acesso ativo veem os chamados pendentes no painel; a identificação exibida é somente o número da mesa e o horário. A equipe marca como atendido.
- Quem ativou Web Push no painel de garçom por link direto também recebe uma notificação. Se push não estiver configurado ou o painel estiver fechado, os chamados continuam salvos e aparecem na lista quando a equipe abrir/atualizar o painel.
- Os chamados não coletam nome, telefone ou localização do cliente.

## Segurança e limites
- Solicitação pública só valida loja aprovada/publicada, atendimento por mesa ativo e mesa cadastrada/ativa.
- A tabela não permite leitura/escrita direta a `anon`/`authenticated`; funções SQL autorizam a solicitação pública e restringem leitura/baixa à equipe da própria loja ou ao link ativo do garçom.
- A função pública é limitada por mesa (uma chamada pendente e intervalo de 30 segundos). Como os QRs existentes usam `mesa=N` sem segredo por mesa, essa etapa não consegue provar que o celular está fisicamente na mesa; o limite reduz repetição, mas não elimina tentativa manual de chamar outra mesa.

## Validação necessária
- Execute `tests/table_waiter_calls_full_rollback.sql` somente no Supabase TEST. Ele instala o draft, testa solicitações públicas, repetição, leitura direta bloqueada, isolamento entre lojas, recusa de kitchen, resolução por owner e garçom, token inválido/revogado e limpeza ao liberar mesa; no final faz rollback de DDL e fixtures.
- O arquivo SQL fica em `supabase/drafts/`, ainda não é uma migration aplicada. O projeto Supabase TEST está pausado no momento; não restaure sem avaliar custo. Não mover para migrations, fazer merge, deploy ou alterar produção sem aprovação separada.
