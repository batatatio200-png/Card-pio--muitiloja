# Base única de agendamentos e reservas — fase 1

## Objetivo do produto
Uma base compartilhada para qualquer serviço ou negócio que reserve horário/recurso: cabeleireiro, manicure, pet shop, dentista, consultoria, oficina mecânica, pousada, camping e outros. A loja configura nomes, serviços, profissionais/unidades e regras; não criamos tabelas e fluxos de banco independentes por ramo. A plataforma opera centralizada, com um tenant/loja por estabelecimento; o cliente usa a conta normal do aplicativo, sem precisar criar projeto Supabase. O novo modelo `appointments` representa agendamento sem catálogo ou vendas; `catalog_appointments` continua significando catálogo e agenda combinados.

## Fluxo comum obrigatório
1. A loja cadastra serviços (duração, preço/sinal opcional), recursos reserváveis (profissional, cadeira, sala, box, elevador, veículo, quarto/chalé), expediente, fuso, antecedência e janela de consulta.
2. A pessoa informa serviço, recurso quando aplicável, horário ou período, nome e contato. A disponibilidade e a gravação são conferidas no servidor; a mesma combinação de recurso e horário é serializada por lock transacional, e o intervalo é validado de novo antes de gravar. Pedido fica como solicitado/aguardando sinal e segura o horário por 30 minutos, salvo confirmação; confirmar encerra o prazo.
3. Um pedido começa solicitado/aguardando sinal, nunca aparece confirmado por engano. O negócio confirma, conclui, cancela ou marca ausência. Sinal só é marcado recebido após verificação; integração automática é uma etapa própria.
4. O estabelecimento mantém um cadastro de cliente próprio, por loja, para localizar visitas anteriores e o serviço realizado. Não há busca pública nem compartilhamento entre lojas.
5. Ao concluir, o profissional/loja registra um resumo do que foi feito e, se necessário, notas privadas e retorno. O histórico é restrito à equipe autorizada da mesma loja e não é exposto pela página pública.

## Tipos sem duplicar o núcleo
- `appointment`: intervalo por horário e duração do serviço.
- `stay`: período de entrada/saída e recurso obrigatório (quarto, chalé, vaga, unidade); data final é exclusiva, como em uma hospedagem.
- O mesmo cadastro de cliente, ciclo de status, auditoria, pagamento/sinal e histórico atende os dois. Telas e textos variam por ramo, mas regras e proteção de dados ficam no núcleo.

## Privacidade e segurança
- Isolamento por `store_id`; chave do cliente não é global. Matching por telefone apenas dentro da própria loja.
- Página pública pode consultar dados publicados e criar solicitação com validação estreita; nunca lê histórico, notas, contatos de outros clientes ou registros internos.
- Histórico e notas são privados e acessíveis apenas a usuários autorizados da loja. Registrar autoria e data; alterações não devem apagar o histórico.
- Para dentista/saúde, esta base guarda histórico operacional do atendimento, não substitui prontuário clínico nem promete conformidade regulatória; minimizar dados e validar requisitos legais antes de ativar informações clínicas.
- Não há confirmação automática de pagamento nem integração de calendário externo nesta fase.

## Fases e critério de pronto

0. **Onboarding central:** cadastro de um estabelecimento de agendamentos pelo login normal da plataforma, sem conta Supabase separada do cliente; um novo modelo `appointments` deve habilitar somente a agenda, com tenant `store_id`, membership e gates de catálogo/públicação bloqueados.
1. **Núcleo:** tabelas neutras, segurança tenant-scoped e APIs para configurar catálogo/recursos/agenda, consultar disponibilidade, solicitar, confirmar/cancelar/concluir e consultar histórico interno. Testes de isolamento, conflito concorrente, estados e autorização no projeto TEST.
2. **Interface comum:** uma página pública e um painel adaptados ao modo appointment/stay; testar primeiro com cenário fictício e depois com loja piloto autorizada.
3. **Verticais:** mapear cabeleireiro/pet/dentista/oficina aos mesmos serviços e recursos; pousada/camping ao modo stay. Só ativar módulos de ramo após seu mapeamento e testes funcionais.
4. **Lançamento:** validar prévia autenticada, celular, segurança e migração; só então mesclar/publicar e oferecer como pronto.

## Estado inicial / decisão de implementação
O salão atual tem catálogo e grade de horários, mas a solicitação é redirecionada ao WhatsApp e não cria reserva. A hospedagem tem consulta e registro interno de reserva paga, em tabelas próprias. O núcleo desta etapa deve ser aditivo; não remover nem renomear o fluxo atual até migração, compatibilidade, rollback e teste de cada vertical.

