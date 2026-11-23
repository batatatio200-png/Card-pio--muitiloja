# Cardápio MultiLoja — instalação pelo navegador

Entrega desta etapa:
- PWA separado para cardápio público do Tio Batata, ADM, Painel Master, Master Regional e painel do garçom.
- Cada PWA tem nome, URL de início e identidade próprios, usa um botão discreto de instalação e registra o service worker na origem HTTPS.
- Android/Chrome usa o prompt nativo quando disponível; iPhone/iPad recebe os passos de Safari → Compartilhar → Adicionar à Tela de Início.
- Ícones fornecidos em PNG 192/512; service worker pronto para exibir e abrir notificações Web Push.
- No fluxo do convite de garçom, o token só é salvo no armazenamento local quando a pessoa toca para instalar; “Sair” remove-o do aparelho.

Limite desta etapa: instalar o PWA e ter um service worker não envia push. Ainda faltam assinatura/armazenamento de subscriptions, backend de envio VAPID e eventos da plataforma que disparem avisos com segurança. Não exibir sucesso nem prometer alertas em segundo plano antes dessa integração.
