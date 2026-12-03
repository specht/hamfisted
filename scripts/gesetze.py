#!/usr/bin/env python3
"""
Holt die für die Prüfung wichtigen Gesetze und Verordnungen als XML von
gesetze-im-internet.de und schreibt sie für die App nach data/gesetze/.

Gesetze und Verordnungen sind amtliche Werke ohne Urheberrechtsschutz
(§ 5 Abs. 1 UrhG); gesetze-im-internet.de bietet das XML ausdrücklich zur
Weiterverarbeitung an. In der App steht bei jedem Gesetz Stand und Quelle.

    python3 scripts/gesetze.py              # herunterladen und umwandeln
    python3 scripts/gesetze.py --xml DIR    # vorhandene XML-Dateien nehmen
                                            # (DIR/<kürzel>/*.xml)

Ausgabe:
    data/gesetze/index.json     Liste der Gesetze mit Titel und Stand
    data/gesetze/<kürzel>.json  ein Gesetz: Gliederung und Normen

Eine Norm besteht aus Blöcken:
    {"p": "Text"}                         Absatz
    {"li": "1.", "b": [Blöcke]}           Listenpunkt mit Nummer/Buchstabe
    {"table": [[Zelle, ...], ...]}        Tabelle ("head": Zahl der Kopfzeilen);
                                          eine Zelle über mehrere Spalten ist
                                          [Text, Spaltenzahl]

Die id einer Norm ist der Dateiname auf gesetze-im-internet.de ohne .html
(__16, __13a, anlage_1), damit sich Links wie
https://www.gesetze-im-internet.de/afuv_2005/__16.html auf die gebündelte
Fassung abbilden lassen.

Nur Standardbibliothek.
"""
import argparse
import io
import json
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'data' / 'gesetze'
BASE = 'https://www.gesetze-im-internet.de'

# Kürzel auf gesetze-im-internet.de, Anzeigename, Hinweis
GESETZE = [
    ('afug_1997', 'AFuG', None),
    ('afuv_2005', 'AFuV', None),
    ('bemfv', 'BEMFV', None),
    ('emvg_2016', 'EMVG', None),
    ('fuag', 'FuAG', None),
    ('tkg_2021', 'TKG', None),
    ('ttdsg', 'TDDDG', 'früher TTDSG'),
]

SUP = str.maketrans('0123456789+-', '⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻')
SUB = str.maketrans('0123456789', '₀₁₂₃₄₅₆₇₈₉')


def norm_id(enbez):
    """'§ 16' -> '__16', '§ 13a' -> '__13a', 'Anlage 1' -> 'anlage_1'."""
    m = re.fullmatch(r'§\s*(\d+[a-z]*)', enbez)
    if m:
        return '__' + m.group(1)
    m = re.fullmatch(r'(Anlage|Anhang)\s*(\d+[a-z]*)?(\s*\(.*\))?', enbez)
    if m:
        return m.group(1).lower() + (f'_{m.group(2)}' if m.group(2) else '')
    s = enbez.lower().replace('§', '').replace('ü', '_').replace('ä', '_') \
        .replace('ö', '_').replace('ß', 'ss')
    return re.sub(r'[^a-z0-9_]+', '_', s).strip('_')


def clean(text):
    text = re.sub(r'[ \t\r\f\v]+', ' ', text.replace(' ', ' '))
    text = re.sub(r' *\n *', '\n', text)
    return text.strip()


def inline(el):
    """Text eines Elements samt Kindern, ohne Blockstruktur."""
    out = []

    def walk(e):
        tag = e.tag
        if tag in ('FnR', 'Footnotes', 'Footnote'):
            return
        if tag == 'BR':
            out.append('\n')
        elif tag == 'IMG':
            out.append('[Abbildung]')
        else:
            text = e.text or ''
            if tag == 'SUP':
                text = text.translate(SUP)
            elif tag == 'SUB':
                text = text.translate(SUB)
            out.append(text)
            for c in e:
                walk(c)
                out.append(c.tail or '')
            return
        # BR/IMG: Tail gehört dem Elternteil, wird dort angehängt

    walk(el)
    return ''.join(out)


