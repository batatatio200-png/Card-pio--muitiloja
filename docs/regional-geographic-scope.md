# Limite geográfico regional — rascunho

## Etapa atual

Cada delegação regional pode usar uma de duas formas, escolhida pelo dono:

- **Raio:** marcar um centro no mapa e definir o raio em metros.
- **Área desenhada:** marcar vértices no mapa para formar um polígono.

A região é salva no servidor. O dono precisa configurá-la antes de ativar a delegação. O painel regional mostra a área e exige que a loja informe um ponto dentro dela. O servidor valida a localização na criação e impede que lojas delegadas sejam movidas para fora depois. A aprovação/publicação da loja continua manual e pertence ao dono da plataforma.

## Limites e segurança

- Geometria é verificada no servidor, não só no mapa do navegador.
- A criação de loja e a alteração da região travam o registro da delegação; duas operações concorrentes não podem ignorar uma à outra.
- Uma região não pode ser alterada para deixar uma loja já licenciada fora do limite.
- A migration é draft e só foi exercitada no projeto TEST. Não está aplicada em produção.
- Coordenadas informadas no mapa são uma alegação de localização, não prova de endereço. O dono continua responsável por verificar a localização durante a aprovação antes de publicar.
- O desenho é um único círculo ou polígono simples, sem múltiplas áreas separadas ou limites administrativos oficiais.

## Validação de teste

- Raio: pontos dentro e fora foram classificados corretamente.
- Polígono: ponto interno e externo foram classificados corretamente.
- Loja de teste dentro da área foi criada; criação fora, mudança de local para fora e alteração de região que excluiria loja foram recusadas.
- Ativação antes de configurar a região foi recusada; depois de configurar, ativou no teste; a conta regional viu apenas a própria região e não pôde alterá-la.
- Fixture transacional foi revertida. Nenhuma conta, região, grant ou loja fictícia ficou salva.

A interface usa mapa do OpenStreetMap via Leaflet/CDN. Teste visual com conta real autenticada e revisão antes de merge/publicação ainda são necessários.
