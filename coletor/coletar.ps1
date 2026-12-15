# Radar de Pautas · Grupo Talks — coletor diário
# Lê as fontes de coletor/fontes.json, classifica por especialidade, escolhe as 5 pautas do dia
# e os temas da semana, e grava em dados/. Roda no Windows PowerShell 5.1 e no pwsh 7 (GitHub Actions).
#
# Com a variável ANTHROPIC_API_KEY definida, o Claude faz a curadoria (chamada, por que importa,
# formato sugerido, gancho e ideias de roteiro). Sem ela, a seleção é feita por regras.

param(
  [string]$Raiz = (Split-Path -Parent $PSScriptRoot),
  [int]$DiasGuardados = 14
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$utf8 = New-Object System.Text.UTF8Encoding $false
$fusoBR = [TimeSpan]::FromHours(-3)
$agora = [DateTimeOffset]::UtcNow
$hojeBR = $agora.ToOffset($fusoBR).ToString('yyyy-MM-dd')

$cfg = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fontes.json'), $utf8) | ConvertFrom-Json
$pastaDados = Join-Path $Raiz 'dados'
$pastaArquivo = Join-Path $pastaDados 'arquivo'
New-Item -ItemType Directory -Force -Path $pastaArquivo | Out-Null

function Write-Log($msg) { Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) }

function Get-SemAcento([string]$s) {
  if (-not $s) { return '' }
  $n = $s.Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($c in $n.ToCharArray()) {
    if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
  }
  return $sb.ToString().ToLowerInvariant()
}

function Get-TextoLimpo([string]$html) {
  if (-not $html) { return '' }
  $t = [regex]::Replace($html, '<[^>]+>', ' ')
  $t = [Net.WebUtility]::HtmlDecode($t)
  $t = [regex]::Replace($t, '\s+', ' ').Trim()
  return $t
}

function Get-Data([string]$s) {
  if (-not $s) { return $null }
  $s = $s.Trim() -replace '\s+(GMT|UTC|UT|Z)$', ' +0000'
  $s = $s -replace '\s+BRT$', ' -0300' -replace '\s+EST$', ' -0500' -replace '\s+EDT$', ' -0400'
  $s = [regex]::Replace($s, '([+-]\d{2})(\d{2})$', '$1:$2')
  $d = [DateTimeOffset]::MinValue
  $estilos = [Globalization.DateTimeStyles]::AssumeUniversal
  if ([DateTimeOffset]::TryParse($s, [Globalization.CultureInfo]::InvariantCulture, $estilos, [ref]$d)) { return $d.ToUniversalTime() }
  $semDia = $s -replace '^[A-Za-z]{3},\s*', ''
  if ([DateTimeOffset]::TryParse($semDia, [Globalization.CultureInfo]::InvariantCulture, $estilos, [ref]$d)) { return $d.ToUniversalTime() }
  return $null
}

function Get-Xml([string]$url) {
  $wc = New-Object Net.WebClient
  $wc.Headers.Add('User-Agent', 'Mozilla/5.0 (RadarDePautas; +https://github.com/)')
  $bytes = $wc.DownloadData($url)
  $ms = New-Object IO.MemoryStream (, $bytes)
  # alguns sites (ex.: G1) mandam o feed compactado em gzip mesmo sem pedir
  if ($bytes.Length -gt 2 -and $bytes[0] -eq 0x1F -and $bytes[1] -eq 0x8B) {
    $gz = New-Object IO.Compression.GZipStream ($ms, [IO.Compression.CompressionMode]::Decompress)
    $saida = New-Object IO.MemoryStream
    $gz.CopyTo($saida); $gz.Dispose()
    $ms = New-Object IO.MemoryStream (, $saida.ToArray())
  }
  $doc = New-Object Xml.XmlDocument
  $doc.XmlResolver = $null
  $doc.Load($ms)
  return $doc
}

function Get-Filho($no, [string]$nome) {
  foreach ($c in $no.ChildNodes) { if ($c.LocalName -eq $nome) { return $c } }
  return $null
}

