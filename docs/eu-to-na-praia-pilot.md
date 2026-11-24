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
