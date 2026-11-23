# Nome e referência no atendimento por mesa

Ao abrir uma mesa/comanda, o garçom preenche o nome do cliente e a referência física (ex.: guarda-sol 12). A identidade e referência ficam na sessão de mesa no banco; a lista do garçom e o QR público da mesa podem ler o nome enquanto a mesa está ocupada. O nome é exibido no checkout de qualquer QR daquela mesa e fica bloqueado para edição, e a referência é mostrada como informação da comanda. O endpoint de criação aplica os dados da sessão no servidor; não depende de parâmetro editável no navegador. A referência e o nome são copiados para cada pedido do cliente ou do garçom como snapshot de `orders.customer_name`/`address_complement`, então continuam no histórico depois de liberar a mesa.

Se já houver pedido não pago e o nome registrado for diferente, não permite sobrescrever a comanda nem misturar dois clientes; apresenta erro. A mesa pode continuar em uso pela mesma pessoa. Ao liberar individualmente ou em lote, os campos da sessão são limpos; pedidos e seus snapshots não são apagados.

Teste Supabase TEST somente rollback: link temporário de garçom abriu Mesa 1 como Ana QA, referência Guarda-sol 12; RPC público do QR retornou esses dados; checkout público foi chamado com nome diferente e o servidor gravou Ana QA + Guarda-sol 12; depois a mesa foi liberada e os dados da sessão deixaram de ser públicos. Tudo revertido.
