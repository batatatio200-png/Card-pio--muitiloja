# Painel do garçom: abertura rápida e estado vivo

A tela agora pinta a grade de mesas antes de aguardar consultas secundárias (fila de pedidos prontos). Ao tocar para abrir uma mesa, mostra a comanda imediatamente, envia a abertura e separa erro de abertura do erro ao listar pedidos. O painel consulta apenas status resumidos de mesas a cada 3 segundos, em endpoint autorizado para link de garçom ou conta de garçom; não refaz o contexto completo nem recarrega produtos para cada atualização. Usa a última resposta como cache e só reconstrói a grade quando status mudar. Tocar em Atualizar pedidos mostra progresso/erro.

Na configuração de mesas do ADM, a quantidade fica recolhida como opcional. A mensagem deixa claro que as mesas existentes não precisam ser salvas para abrir: salvamento só configura quantidade. A opção segue disponível para lojas que precisem ajustar de 1 a 20.

Teste SQL rollback-only no Supabase TEST verifica respostas de duas mesas e recusa link de garçom inválido. Validador verifica JavaScript e presença dos estados de interface. Nenhuma mesa real foi aberta/fechada por esse patch.
