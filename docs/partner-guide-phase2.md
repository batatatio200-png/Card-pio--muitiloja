# Guia central — incremento 2 (PR em rascunho)

## Fluxo de produto refletido

1. A pessoa abre um QR de mesa, restaurante ou outro ambiente suportado.
2. Vê uma página de boas-vindas com nome da empresa, logo, fundo e texto configuráveis, mais botões opcionais como “Ver cardápio” e “Ver dicas”. Marca e nome são do estabelecimento/operador e editáveis; não se assume uma marca universal.
3. O diretório central lista perfis que aderiram e filtra por cidade/bairro, categoria, capacidade de grupo, faixa de preço e contexto de entrada.
4. Após um pedido concluído real, a pessoa deverá voltar à mesma página e ver uma dica complementar escolhida/editada pelo Painel Mestre; recomendações devem fazer sentido para o ambiente de entrada, não apenas repetir a categoria do local.

## O que foi implementado e testado neste incremento

- `partner-guide-phase2-lab.html` demonstra localmente a personalização da apresentação e dos botões; logo selecionado é lido como prévia em memória, sem upload. Um controle explícito de **simulação** mostra o retorno à apresentação e uma fixture de dica contextual. Nenhum checkout, pedido ou pagamento é chamado.
- `partner-guide-test-config.js` contém uma configuração pública isolada apontando exclusivamente ao projeto de teste `ejsiymcevzdxeefptvmq` (`https://ejsiymcevzdxeefptvmq.supabase.co`). Não importa, copia ou altera `config.js` nem o projeto de produção `ghwzufzxshigdglyqksj`.
- `supabase/drafts/078_partner_guide_context_api.draft.sql` estende o perfil opt-in de 077 com contextos do QR, campos de curadoria reservados ao Painel Mestre e RPCs públicas de leitura com projeção limitada. A ficha é visível apenas quando ativa e a loja está aprovada/publicada; a tabela não pode ser lida anonimamente. A função de leitura de destaque não significa que ocorreu um pedido.
- No projeto de teste existe apenas uma ficha sintética para a loja `Reserva Demo — Ambiente isolado`; não há perfil real de parceiro, cliente, catálogo ativo, link de catálogo, imagem ou contato. `catalog_url` e capa estão nulos. A loja existente não foi modificada.
- API pública testada com sucesso para localidade, categoria, capacidade, orçamento e contexto; contexto não listado retorna vazio. Desativei temporariamente apenas a ficha sintética e confirmei resposta vazia, depois restaurei o opt-in; a loja sintética permaneceu intacta. RPC de destaque retorna vazio enquanto não há seleção autorizada de Painel Mestre. Leitura anônima direta da tabela e chamada anônima ao predicado antigo de elegibilidade foram negadas.

## Segurança e limites

- O rascunho 078 foi aplicado **somente** no projeto isolado para validar SQL/RPC/RLS; produção não foi consultada nem escrita nesta etapa, `web.html`/`config.js` não foram alterados e não houve mudança de modos, horários, reservas ou cartões existentes.
- Somente perfis opt-in aparecem na listagem. Um trigger protege os campos de destaque/nota/prioridade para que só `is_platform_admin()` possa alterá-los. Não há administrador de plataforma sintético nesta instância de teste, então esse caminho de escrita e a edição pelo Painel Mestre não foram executados; o endpoint de destaque foi verificado vazio.
- Não há integração de catálogo individual; a ficha retornada não aponta a um cardápio. Nenhum link real foi criado ou inferido.
- Ainda não há CRUD de perfil no painel da loja, interface de curadoria Painel Mestre, vinculação de contexto a QR real, configuração persistente de apresentação, conclusão de pedido real, retorno automático pós-checkout, recomendações por complementaridade validadas, disponibilidade por data/horário, reserva, inventário ou pagamento.
- Não mesclar esta PR. A prévia Netlify segue protegida; se exigir login, preservar a proteção e compartilhar captura, não abrir acesso.