BLOCK_TAGS = {'P', 'DL', 'table', 'Title', 'pre', 'Content', 'LA', 'DD', 'Footnotes'}


def blocks(el):
    """Blöcke eines Elements: Absätze, Listen, Tabellen."""
    result = []
    buf = []

    def flush():
        text = clean(''.join(buf))
        buf.clear()
        if text:
            result.append({'p': text})

    def walk_children(e):
        if e.text:
            buf.append(e.text)
        for c in e:
            tag = c.tag
            if tag == 'DL':
                flush()
                items = list(c)
                i = 0
                while i < len(items):
                    label = ''
                    if items[i].tag == 'DT':
                        label = clean(inline(items[i]))
                        i += 1
                    if i < len(items) and items[i].tag == 'DD':
                        result.append({'li': label, 'b': blocks(items[i])})
                        i += 1
                    elif label:
                        result.append({'li': label, 'b': []})
            elif tag == 'table':
                flush()
                result.append(table(c))
            elif tag in ('P', 'Title'):
                flush()
                walk_children(c)
                flush()
            elif tag == 'pre':
                flush()
                text = (inline(c)).strip('\n')
                if text.strip():
                    result.append({'p': text})
            elif tag in ('Footnotes', 'Footnote', 'FnR'):
                pass
            elif tag in ('LA', 'Content', 'DD', 'noindex', 'NB') or any(
                    g.tag in ('DL', 'table', 'P') for g in c.iter() if g is not c):
                walk_children(c)
            else:
                buf.append(inline(c))
            if c.tail:
                buf.append(c.tail)

    walk_children(el)
    flush()
    return result


def table(el):
    """CALS-Tabelle als regelmäßiges Raster. Verbundene Zellen (namest/nameend,
    morerows) stehen in der ersten Zelle, die übrigen bleiben leer."""
    rows = []
    head = 0
    for tgroup in el.iter('tgroup'):
        cols = {c.get('colname'): i for i, c in enumerate(tgroup.findall('colspec'))}
        ncols = int(tgroup.get('cols') or len(cols) or 1)
        pending = {}  # Spalte -> noch zu überspringende Zeilen (morerows)
        for part in tgroup:
            if part.tag not in ('thead', 'tbody'):
                continue
            for row in part.findall('row'):
                cells = [''] * ncols
                taken = set()
                for col, left in list(pending.items()):
                    taken.add(col)
                    pending[col] = left - 1
                    if pending[col] <= 0:
                        del pending[col]
                col = 0
                for e in row.findall('entry'):
                    while col in taken:
                        col += 1
                    start = cols.get(e.get('namest') or e.get('colname'), col)
                    end = cols.get(e.get('nameend'), start)
                    if start >= ncols:
                        break
                    span = min(end, ncols - 1) - start + 1
                    cells[start] = clean(inline(e))
                    for c in range(start + 1, start + span):
                        cells[c] = None  # von der Zelle links überdeckt
                    more = int(e.get('morerows') or 0)
                    for c in range(start, min(end, ncols - 1) + 1):
                        taken.add(c)
                        if more:
                            pending[c] = more
                    col = end + 1
                if any(cells):
                    rows.append(cells)
                    if part.tag == 'thead':
                        head += 1
    # Leere Spalten weglassen. Eine Zelle über mehrere Spalten wird zu
    # [Text, Spaltenzahl], die überdeckten Zellen entfallen.
    width = max((len(r) for r in rows), default=0)
    keep = [i for i in range(width) if any(i < len(r) and r[i] for r in rows)]
    out = []
    for r in rows:
        r = r + [''] * (width - len(r))
        line = []
        for i in keep:
            if r[i] is None:
                # überdeckt: nur ausgeben, wenn die überdeckende Zelle fehlt
                owner = max(j for j in range(i) if r[j] is not None)
                if owner not in keep:
                    line.append('')
                continue
            end = i + 1
            while end < width and r[end] is None:
                end += 1
            span = sum(1 for k in keep if i <= k < end)
            line.append(r[i] if span == 1 else [r[i], span])
        out.append(line)
    t = {'table': out}
    if head:
        t['head'] = head
    title = el.find('Title')
    if title is not None and clean(inline(title)):
        t['title'] = clean(inline(title))
    return t


