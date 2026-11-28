# Pet shop — ficha do pet, histórico e pacotes

## Relação com a base multi-negócio
Esta especificação complementa [`unified-service-booking-core-phase1.md`](./unified-service-booking-core-phase1.md). O pet shop deve reutilizar o núcleo comum de agendamentos, clientes, serviços, equipe, disponibilidade, permissões e histórico. Não criar um segundo motor de agenda nem tabelas/fluxos paralelos por estabelecimento. As regras abaixo são a extensão específica do ramo pet shop.

## Objetivo da primeira fatia
Permitir que a equipe cadastre o tutor e seus pets, consulte com segurança o histórico individual do animal e venda pacotes de serviços com saldo rastreável. Uma sessão só é consumida quando um serviço elegível daquele pet é concluído.

## Cadastro do tutor e do pet
- Cada cadastro pertence a uma única loja (`store_id`); um tutor pode ter vários pets.
- Dados mínimos do tutor: nome e contato necessários para atendimento, com consentimento e acesso restrito à equipe autorizada.
- Dados do pet: nome, espécie, porte e observações úteis ao cuidado. Campos adicionais devem ser configuráveis e minimizados.
- Permitir registrar alergias/sensibilidades declaradas pelo tutor, produtos a evitar, cuidados e preferências. Identificar essas informações como informadas pelo tutor, não como diagnóstico veterinário.
- Mostrar alertas relevantes de forma destacada na ficha e durante o atendimento, sem expor dados na página pública, URL, QR ou notificações públicas.
- Registrar autoria e data de criação/alteração das observações importantes; manter trilha de auditoria em vez de apagar silenciosamente informações anteriores.

## Histórico por pet
Cada atendimento concluído deve registrar:
- pet e tutor relacionados;
- serviço executado, data/hora e profissional responsável;
- resumo do que foi feito e observações de atendimento;
- produtos utilizados, quando registrados, e alertas relevantes;
- pacote/sessão usada, se aplicável;
- usuário que concluiu o atendimento e horário da conclusão.

Histórico e notas internas só podem ser consultados por usuários autorizados da mesma loja. O tutor pode consultar apenas o histórico que a loja decidir disponibilizar por uma área autenticada; não expor histórico em página pública. Não apresentar registros como prontuário ou orientação veterinária.

## Pacotes
- A loja configura pacotes com nome, descrição, preço, validade opcional, quantidade de sessões e serviços elegíveis; critérios por porte podem ser configurados quando necessários.
- O pacote ativo é associado ao tutor e ao pet a que se destina. Se uma loja permitir compartilhar entre pets, isso deve ser uma configuração explícita, nunca o padrão presumido.
- Exibir total contratado, sessões utilizadas, saldo, validade e extrato de movimentações.
- Antes de concluir, a equipe vê se existe pacote válido e compatível, além do saldo disponível. Se houver mais de uma opção, a seleção do pacote é explícita e auditada.

## Regra inviolável de baixa
- Agendar, confirmar, iniciar, remarcar, cancelar ou marcar falta não consome sessão.
- Ao concluir o serviço, a baixa da sessão elegível ocorre no servidor, na mesma operação transacional que registra a conclusão e o evento de uso.
- A operação é idempotente: repetir a confirmação do mesmo atendimento não pode descontar novamente.
- Impedir saldo negativo, pacote expirado e serviço fora das regras do pacote.
- Se não houver pacote elegível ou saldo, não criar baixa; permitir conclusão apenas pela regra comercial da loja, com motivo explícito quando necessário.
- Um atendimento concluído não é apagado para corrigir erro. Estorno de sessão é uma operação separada, autorizada e auditada, vinculada ao uso original e com motivo.
- O extrato mostra data, serviço, pet, profissional, atendimento de origem e usuário responsável por cada débito/estorno.

## Permissões e isolamento
- Tutor acessa apenas seu próprio cadastro, seus pets e, se implementado, a parte do histórico que a loja autorizou compartilhar.
- Funcionário acessa apenas dados necessários à sua função e à loja correspondente.
- Toda RPC/API valida sessão, papel, `store_id`, vínculo tutor-pet, pacote e atendimento no servidor; ocultar botão na interface não substitui autorização no backend.
- Não permitir que usuário de uma loja pesquise ou descubra clientes, animais, pacotes ou históricos de outra loja.

## Entrega em etapas
1. **Inspeção e modelo:** verificar a base multi-negócio existente e mapear entidades reutilizáveis antes de propor alteração de schema.
2. **Ficha do pet:** CRUD autorizado de tutor/pet e observações, com isolamento e auditoria testados em TEST.
3. **Histórico:** criar registro de atendimento concluído e consulta interna por pet; conferir permissão e privacidade.
4. **Pacotes:** configuração, venda/associação, saldo e extrato, sem integração de pagamento presumida.
5. **Baixa transacional:** conclusão + débito idempotente, validação de saldo/validade/serviço e estorno auditável.
6. **Interface móvel:** conferir fluxo no ADM em celular e validar com dados exclusivamente fictícios no TEST.
7. **Piloto:** somente após aprovação explícita, configurar o pet shop piloto; não misturar dados com Tio Batata nem com outras lojas.

