# Radar de Pautas · Grupo Talks

Portal dos professores do Grupo Talks para criar conteúdo, de acesso livre (sem login e sem compra): todo dia, as **5 notícias de medicina mais relevantes** (prioridade para o Brasil),
os **temas da semana** com ideias de roteiro e um espaço para **salvar** o que vai virar vídeo, carrossel ou debate.
É independente do Portal do Aluno: só usa o mesmo visual (cores, fonte e componentes de vidro). Funciona no celular e pode ser instalado como app.

## O que tem

| Aba | Para que serve |
|---|---|
| **Pautas do dia** | As 5 escolhidas: título, chamada, fonte, formato sugerido (Reels, Carrossel, Debate, Opinião, Notícia rápida). Botões **Enviar no WhatsApp** e **Copiar texto** já formatados para o grupo. Dá para ver os dias anteriores. |
| **Temas da semana** | 4 ou 5 grandes assuntos dos últimos 7 dias, com notícias de referência e ideias de conteúdo. **Copiar para roteiro** gera um briefing pronto. |
| **Notícias** | Tudo o que foi coletado (14 dias). Filtros por especialidade (Emergência, Pediatria, Clínica, Geral), Brasil/Internacional, período e "só fontes oficiais". A escolha de especialidades fica salva. |
| **Salvos** | O que cada pessoa guardou, com anotação e marcação "virou conteúdo". Fica no aparelho de cada um. |
| **Instalar app** | Passo a passo para iPhone e Android. |

## Como a coleta funciona

`coletor/coletar.ps1` roda **todo dia às 5h30** (e às 12h em dias úteis) pelo GitHub Actions:

1. Lê as fontes de `coletor/fontes.json`: Agência Brasil, Ministério da Saúde, SBP, CFM, Medicina S/A, Folha,
   Medscape, JAMA, OMS e buscas no Google Notícias por especialidade (só aceita veículos da lista de confiáveis).
2. Classifica por especialidade, junta notícias repetidas (e conta em quantas fontes saiu) e dá uma nota:
   mais recente, do Brasil, fonte oficial e repercussão pesam mais; celebridade e edital pesam menos.
3. Escolhe as 5 do dia e os temas da semana e grava em `dados/` (`hoje.json`, `noticias.json` e `arquivo/AAAA-MM-DD.json`).

**Curadoria com IA (recomendado):** cadastre a chave da API do Claude no repositório em
*Settings → Secrets and variables → Actions → New repository secret*, nome `ANTHROPIC_API_KEY`
(a chave sai em console.anthropic.com). Com ela, o Claude escreve a chamada, o "por que importa", o gancho do vídeo
e as ideias de roteiro de cada tema. Sem a chave, a seleção é feita só pelas regras acima e a chamada é o resumo da fonte.
Custo estimado: poucos centavos de dólar por dia.

Para mudar fontes, palavras ou veículos confiáveis, edite `coletor/fontes.json`.

## Rodar no computador

```powershell
powershell -ExecutionPolicy Bypass -File .\coletor\coletar.ps1     # atualiza dados/
powershell -ExecutionPolicy Bypass -File .\serve.ps1 -Root . -Port 8870
```
Abra http://localhost:8870.

## Publicar (GitHub Pages)

1. Crie o repositório (ex.: `gtalksmkt/radar-de-pautas`) e envie estes arquivos.
2. *Settings → Pages*: branch `main`, pasta `/ (root)`.
3. *Actions → Coletar pautas do dia → Run workflow* para a primeira coleta.

O endereço fica `https://gtalksmkt.github.io/radar-de-pautas/`. Esse é o link para mandar aos professores e para instalar no celular.
