# Tio Batata TV Roku — aplicativo independente

Canal Roku próprio, em SceneGraph/BrightScript, separado do aplicativo Android e do player já publicado. O código, a versão e o pacote Roku ficam à parte; não é um modo do APK nem uma página web dentro do Roku.

## Implementado nesta etapa
- tela Roku nativa com identidade visual e navegação pelo controle;
- pareamento por código temporário de 8 dígitos: o app gera o código e aguarda o administrador confirmar no ADM;
- depois do vínculo, lê a loja e opções públicas da TV usando a configuração **somente do Supabase TEST**;
- toca a playlist de TV atribuída ao terminal ou, quando não houver, os conteúdos da vitrine/playlist da loja;
- mostra imagens e vídeos diretos MP4/HLS/WebM compatíveis com o Roku; YouTube requer adaptação própria e segue pendente;
- se a loja habilitou avisos de pedidos, consulta o RPC existente e intercala até dois pedidos depois de cada três conteúdos, mostrando somente número, status, mesa, primeiro nome, primeiro nome do garçom e itens;
- verifica o vínculo/licença a cada minuto e pausa o conteúdo se o servidor informar que o terminal já não está ativo.

O código temporário expira em até cinco minutos. A confirmação continua obedecendo as regras de licenças já aplicadas no backend. O app não emite licenças, não desvincula terminais e esta etapa não abriu pedido de pareamento nem alterou licença em produção. **Nenhum aparelho Roku está pareado ainda.**

## Ainda falta antes de uso
- compilar com BrighterScript e corrigir eventuais avisos/erros de compilação;
- instalar e validar em aparelho Roku físico: pareamento, imagem/vídeo, pedidos, controle remoto e reconexão;
- dar suporte aos outros recursos da TV, como YouTube, intersticiais, clima, relógio, áudio e atualização de playlist sem reiniciar;
- após validar TEST, obter autorização para apontar o canal à produção;
- decidir e executar a distribuição do aplicativo Roku. O ZIP de desenvolvimento não é lançamento na Roku Channel Store.

**Não distribuir nem instalar em Roku de cliente ainda.** O backend desta PR é TEST e não houve compilação por ferramenta Roku nem teste físico.

## Estrutura e validação local
A pasta `roku-tv/` tem `manifest`, entry point `source/main.brs`, componentes SceneGraph, imagens e testes. A documentação Roku descreve o pacote e o Developer Mode:
https://developer.roku.com/dev/docs/developing-scenegraph-applications
https://developer.roku.com/dev/docs/developer-setup

Rode os testes de estrutura/segurança com:
`python3 -m unittest discover -s roku-tv/tests -v`
