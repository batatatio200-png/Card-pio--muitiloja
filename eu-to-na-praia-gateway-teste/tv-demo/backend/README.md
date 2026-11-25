# Eu Tô Na Praia TV — backend de referência local (dados sintéticos)

Este serviço de domínio SQLite é um recorte executável para testar persistência, isolamento por loja, papéis `master`/`store`, delegação explícita por capacidade, upload binário limitado e composição 1600×900 ancorada em categorias/produtos do catálogo. Use apenas fixtures sintéticas; o teste reabre o arquivo SQLite para verificar persistência.

**Não é produção nem autenticação:** não contém servidor HTTP, integração Supabase, sessão, login ou verificação JWT. O argumento `user_id` precisa vir de uma camada de sessão autenticada e verificada antes de qualquer uso real; não exponha esta classe diretamente à internet ou ao navegador. O `admin.html` segue sendo uma demonstração localStorage sem login e não está conectado a este serviço. Arquivos reais, lojas, lojas MultiLoja, terminals, licenças e aparelhos não são usados.

A gravação de uploads guarda bytes no SQLite, exige MIME permitido + assinatura do conteúdo, limita a 10 MiB, impede caminho de arquivo arbitrário e verifica escopo por loja antes de ler; mover para object storage exige bucket privado, chaves sem URL pública permanente, políticas por tenant e varredura/limites adicionais. A migração para Supabase deve ainda reimplementar estes limites no servidor/RLS e validar o fluxo com um projeto descartável realmente isolado.

Execute os testes locais:

```sh
cd eu-to-na-praia-gateway-teste/tv-demo/backend
python3 -m unittest -v
```

O catálogo é representado por categoria → produtos vinculados, consultado por `store_id`. `../layout.html` é um laboratório visual separado com categorias/produtos sintéticos e arraste/redimensionamento por ponteiro, além de mover/redimensionar por teclado; grava somente no `localStorage` do navegador. O serviço backend aceita módulos referenciando categorias/produtos existentes, conteúdo autorizado ou relógio e comprova a persistência da geometria nos testes SQLite. O laboratório visual não está conectado ao SQLite, catálogo vivo existente, preview/player ou TV física. O limite 16:9 e a composição são contratos do protótipo, não integração de TV.
