# Evidência da migração canônica de contexto do guia de parceiros

## Origem recuperada

A migração foi reconstruída a partir do histórico `supabase_migrations.schema_migrations` do projeto isolado `ejsiymcevzdxeefptvmq`, sem consulta ou escrita em produção. O registro-base de perfis é `20261122220714` (`partner_guide_phase2_test`). Para a evolução de contexto e curadoria, foram comparados os registros completos `20261122220805` (`partner_guide_context_feature_test`), `20261122220940` (`partner_guide_context_feature_test_v2`), `20261122221104` (`partner_guide_context_feature_test_v3`) e a revisão final de segurança `20261122222130` (`partner_guide_context_api_security_test`). Os registros intermediários documentam a evolução; a última versão é a referência dos campos, constraints, trigger, policy e projeções públicas.

O registro final confirma os campos `entry_contexts`, `welcome_featured`, `welcome_feature_priority` e `welcome_feature_note`; o limite de 1–10 contextos permitidos (`general`, `table`, `restaurant`, `lodging`, `beach`, `camping`, `event`); o limite de 240 caracteres da nota; a curadoria reservada a `is_platform_admin()`; e RPCs públicos que retornam somente campos de divulgação, sem IDs de loja, IDs de proprietário ou contatos. A seleção de destaque não comprova a conclusão de um pedido.

## Ajustes de segurança e compatibilidade

O SQL experimental de 078 declarava defaults em uma RPC de cinco argumentos enquanto a API de quatro argumentos de 061 permanecia. Isso cria sobreposição para chamadas PostgREST sem todos os argumentos. A migração canônica 062 preserva a assinatura de quatro argumentos e cria a de cinco argumentos **sem defaults**, para despacho por aridade exata. O RPC de destaque continua aceitando contexto `general` por default, pois não tem overload concorrente.

A migração é estritamente aditiva e falha se os campos, constraints, trigger, policy ou funções novos já existirem; não usa `IF NOT EXISTS`, `DROP` ou substituições silenciosas. O SELECT direto anônimo continua revogado, e somente as projeções públicas têm `EXECUTE` para `anon`/`authenticated`. O draft 077 passa a exigir essa migração e valida a assinatura sem overload antes de qualquer DDL; a criação de tabelas/índices/objetos usa nomes únicos e falha em caso de drift.

## Teste e limites

`tests/partner_guide_context_migration_rollback.sql` exercita o contrato em schema-sombra com fixtures exclusivamente sintéticas e termina em `ROLLBACK`. `tests/partner-guide-context-source-contract.py` verifica os invariantes do SQL e a dependência/ordem do draft 077. Nenhuma alteração é aplicada ao banco público/produção, nenhum pedido ou pagamento é criado e nenhuma integração de UI é declarada por esta migração.
