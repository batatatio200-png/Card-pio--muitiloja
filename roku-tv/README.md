# Tio Batata TV Roku — aplicativo independente

Canal Roku próprio, em SceneGraph/BrightScript, separado do aplicativo Android e do player já publicado. O código, versão e pacote Roku ficam à parte; não é um modo do APK nem uma página web dentro do Roku.

## Implementado nesta etapa
- tela Roku nativa com identidade visual e navegação pelo controle;
- pareamento por código numérico temporário de 8 dígitos: o app gera o código, exibe para o dono e consulta se o ADM confirmou;
- carregamento, após o pareamento, de dados públicos da loja, opções da TV, cartões de promoção/parceiro, produtos e playlist customizada;
- apresentação de imagens e vídeos diretos MP4/HLS/WebM compatíveis com o Roku;
- verificação periódica do vínculo para pausar a programação se a licença deixar de estar ativa;
- esta cópia está configurada **somente para o Supabase TEST**; não acessa produção.

O código temporário expira em até cinco minutos. O app não chama a função de emitir licença adicional nem a de desvincular terminal. A confirmação no ADM segue a regra de licenças já aplicada pelo servidor; este trabalho não criou pedido de pareamento nem alterou licença em produção.

## Ainda falta
- teste com compilador BrightScript e em um aparelho Roku físico;
- validar o pareamento no TEST em aparelho real;
- compatibilidade de YouTube, intersticiais/avisos de pedidos, clima, relógio e áudio;
- uma promoção aprovada para trocar a configuração TEST por produção e seguir o fluxo existente de licenças;
- publicação/distribuição do canal. O pacote de desenvolvimento não é lançamento na Roku Channel Store.

**Não instalar em aparelhos de cliente ainda.** O pacote só aponta para TEST e a validação física não foi feita.

## Estrutura e instalação
A pasta `roku-tv/` contém o `manifest`, entry point `source/main.brs`, componentes SceneGraph, ícones e splash. Roku documenta esta estrutura e o Developer Mode em:
https://developer.roku.com/dev/docs/developing-scenegraph-applications
https://developer.roku.com/dev/docs/developer-setup

## Testes e pacote
`python3 -m unittest discover -s roku-tv/tests -v`

A PR também executa o compilador BrighterScript em CI e gera um ZIP de desenvolvimento como artefato temporário, para baixar e testar em Roku depois que a compilação passar.