function Read-Feed([string]$url) {
  $doc = Get-Xml $url
  $itens = @()
  $nos = @($doc.SelectNodes("//*[local-name()='item']")) + @($doc.SelectNodes("//*[local-name()='entry']"))
  foreach ($n in $nos) {
    $titulo = Get-TextoLimpo ((Get-Filho $n 'title').InnerText)
    $linkNo = Get-Filho $n 'link'
    $link = if ($linkNo) { if ($linkNo.GetAttribute('href')) { $linkNo.GetAttribute('href') } else { $linkNo.InnerText.Trim() } } else { '' }
    $descNo = Get-Filho $n 'description'; if (-not $descNo) { $descNo = Get-Filho $n 'summary' }; if (-not $descNo) { $descNo = Get-Filho $n 'encoded' }
    $dataNo = Get-Filho $n 'pubDate'; if (-not $dataNo) { $dataNo = Get-Filho $n 'published' }; if (-not $dataNo) { $dataNo = Get-Filho $n 'updated' }; if (-not $dataNo) { $dataNo = Get-Filho $n 'date' }
    $fonteNo = Get-Filho $n 'source'
    $itens += [pscustomobject]@{
      titulo = $titulo
      link   = $link
      resumo = if ($descNo) { Get-TextoLimpo $descNo.InnerText } else { '' }
      data   = if ($dataNo) { Get-Data $dataNo.InnerText } else { $null }
      fonte  = if ($fonteNo) { $fonteNo.InnerText.Trim() } else { '' }
    }
  }
  return $itens
}

# ---------- Classificação ----------
$palavras = @{
  emergencia = @('emergencia', 'pronto-socorro', 'pronto socorro', 'samu', ' upa', 'urgencia', 'trauma', 'parada cardi', 'reanimacao', ' rcp', ' avc', 'derrame', 'infarto', 'sepse', 'septic', 'intoxica', 'envenena', 'choque', 'afogamento', 'queimad', 'acidente', 'pre-hospitalar', 'overdose', 'picada', 'anafila', 'emergency', 'cardiac arrest', 'stroke', 'sepsis', 'resuscitation', 'injur', 'poison', 'heat', 'calor extremo', 'insolacao', 'desidrata', 'resgate', 'politrauma', 'tce', 'convuls', 'hemorrag')
  intensiva  = @(' uti ', ' utis ', ' uti,', ' uti.', '(uti', 'uti neonatal', 'uti pediatrica', 'terapia intensiva', 'cuidados intensivos', 'intensivista', 'medicina intensiva', 'amib', 'ventilacao mecanica', 'intubac', 'ecmo', 'sedacao', 'sepse', 'septic', 'sepsis', 'choque septico', 'paciente critico', 'pacientes criticos', 'paciente grave', 'estado grave', 'internado em estado', 'leitos de uti', 'vasopress', 'delirium', 'intensive care', ' icu ', 'critical care', 'critically ill', 'mechanical ventilation', 'organ failure', 'falencia', 'traqueostomia', 'hemodinami')
  pediatria  = @('crianca', 'infantil', 'pediatr', 'bebe', 'recem-nascido', 'recem nascido', 'neonat', 'adolescen', ' sbp', 'amamenta', 'aleitamento', 'escolar', 'bronquiolite', 'vsr', 'sarampo', 'puericultura', 'child', 'infant', 'pediatric', 'newborn', 'adolescent', 'kids', 'teen', 'gestante', 'gravidez', 'prematur', 'mamae', 'puerper')
  clinica    = @('hipertens', 'diabetes', 'cardiolog', 'cardiovascular', 'oncolog', 'cancer', 'renal', 'insuficiencia', 'pneumon', 'asma', 'dpoc', 'obesidade', 'colesterol', 'tireoid', 'alzheimer', 'demencia', 'antibiot', 'medicamento', 'tratamento', 'diretriz', 'ensaio clinico', 'estudo', 'pesquisa', 'hepatite', ' hiv', 'tuberculose', 'dengue', 'chikungunya', 'covid', 'influenza', 'gripe', 'vacina', 'semaglutida', 'tirzepatida', 'anvisa aprova', 'trial', 'diabetes', 'hypertension', 'heart', 'drug', 'treatment', 'guideline', 'study', 'patients', 'vaccine', 'infection', 'clinical', 'doenca', 'sindrome', 'diagnost', 'exame', 'rastreamento')
  geral      = @(' sus', 'ministerio da saude', 'anvisa', ' cfm', 'conselho federal de medicina', 'residencia medica', 'medicos', 'medico', 'saude publica', 'hospital', 'planos de saude', 'ans ', 'revalida', 'enem', 'faculdade de medicina', 'escola medica', 'profissionais de saude', 'telemedicina', 'inteligencia artificial', 'who ', 'health', 'oms', 'opas', 'saude')
}
$medicoMinimo = @('saude', 'medic', 'hospital', 'doenca', 'paciente', 'vacina', 'tratamento', ' sus', 'anvisa', 'cancer', 'virus', 'infecc', 'cirurg', 'diagnost', 'remedio', 'farmac', 'clinic', 'emergencia', 'sintoma', 'crianca', 'pediatr', 'health', 'patient', 'disease', 'clinical')

