# Tio Batata TV Roku — aplicativo independente

Canal Roku nativo em SceneGraph/BrightScript, separado do aplicativo Android e do player já publicado. O código, a versão e o pacote Roku ficam à parte.

## Pronto para primeiro teste de desenvolvimento
- Pareamento Roku por código temporário de 8 dígitos, com confirmação do administrador no ADM. Cada Roku recebe uma credencial aleatória própria de 256 bits, e o servidor guarda apenas seu hash.
- RPCs Roku aplicados e verificados **somente no Supabase Tio Batata TV Integration Test**. A confirmação ainda segue o controle de licença existente do ADM; não foram criadas licenças.
- Carrega a playlist de TV atribuída ao terminal ou, quando não houver, conteúdos da vitrine/playlist.
- Suporta imagens e vídeos diretos MP4/HLS/WebM. YouTube, intersticiais, clima, relógio e áudio ainda não estão implementados.
- Com avisos habilitados, consulta pedidos pelo RPC Roku protegido e intercala até dois pedidos após três conteúdos; mostra número, status, mesa, primeiro nome, primeiro nome do garçom e itens.
- Revalida a licença periodicamente e pausa o player se o servidor negar o vínculo.
- Build 4: corrige a causa do diagnóstico anterior: os nós Timer e a Task de rede foram anexados à árvore SceneGraph. Sem essa ligação, callbacks e watchdogs não executam. Agora a tela mostra BUILD 4; as requisições têm limite de 10 segundos e o watchdog informa estado/falha após 18 segundos, em vez de ficar indefinidamente em “Gerando seu código”.

## Testes executados
- Compilação BrighterScript concluída; ZIP Roku de desenvolvimento gerado.
- 4 testes de contrato local passaram e os dois XML passaram no parser.
- No Supabase TEST: o RPC criou um código temporário com credencial de 64 caracteres hexadecimais; terminal inexistente/segredo inválido não recebeu conteúdo; RPC de pedidos negou acesso sem autenticação do terminal.
- Nenhum Roku físico foi testado ou pareado. Um pedido de pareamento temporário de teste foi criado durante o smoke test; expira em até cinco minutos e será limpo pela rotina de expiração do próprio RPC.

**Pacote somente para teste técnico em Roku de desenvolvimento. Não é lançamento para clientes nem publicação na Roku Channel Store.** Não aponta para o Supabase de produção. O pareamento físico depende do ADM aprovar o código e de licença de TV livre no ambiente usado.

## Teste físico
Ative Developer Mode no aparelho Roku, instale o ZIP de desenvolvimento pelo Development Application Installer e valide imagem, vídeo, controle e rede. O primeiro pareamento requer confirmar o código no ADM. A documentação oficial está em:
https://developer.roku.com/dev/docs/developing-scenegraph-applications
https://developer.roku.com/dev/docs/developer-setup

Para rodar os testes locais:
`python3 -m unittest discover -s roku-tv/tests -v`
