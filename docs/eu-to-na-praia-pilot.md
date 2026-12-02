# Eu Tô Na Praia — piloto do guia de Bertioga

Página isolada `eu-to-na-praia.html`; não altera a Tio Batata, o `index.html`, o checkout nem pedidos. Protótipo estático, sem cadastro de comerciantes, reservas, raspadinhas ou serviço de dados.

## Identidade e reuso

Marca, cidade, chamada e texto ficam em `eu-to-na-praia-config.js`. Para rebatizar para um cliente, substitua esses campos e o arquivo de logo em `assets/`. A marca ainda não tem um editor de painel: essa edição precisa ser feita no arquivo até uma fase própria de administração de marca.

## Localização e QR

- A página não pede localização ao abrir. O visitante escolhe “Usar minha localização”.
- A permissão do navegador é usada apenas para mostrar o marcador “Você está aqui” nesta tela. A coordenada não é enviada ao painel nem armazenada; o provedor cartográfico pode receber requisições dos blocos referentes à área que aparece na tela. Não há associação com QR.
- Negar a permissão não bloqueia o mapa nem a exploração do conteúdo de Bertioga.
- QR não é requisito; qualquer pessoa pode abrir a URL pública diretamente.

## Conteúdo e segurança editorial

- Primeira seleção de mapa: Praia da Enseada, São Lourenço, Itaguaré e Forte São João. Coordenadas/links a partir de resultados do Google Maps; textos de contexto e links oficiais da Prefeitura.
- Informações sobre 12 trilhas e exigência de monitores conferidas no portal oficial em 24/11/2026. A exceção da trilha autoguiada e o agendamento aparecem na própria página da Prefeitura.
- Destaque natalino foi publicado em 19/11/2026 e informa programação de 20/11 a 23/12; requer revisão/retirada após o período. Horários e locais devem ser confirmados na fonte oficial.
- Mapa cartográfico por OpenStreetMap/Leaflet, com atribuição visível. Não armazena posição do visitante.

## Combinados de praia (revisado em 24/11/2026)

- Destaque colocado logo depois da apresentação, com uma chamada positiva e resumo visível de regras, antes das novidades e do restante do guia.
- Prefeitura: seu alerta publicado em 06/11/2023 informa proibição de camping e churrasco e lista animais/caixas de som entre práticas proibidas; por ser publicação antiga, a página avisa que visitante deve checar atualização antes do passeio.
- Tendas: matéria do g1 de 26/12/2025 cita a orientação da Prefeitura de Bertioga: uso individual ou estritamente familiar, sem delimitação de espaço nem estruturas fixas. O resumo marca como orientação a confirmar, não parecer jurídico.
- Não inferir que uma regra de município vizinho vale em Bertioga. Não publicar valor de multa nem regra sobre coolers/guarda-sóis sem fonte municipal atual.

## Limites desta etapa

Sem integração com o Painel Regional, gestão de parceiros, notícias automáticas, cadastro editorial, fotos licenciadas, reservas, compra, raspadinha ou publicação em produção. Essas fases exigem implementação e validação próprias. A página é apenas um protótipo para revisão do conceito.


## Próxima tela: experiências e origem do QR (prévia privada)

- Mantém-se a página inicial e o bloco dos combinados; o CTA principal abre `eu-to-na-praia-experiencias.html`, tela separada com carrossel horizontal de experiências/dicas de fontes públicas verificadas.
- A tela lê `tipo` (direto, barraca, hospedagem ou camping) e `origem_nome` somente para ajustar texto e ocultar a categoria repetida: vindo de hospedagem/camping não mostra hospedagens/campings; vindo de barraca não mostra a categoria de barracas. O QR direto apresenta todas as categorias gerais. Isso é lógica de interface nesta prévia, ainda sem catálogo/listagem de parceiros.
- O conteúdo editorial inicial usa Portal de Turismo da Prefeitura, páginas oficiais de praias e trilhas. Passeios de escuna são apresentados como ideia citada no portal, sem afirmar disponibilidade; o visitante precisa confirmar agenda com o operador.
- As categorias de hospedagem/camping e serviços de barracas aparecem como avisos de que ainda não há estabelecimentos verificados cadastrados; não inventar nomes, vagas, preços, agendamento ou parceria.
- Se um QR já levar `loja=<slug-publicado>`, a prévia mostra um botão interno para `web.html?loja=<slug>`; o cardápio público existente resolve nome e logo da loja pelo slug. Ainda não há cadastro/mapeamento do QR do guia para uma loja parceira, nem fluxo comercial/admin deste projeto. Não usar links de teste para pedidos reais.
- Somente PR/Deploy Preview privado; não mesclado, sem publicação no site de produção.


## Destaques de praias regionais (revisado em 24/11/2026)