## Evidência atual (somente TEST)
- Núcleo de 8 tabelas, APIs administrativas, leitura pública e pedido público de horário aplicados no projeto isolado TEST `ejsiymcevzdxeefptvmq`. Atualização 24/11/2026: as migrations 083–090 foram aplicadas em produção, com 9 tabelas/16 funções e zero lojas compatíveis ou registros operacionais; a migration 091 foi aplicada somente em TEST.
- Teste transacional com dados fictícios e `ROLLBACK` para atendimento: setup de serviço/profissional/expediente, catálogo e disponibilidade públicos, criação de pedido, bloqueio de intervalo sobreposto, duplicata recusada, confirmação manual, registro do que foi realizado e recuperação do histórico do cliente na mesma loja.
- Teste adicional transacional de hospedagem/camping: pesquisa por entrada/saída e hóspedes, comparação de capacidade, pedido com sinal pendente, cálculo de noites/total, bloqueio do intervalo e liberação da mesma unidade na data de checkout (exclusiva); todos os registros revertidos.
- O teste também confirma que loja comum de catálogo não acessa as RPCs de agenda sem modo autorizado. Todas as fixtures (usuário, lojas, cliente e agendamentos) foram revertidas; contagens finais zeradas.
- Confirmado por leitura que as tabelas têm RLS, sem SELECT/INSERT direto de `anon`/`authenticated`; RPCs administrativas negadas a `anon` e disponíveis a `authenticated`, com verificação de `is_store_admin` dentro de cada função.
- Testes SQL transacionais e contratos estáticos não substituem a validação autenticada do painel ou a revisão independente de segurança/privacidade. Em 24/11/2026, duas chamadas concorrentes para o mesmo horário no TEST produziram um sucesso e uma recusa; as fixtures foram removidas. Teste em celular permanece pendente.

## Atualização — interface administrativa comum (somente PR/TEST)
- `booking-admin.html` oferece configuração reutilizável de serviços, recursos, vínculos, expediente (atendimento), sinal e regras; lista pedidos, confirma manualmente após conferência, cancela, marca ausência, conclui com resumo/notas privadas e pesquisa histórico por telefone, sempre por RPCs protegidas por loja.
- O menu do ADM oferece a tela para `salon`, `catalog_appointments` e `hospitality`. A tela valida sessão, papel/membership e gate no servidor; hospitalidade configura serviço por noite/unidade, hóspedes e exibe datas/total dos pedidos. Para hospedagem, reserva pública continua sempre solicitada e exige confirmação manual, mesmo sem sinal.
- Drafts estão ordenados: `088` pesquisa/pedido público de estadia; `089` garante confirmação manual obrigatória de estadia sem sinal; `090` workspace administrativo, listagem com hóspedes/noites/total e guardas adicionais.
- A interface e alterações de SQL permanecem em rascunho/teste. O workspace ainda não teve teste visual autenticado na prévia; não alegar validação de usabilidade em celular.

## Limites da fatia ainda em andamento
- Hospedagem pública já pesquisa entrada/saída e hóspedes, respeita capacidade, intervalo com saída exclusiva e valor estimado por noite; a página avisa que pedido não confirma reserva, o sinal não é processado e toda solicitação expira após até 30 minutos sem confirmação. Ainda faltam calendário de bloqueios/exceções, regras de check-in/out, sazonalidade e testes completos da interface administrativa.
- O draft 091 adiciona um limite server-side compartilhado de 12 gravações por prefixo IP em 10 minutos, usando `context.ip` confiável da Netlify, HMAC e tabela privada; o limite anterior por telefone continua adicional. A migration 091 e o teste transacional (12 permitidas, 13ª negada, rollback) foram executados somente em TEST. CAPTCHA não foi adicionado.
- Ainda faltam navegação autenticada completa do painel, teste físico no celular, revisão independente de segurança/privacidade, pagamentos online, migração dos registros antigos e integração com o diretório regional.
- A prévia usa o projeto TEST apenas em host exato de Deploy Preview; main/produção usa configuração de produção. Netlify Function variables foram configuradas separadamente para TEST e Production, em escopo server-only. O fluxo público sintético do gateway passou em preview após correção do nome da RPC e todos os registros foram removidos. O preview permanece privado; não torna o produto comercialmente pronto.
- Sequência 083 → 083a → 084–090 aplicada em produção em 24/11/2026, sem lojas/modelos elegíveis nem dados operacionais. O draft 091 (limitador HMAC e permissões server-only) foi aplicado e validado apenas no TEST; não foi aplicado à produção. O main continua sem gateway Netlify e os RPCs de gravação direta estão revogados para `anon`/`authenticated`.
- Compatibilidade: não substituir automaticamente os antigos fluxos de salão/hospedagem; ambos continuam separados e não foram migrados. A verificação de produção após as migrations encontrou zero lojas dos modelos `salon`, `catalog_appointments`, `hospitality` e zero reservas/clientes/atendimentos; esses ramos precisam de configuração e validação antes de ativar.
- Não é fluxo pronto para vender; migrations de schema existem em produção, mas nenhum negócio foi configurado/ativado e as gravações diretas permanecem bloqueadas. Manter o PR draft até concluir painel autenticado, revisão independente e plano coordenado para migration 091 e deploy do gateway.

## Proposta de atuação central `appointments` (draft 08/12/2026)
- A plataforma deve hospedar uma só instalação central; cada cliente usa o login normal do aplicativo e recebe um tenant próprio (`store_id`), sem projeto Supabase separado.
- A primeira fatia de código adiciona a opção **Agendamentos (sem cardápio)** no cadastro existente, direciona o painel aprovado ao workspace de agenda e exibe link público por slug. `catalog_appointments` continua sendo catálogo + agenda.
- O draft `097_appointments_only_business_model.draft.sql` amplia o enum lógico, preserva a aprovação/taxa e vínculo do owner, habilita somente o gate `appointment` e bloqueia publicação de catálogo no servidor.
- A alteração ainda está em branch/PR para revisão; não foi aplicada no projeto TEST nem em produção. O projeto TEST conhecido está inativo. Runtime/isolamento, concorrência e fluxo autenticado precisam passar antes de qualquer migration; publicação também exige aprovação separada.

