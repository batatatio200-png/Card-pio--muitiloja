# Tio Batata TV Roku — piloto de produção

Canal Roku nativo SceneGraph/BrightScript, separado do aplicativo Android e do player já publicado. Pacote Roku de piloto apontado para o Supabase de produção da Tio Batata no ambiente de produção.

## Build 17 — playlists por terminal e regras de rotação
- Composição inspirada na TV Android: arte e vídeo permanecem à esquerda dentro da área fixa de 685 × 535; imagens usam scaleToFit para se adaptar proporcionalmente ao espaço sem cortes nem ultrapassar os limites, enquanto o painel lateral mostra título/descrição e avisos temporários com até cinco pedidos por página; a arte aparece à esquerda e a descrição do produto não fica por baixo do cartão. O Roku consulta pedidos a cada dois segundos, mostra uma página por dez segundos ao detectar um pedido/alteração e volta à programação. Paleta reproduzida: fundo #100E0D, painel #211B17, acento dourado #FFC247, texto principal branco e texto secundário #E8DED4. O conteúdo da playlist continua alternando normalmente.
- Playlists atribuídas individualmente a cada terminal, com reutilização da mesma playlist em várias TVs; ordem sequencial ou aleatória; duração, intervalo de datas, dias da semana e faixa horária configuráveis por mídia. As regras de agenda são interpretadas pelo relógio local do Roku e reavaliadas periodicamente somente nas playlists com regras, evitando interromper reprodução sem agenda.
- Na recuperação de vínculo revogado, limpa apenas a credencial local inválida, solicita novo código de pareamento automaticamente e mantém a programação/playlist no servidor intacta. Tela de pareamento separa título, código e explicação para evitar sobreposição.
- Textos do cabeçalho de diagnóstico e rodapé (“aplicativo Roku pareado seguro”, “programação da loja / canal Roku independente”) ficam ocultos durante a programação.
- Relógio local do Roku e data no cabeçalho; temperatura atual solicitada ao Open-Meteo usando `show_weather`, latitude/longitude e cidade já salvas para a loja.
- Clima atualiza a cada 15 minutos; relógio atualiza a cada segundo. Se o clima estiver desligado ou sem coordenadas, o indicador fica oculto.
- Consulta de clima é somente GET ao host fixo `api.open-meteo.com`; credenciais Supabase não são enviadas a esse host.
- Preserva endpoint de produção, registro `TioBatataRokuProduction`, autenticação e pareamento existentes.

## Conteúdo e limites do piloto
- Carrega a playlist de TV atribuída ao terminal ou os conteúdos permitidos pela configuração da loja.
- Suporta imagens e vídeos diretos MP4/HLS/WebM. YouTube, intersticiais e áudio ainda não estão implementados.
- Avisos de pedidos consultam RPC protegido e exibem campos limitados: número, status, mesa, primeiro nome, garçom e itens.
- Nenhuma licença, pareamento ou configuração de terminal existente foi alterada nesta etapa de layout.

## Validação
- O painel lateral de pedidos atualiza pelo RPC protegido; dados de arte/descrição ficam no painel ao lado. Clima Open-Meteo respondeu para as coordenadas salvas da loja: 17,1 °C no momento da conferência (valor dinâmico).
- BrighterScript, testes locais de contrato e XML precisam passar antes de compartilhar o ZIP.
- Ainda falta validar este layout visualmente no Roku físico; não declarar o novo visual concluído até conferir foto após instalação.

**Sideload técnico de produção; não é lançamento para clientes nem publicação na Roku Channel Store.**

## Instalação
Use Developer Mode e Development Application Installer no Roku, faça upload do ZIP sem descompactar e instale. Confirme BUILD 17. A instalação usa o registro Roku de produção existente para tentar preservar o vínculo. Se aparecer código novo, não aprove: envie uma foto primeiro.
