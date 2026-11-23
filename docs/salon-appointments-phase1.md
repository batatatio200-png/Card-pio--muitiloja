# Salão — serviços, consulta e controle interno de reservas

- O lojista cadastra serviços, duração, preços/sinais definidos pelo negócio e expediente.
- A página pública opcional mostra horários do expediente e inicia conversa com a loja. Não cria reserva nem pagamento.
- O administrador pode registrar uma reserva externa depois de conferir o recebimento do sinal configurado, informando a referência do pagamento. O horário fica bloqueado na consulta pública. O registro exige modelo de salão/agendamento, expediente, serviço ativo com sinal positivo, janela de agenda e ausência de conflito. A operação usa lock transacional por loja para impedir duas gravações simultâneas sobre intervalos que se cruzam.
- Cancelar a reserva libera o horário.
- Nesta etapa o Pix continua verificado manualmente pelo administrador; não há checkout de reserva, confirmação automática por webhook, lembrete, nem link de atraso automático. A tolerância de atraso definida pelo projeto ainda fica para etapa posterior.