function Get-Tags([string]$texto, [string]$tagFonte) {
  $t = ' ' + (Get-SemAcento $texto) + ' '
  $tags = New-Object System.Collections.Generic.List[string]
  foreach ($k in @('emergencia', 'pediatria', 'clinica', 'intensiva')) {
    foreach ($p in $palavras[$k]) { if ($t.Contains($p)) { $tags.Add($k); break } }
  }
  if ($tagFonte -and -not $tags.Contains($tagFonte)) { $tags.Insert(0, $tagFonte) }
  $tags.Add('geral')
  return , @($tags | Select-Object -Unique)
}

function Test-Medico([string]$texto) {
  $t = ' ' + (Get-SemAcento $texto) + ' '
  foreach ($p in $medicoMinimo) { if ($t.Contains($p)) { return $true } }
  return $false
}

function Get-NivelFonte([string]$fonte) {
  foreach ($n in @('1', '2')) {
    foreach ($c in $cfg.confiaveis.$n) {
      if ($fonte -eq $c -or $fonte -like "$c *" -or $fonte -like "* $c" -or ($c.Length -ge 5 -and $fonte -like "*$c*")) { return [int]$n }
    }
  }
  return 0
}

function Get-Id([string]$s) {
  $sha = [Security.Cryptography.SHA1]::Create()
  $h = $sha.ComputeHash($utf8.GetBytes((Get-SemAcento $s)))
  return (($h[0..5] | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Get-Tokens([string]$titulo) {
  $t = Get-SemAcento $titulo
  return @([regex]::Matches($t, '[a-z0-9]{4,}') | ForEach-Object { $_.Value } | Select-Object -Unique)
}

function Get-FormatoSugerido($n) {
  $t = ' ' + (Get-SemAcento ($n.titulo + ' ' + $n.resumo)) + ' '
  if ($t -match 'estudo|pesquisa|ensaio|study|trial|revela|descobr|cientistas|meta-analise') { return 'Carrossel' }
  if ($t -match 'cfm|resolucao|proib|aprova|projeto de lei| lei |polemic|debate|regra|regulament|stf|justica|greve|residencia|revalida|piso') { return 'Debate' }
  if ($t -match 'surto|alerta|casos|mortes|morre|epidemia|aumento|emergencia|recorde|explos|calor|onda') { return 'Reels' }
  if ($t -match 'opiniao|artigo|coluna|analise|entrevista') { return 'Opiniao' }
  return 'Noticia rapida'
}

# ---------- Coleta ----------
$brutos = New-Object System.Collections.Generic.List[object]

foreach ($f in $cfg.rss) {
  try {
    $itens = Read-Feed $f.url
    $ok = 0
    foreach ($i in $itens) {
      if (-not $i.titulo -or -not $i.link) { continue }
      $txt = $i.titulo + ' ' + $i.resumo
      if ($f.filtrar -and -not (Test-Medico $txt)) { continue }
      $brutos.Add([pscustomobject]@{ titulo = $i.titulo; link = $i.link; resumo = $i.resumo; data = $i.data; fonte = $f.nome; pais = $f.pais; nivel = [int]$f.nivel; tagFonte = $f.tag; via = 'rss' })
      $ok++
    }
    Write-Log "$($f.nome): $ok itens"
  } catch { Write-Log "FALHOU $($f.nome): $($_.Exception.Message)" }
}

foreach ($g in $cfg.google) {
  $q = [Uri]::EscapeDataString($g.q + ' when:3d')
  $url = "https://news.google.com/rss/search?q=$q&hl=pt-BR&gl=BR&ceid=BR:pt-419"
  try {
    $itens = Read-Feed $url
    $ok = 0
    foreach ($i in $itens) {
      $titulo = $i.titulo
      if ($i.fonte -and $titulo.EndsWith(" - $($i.fonte)")) { $titulo = $titulo.Substring(0, $titulo.Length - $i.fonte.Length - 3).Trim() }
      $fonte = ($i.fonte -replace '\s*\|\s*Home$', '' -replace '\.$', '' -replace '^www\.', '').Trim()
      if ($fonte -eq 'gov.br') { $fonte = 'Governo Federal (gov.br)' }
      $nivel = Get-NivelFonte $fonte
      if ($nivel -eq 0) { continue }
      $brutos.Add([pscustomobject]@{ titulo = $titulo; link = $i.link; resumo = ''; data = $i.data; fonte = $fonte; pais = 'BR'; nivel = $nivel; tagFonte = $g.tag; via = 'google' })
      $ok++
    }
    Write-Log "Google Notícias ($($g.tag)): $ok itens de fontes confiáveis"
  } catch { Write-Log "FALHOU Google ($($g.tag)): $($_.Exception.Message)" }
}

# ---------- Junta com o que já existia, deduplica ----------
$arqNoticias = Join-Path $pastaDados 'noticias.json'
$anteriores = @()
if (Test-Path $arqNoticias) {
  try { $anteriores = @(([IO.File]::ReadAllText($arqNoticias, $utf8) | ConvertFrom-Json).noticias) } catch { $anteriores = @() }
}

$limite = $agora.AddDays(-$DiasGuardados)
$lista = New-Object System.Collections.Generic.List[object]
$porId = @{}

foreach ($a in $anteriores) {
  # o pwsh 7 converte datas ISO do JSON em DateTime; volta para texto ISO
  foreach ($campo in @('data', 'coletada')) {
    if ($a.$campo -is [DateTime]) {
      $dt = $a.$campo
      if ($dt.Kind -eq [DateTimeKind]::Unspecified) { $dt = [DateTime]::SpecifyKind($dt, [DateTimeKind]::Utc) }
      $a.$campo = ([DateTimeOffset]$dt.ToUniversalTime()).ToString('o')
    }
  }
  $d = Get-Data $a.data
  if ($d -and $d -lt $limite) { continue }
  # reclassifica com as palavras atuais (ex.: quando entra uma especialidade nova)
  $dica = [string](@($a.tags)[0]); if ($dica -eq 'geral') { $dica = '' }
  $a.tags = Get-Tags ($a.titulo + ' ' + $a.resumo) $dica
  $a | Add-Member -NotePropertyName _tok -NotePropertyValue (Get-Tokens $a.titulo) -Force
  $lista.Add($a); $porId[$a.id] = $a
}

function Find-Parecida($tok) {
  if ($tok.Count -lt 3) { return $null }
  foreach ($x in $lista) {
    $inter = @($tok | Where-Object { $x._tok -contains $_ }).Count
    $uniao = @($tok + $x._tok | Select-Object -Unique).Count
    if ($uniao -gt 0 -and ($inter / $uniao) -ge 0.55) { return $x }
  }
  return $null
}

# Quando a mesma notícia chega pelo feed do próprio site, troca o link do Google News pelo link direto
# (que leva à matéria) e aproveita o resumo do feed
function Update-LinkDireto($ex, $b) {
  if ($b.via -ne 'rss' -or [string]$ex.link -notlike '*news.google.com*') { return }
  $ex.link = $b.link
  if ($b.resumo) { $r = $b.resumo; if ($r.Length -gt 420) { $r = $r.Substring(0, 417).TrimEnd() + '...' }; $ex.resumo = $r }
  $ex.fonte = $b.fonte
  $ex.fontes = @(@($b.fonte) + @(@($ex.fontes) | Where-Object { $_ -ne $b.fonte }))
  if ([int]$b.nivel -gt 0 -and [int]$b.nivel -lt [int]$ex.nivel) { $ex.nivel = [int]$b.nivel }
  $script:trocados++
}

$novas = 0; $trocados = 0
foreach ($b in $brutos) {
  $data = if ($b.data) { $b.data } else { $agora }
  if ($data -lt $limite) { continue }
  if ($data -gt $agora.AddHours(2)) { $data = $agora }
  $id = Get-Id $b.titulo
  if ($porId.ContainsKey($id)) {
    $ex = $porId[$id]
    if (@($ex.fontes) -notcontains $b.fonte) { $ex.fontes = @(@($ex.fontes) + $b.fonte) }
    Update-LinkDireto $ex $b
    continue
  }
  $tok = Get-Tokens $b.titulo
  $par = Find-Parecida $tok
  if ($par) {
    if (@($par.fontes) -notcontains $b.fonte) { $par.fontes = @(@($par.fontes) + $b.fonte) }
    if (-not $par.resumo -and $b.resumo) { $par.resumo = $b.resumo }
    Update-LinkDireto $par $b
    continue
  }
  $resumo = $b.resumo
  if ($resumo.Length -gt 420) { $resumo = $resumo.Substring(0, 417).TrimEnd() + '...' }
  $n = [pscustomobject]@{
    id       = $id
    titulo   = $b.titulo
    resumo   = $resumo
    link     = $b.link
    fonte    = $b.fonte
    fontes   = @($b.fonte)
    nivel    = $b.nivel
    pais     = $b.pais
    data     = $data.ToString('o')
    tags     = (Get-Tags ($b.titulo + ' ' + $b.resumo) $b.tagFonte)
    formato  = ''
    coletada = $agora.ToString('o')
    _tok     = $tok
  }
  $n.formato = Get-FormatoSugerido $n
  $lista.Add($n); $porId[$id] = $n; $novas++
}
Write-Log "Notícias novas: $novas · links do Google trocados pelo link direto: $trocados · total guardado: $($lista.Count)"

# o campo formato pode vir acentuado de execuções anteriores: volta para a chave interna
$chavesFormato = @{ 'Opinião' = 'Opiniao'; 'Notícia rápida' = 'Noticia rapida' }
foreach ($n in $lista) { $f = [string]$n.formato; if ($chavesFormato.ContainsKey($f)) { $n.formato = $chavesFormato[$f] } }

# ---------- Pontuação ----------
function Get-Pontos($n) {
  $d = Get-Data $n.data
  $horas = if ($d) { ($agora - $d).TotalHours } else { 48 }
  $p = [Math]::Max(0, 72 - $horas) / 72 * 40
  if ($n.pais -eq 'BR') { $p += 30 }
  if ($n.nivel -eq 1) { $p += 15 } elseif ($n.nivel -eq 2) { $p += 8 }
  $tg = @($n.tags)
  if ($tg -contains 'emergencia') { $p += 10 }
  if ($tg -contains 'pediatria') { $p += 6 }
  if ($tg -contains 'intensiva') { $p += 8 }
  if ($tg -contains 'clinica') { $p += 5 }
  $p += [Math]::Min(4, (@($n.fontes).Count - 1)) * 6
  if ($n.resumo) { $p += 3 }
  # link direto (não do Google News): o professor e a IA conseguem ler a matéria
  if ([string]$n.link -notlike '*news.google.com*') { $p += 4 }
  $t = Get-SemAcento ($n.titulo + ' ' + $n.resumo)
  if ($t -match 'cantor|cantora|atleta|\bator\b|atriz|famos|celebridade|influenciador|\bbbb\b|novela|reality|injuria|indiciado|policia') { $p -= 30 }
  if ($t -match 'errata|edital|inscric|cronograma|processo seletivo|podcast|pedcast|episodio|webinar|evento gratuito') { $p -= 20 }
  return [Math]::Round($p, 1)
}
foreach ($n in $lista) { $n | Add-Member -NotePropertyName pontos -NotePropertyValue (Get-Pontos $n) -Force }

$ordenadas = @($lista | Sort-Object -Property @{ Expression = 'pontos'; Descending = $true })
$ult48 = @($ordenadas | Where-Object { (Get-Data $_.data) -gt $agora.AddHours(-48) })
if ($ult48.Count -lt 5) { $ult48 = $ordenadas }
$semana = @($ordenadas | Where-Object { (Get-Data $_.data) -gt $agora.AddDays(-7) })

function Select-Diverso($cands, [int]$qtd, [bool]$semTag = $false) {
  $esc = @(); $usados = @{}
  $porFonte = @{}; $porTag = @{}; $intl = 0
  foreach ($c in $cands) {
    if ($esc.Count -ge $qtd) { break }
    $principal = [string](@($c.tags)[0])
    $fonte = [string]$c.fonte
    if ([int]$porFonte[$fonte] -ge 2) { continue }
    if (-not $semTag -and $principal -ne 'geral' -and [int]$porTag[$principal] -ge 2) { continue }
    if ($c.pais -ne 'BR' -and $intl -ge 1) { continue }
    $parecida = $false
    foreach ($x in $esc) {
      $inter = @($c._tok | Where-Object { $x._tok -contains $_ }).Count
      if ($inter -ge 3 -or ($c._tok.Count -gt 0 -and $inter / [Math]::Max(1, [Math]::Min($c._tok.Count, $x._tok.Count)) -ge 0.5)) { $parecida = $true; break }
    }
    if ($parecida) { continue }
    $esc += $c; $usados[$c.id] = 1
    $porFonte[$fonte] = 1 + [int]$porFonte[$fonte]
    $porTag[$principal] = 1 + [int]$porTag[$principal]
    if ($c.pais -ne 'BR') { $intl++ }
  }
  foreach ($c in $cands) { if ($esc.Count -ge $qtd) { break }; if (-not $usados.ContainsKey($c.id)) { $esc += $c; $usados[$c.id] = 1 } }
  return $esc
}

$nomesFormato = @{ 'Carrossel' = 'Carrossel'; 'Debate' = 'Debate'; 'Reels' = 'Reels'; 'Opiniao' = 'Opinião'; 'Noticia rapida' = 'Notícia rápida' }

# ---------- Curadoria (Claude ou regras) ----------
$curadoria = 'regras'
$destaques = @()
$temas = @()
$especialidades = @('emergencia', 'pediatria', 'clinica', 'intensiva')
$porEspecialidade = [ordered]@{}
$curadoriaEsp = 'regras'

function ConvertTo-Destaque($d) {
  $o = [ordered]@{ id = [string]$d.id; chamada = [string]$d.chamada; por_que_importa = [string]$d.por_que_importa; formato = [string]$d.formato; gancho = [string]$d.gancho }
  # resumo e mini-roteiro escritos pela IA (quando houver)
  if ($d.resumo) { $o.resumo = [string]$d.resumo }
  if ($null -ne $d.lido) { $o.lido = [bool]$d.lido }
  if ($d.roteiro) { $o.roteiro = @(@($d.roteiro) | ForEach-Object { [ordered]@{ etapa = [string]$_.etapa; texto = [string]$_.texto } }) }
  return $o
}

# Se a curadoria com IA do dia já foi feita (pela API ou pela tarefa agendada do Claude), mantém
$arqHoje = Join-Path $pastaDados 'hoje.json'
if (Test-Path $arqHoje) {
  try {
    $prev = [IO.File]::ReadAllText($arqHoje, $utf8) | ConvertFrom-Json
    $pd = $prev.data; if ($pd -is [DateTime]) { $pd = $pd.ToString('yyyy-MM-dd') }
    if ([string]$pd -eq $hojeBR -and $prev.curadoria -eq 'claude') {
      foreach ($d in @($prev.destaques)) {
        if ($porId.ContainsKey($d.id)) { $destaques += ConvertTo-Destaque $d }
      }
      foreach ($t in @($prev.temas_semana)) {
        $temas += [ordered]@{ tema = $t.tema; resumo = $t.resumo; ids = @($t.ids | Where-Object { $porId.ContainsKey($_) }); ideias = @($t.ideias | ForEach-Object { [ordered]@{ formato = $_.formato; ideia = $_.ideia } }); especialidade = [string]$t.especialidade }
      }
      if ($destaques.Count -ge 3) { $curadoria = 'claude'; Write-Log 'Mantendo a curadoria com IA já feita hoje.' } else { $destaques = @(); $temas = @() }
    }
    if ([string]$pd -eq $hojeBR -and $prev.curadoria_especialidades -eq 'claude' -and $prev.por_especialidade) {
      foreach ($e in $especialidades) {
        $lst = @(@($prev.por_especialidade.$e) | Where-Object { $_ -and $porId.ContainsKey($_.id) } | ForEach-Object { ConvertTo-Destaque $_ })
        if ($lst.Count -gt 0) { $porEspecialidade[$e] = $lst }
      }
      if ($porEspecialidade.Count -eq $especialidades.Count) { $curadoriaEsp = 'claude'; Write-Log 'Mantendo as pautas por especialidade feitas pela IA hoje.' } else { $porEspecialidade = [ordered]@{} }
    }
  } catch { Write-Log "Não deu para ler o hoje.json anterior: $($_.Exception.Message)" }
}

function Get-Candidato($n) {
  $r = $n.resumo; if ($r.Length -gt 300) { $r = $r.Substring(0, 300) }
  return [ordered]@{ id = $n.id; titulo = $n.titulo; fonte = $n.fonte; outras_fontes = (@($n.fontes).Count - 1); pais = $n.pais; data = $n.data; tags = @($n.tags); resumo = $r }
}

if ($curadoria -ne 'claude' -and $env:ANTHROPIC_API_KEY) {
  try {
    Write-Log 'Pedindo a curadoria ao Claude...'
    $cand48 = @($ult48 | Select-Object -First 70 | ForEach-Object { Get-Candidato $_ })
    $candSem = @($semana | Select-Object -First 90 | ForEach-Object { Get-Candidato $_ })
    $sistema = @'
Você é o editor de pautas do Grupo Talks, empresa brasileira de educação médica (Emergency Talks, Ped Talks, Intensive Talks). O público são médicos e estudantes de medicina no Brasil, com foco em medicina de emergência, pediatria, clínica médica e medicina em geral. A equipe de marketing usa suas escolhas para criar vídeos (Reels), carrosséis, debates e artigos de opinião no Instagram e no YouTube.

Regras:
- Use somente as notícias da lista recebida e cite-as pelo id. Não invente fatos, números ou fontes que não estejam no título ou no resumo.
- Priorize o que acontece no Brasil. Inclua uma notícia internacional apenas se for de fato relevante para a prática médica aqui.
- Prefira fontes oficiais, sociedades médicas e revistas científicas; evite fofoca, celebridades e conteúdo sensacionalista.
- Varie as especialidades e evite repetir a mesma história.
- Escreva em português do Brasil, tom profissional e direto, sem emojis.
- formato: um entre "Reels", "Carrossel", "Debate", "Opinião", "Notícia rápida".
'@
    $pedido = "Hoje é $hojeBR.`n`nTAREFA 1: escolha as 5 principais pautas do dia entre as notícias das últimas 48 horas. Para cada uma: chamada (uma frase de até 140 caracteres, que funcione como manchete de post), por_que_importa (até 2 frases, para o médico), formato e gancho (a primeira frase de um vídeo ou o título do primeiro card do carrossel).`n`nTAREFA 2: identifique os 5 grandes temas da semana entre as notícias dos últimos 7 dias. Para cada tema: tema (curto), resumo (2 a 3 frases), ids das notícias que o sustentam e 2 ideias de conteúdo (formato + ideia de roteiro em uma frase).`n`nNOTÍCIAS DAS ÚLTIMAS 48 HORAS:`n" + (ConvertTo-Json -InputObject $cand48 -Depth 5 -Compress) + "`n`nNOTÍCIAS DOS ÚLTIMOS 7 DIAS:`n" + (ConvertTo-Json -InputObject $candSem -Depth 5 -Compress)

    $formatos = @('Reels', 'Carrossel', 'Debate', 'Opinião', 'Notícia rápida')
    $schema = [ordered]@{
      type = 'object'; additionalProperties = $false; required = @('destaques', 'temas_semana')
      properties = [ordered]@{
        destaques = [ordered]@{ type = 'array'; items = [ordered]@{ type = 'object'; additionalProperties = $false; required = @('id', 'chamada', 'por_que_importa', 'formato', 'gancho')
            properties = [ordered]@{ id = @{ type = 'string' }; chamada = @{ type = 'string' }; por_que_importa = @{ type = 'string' }; formato = @{ type = 'string'; enum = $formatos }; gancho = @{ type = 'string' } } } }
        temas_semana = [ordered]@{ type = 'array'; items = [ordered]@{ type = 'object'; additionalProperties = $false; required = @('tema', 'resumo', 'ids', 'ideias')
            properties = [ordered]@{ tema = @{ type = 'string' }; resumo = @{ type = 'string' }; ids = @{ type = 'array'; items = @{ type = 'string' } }
              ideias = [ordered]@{ type = 'array'; items = [ordered]@{ type = 'object'; additionalProperties = $false; required = @('formato', 'ideia'); properties = [ordered]@{ formato = @{ type = 'string'; enum = $formatos }; ideia = @{ type = 'string' } } } } } } }
      }
    }
    $corpo = [ordered]@{
      model         = 'claude-opus-5-5'
      max_tokens    = 16000
      fallbacks     = 'default'
      output_config = [ordered]@{ effort = 'medium'; format = [ordered]@{ type = 'json_schema'; schema = $schema } }
      system        = $sistema
      messages      = @(@{ role = 'user'; content = $pedido })
    }
    $json = ConvertTo-Json -InputObject $corpo -Depth 20 -Compress
    $headers = @{ 'x-api-key' = $env:ANTHROPIC_API_KEY; 'anthropic-version' = '2026-10-21'; 'anthropic-beta' = 'server-side-fallback-2026-07-01' }
    $resp = Invoke-RestMethod -Method Post -Uri 'https://api.anthropic.com/v1/messages' -Headers $headers -ContentType 'application/json; charset=utf-8' -Body ($utf8.GetBytes($json)) -TimeoutSec 600
    if ($resp.stop_reason -eq 'refusal') { throw "Claude recusou ($($resp.stop_details.category))" }
    if ($resp.stop_reason -eq 'max_tokens') { throw 'Resposta cortada por max_tokens' }
    $texto = (@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ''
    $out = $texto | ConvertFrom-Json
    foreach ($d in @($out.destaques)) {
      if ($porId.ContainsKey($d.id)) { $destaques += ConvertTo-Destaque $d }
    }
    foreach ($t in @($out.temas_semana)) {
      $ids = @($t.ids | Where-Object { $porId.ContainsKey($_) })
      $temas += [ordered]@{ tema = $t.tema; resumo = $t.resumo; ids = $ids; ideias = @($t.ideias | ForEach-Object { [ordered]@{ formato = $_.formato; ideia = $_.ideia } }) }
    }
    if ($destaques.Count -ge 3) { $curadoria = 'claude' } else { throw 'Poucos destaques válidos na resposta' }
    Write-Log "Curadoria do Claude ok ($($resp.model), $($resp.usage.input_tokens) tokens de entrada, $($resp.usage.output_tokens) de saída)"
  } catch {
    Write-Log "Curadoria do Claude falhou, usando regras: $($_.Exception.Message)"
    $destaques = @(); $temas = @()
  }
}

if ($curadoria -eq 'regras') {
  foreach ($n in (Select-Diverso $ult48 5)) {
    $ch = $n.resumo
    if (-not $ch) { $ch = '' }
    if ($ch.Length -gt 180) { $ch = $ch.Substring(0, 177).TrimEnd() + '...' }
    $destaques += [ordered]@{ id = $n.id; chamada = $ch; por_que_importa = ''; formato = $nomesFormato[$n.formato]; gancho = '' }
  }
  $rotulos = @{ emergencia = 'Medicina de emergência'; pediatria = 'Pediatria'; clinica = 'Clínica médica'; intensiva = 'Medicina intensiva' }
  foreach ($tag in $especialidades) {
    $doTema = @($semana | Where-Object { @($_.tags) -contains $tag } | Select-Object -First 4)
    if ($doTema.Count -eq 0) { continue }
    $temas += [ordered]@{
      tema = $rotulos[$tag]; resumo = "As notícias de $($rotulos[$tag].ToLower()) que mais apareceram nas fontes nesta semana."
      ids = @($doTema | ForEach-Object { $_.id })
      ideias = @(@($doTema | Select-Object -First 2) | ForEach-Object { [ordered]@{ formato = $nomesFormato[$_.formato]; ideia = $_.titulo } })
      especialidade = $tag
    }
  }
}

# Pautas por especialidade (as 5 de cada área). Feitas por regras, a menos que a IA já tenha feito hoje.
if ($curadoriaEsp -eq 'regras') {
  $porEspecialidade = [ordered]@{}
  $iaPorId = @{}; foreach ($d in $destaques) { $iaPorId[$d.id] = $d }
  foreach ($e in $especialidades) {
    $cands = @($ult48 | Where-Object { @($_.tags) -contains $e })
    if ($cands.Count -lt 5) { $cands = @($cands + @($semana | Where-Object { @($_.tags) -contains $e -and $cands -notcontains $_ })) }
    $lst = @()
    foreach ($n in (Select-Diverso $cands 5 $true)) {
      if ($iaPorId.ContainsKey($n.id)) { $lst += $iaPorId[$n.id]; continue }
      $ch = [string]$n.resumo
      if ($ch.Length -gt 180) { $ch = $ch.Substring(0, 177).TrimEnd() + '...' }
      $lst += [ordered]@{ id = $n.id; chamada = $ch; por_que_importa = ''; formato = $nomesFormato[[string]$n.formato]; gancho = '' }
    }
    $porEspecialidade[$e] = $lst
  }
}

# ---------- Grava ----------
function ConvertTo-Saida($n) {
  return [ordered]@{ id = $n.id; titulo = $n.titulo; resumo = $n.resumo; link = $n.link; fonte = $n.fonte; fontes = @($n.fontes); nivel = [int]$n.nivel; pais = $n.pais; data = $n.data; tags = @($n.tags); formato = $nomesFormato[[string]$n.formato]; pontos = $n.pontos; coletada = $n.coletada }
}
# o campo formato pode já vir acentuado de execuções anteriores
foreach ($n in $lista) { $f = [string]$n.formato; foreach ($k in @($nomesFormato.Keys)) { if ($nomesFormato[$k] -eq $f) { $n.formato = $k } } }

$saidaNoticias = [ordered]@{ atualizado = $agora.ToString('o'); noticias = @($ordenadas | ForEach-Object { ConvertTo-Saida $_ }) }
$saidaHoje = [ordered]@{ data = $hojeBR; atualizado = $agora.ToString('o'); curadoria = $curadoria; curadoria_especialidades = $curadoriaEsp; destaques = @($destaques); por_especialidade = $porEspecialidade; temas_semana = @($temas) }

[IO.File]::WriteAllText($arqNoticias, (ConvertTo-Json -InputObject $saidaNoticias -Depth 8), $utf8)
[IO.File]::WriteAllText((Join-Path $pastaDados 'hoje.json'), (ConvertTo-Json -InputObject $saidaHoje -Depth 8), $utf8)

# Arquivo do dia (pauta + notícias citadas), para consultar dias anteriores
$citadas = @{}
foreach ($d in $destaques) { $citadas[$d.id] = 1 }
foreach ($t in $temas) { foreach ($i in $t.ids) { $citadas[$i] = 1 } }
foreach ($e in @($porEspecialidade.Keys)) { foreach ($d in @($porEspecialidade[$e])) { $citadas[$d.id] = 1 } }
$doDia = [ordered]@{ pauta = $saidaHoje; noticias = @($ordenadas | Where-Object { $citadas.ContainsKey($_.id) } | ForEach-Object { ConvertTo-Saida $_ }) }
[IO.File]::WriteAllText((Join-Path $pastaArquivo "$hojeBR.json"), (ConvertTo-Json -InputObject $doDia -Depth 8), $utf8)

$dias = @(Get-ChildItem $pastaArquivo -Filter '*.json' | Where-Object { $_.BaseName -match '^\d{4}-\d{2}-\d{2}$' } | Sort-Object Name -Descending | ForEach-Object { $_.BaseName })
[IO.File]::WriteAllText((Join-Path $pastaArquivo 'indice.json'), (ConvertTo-Json -InputObject @($dias) -Compress), $utf8)

Write-Log "Pronto: $($destaques.Count) pautas do dia, $($temas.Count) temas da semana (curadoria: $curadoria)."
