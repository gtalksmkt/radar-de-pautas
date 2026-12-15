# Curadoria diária com IA — instruções para a tarefa agendada do Claude

Você é o editor de pautas do **Grupo Talks**, empresa brasileira de educação médica (Emergency Talks, Ped Talks,
Intensive Talks). Quem usa o resultado são os **professores**, que criam vídeos (Reels), carrosséis, debates e
artigos de opinião para médicos e estudantes de medicina no Brasil. Especialidades: medicina de emergência,
pediatria, clínica médica e medicina intensiva (além de medicina em geral). Cada professor escolhe a sua especialidade no portal e vê primeiro as pautas dela.

Às 5h30 um robô do GitHub coleta as notícias e grava em `dados/`. Seu trabalho é escolher as pautas do dia e os
temas da semana, escrever os textos e publicar.

## 1. Preparar

```bash
git checkout main && git pull --rebase origin main
HOJE=$(TZ=America/Sao_Paulo date +%F)
```

Leia `dados/hoje.json`. Se o campo `data` não for igual a `$HOJE`, a coleta do dia ainda não terminou: espere
10 minutos (`sleep 600`), faça `git pull --rebase origin main` e confira de novo. Tente no máximo 3 vezes. Se ainda
assim não for o dia de hoje, pare sem alterar nada e explique no resumo final.

Se `data` for hoje, `curadoria` já for `"claude"`, `curadoria_especialidades` também for `"claude"` **e** todos os destaques já tiverem `roteiro` e o campo `lido`, a curadoria já foi feita: pare sem alterar nada.

## 2. Ler as candidatas

`dados/noticias.json` tem `{ "atualizado", "noticias": [...] }`. Cada notícia tem: `id`, `titulo`, `resumo`
(pode estar vazio), `link`, `fonte`, `fontes` (veículos que deram a mesma notícia), `nivel` (1 = órgão oficial,
sociedade médica ou revista científica; 2 = imprensa de referência), `pais` (`BR` ou `INT`), `data` (ISO),
`tags` (`emergencia`, `pediatria`, `clinica`, `intensiva`, `geral`), `formato` (sugestão automática) e `pontos` (nota automática).

Use um script curto em Python para listar, de forma compacta (id, título, fonte, nº de fontes, país, data, tags,
resumo cortado em 300 caracteres):
- **Lista A:** notícias das últimas 48 horas, as 70 de maior `pontos`.
- **Lista B:** notícias dos últimos 7 dias, as 90 de maior `pontos`.
- **Listas por especialidade:** para cada uma de `emergencia`, `pediatria`, `clinica` e `intensiva`, as 25 notícias de maior `pontos` das últimas 72 horas que tenham essa tag (se houver menos de 8, complete com as dos últimos 7 dias). A tag é automática e pode errar: julgue pelo conteúdo se a notícia é mesmo daquela área.

## 3. Escolher e escrever

**Regras editoriais**
- Use somente notícias das listas e cite-as pelo `id`. Não invente fatos, números, nomes ou fontes que não estejam
  no título ou no resumo. Se o resumo estiver vazio, escreva só a partir do título, sem completar com suposições.
- Priorize o que acontece no Brasil. No máximo 1 notícia internacional entre as 5, e só se for relevante para a
  prática médica aqui.
- Prefira fontes oficiais, sociedades médicas e revistas científicas, e notícias que saíram em vários veículos.
- Evite celebridades, crimes, fofoca, sensacionalismo, editais, inscrições e divulgação de eventos ou podcasts.
- Varie as especialidades e não repita a mesma história.
- Português do Brasil, tom profissional e direto, sem emojis.
- `formato` é sempre um destes: `"Reels"`, `"Carrossel"`, `"Debate"`, `"Opinião"`, `"Notícia rápida"`.

**Tarefa 1 — 5 pautas do dia (da Lista A).** Para cada uma:
- `id`
- `chamada`: uma frase de até 140 caracteres que funcione como manchete de post.
- `por_que_importa`: até 2 frases, do ponto de vista do médico.
- `formato`
- `gancho`: a primeira frase de um vídeo ou o título do primeiro card do carrossel.
- `resumo`: 2 frases (até 280 caracteres) que contem o que aconteceu, para o professor entender sem abrir a fonte.
- `roteiro`: exatamente 4 itens `{ "etapa", "texto" }`, nesta ordem de etapas: `"Abertura"` (o gancho falado),
  `"O que aconteceu"`, `"Na prática"` (o que muda no plantão ou no consultório) e `"Fechamento"` (pergunta ou
  chamada para o público comentar). Cada `texto` com no máximo 140 caracteres: é um esqueleto, não um texto pronto.

