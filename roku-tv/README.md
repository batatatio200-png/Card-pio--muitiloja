# Tio Batata TV Roku — piloto de produção

Canal Roku nativo SceneGraph/BrightScript, separado do aplicativo Android e do player já publicado.

## Build 8 — Pacote Roku de produção
- Aponta exclusivamente para o Supabase de produção da loja Tio Batata no ambiente de produção.
- Usa `TioBatataRokuProduction`, uma seção de registro local separada para não reutilizar o vínculo TEST que ficou no Roku.
- Requisição assíncrona, timeout de 10 s, leitura de corpo e status pelo evento de rede; watchdog visual de 18 s.
- A migration Roku foi aplicada e verificada em produção. O ADM já aceita código numérico de 8 dígitos.
- Há uma licença Roku addon adicional ativa e livre, liberada após a solicitação do dono.
- O código expira em cinco minutos; somente a confirmação manual no ADM vincula o Roku à loja e associa a licença.

- Layout em duas colunas: pôster até 746 × 420 (preserva a proporção da arte quadrada, área 42% mais alta que a anterior), vídeo à esquerda e descrição/pedidos à direita.

## Conteúdo e limites deste piloto
- Carrega a playlist de TV atribuída ao terminal ou os conteúdos permitidos pela configuração da loja.
- Suporta imagens e vídeos diretos MP4/HLS/WebM. YouTube, intersticiais, clima, relógio e áudio ainda não estão implementados.
- Avisos de pedidos consultam RPC protegido e exibem campos limitados: número, status, mesa, primeiro nome, garçom e itens.
- Nenhuma TV existente, licença atual, playlist ou pareamento anterior foi alterado.

## Testes concluídos e pendência
- BrighterScript compilado; testes locais de contrato e XML validados. Layout novo ainda aguarda conferência visual no Roku físico.
- Migration, funções e permissões verificadas no Supabase de produção.
- Ainda falta instalar e testar este pacote específico no Roku físico e confirmar o código no ADM. O uso de programação real só fica comprovado após essa etapa.

**Pacote de sideload para piloto técnico. Não é publicação na Roku Channel Store nem versão para clientes.** Não use o código numérico em qualquer outro ambiente.

## Instalação
Use Developer Mode e Development Application Installer no Roku, faça upload do ZIP sem descompactar e instale. Ao abrir, confirme que aparece BUILD 8. O código gerado deve ser digitado na seção TV / Totem → Vincular TV do ADM de produção da loja Tio Batata, dentro de cinco minutos. Não aprove no ADM de teste.

Documentação oficial:
https://developer.roku.com/dev/docs/developing-scenegraph-applications
https://developer.roku.com/dev/docs/developer-setup
