# Limite geográfico regional — rascunho PR #84

## Escolha do dono da plataforma

Cada delegação pode usar uma das opções:

- **Raio:** escolher um centro no mapa e definir o raio em metros.
- **Área desenhada:** marcar vértices no mapa para formar um polígono simples.

O dono define a região antes de ativar. O painel regional exibe o limite escolhido e exige uma localização para cada loja nova. A loja continua não publicada e pendente de aprovação; o dono deve verificar o endereço/localização antes de liberar.

## Validações e segurança no servidor

- Geometria verificada no PostgreSQL, não confiada ao JavaScript.
- Polígonos nulos, repetidos, colineares, auto-intersectantes ou que cruzem o antimeridiano são recusados.
- Criação de loja e edição da fronteira se sincronizam pelo lock da delegação.
- A região não pode mudar se excluir uma loja licenciada já cadastrada; localização de loja regional não pode ser movida para fora.
- Delegação não ativa sem fronteira; a RPC antiga de criação sem coordenadas é removida.
- RLS habilitado e sem acesso direto do cliente à tabela geográfica; alterações ficam em trilha de auditoria privada.
- Uma localização marcada no mapa é declaração, não prova do endereço. A aprovação manual continua necessária.

## Testes concluídos em TEST

- Raio e polígono: pontos dentro/fora classificados; criação dentro aceita e fora recusada.
- Movimento de localização para fora e edição de área que exclua loja existente recusados.
- Ativação antes de configurar área recusada; depois aceita; só o dono configura a região; conta regional vê sua própria região e não pode editá-la.
- Geometrias auto-intersectantes, repetidas, colineares, nulas e com cruzamento internacional recusadas.
- Auditoria registra a mudança pelo ator correto, sem leitura por anon/authenticated.
- Testes transacionais revertidos; fixtures removidas e contagens finais zeradas.
- Interface interativa dos painéis verificada em prévia privada com backend fictício. Não houve gravação real através da interface.
- Teste HTTP com autenticação Supabase real em TEST usando três contas fictícias: dono cria delegação, ativação sem limite falha, terceiro não configura, dono define região/ativa, regional enxerga só seu escopo, localização fora é recusada, localização dentro é aceita e quota é respeitada. Contas e demais dados fictícios foram apagados após o teste.
- Teste da interface real com sessão autenticada e projeto TEST: dono fictício criou uma delegação de raio, salvou área e ativou; regional fictício teve um ponto fora recusado e criou loja em ponto dentro. O banco confirmou a loja não publicada e pendente, e a licença reservada; dados fictícios removidos e contagens zeradas. As páginas de teste apenas trocaram a configuração para o projeto TEST e adicionaram login fictício.
- Teste da interface autenticada para polígono com projeto TEST: dono fictício desenhou e salvou quatro vértices, ativou a delegação fictícia, regional teve ponto fora recusado e criou loja fictícia dentro da área. Banco confirmou loja não publicada, aprovação e licença pendentes. Fixtures e usuários fictícios removidos; contagens de teste zeradas.
- Teste físico no celular ainda pendente.

## Ainda não publicado

PR #84 está em draft. A migration `064_regional_geographic_scope.sql` foi aplicada apenas ao projeto TEST para validar; não foi aplicada à produção. Falta revisão final antes de merge/publicação. A interface usa Leaflet e tiles OpenStreetMap via CDN.
