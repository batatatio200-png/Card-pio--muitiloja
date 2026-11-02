# Etapa real: composição por TV — rascunho

## Objetivo
Salvar no futuro uma composição para cada terminal autorizado, sem sobrescrever configurações de loja, playlist, localização ou outro terminal. O arquivo `062_terminal_layout_draft.sql` é rascunho e não foi aplicado.

## O que esta etapa acrescenta (continua sem integração ativa)
- Adaptador isolado `tv-terminal-admin-adapter.js` para a próxima integração ao ADM: listar terminais ativos pareados da loja, selecionar pelo RPC de leitura, manter estado sujo e salvar exclusivamente pela RPC dedicada com `expected_version`. Não faz `upsert`/insert/update direto.
- Validador cliente espelhado em allowlist estrita (catálogo, relógio e texto apenas); mídia, vídeo e fila continuam bloqueados. Conflito SQLSTATE `40001` preserva as alterações locais e deixa a sessão como não salva.
- Testes com fixtures para listagem, seleção, validação, salvamento via RPC e conflito sem descartar mudanças. Os testes ainda precisam ser executados em ambiente Node.

## O que o rascunho SQL contém
- Tabela separada por terminal. Acesso direto revogado de anon e authenticated, RLS ligada.
- Leitura/salvamento por RPC autenticada, somente administradores da loja dona do terminal. Confere TV ativa, pareada e licença ativa.
- Salvamento verifica versão esperada e retorna conflito quando outra sessão já editou, em vez de perder alterações.
- Validação estrita no servidor, no máximo 30 módulos: por enquanto só estrutura de catálogo, relógio e texto. Bloqueia chaves extras, duplicados, dimensões fora dos limites e módulos sem campos.
- Nenhum player ou ADM usa estas RPCs ainda; esse código não afeta o player nem fluxo de pedidos. Não houve escrita em produção.

## Limitações e passos obrigatórios antes de produção
1. Integrar o adaptador em uma seção nova do ADM, com estado de loja autenticada, seletor e interface visual do editor, sem substituir configuração atual; validar lista e RPCs em fixtures autenticadas.
2. O teste de Node deste adaptador precisa rodar no ambiente do repositório; depois testar a interação no navegador com fixtures e revisar o diff.
3. Tratar mídia, vídeo e pedidos separadamente; validar referências a conteúdo da loja, arquivos e provedores, e não aceitar HTML/URLs arbitrários. Vídeo com som depende das políticas do dispositivo.
4. Provar criptograficamente que é a TV pareada: UUID sozinho não autentica o aparelho. Não expor por RPC anônima layouts privados ou dados de pedidos. Rever o fluxo de pareamento e a limpeza de solicitações pendentes.
5. Implementar leitura da composição pelo player seguro e um fallback para a playlist atual quando a composição estiver desativada, inválida ou indisponível.
6. Executar testes SQL/segurança concorrente e browser/TV com dados fictícios; validar retrato e paisagem em aparelhos. Só então revisar a migração, e verificar deploy antes de aplicar.

Esta etapa não significa que a composição real esteja funcionando. O laboratório publicado ainda usa localStorage e dados fictícios. Não há pedido nem cobrança de teste.
