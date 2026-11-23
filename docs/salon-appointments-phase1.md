# Salão e serviços com horário — etapas publicadas

## Cadastro administrativo

A loja define serviços, duração, preço/sinal informados pelo próprio negócio e expediente semanal. As RPCs administrativas exigem sessão e papel de administrador da loja; só aceitam lojas cujo modelo seja `salon` ou `catalog_appointments`.

## Consulta pública de serviços e horários previstos

O administrador pode optar por exibir a lista de serviços e horários previstos pelo expediente, por uma página pública (`salon-public.html?loja=<slug>`). O visitante pode abrir uma conversa no WhatsApp do estabelecimento com o serviço, data e hora escolhidos.

A página informa explicitamente que os horários são derivados do expediente e ainda não cruzam reservas existentes. O contato não cria nem confirma reserva, e não há cobrança online nesta etapa. O estabelecimento confirma disponibilidade e sinal pelo seu processo atual.

## Próxima etapa

Criar reservas concorrentes/idempotentes, bloquear horário durante o pagamento, usar o sinal configurado pelo negócio e só confirmar após aprovação confiável do pagamento; incluir tolerância de atraso de 30 minutos e link manual para avisar atraso. Hospedagem continua pendente.
