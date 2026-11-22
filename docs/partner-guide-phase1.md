# Guia central de parceiros — etapa de laboratório (PR privada)

## Auditoria na base

Revisão feita na ponta `main` `1e2f5a9be6a5a40dd6c2fb7a1523b41443a0be12` (22 nov 2026). A aplicação já tem cartões `storefront_cards` por loja e uma página de parceiros no `web.html`, além de carrossel; essa tabela/página é promocional e não modela categorias, localidade, capacidade ou faixa de preço de um guia central. O `main` também contém o fluxo de reserva de mesas (migração draft 076 e interface própria); ele não foi editado. O `config.js` referencia o ambiente existente, portanto esta mudança não o importa, altera ou acessa.

## Escopo desta etapa

- `partner-guide-lab.html` é uma maquete interativa isolada, com dados fictícios embutidos apenas na página. Localidade, tipo, capacidade mínima do grupo e orçamento máximo filtram os exemplos no navegador. Não envia dados, não faz chamadas ao Supabase e não cria pedidos.
- `supabase/drafts/077_partner_profiles.draft.sql` propõe um perfil público por loja parceira, com categoria, descrição, cidade/bairro, faixa de preço, capacidade e capa. A publicação exige adesão explícita (`is_active`), loja aprovada e publicada; escrita fica restrita a administrador da própria loja aprovada. É rascunho, não executado.
- O catálogo individual, horário/data e disponibilidade, reservas, pagamentos e recomendações após pedido/visita **não estão implementados**. O modelo inicial não representa inventário nem disponibilidade; não se deve inferir que uma capacidade/faixa está disponível para uma data.
- Os cartões promocionais existentes permanecem intactos. Não foram incluídos lojistas, links, fotos, coordenadas ou dados de clientes reais.

## Verificações para quando houver backend de teste isolado

1. Aplicar 077 somente em projeto Supabase descartável/de teste, depois de confirmar 001/005; nunca executar no projeto de produção sem nova aprovação explícita.
2. Criar duas lojas fictícias e testar: perfil ativo visível somente quando a loja estiver aprovada e publicada; inativo, não aprovado e não publicado invisíveis; usuário de loja A não altera perfil de B; membro de leitura não ganha permissões de escrita.
3. Usar somente dados de teste. Não adicionar segredos/chaves ao HTML nem ao repositório. Se não existir ambiente Supabase isolado já aprovado, a etapa fica no laboratório estático.
4. Uma integração de catálogo deve construir o endereço a partir do slug público da loja e validar o destino; não reutilizar `storefront_cards` como fonte de perfil/capacidade/preço.

## Validação local

- Abrir `partner-guide-lab.html` num navegador moderno, experimentar cada filtro e limpar os filtros; a quantidade e os cartões devem atualizar.
- Executar `python3 tests/test_partner_guide_lab.py`.
- Revisar no preview privado: celular e desktop, leitores de tela/foco do diálogo, console e isolamento. Se um preview Netlify exigir login, manter a proteção e pedir ao dono que o abra; não desativar proteção nem usar Netlify Drop.