def parse(xml_bytes, slug, abk, hinweis):
    root = ET.fromstring(xml_bytes)
    normen = []
    meta = {}
    for n in root.findall('norm'):
        md = n.find('metadaten')
        if md is None:
            continue
        if md.find('kurzue') is not None or md.find('langue') is not None:
            meta['titel'] = (md.findtext('kurzue') or md.findtext('langue') or '').strip()
            meta['lang'] = (md.findtext('langue') or '').strip()
            meta['stand'] = '; '.join(
                s.findtext('standkommentar', '').strip()
                for s in md.findall('standangabe') if s.findtext('standkommentar'))
            meta['xml_stand'] = n.get('builddate', '')[:8]
            continue
        g = md.find('gliederungseinheit')
        enbez = (md.findtext('enbez') or '').strip()
        if g is not None and not enbez:
            kz = g.findtext('gliederungskennzahl') or ''
            normen.append({
                'g': clean(g.findtext('gliederungsbez') or ''),
                't': clean(inline(g.find('gliederungstitel'))
                           if g.find('gliederungstitel') is not None else ''),
                'level': max(1, len(kz) // 3),
            })
            continue
        if not enbez or enbez == 'Inhaltsübersicht':
            continue
        titel_el = md.find('titel')
        content = n.find('textdaten/text/Content')
        b = blocks(content) if content is not None else []
        normen.append({
            'id': norm_id(enbez),
            'bez': enbez,
            't': clean(inline(titel_el)) if titel_el is not None else '',
            'b': b,
        })
    ids = [x['id'] for x in normen if 'id' in x]
    dup = {i for i in ids if ids.count(i) > 1}
    if dup:
        raise SystemExit(f'{slug}: doppelte ids {sorted(dup)}')
    x = meta.get('xml_stand', '')
    return {
        'slug': slug,
        'abk': abk,
        'hinweis': hinweis,
        'titel': meta.get('titel', abk),
        'lang': meta.get('lang', ''),
        'stand': meta.get('stand', ''),
        'xml_stand': f'{x[6:8]}.{x[4:6]}.{x[:4]}' if len(x) == 8 else '',
        'abruf': date.today().isoformat(),
        'url': f'{BASE}/{slug}/',
        'normen': normen,
    }


def lade_xml(slug, xml_dir):
    if xml_dir:
        files = sorted((Path(xml_dir) / slug).glob('*.xml'))
        if not files:
            raise SystemExit(f'kein XML in {Path(xml_dir) / slug}')
        return files[0].read_bytes()
    req = urllib.request.Request(f'{BASE}/{slug}/xml.zip',
                                 headers={'User-Agent': 'hamfisted-gesetze/1.0'})
    with urllib.request.urlopen(req, timeout=60) as r:
        z = zipfile.ZipFile(io.BytesIO(r.read()))
    name = next(n for n in z.namelist() if n.endswith('.xml'))
    return z.read(name)


def dumps(o):
    return json.dumps(o, ensure_ascii=False, separators=(',', ':'))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--xml', help='Verzeichnis mit <kürzel>/*.xml statt Download')
    args = ap.parse_args(argv)
    OUT.mkdir(parents=True, exist_ok=True)
    index = []
    for slug, abk, hinweis in GESETZE:
        g = parse(lade_xml(slug, args.xml), slug, abk, hinweis)
        # eine Norm pro Zeile, damit Änderungen im Diff lesbar bleiben
        kopf = {k: v for k, v in g.items() if k != 'normen'}
        text = dumps(kopf)[:-1] + ',"normen":[\n' + \
            ',\n'.join(dumps(n) for n in g['normen']) + '\n]}\n'
        (OUT / f'{slug}.json').write_text(text, encoding='utf-8')
        n = sum(1 for x in g['normen'] if 'id' in x)
        index.append({**kopf, 'normen': n})
        print(f'{abk:6} {n:4} Normen  {len(text) // 1024:4} KB  {g["stand"][:70]}')
    (OUT / 'index.json').write_text(
        '[\n' + ',\n'.join(dumps(e) for e in index) + '\n]\n', encoding='utf-8')


if __name__ == '__main__':
    main()
