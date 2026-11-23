# Salão/barbearia — etapa 1 (draft isolado)

## Incluído

- Configuração administrativa de fuso horário, antecedência mínima, horizonte futuro e intervalos.
- Expediente semanal por dia, com no máximo um período diário; horários que cruzam a meia-noite são rejeitados.
- Cadastro/edição/ativação de serviços, duração, preço opcional e sinal opcional. Os valores ficam a cargo do lojista.
- RPCs protegidas por `is_store_admin`, tabelas com RLS, leitura privada para administradores e sem escrita direta nas tabelas.

## Limites desta etapa

- Não há página pública de agendamento, disponibilidade pública, reserva, cobrança, aprovação de pagamento ou confirmação automática.
- Configurar um sinal não cobra o cliente nem confirma uma reserva.
- Não foi integrado ao menu do ADM enquanto o cadastro/tipo de negócio ainda não identifica de forma confiável quais lojas são salão/barbearia. A tela direta exige sessão autenticada e valida que a pessoa é administradora daquela loja.
- Nenhuma licença regional recebe este módulo: licenciamento de salão/barbearia exige enforcement próprio no servidor.
- A migração é draft e não foi aplicada à produção. Testar em Supabase TEST antes de considerar publicação.

## Próximas verificações

- Aplicar a migração somente no projeto TEST e testar RLS/RPCs com owner de loja, outro lojista e anônimo.
- Exercitar UI de administração com sessão autenticada de teste; validar serviço, preço/sinal, horários fechados e inválidos, e fuso.
- Projetar/publicar depois o fluxo público com bloqueio concorrente de horários; integrar pagamento de sinal e só então permitir confirmação após aprovação.
