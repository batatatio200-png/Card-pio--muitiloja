# Tio Batata TV Roku — aplicativo independente

Canal Roku próprio, em SceneGraph/BrightScript, separado do aplicativo Android e do player já publicado. Código, versão e pacote Roku ficam à parte; não é um modo do APK nem uma página web dentro do Roku.

## Implementado no código da PR
- tela Roku nativa com identidade visual e navegação pelo controle;
- fluxo para solicitar código temporário de 8 dígitos e esperar a confirmação do dono no ADM;
- proposta de credencial aleatória de 256 bits guardada no registro local do canal, com hash no servidor; ID público do terminal não é tratado como senha;
- carregamento da playlist atribuída ou, na ausência dela, conteúdos da vitrine/playlist da loja;
- imagem e vídeo direto MP4/HLS/WebM; YouTube fica pendente;
- quando habilitado, estrutura para consultar pedidos e intercalar até dois pedidos após três conteúdos, exibindo somente número, status, mesa, primeiro nome, primeiro nome do garçom e itens;
- verificação periódica do vínculo e licença.

## Estado de validação
A migração `20261127050000_roku_secure_pairing_and_orders.sql` e o código cliente estão em revisão na PR. **A migração ainda não foi aplicada nem validada no Supabase TEST.** Os testes locais são de contrato/estrutura, não de execução BrightScript nem do backend.

**Não instalar nem distribuir esta versão.** O compilador BrighterScript e um Roku físico ainda não foram usados, o endpoint de produção não está configurado e o fluxo de licença/distribuição não foi validado. Nenhum Roku foi pareado e nenhuma licença de produção foi alterada.

## Ainda falta
- aplicar e testar a migração exclusivamente no projeto Tio Batata TV Integration Test;
- compilar e instalar num Roku físico; corrigir o que surgir;
- validar pareamento confirmado pelo ADM, persistência da credencial, reprodução, pedidos, reconexão e revogação;
- atualizar mudanças de playlist sem interromper a tela; adaptar YouTube, intersticiais, clima, relógio e áudio;
- só após a validação e autorização, preparar a configuração de produção e publicar/distribuir o canal Roku.

## Estrutura
A pasta `roku-tv/` inclui o `manifest`, entry point `source/main.brs`, componentes SceneGraph, ícones, player em desenvolvimento, migração de backend e testes. Documentação oficial Roku:
https://developer.roku.com/dev/docs/developing-scenegraph-applications
https://developer.roku.com/dev/docs/developer-setup

Testes locais:
`python3 -m unittest discover -s roku-tv/tests -v`