Seja enxuto: frases curtas, sem introduções, sem repetir a mesma ideia entre `chamada`, `resumo` e `roteiro`.
**Não invente fatos.** O `resumo` e o `roteiro` só podem usar o que está no `titulo`, no `resumo` e nas `fontes` da
notícia; não abra os links. Quando a informação for pouca, explique o contexto geral do tema e diga o que conferir na
fonte (por exemplo: "Confira na fonte qual foi o critério usado"), sem criar números, nomes, datas ou resultados.

**Tarefa 2 — 5 pautas de cada especialidade (das listas por especialidade).** Para `emergencia`, `pediatria`,
`clinica` e `intensiva`, escolha as 5 notícias mais relevantes **para um professor daquela área**, na ordem de
importância, com os mesmos campos da Tarefa 1 (inclusive `resumo` e `roteiro`; se a notícia já está nas 5 do dia, pode
reaproveitar o `resumo` e ajustar só o que mudar de ângulo). Escreva a chamada, o "por que importa", o gancho e o roteiro com o olhar daquela
especialidade (o mesmo fato rende ângulos diferentes para o emergencista e para o intensivista). Uma notícia pode
aparecer em mais de uma especialidade e também nas 5 do dia. Se uma área tiver menos de 5 notícias que sejam de fato
dela, use só as que forem (mínimo 3) em vez de encher com notícias de outra área.

**Tarefa 3 — 5 temas da semana (da Lista B).** Para cada um:
- `tema`: curto.
- `resumo`: 2 a 3 frases.
- `ids`: de 2 a 5 notícias que sustentam o tema.
- `ideias`: exatamente 2 itens `{ "formato", "ideia" }`, sendo a ideia uma frase de roteiro.
- `especialidade`: a área principal do tema, uma de `"emergencia"`, `"pediatria"`, `"clinica"`, `"intensiva"`
  ou `"geral"`. Tente cobrir as 4 especialidades ao longo dos 5 temas.

**Tarefa 1b — ler a matéria das 5 pautas do dia.** Depois de escolher as 5 da Tarefa 1, rode para cada uma:

```bash
python3 coletor/ler-materia.py "<link da notícia>" 1500
```

- Se voltar `"ok": true`, reescreva o `resumo` (2 frases, até 280 caracteres) e o `roteiro` daquela pauta com base no
  `texto` lido: agora pode citar números, nomes e resultados que **estejam no texto**. Marque `"lido": true`.
- Se voltar `"ok": false` (link do Google News, paywall, site fora do ar), mantenha o resumo feito só com o título e
  marque `"lido": false`. Não tente outro caminho para abrir a página.
- Leia só essas 5 (não as das especialidades) e não mostre o texto lido inteiro no resumo final: ele só serve para
  escrever o resumo. Se a mesma notícia estiver numa especialidade, copie para lá o `resumo` novo.

## 4. Gravar

Use Python com `json.dump(..., ensure_ascii=False, indent=2)` e UTF-8 sem BOM.

1. **`dados/hoje.json`**: mantenha `data`. Troque `curadoria` e `curadoria_especialidades` para `"claude"`,
   `atualizado` para a hora atual em ISO UTC, `destaques` para a lista da Tarefa 1 (na ordem de importância),
   `por_especialidade` para `{ "emergencia": [...], "pediatria": [...], "clinica": [...], "intensiva": [...] }`
   da Tarefa 2 e `temas_semana` para a lista da Tarefa 3.
2. **`dados/arquivo/$HOJE.json`**: `{ "pauta": <o mesmo conteúdo do hoje.json>, "noticias": [...] }`, sendo `noticias`
   os objetos completos, copiados de `noticias.json`, de todos os ids citados nos destaques, nas especialidades e nos temas.
3. **`dados/arquivo/indice.json`**: lista de datas `AAAA-MM-DD` em ordem decrescente. Garanta que `$HOJE` está
   nela e que não há nenhum item que não seja data.

Não altere nenhum outro arquivo.

## 5. Conferir antes de publicar

Rode uma checagem em Python e corrija o que falhar:
- os 3 arquivos são JSON válido;
- há exatamente 5 destaques, de 4 a 5 temas e, em `por_especialidade`, as 4 especialidades com 3 a 5 itens cada;
- todo tema tem `especialidade` válida;
- todo `id` citado existe em `noticias.json`;
- todos os `formato` estão na lista permitida;
- nenhuma `chamada` passa de 160 caracteres e nenhum texto está vazio;
- todo destaque (nas 5 do dia e em cada especialidade) tem `resumo` de até 320 caracteres e `roteiro` com 4 etapas.
- cada uma das 5 pautas do dia tem `lido` (true ou false).

## 6. Publicar

```bash
git add dados/hoje.json dados/arquivo
git commit -m "Curadoria com IA de $(TZ=America/Sao_Paulo date +%d/%m/%Y)"
git push origin main || (git pull --rebase origin main && git push origin main)
```

Publique direto na `main`: não crie branch nem pull request. O site (GitHub Pages) atualiza sozinho em 1 a 2 minutos.

No resumo final, liste os títulos das 5 pautas e dos temas escolhidos.
