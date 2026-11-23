# Evidência da migração-base `partner_profiles`

## Fonte autoritativa encontrada

A árvore/migração rastreada em `main` não contém criação de `public.partner_profiles` (a série versionada vai até `060_tv_pairing_search_path.sql`). A PR #67 contém um SQL em `supabase/drafts/077_partner_profiles.draft.sql`, mas ele é um rascunho posterior e, isoladamente, não prova a origem histórica.

A origem foi recuperada do histórico de migrações do projeto **isolado** `ejsiymcevzdxeefptvmq` (nenhuma consulta ou escrita no projeto de produção `ghwzufzxshigdglyqksj`):

- `20261122220714` / `partner_guide_phase2_test` é a primeira migração do histórico de teste que contém `CREATE TABLE public.partner_profiles`. O registro conserva o SQL completo. Essa definição contém `catalog_url`, FK `store_id` obrigatória e única para `stores`, restrições de categoria/texto/preço/capacidade/HTTPS, índice parcial de opt-in, RLS e as políticas de membro/admin.
- `20261122221103` / `partner_guide_profiles_draft_validation` é posterior. Seu `CREATE TABLE IF NOT EXISTS` é idempotente e não altera uma tabela já existente; a definição não contém `catalog_url`. Portanto não é a criação original. O arquivo-base canônico desta PR segue o primeiro registro e mantém `catalog_url`.
- `20261122220805` e `20261122220940` documentam a evolução posterior dos campos de contexto/curadoria (`entry_contexts`, `welcome_featured`, `welcome_feature_priority`, `welcome_feature_note`) e das RPCs. Esses campos não pertencem à criação-base 061.

## Migração-base adicionada

`061_partner_profiles.sql` cria a tabela com o formato da criação registrada em `20261122220714`, falha de forma explícita se encontrar uma tabela preexistente fora de banda, mantém RLS e isolamento por loja, revoga acesso direto de `anon` e publica somente a projeção permitida via `get_public_partner_guide`. O helper legado `is_partner_store_public` é mantido para compatibilidade com 078, mas não tem EXECUTE concedido a `anon`.

## Teste de transação

`tests/partner_profiles_migration_rollback.sql` foi executado somente no projeto isolado. O SQL reproduziu a migração em um schema-sombra novo, com lojas e membros fictícios; verificou constraints/FK/unique, grants, RLS, leitura pública apenas pela RPC filtrada, isolamento de leitura de membro, edição por admin somente para loja aprovada e rejeição de preço/categoria/URL inválidos. Tudo ficou em `BEGIN … ROLLBACK`; a conferência posterior confirmou que o schema-sombra não existe mais e que a tabela pública manteve suas 19 colunas e três políticas. Nenhuma fixture persistiu.

## Dependências e limites após a recuperação

A origem da criação-base e dos campos de contexto foi reconciliada com registros rastreáveis. `062_partner_guide_context.sql` fecha a dependência de colunas do preflight de `supabase/drafts/077_partner_location_proximity.draft.sql`; a ordem prevista é `060 → 061 → 062 → 077`. O draft 077 agora falha diante de tabelas/colunas/objetos preexistentes e requer a RPC de cinco argumentos sem defaults criada por 062. Ainda é apenas draft: não foi aplicado como migration ao banco de teste, não está integrado ao fluxo operacional da UI e não libera produção ou lançamento.

Em qualquer ambiente que já tenha `partner_profiles`, a preflight da 061 exige reconciliação explícita antes de execução. A 062 também falha diante de schema divergente. PR permanece privada e em rascunho; sem merge, publicação ou alteração no banco de produção.