# Guia central de parceiros — etapa de laboratório (PR privada)

## Auditoria na base

Revisão feita na ponta `main` `1e2f5a9be6a5a40dd6c2fb7a1523b41443a0be12` (22 nov 2026). A aplicação já tem cartões `storefront_cards` por loja e uma página de parceiros no `web.html`, além de carrossel; essa tabela/página é promocional e não modela categorias, localidade, capacidade ou faixa de preço de um guia central. O `main` também contém o fluxo de reserva de mesas (migração draft 076 e interface própria); ele não foi editado. O `config.js` referencia o ambiente existente, portanto esta mudança não o importa, altera ou acessa.

## Escopo desta etapa

- `partner-guide-lab.html` é uma maquete interativa isolada, com dados fictícios embutidos apenas na página. Localidade, tipo, capacidade mínima do grupo e orçamento máximo filtram os exemplos no navegador. Não envia dados, não faz chamadas ao Supabase e não cria pedidos.
- `supabase/drafts/077_partner_profiles.draft.sql` propõe um perfil de parceiro por loja com adesão explícita, categoria, descrição, cidade/bairro, faixa de preço, capacidade e capa.
- O catálogo individual, horário/data e disponibilidade, reservas, pagamentos e recomendações após pedido/visita não estão implementados. Não se deve inferir que uma capacidade/faixa está disponível para uma data.
- Os cartões promocionais existentes permanecem intactos. Não foram incluídos lojistas, links, fotos, coordenadas ou dados de clientes reais.

## Atualização de segurança e produto — etapa 2

- O rascunho 077 isolado, como originalmente escrito, NÃO deve ser aplicado sozinho: ele incluía leitura anônima direta da tabela. O rascunho 078 revoga essa permissão/política e o antigo predicado público de elegibilidade; a leitura pública passa somente por RPC com projeção limitada e elegibilidade `is_active` + loja aprovada/publicada. Aplicar qualquer DDL exige revisão/autorizações e ambiente isolado; nunca executar no projeto de produção sem nova aprovação explícita.
- O fluxo de produto agora considera QR de mesa/restaurante/outros ambientes suportados, página de boas-vindas com marca editável e diretório central contextual; após pedido real deverá retornar à página com dica complementar selecionada no Painel Mestre.
- A tela `partner-guide-phase2-lab.html` e o teste de API usam somente a instância Supabase isolada documentada em `partner-guide-phase2.md`; a imagem/logomarca fica em prévia local e a conclusão do pedido é apenas simulada.
- Ver `partner-guide-phase2.md` para o que foi testado e os limites ainda pendentes. Não mesclar sem aprovação explícita.
