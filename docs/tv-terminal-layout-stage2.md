# Etapa real: composição por TV — rascunho

## Objetivo
Salvar no futuro uma composição para cada terminal autorizado, sem sobrescrever configurações de loja, playlist, localização ou outro terminal. O arquivo `062_terminal_layout_draft.sql` é rascunho e não foi aplicado.

## O que a etapa contém
- Tabela separada por terminal. Acesso direto revogado de anon e authenticated, RLS ligada.
- Leitura/salvamento por RPC autenticada, somente administradores da loja dona do terminal. Confere TV ativa, pareada e licença ativa.
- Salvamento verifica versão esperada e retorna conflito quando outra sessão já editou, em vez de perder alterações.
- Validação estrita no servidor, no máximo 30 módulos: por enquanto só estrutura de catálogo, relógio e texto. Bloqueia chaves extras, duplicados, dimensões fora dos limites e módulos sem campos.
- Nenhum player ou ADM usa estas RPCs ainda; esse código não afeta o player nem fluxo de pedidos. Não houve escrita em produção.

## Limitações e passos obrigatórios antes de produção
1. Integrar o editor ao ADM, listar terminais da loja e adaptar dados atuais do laboratório ao esquema validado; adicionar erro de versão e indicação de edição não salva.
2. Tratar mídia, vídeo e pedidos separadamente; validar referências a conteúdo da loja, arquivos e provedores, e não aceitar HTML/URLs arbitrários. Vídeo com som depende das políticas do dispositivo.
3. Provar criptograficamente que é a TV pareada: UUID sozinho não autentica o aparelho. Não expor por RPC anônima layouts privados ou dados de pedidos. Rever o fluxo de pareamento e a limpeza de solicitações pendentes.
4. Implementar leitura da composição pelo player seguro e um fallback para a playlist atual quando a composição estiver desativada, inválida ou indisponível.
5. Executar testes SQL/segurança concorrente e browser/TV com dados fictícios; validar retrato e paisagem em aparelhos. Só então revisar a migração, e verificar deploy antes de aplicar.

Esta etapa não significa que a composição real esteja funcionando. O laboratório publicado ainda usa localStorage e dados fictícios. Não há pedido nem cobrança de teste.
