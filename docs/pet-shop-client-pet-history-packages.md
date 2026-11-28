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
- Revisão do repositório confirmou que a agenda comum já tem cliente por loja, agendamentos, histórico interno e regras de autorização; ainda não tinha ficha de pet nem vínculo do atendimento ao animal.
- Criado `supabase/drafts/093_pet_profiles_stage1.draft.sql`: perfil de pet ligado ao cliente da mesma loja, alertas privados, vínculo opcional atendimento-pet com FK composta e trilha de auditoria. RLS foi ativado e grants diretos para `anon`/`authenticated` foram revogados. É um draft aditivo, não uma migration de produção.
- O draft foi executado no projeto isolado de teste `Tio Batata TV Integration Test` (ref `ejsiymcevzdxeefptvmq`), separado da produção. O primeiro roteiro de rollback tinha uma fixture incorreta; foi corrigida para usar o pet de outra loja e atualizada em `tests/pet_profiles_stage1_rollback.sql`.
- A execução do roteiro corrigido terminou sem erro SQL e o arquivo termina em `ROLLBACK`; portanto o teste transacional passou e deve reverter as fixtures. Uma consulta REST de leitura retornou arrays vazios, mas as tabelas privadas não concedem SELECT direto a `anon`, então esse resultado não é evidência suficiente da contagem no banco. A consulta final pelo SQL Editor falhou por perda de conexão; resta reconectar para confirmar explicitamente as contagens zeradas.
- O draft foi aplicado apenas no projeto isolado de teste para validar o modelo. Não foi aplicado em produção. A validação final de limpeza ainda deve ser conferida antes de declarar a etapa totalmente fechada.
- Nenhuma interface, RPC de pet, pacote, débito de sessão, publicação ou alteração de produção foi feita nesta etapa. O próximo passo é reconectar ao TEST, confirmar ausência das fixtures e fechar a validação de isolamento antes de implementar os RPCs autorizados da ficha do pet.
