# Revisão — fila da TV e composição livre (sem produção)

## Estado da proposta
O draft anterior da fila foi retirado da implementação do player/ADM: ele consultava pedidos por UUID público do terminal, sem autenticação criptográfica do dispositivo. O identificador sozinho não prova que a TV é o aparelho pareado.

A tela de configuração, player e banco publicados permanecem sem alterações nesta PR. Não foi aplicada migração, nenhum pedido/configuração/terminal real foi criado ou alterado, e nada foi mesclado ou publicado.

## Demonstração
`tv-order-queue-fixture.html` ilustra o comportamento visual com dados inteiramente fictícios. Não chama APIs, Supabase ou dados do projeto. Pode marcar um pedido exemplo pronto, removê-lo e reiniciar.

## Próximo trabalho para integrar pedidos reais com segurança
1. Criar autenticação de dispositivo: segredo aleatório gerado na TV, verificador hash no servidor, troca HTTPS por sessão curta escopada àquele terminal; segredo nunca na URL/log. Desativação/licença revogada precisa negar futuras leituras.
2. Corrigir também risco separado no pareamento público: a função observada remove pedidos pendentes globalmente; limitar criação e limpar apenas solicitações expiradas/próprias.
3. Só depois ligar RPC protegida da fila, controles independentes de consentimento desligados por padrão e dado mínimo. Nome público na TV é opcional e merece revisão.
4. Testar tudo em projeto descartável e preview privado. Nenhum teste deve inserir ou modificar pedido real.

## Editor de composição livre
O editor da PR #44 continua laboratório com dados fictícios e `localStorage`, sem conexão ao ADM, servidor, terminais ou player real. Persistência precisa usar API autenticada, por tela licenciada, com validação estrita do layout, concorrência/versionamento e fallback à playlist atual. A migração 062 do draft inseguro foi removida da proposta; não há tabela de composição aplicada.

A integração real deve ser feita em etapas separadas: testes do editor; autenticação de TV; persistência da composição por tela; renderizador opcional no player. Nenhum passo de produção está autorizado ou executado.
