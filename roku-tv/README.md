# Tio Batata TV para Roku — aplicativo independente

Este é um aplicativo/canal Roku próprio, separado do aplicativo Android e do player já publicado. Tem seu próprio pacote instalável Roku e será distribuído/testado como um app Roku independente; não é um modo alternativo do app Android nem uma página web dentro do Roku.

Este diretório contém a etapa 1 em SceneGraph/BrightScript. Ele permanece isolado da TV Android e do player publicado.

## Produto e instalação separados
- nome do canal/aplicativo: **Tio Batata TV para Roku**;
- pacote para instalação Roku, criado separadamente do APK Android;
- código, versão e fluxo de publicação Roku independentes;
- quando conectado ao sistema, o Roku terá vínculo/licença próprio aprovado pelo dono, sem ocupar, reutilizar ou alterar uma licença de outro aparelho.

O ZIP de desenvolvimento é só um pacote de prévia para instalação/sideload em Roku; não equivale a publicação na Roku Channel Store.

**Não distribuir este pacote como versão pronta para clientes ainda:** falta compilar/instalar em um aparelho Roku real e concluir o vínculo/licença Roku independente.

A prévia desta etapa não acessa Supabase, loja, pedidos nem licenças.

## O que esta etapa faz
- inicia um canal Roku nativo SceneGraph/BrightScript;
- mostra a identidade Tio Batata e navegação com controle remoto;
- deixa explícito que esta versão ainda é uma prévia local.

## O que ainda não faz
- não conecta ao Supabase nem lê programação, mídia, pedidos ou dados pessoais;
- não pareia nem registra dispositivos;
- não cria, altera ou consome licenças e não toca conteúdo de produção.

## Instalação de desenvolvimento
O pacote segue a estrutura de canal SceneGraph documentada pela Roku. Para teste físico, ative o Developer Mode no aparelho e instale o ZIP de desenvolvimento pelo Development Application Installer. Instruções oficiais: https://developer.roku.com/dev/docs/developer-setup

## Decisão necessária antes da integração real
O Roku é um novo aparelho e terá fluxo de vínculo/licença independente. Não reutilizar um slug/licença de produção como forma de contornar o controle de licenças. Só depois de validar o canal Roku num aparelho real integrar a programação ativa e os pedidos.

## Validar os arquivos
`python3 -m unittest discover -s roku-tv/tests -v`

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
