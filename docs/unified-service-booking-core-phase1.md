# Base única de agendamentos e reservas — fase 1

## Objetivo do produto
Uma base compartilhada para qualquer serviço ou negócio que reserve horário/recurso: cabeleireiro, manicure, pet shop, dentista, consultoria, oficina mecânica, pousada, camping e outros. A loja configura nomes, serviços, profissionais/unidades e regras; não criamos tabelas e fluxos de banco independentes por ramo.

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
1. **Núcleo:** tabelas neutras, segurança tenant-scoped e APIs para configurar catálogo/recursos/agenda, consultar disponibilidade, solicitar, confirmar/cancelar/concluir e consultar histórico interno. Testes de isolamento, conflito concorrente, estados e autorização no projeto TEST.
2. **Interface comum:** uma página pública e um painel adaptados ao modo appointment/stay; testar primeiro com cenário fictício e depois com loja piloto autorizada.
3. **Verticais:** mapear cabeleireiro/pet/dentista/oficina aos mesmos serviços e recursos; pousada/camping ao modo stay. Só ativar módulos de ramo após seu mapeamento e testes funcionais.
4. **Lançamento:** validar prévia autenticada, celular, segurança e migração; só então mesclar/publicar e oferecer como pronto.

## Estado inicial / decisão de implementação
O salão atual tem catálogo e grade de horários, mas a solicitação é redirecionada ao WhatsApp e não cria reserva. A hospedagem tem consulta e registro interno de reserva paga, em tabelas próprias. O núcleo desta etapa deve ser aditivo; não remover nem renomear o fluxo atual até migração, compatibilidade, rollback e teste de cada vertical.

## Evidência atual (somente TEST)
- Núcleo de 8 tabelas, APIs administrativas, leitura pública e pedido público de horário aplicados no projeto isolado TEST `ejsiymcevzdxeefptvmq`; nada foi aplicado em produção.
- Teste transacional com dados fictícios e `ROLLBACK`: setup de serviço/profissional/expediente, catálogo e disponibilidade públicos, criação de pedido, bloqueio de intervalo sobreposto, duplicata recusada, confirmação manual, registro do que foi realizado e recuperação do histórico do cliente na mesma loja.
- O teste também confirma que loja comum de catálogo não acessa as RPCs de agenda sem modo autorizado. Todas as fixtures (usuário, lojas, cliente e agendamentos) foram revertidas; contagens finais zeradas.
- Confirmado por leitura que as tabelas têm RLS, sem SELECT/INSERT direto de `anon`/`authenticated`; RPCs administrativas negadas a `anon` e disponíveis a `authenticated`, com verificação de `is_store_admin` dentro de cada função.
- Testes SQL transacionais e contratos estáticos não substituem a validação visual/autenticada em navegador, o teste físico no celular ou a revisão de concorrência com duas sessões simultâneas.

## Atualização da fase 2 — painel comum de atendimentos (somente PR/TEST)
- `booking-admin.html` adiciona uma interface reutilizável para `salon` e `catalog_appointments`; o ADM da loja ganha link no menu de Atuação. A página verifica sessão, associação à loja, papel `owner/admin`, ramo e novamente a autorização no servidor.
- A interface configura regras da agenda, serviços/preço/sinal, profissionais e recursos, vínculos serviço-recurso e faixas de expediente; lista solicitações; exige conferência humana antes de confirmar sinal; permite cancelamento/ausência, conclusão com resumo/notas privadas e consulta de histórico pelo telefone dentro da loja.
- A página acessa dados de agendamentos/histórico exclusivamente por RPCs administrativos protegidas, sem SELECT direto das tabelas privadas. As notas são operacionais e não um prontuário médico.
- Draft 088 adiciona a leitura de configuração autorizada e impede confirmar solicitação pública após expirar; protege também contra marcar ausência antes do horário e concluir atendimento futuro ou duplicar conclusão.
- Nenhuma configuração real ou produção foi alterada. Este draft permanece restrito ao projeto TEST e a prévia privada.

## Limites da fatia ainda em andamento
- O núcleo público cobre pedidos `appointment`; `stay` ainda não possui busca/criação pública de reserva por período nem UI de hospedagem/camping. A estrutura atual não é uma implementação pronta para pousada/camping.
- A taxa atual limita por telefone a até 3 solicitações em 10 minutos; ainda não há limitação independente por IP, CAPTCHA ou mitigação completa contra abuso por números falsos. Não considerar a limitação atual defesa anti-spam suficiente.
- Ainda faltam teste concorrente com duas sessões simultâneas, teste visual autenticado do novo painel em prévia privada, revisão independente de segurança/privacidade, lembretes, integração de pagamento online, migração dos registros antigos e diretório regional.
- A configuração de TEST em qualquer página de demonstração é temporária; deve ser removida antes de qualquer merge.
- Não é fluxo comercial pronto para cliente até fechar as lacunas acima e testar em ambiente autorizado.
