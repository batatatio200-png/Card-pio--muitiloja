# Ícone de instalação por loja

Nos PWA da vitrine pública, ADM e Garçom, a identidade instalada é criada no navegador a partir da loja escolhida/aberta: nome e nome curto, `start_url` e `id` são isolados pelo slug; o ícone usa `stores.logo_path` como ícone do manifest e `apple-touch-icon`. O start URL do garçom não tem token de convite; se o responsável instala pela ação do botão, o convite pode ser preservado apenas no armazenamento local do aparelho e removido ao sair.

A vitrine não oferece instalação em QR de mesa/comanda nem quando delivery e retirada estão ambos desligados. O ADM aceita `?loja=<slug>` e reabre a loja escolhida. O Master usa identidade da plataforma, não de uma loja.

Se uma loja ainda não tem `logo_path`, usa o ícone padrão da plataforma. Tio Batata foi conferida em 2026-11-23 e está sem `logo_path` salvo; o dono precisa cadastrar/enviar a logo no ADM para o atalho mostrar a mascote própria.
