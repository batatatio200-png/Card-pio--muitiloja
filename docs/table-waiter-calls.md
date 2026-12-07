# Chamar garçom pelo QR da mesa

## Fluxo
- Cada QR de mesa leva loja, número da mesa, origem regional quando configurada e um token aleatório exclusivo de 256 bits da mesa.
- O botão “Chamar garçom” só aparece quando o token do QR é válido para aquela loja e mesa. O backend também exige o token; trocar apenas o número da mesa não autoriza outro chamado.
- A fila mostra número/horário para a equipe autorizada. Há um chamado pendente por mesa e intervalo de 30 segundos após baixa; ao liberar a mesa, qualquer chamado antigo pendente é encerrado.
- QRs impressos pelos fluxos atualizados do ADM e do painel de garçom usam o mesmo token estável, carregado por RPC autenticada. Os tokens brutos ficam numa tabela sem grants/RLS público e só são retornados a owner/admin/caixa ou ao garçom ativo para sua loja.
- Garçons de link direto com Web Push já ativado recebem aviso opcional. A fila salva no servidor continua sendo a fonte principal.
- Chamados não coletam nome, telefone ou localização do cliente.

## QRs já impressos
Os QRs antigos, sem `mesa_token`, continuam abrindo o cardápio e aceitando pedidos como antes, mas não exibem “Chamar garçom”. Depois da integração em produção, será preciso reimprimir/colocar os QRs gerados pela versão nova para habilitar essa ação. O destino novo permanece estável até uma eventual rotação administrativa do token.

## Segurança e validação
- A tabela de tokens e a tabela de chamados não têm leitura/escrita direta para `anon`/`authenticated`; somente funções `SECURITY DEFINER` com validação da loja, papel ou token do garçom.
- Tokens de outra mesa/loja, token ausente, chamada legada apenas com `mesa=N`, perfil kitchen e link revogado são recusados.
- Execute `tests/table_waiter_calls_full_rollback.sql` somente no Supabase TEST. O script instala os dois drafts, testa interface RPC/ACLs, owner, cashier boundary, garçom autenticado e link direto, usa dados sintéticos e termina com rollback completo.
- Os dois arquivos SQL permanecem em `supabase/drafts/`. Não aplicar migration persistente, fazer merge, publicar ou alterar produção sem autorização separada.
