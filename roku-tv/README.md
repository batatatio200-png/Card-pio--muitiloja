# Roku TV — etapa 1 (prévia nativa)

Pacote inicial Roku em SceneGraph/BrightScript, isolado da TV Android e do player publicado.

## O que esta etapa faz
- inicia um canal nativo para Roku;
- mostra a identidade visual do Tio Batata e uma navegação simples pelo controle remoto;
- deixa explícito que esta versão ainda é uma prévia local.

## O que ainda não faz
- não conecta ao Supabase nem lê programação, mídia, pedidos ou dados pessoais;
- não pareia nem registra dispositivos;
- não cria, altera ou consome licenças e não toca conteúdo de produção.

## Instalação de desenvolvimento
O pacote segue a estrutura de canal SceneGraph documentada pela Roku. Para teste físico, ative o Developer Mode no aparelho e instale o ZIP de desenvolvimento pelo Development Application Installer. Instruções oficiais: https://developer.roku.com/dev/docs/developer-setup

## Decisão necessária antes da integração real
Como Roku é um novo aparelho, a etapa seguinte deve definir com o dono da loja se haverá uma licença de tela própria para Roku ou outro fluxo autorizado. Não reutilizar um slug/licença de produção como forma de contornar o controle de licenças. Só depois disso integrar programação ativa, player e pedidos.

## Validar os arquivos
`python3 -m unittest discover -s roku-tv/tests -v`