- Carrossel acrescenta Itaguaré com referência municipal à praia preservada e sem comércio, recomendando conferir acesso/regras do parque.
- A seleção atual destaca Riviera de São Lourenço (Bertioga) no lugar da antiga opção regional Prainha Branca. A Prefeitura de Bertioga destaca infraestrutura/comércio na Riviera e descreve Praia de São Lourenço; não prometer disponibilidade de serviços.
- A fala “Praia do Uno” foi interpretada provisoriamente como Barra do Una: fonte de turismo de São Sebastião mostra que é outro município. O card indica o município e não sugere proximidade/rota validada; o usuário confirmou que era Barra do Una.
- Eventos/passeios de escuna antigos não foram publicados como disponíveis agora. Barra do Una aparece como destino de São Sebastião, separado das praias de Bertioga; não há recomendação automática de proximidade.


## Fluxo por praia e regras antes das atrações (prévia)

- Tela de experiências passa a começar pela escolha da praia; experiência/carrossel fica oculto até selecionar uma praia, ler o resumo e tocar “Entendi — ver o que tem por aqui”.
- Para cada praia selecionável, mostrar nome e município e orientação ligada à municipalidade correspondente: praias de Bertioga usam aviso municipal como resumo com aviso de antiguidade; Riviera de São Lourenço aponta as fontes municipais de Bertioga; Barra do Una aponta Turismo de São Sebastião e diz explicitamente que não se deve aplicar automaticamente regra de Bertioga.
- Links abrem fonte oficial/municipal antes da descoberta de conteúdo. O botão de continuar é um passo de navegação, não declaração legal de que o visitante leu ou aceitou termos.
- QR pode levar `praia=<chave>` para abrir regras daquela praia; o mapa/descoberta completa e o conteúdo de parceiro permanecem sem integração/cadastro nesta etapa.
- Não há fiscalização de aceitação, GPS, comparação de proximidade ou parceiros atuais.
- Após continuar, o carrossel mostra apenas o card da praia selecionada; praias sem conteúdo confirmado exibem aviso de preparação. Categorias e outras praias ficam ocultas para não misturar destinos. O resumo de Bertioga indica que a fonte é de 2023.


## Ajuste de chamada e Riviera (24/11/2026)

- A chamada agora convida a ver o que há para curtir nas praias, sem perguntar qual a pessoa já conhece. A pessoa seleciona uma opção, confere primeiro os combinados e segue para o conteúdo daquela praia.
- Riviera de São Lourenço substituiu Prainha Branca na seleção. A Prefeitura de Bertioga descreve infraestrutura/comércio na área e mantém página específica para Praia de São Lourenço.
- Para Riviera, o resumo de regras aponta o aviso municipal geral de Bertioga, datado de 06/11/2023, sem afirmar que sejam regras especiais da Riviera; avisa para confirmar condições e serviços atuais.
- Link oficial da praia: https://www.bertioga.sp.gov.br/turismo/pontos-turisticos/praias/praia-de-sao-lourenco.



## Apresentação de prospectos e adesão (prévia, 24/11/2026)

- Depois de selecionar praia e ler os combinados, mostrar um showcase visual por praia com alguns candidatos de fonte pública: imagem, nome, tipo e região, sem tratar como parceiro confirmado. Cada card tem CTA “Sou responsável — quero anunciar”.
- O CTA abre um modal demonstrativo que explica confirmação do perfil, escolha de plano/módulos e ativação após aprovação. Não coleta nem envia dados, e informa que cadastro, preço/plano, pagamento e confirmação ainda não estão conectados.
- O texto explica a proposta de divulgação cruzada entre negócios que aderirem, sem promessa de alcance.
- Fotos são uma demonstração obtida via Google Places, com crédito no card. URLs de foto da API são temporárias/cacheáveis por um dia; não usar esses endereços como ativos permanentes de produção. Antes de qualquer publicação real, substituir por imagens enviadas/consentidas pelo comércio ou por integração permitida e estável, verificar identidade do responsável e confirmação/adesão.
- O conteúdo é estático e a lista é parcial, não exaustiva. Nada foi contatado, contratado, cobrado ou publicado como parceiro. PR/deploy preview privado; fluxo comercial real pendente de decisão de planos/preços, termos, captura de interesse, integração e pagamentos.



## Prospectos confirmados pelo responsável (24/11/2026)

