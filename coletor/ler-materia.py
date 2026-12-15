#!/usr/bin/env python3
"""Lê o texto de uma matéria para a curadoria com IA do Radar de Pautas.

Uso:  python3 coletor/ler-materia.py <url> [limite_de_caracteres]
Saída: uma linha JSON {"ok": bool, "url": ..., "texto": ..., "motivo": ...}

Só usa a biblioteca padrão. Não contorna paywall nem bloqueio: se o site recusar,
se o link for do Google News (que não leva direto à matéria) ou se vier pouco texto,
responde ok=false e a curadoria segue com o resumo feito só com o título.
"""
import html
import json
import re
import sys
import urllib.request
from html.parser import HTMLParser
from urllib.parse import urlparse

UA = 'Mozilla/5.0 (compatible; RadarDePautas/1.0; +https://gtalksmkt.github.io/radar-de-pautas/)'
IGNORAR = {'script', 'style', 'noscript', 'svg', 'nav', 'footer', 'header', 'aside', 'form', 'figure', 'button'}


class Leitor(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.meta = {}
        self.pilha_ignorar = 0
        self.em_p = False
        self.buf = []
        self.paragrafos = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == 'meta':
            chave = (a.get('property') or a.get('name') or '').lower()
            if chave in ('og:description', 'description', 'twitter:description') and a.get('content'):
                self.meta.setdefault(chave, a['content'])
        if tag in IGNORAR:
            self.pilha_ignorar += 1
        if tag == 'p' and not self.pilha_ignorar:
            self.em_p, self.buf = True, []

    def handle_endtag(self, tag):
        if tag in IGNORAR and self.pilha_ignorar:
            self.pilha_ignorar -= 1
        if tag == 'p' and self.em_p:
            t = re.sub(r'\s+', ' ', ''.join(self.buf)).strip()
            if len(t) >= 60:
                self.paragrafos.append(t)
            self.em_p = False

    def handle_data(self, data):
        if self.em_p and not self.pilha_ignorar:
            self.buf.append(data)


def responder(ok, url, texto='', motivo=''):
    print(json.dumps({'ok': ok, 'url': url, 'texto': texto, 'motivo': motivo}, ensure_ascii=False))
    sys.exit(0)


def main():
    if len(sys.argv) < 2:
        responder(False, '', motivo='faltou a url')
    url = sys.argv[1]
    limite = int(sys.argv[2]) if len(sys.argv) > 2 else 1500
    if urlparse(url).hostname in ('news.google.com',):
        responder(False, url, motivo='link do Google News não leva direto à matéria')
    try:
        req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'pt-BR,pt;q=0.9'})
        with urllib.request.urlopen(req, timeout=15) as r:
            if 'html' not in (r.headers.get('Content-Type') or ''):
                responder(False, url, motivo='não é uma página HTML')
            bruto = r.read(1_500_000)
            cs = r.headers.get_content_charset() or 'utf-8'
            final = r.geturl()
    except Exception as e:  # site fora do ar, 403, tempo esgotado...
        responder(False, url, motivo=f'não abriu: {type(e).__name__}')
    p = Leitor()
    try:
        p.feed(bruto.decode(cs, errors='replace'))
    except Exception:
        pass
    desc = html.unescape(p.meta.get('og:description') or p.meta.get('description') or p.meta.get('twitter:description') or '').strip()
    partes, total = [], 0
    for par in p.paragrafos:
        if desc and par[:80] in desc:
            continue
        partes.append(par)
        total += len(par)
        if total >= limite:
            break
    texto = (desc + '\n' if desc else '') + '\n'.join(partes)
    texto = texto[:limite].strip()
    if len(texto) < 200:
        responder(False, final, texto, 'pouco texto (paywall ou página só com script)')
    responder(True, final, texto)


if __name__ == '__main__':
    main()