## Critérios de aceite
- Um tutor pode ter mais de um pet e cada pet mantém histórico independente.
- Alertas do animal aparecem para equipe autorizada, sem sair em telas públicas.
- Sessão não baixa ao agendar, cancelar, faltar ou iniciar; baixa uma única vez ao concluir serviço elegível.
- Serviço incompatível, pacote expirado ou saldo insuficiente não gera débito.
- Estorno mantém o débito original visível e acrescenta evento reverso com autoria/motivo.
- Acesso cruzado entre lojas, tutor e pet sem vínculo é negado no backend.
- Testes concorrentes e repetidos não permitem saldo negativo nem baixa duplicada.
- Relatar separadamente o que foi implementado, testado em TEST, validado visualmente e ainda está pendente. Esta especificação, por si só, não autoriza migração de produção, publicação nem ativação para uma loja real.

## Progresso da implementação — etapa 1
- Revisão do repositório confirmou que a agenda comum já tem cliente por loja, agendamentos, histórico interno e regras de autorização; antes desta etapa não havia ficha de pet nem vínculo de atendimento ao animal.
- `supabase/drafts/093_pet_profiles_stage1.draft.sql` foi aplicado apenas no projeto isolado de teste `Tio Batata TV Integration Test` (ref `ejsiymcevzdxeefptvmq`). Acrescenta perfil do pet ligado ao cliente da mesma loja, alertas privados, vínculo opcional ao agendamento com FK composta e auditoria.
- O teste de isolamento da etapa 1 foi corrigido e executado com rollback. Consulta final no SQL Editor confirmou todas as contagens das fixtures zeradas: usuários 0, lojas 0, tutores 0, pets 0, serviços 0, agendamentos 0, auditoria de pets 0 e administrador temporário 0.

## Progresso da implementação — etapa 2 (somente TEST)
- Criado `supabase/drafts/094_pet_profile_admin_rpcs.draft.sql` com três RPCs `SECURITY DEFINER`, `search_path` vazio/fixo, checagem de sessão, `is_store_admin` e módulo de agenda ativo da loja: `booking_pet_admin_save` (criar/editar), `booking_pet_admin_list` (listar) e `booking_pet_admin_get` (consultar um pet e alertas). O tutor responsável não pode ser trocado pelo update; mudanças de campos geram evento de auditoria com ator.
- Revogado acesso direto às funções para `PUBLIC`, `anon` e `authenticated`; execução é concedida a `authenticated`, mas cada chamada verifica no servidor a equipe autorizada e a própria loja. Nenhum cliente/tutor sem associação de equipe ganha leitura por entrar na sessão.
- O draft 094 foi aplicado somente no projeto TEST separado, não em produção. O arquivo continua em `supabase/drafts`; transformá-lo em migration real será etapa separada e exige aprovação explícita do usuário.
- `tests/pet_profile_admin_rpcs_test.sql` executou com `ROLLBACK` e terminou com `PASS`. Cobriu criação, edição, listagem e consulta positivas para owner/admin da loja; leitura/listagem/edição negativas para owner de outra loja; leitura negativa para usuário autenticado sem associação; e chamadas negativas `anon` explícitas para as três RPCs.
- O mesmo teste gravou o sentinela fictício `PET_ALERT_SENTINEL_970_PRIVATE_EDITED` e verificou que ele não aparece no catálogo público nem no resultado de horários públicos. Confirmou slots públicos presentes e acesso direto `anon` às tabelas/RPCs negado.
- Auditoria de criação/edição foi conferida no teste com autor e nome do campo alterado. O administrador de plataforma sintético usado somente para construir a loja aprovada foi removido antes dos testes de leitura e o teste falha caso ainda exista.
- Consulta final no SQL Editor após o rollback confirmou: usuários 0, lojas 0, tutores 0, pets 0, serviços 0, agendamentos 0, auditoria 0 e administrador temporário 0.
- Esta etapa é apenas schema/API de teste. Não foi criada tela, histórico visual, pacote ou débito de sessão; não houve publicação, migration de produção, alteração do cardápio ou merge da PR 192.

## Próxima etapa e aprovações
- Etapa seguinte no briefing: desenhar o histórico do atendimento por pet reutilizando o booking existente, depois de revisar a estrutura e apresentar o recorte pequeno para validação.
- Migração do rascunho `093`/`094` para migrations formais de produção é trabalho separado e fica bloqueada até autorização explícita.
- Pacotes e baixa transacional de sessões continuam para etapas posteriores, como definido no briefing.