- O responsável do projeto confirmou que conhece e sabe que existem em Bertioga: Barraca da Dai, Barraca do Carlinho, Point da Família, Barraca da Hélia, Sol e Mar, Barraca do Careca e Barraca do Denis. Confirmar existência com ele não significa parceria/contratação.
- Nesta revisão visual foram incluídos cards para Barraca da Dai, Barraca do Carlinho (listagem pública escreve “Carlinhos”), Point da Família, Sol e Mar Barraca de Praia, Barraca do Careca e Barraca do Denis. Os registros públicos informam setores diferentes: Centro/Vila Clais, Maitinga e Vista Linda; exibir a região explicitamente para não sugerir que todos ficam no mesmo trecho. Careca e Denis devem permanecer como dois prospectos distintos por confirmação do responsável, apesar dos endereços aproximados no Maps.
- “Barraca da Hélia” foi confirmada verbalmente pelo responsável. Na atualização de 24/11/2026, ele informou que ela fica em Maitinga entre a Barraca do Carlinho e a Barraca da Dai. Não foi identificada ficha pública inequívoca nem foto correspondente; o showcase mostra card temporário na ordem informada com placeholder “Foto a confirmar”, sem reutilizar imagem de Hellen/Ellen ou de outra barraca.
- Imagens da demonstração são referências do Google Places com atribuição; suas URLs podem expirar. Para produto publicado, obter foto oficial autorizada ou integração com uso permitido; não assumir autorização comercial de qualquer imagem apenas por estar pública.
- Nenhum dos estabelecimentos foi contatado. A lista e a página continuam sendo uma amostra de prospectos, não inventário completo.


- A prévia privada foi atualizada com um sétimo card, “Barraca da Hélia”, em Maitinga entre Carlinho e Dai segundo informação direta do responsável. Foto e ficha pública exata continuam pendentes; o card deixa isso explícito.



## Expansão do levantamento no trecho Maitinga (24/11/2026)

- A pedido do responsável, a prospecção se estende além de barracas para pousadas/hospedagens e comércios próximos ao trecho do Carlinho e da Dai. Pesquisas públicas em Google Places foram executadas com ponto de referência em Maitinga e raio aproximado de até 1,8 km; distâncias, quando citadas, são de linha reta e não distância por ruas. O recorte é uma amostra de busca, não inventário completo nem prova de operação presencial.
- A prévia da Enseada recebeu 7 referências de hospedagem: POUSADA MAITINGA, Cádiz Pousada e Lazer, Pé na Areia Hotel Pousada, Inn 12 Acquaville, Pousada La Naila, Pousada do Francês Bertioga e Praia Maitinga - Hospedagem. Fichas públicas localizam as primeiras quatro em Maitinga; La Naila e Pousada do Francês aparecem em Jardim Rio da Praia; o último resultado usa “Vila Agao” no endereço retornado. Não presumir que todas ficam imediatamente ao lado da barraca.
- Também foram incluídos 5 estabelecimentos de outros tipos na amostra: Bella Casa Pães e Doces, Farma Saúde, Supermercado Krill, Dom Miguel Espaço Gourmet e Sorveteria Napoleta Bertioga. Regiões/endereço ficam visíveis no card, com link para conferir a ficha individual no mapa.
- O conjunto anterior de barracas foi mantido; cartões são marcados como prospectos, não parceiros. O filtro de QR continua ocultando outras barracas para QR de barraca e hospedagens para QR de hospedagem.
- Os endereços de imagens do Google Places podem expirar e o acesso público não equivale a autorização de republicação. Cada card credita a imagem pública; antes de exposição duradoura, pedir imagem oficial/autorizada. Nada foi contatado.
- Busca nominal por “Barraca da Thaia/Thais” no Maitinga não encontrou correspondência inequívoca (resultados irrelevantes ou de outras cidades). Não criar card separado até confirmar nome/endereço com o responsável.


## Organização visual dos prospectos por categoria (24/11/2026)

- A vitrine agora divide cards em seções distintas com título e quantidade: Barracas, Hospedagem, Restaurantes e Outros comércios e serviços. Categorias sem resultados não aparecem; cards mantêm sua região, fonte de foto e link para mapa.
- O grupo “Outros comércios e serviços” reúne padaria, farmácia e mercado. O restaurante Dom Miguel entra em “Restaurantes”.
- Os filtros de tipo de QR permanecem aplicados antes de organizar os grupos: QR de barraca não repete barracas; QR de hospedagem não repete hospedagens.

- Botões de filtro exibem “Todas” ou uma categoria disponível; escolha visual não altera nem grava dados. As fichas de restaurantes de Itaguaré e Barra do Una têm categoria explícita para continuar aparecendo em suas praias.


## Passeio de escuna — protótipo de experiência (24/11/2026)

- Incluído na categoria “Passeios e experiências” um prospecto identificado pela ficha pública como “Passeio de Escuna em Bertioga - barco do pirata”, com localização/endereço no Centro, link do mapa, perfil de imagem atribuído e site público da Escuna Gênesis. Não houve contato; vínculo entre a ficha e operação comercial deve ser confirmado com o responsável.
- A página `eu-to-na-praia-escuna-demo.html` mostra dois modos: visitante seleciona data, horário de saída e quantidade de ingressos; responsável define a data e, para cada saída, a hora de partida e até quando aceita a compra. “Preço” deixa claro que seria definido pelo operador.
- Horários iniciais 10:00/14:00 e limites 09:00/13:00 são fictícios para a demonstração, editáveis apenas na tela. Validação impede limite igual ou posterior à partida. O operador pode adicionar/remover saídas e enviar as escolhas para a visualização do visitante dentro da mesma página.
- A ação do visitante simula seleção e repete que não é reserva, ingresso nem confirmação. Não há backend, capacidade, pagamento, envio de dados nem persistência. Nenhum prazo, tarifa ou horário real da Escuna Gênesis é afirmado.
- Informações sobre saída pelo Canal de Bertioga e atrações a bordo aparecem no site público consultado, mas devem ser confirmadas pelo responsável antes de uso promocional. Imagem tem crédito Google Maps e permissão para uso permanente não foi confirmada.
- Botão do card abre a demonstração. A vitrine continua privada e não foi publicada em produção; nada foi enviado à empresa.


## Categoria Adegas e tabacarias (24/11/2026)

- Incluída na vitrine privada a categoria própria “Adegas e tabacarias”, com fichas de fontes públicas do Google Maps: Adega & Tabacaria Siqueira (Centro), Smoke Culture headshop (Centervalle), Salsa Tabacaria Headshop (Jardim Albatroz), Tabacaria Bert's narguilé (Jardim Vicente de Carvalho), Adega Diretoria Drinks, Adega Litoral e Adega Império Drink’s (Maitinga), e ADEGA CAMALEÃO (Centro).
- Cada card apresenta bairro/região conforme o endereço público e a imagem com crédito apontado pelo Google Maps, além de link para a ficha do mapa. Prospectos distribuídos em Bertioga, não necessariamente próximos entre si nem todos na orla.
- Listagem é uma amostra e snapshots públicos não confirmam funcionamento presencial, identidade atual, parceria, disponibilidade ou autorização para republicar imagens. Sem contato com os negócios. Revisar e substituir por imagens autorizadas antes de divulgação pública.
- Pesquisa via Places retornou mais candidatos e resultados paginados; cobertura parcial, aberta para correções e expansão.

## Pulseirinha de proteção e instalação no celular — etapa inicial (24/11/2026)

- A apresentação principal agora destaca pulseirinha por QR e página web instalável, com chamada adicional na área de avisos/combinados. O texto informa até dois perfis infantis por responsável, dados autorizados e ponto atualizado manualmente; sem rastreamento automático.
- Incluídos manifest e ícones para adicionar o guia à tela inicial como página web instalável. Não há novo service worker nem cache offline: o projeto já possui um worker de notificações na raiz, que não deve ser substituído. A instalação efetiva depende do navegador/aparelho e precisa ser validada em Android/iPhone reais.
- Nova página `eu-to-na-praia-pulseirinha-demo.html` é somente demonstração local da seleção de dois perfis/apelidos fictícios e ponto de referência fictício. Não há login, QR funcional, gravação, transmissão ou rastreamento. A página avisa para não inserir dados reais.
- Testes estáticos verificam os links de entrada, limite de dois perfis, permissões de exibição, ausência de envio/armazenamento no protótipo e integridade do manifest/ícones. Esses testes não substituem teste físico de instalação, leitura do QR ou auditoria de backend.
- Login, conta por responsável, compartilhamento seguro de até dois perfis infantis, criação/revogação de QRs e página pública restrita a dados autorizados continuam pendentes. Não usar a demonstração como ferramenta real de proteção/emergência.

## Página de leitura da pulseirinha — teste de fluxo (24/11/2026)

- Protótipo atualizado para mostrar fluxo com dois perfis fictícios: responsável preenche nome/telefone de exemplo, identifica a criança e informa manualmente a barraca/ponto. Pode escolher se o primeiro nome do responsável, nome/identificação da criança e ponto aparecem na página de leitura simulada.
- Ao simular a leitura, a página exibe a marca Eu Tô Na Praia, “Você encontrou esta criança?”, orientação para procurar o salva-vidas e pedir ajuda a funcionário de barraca, ponto autorizado e botão “Ligar para o responsável”. Telefone não é exibido no mock; o botão é deliberadamente inerte, não chama ninguém. Não há QR real, login, salvamento ou envio.
- A chamada direta via link de discador pode ocultar o telefone visualmente, mas o aparelho recebe o número; ocultá-lo também do dispositivo exige serviço de intermediação de chamadas. Avaliar privacidade, custos e regras antes da arquitetura final.
- Em produção: autenticação do responsável, proteção dos dados, consentimentos granulares, QR aleatório revogável por perfil, página pública mínima, botão de chamada validado, fluxo de emergência e testes de abuso/segurança ainda são pendentes. Não usar dados reais nem apresentar a demonstração como sistema de proteção ativo.
