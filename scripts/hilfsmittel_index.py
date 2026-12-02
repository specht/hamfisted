#!/usr/bin/env python3
"""
Erzeugt den Suchindex für die Hilfsmittel (data/hilfsmittel_index.json) per
Texterkennung (tesseract) aus assets/hilfsmittel-<n>-300.jpg und prüft dabei,
ob die Positionen in explanations/hilfsmittel_abschnitte.json zu den
Überschriften auf den Seiten passen.

Der Text im PDF der BNetzA ist wegen eigener Schriftkodierung nicht lesbar,
deshalb OCR. Formeln erkennt OCR nicht zuverlässig; gesucht wird in Text,
Überschriften und Tabellen (z. B. Bandplänen).

Aufruf (tesseract mit deutschen Sprachdaten muss installiert sein):
    python3 scripts/hilfsmittel_index.py              # Index schreiben + prüfen
    python3 scripts/hilfsmittel_index.py --pruefen    # nur Abschnitte prüfen
    python3 scripts/hilfsmittel_index.py --abschnitte # nur die Abschnitte im
                                                      # Index erneuern (ohne OCR)

Der Index enthält die Abschnitte aus hilfsmittel_abschnitte.json (Überschriften
mit geprüfter Position, in der Suche zuerst) und die OCR-Zeilen.

Umgebungsvariable TESSERACT: Pfad zum tesseract-Programm (Standard: tesseract).
"""

import argparse
import csv
import io
import json
import os
import re
import subprocess
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / 'assets'
INDEX_PATH = ROOT / 'data' / 'hilfsmittel_index.json'
ABSCHNITTE_PATH = ROOT / 'explanations' / 'hilfsmittel_abschnitte.json'
BILDER = range(1, 25)
OFFSET = 2  # Bilddatei n = gedruckte Seite + 2
# Wie weit die Abschnittsposition (y) von der erkannten Überschrift abweichen darf
TOLERANZ_Y = 0.025

# Typische OCR-Fehler bei Umlauten: „ü“ wird als „ii“ oder „ti“ gelesen.
# In deutschen Wörtern kommt „ii“ sonst nicht vor.
OCR_KORREKTUREN = [
    (re.compile(r'(?<=\w)ii(?=\w)'), 'ü'),
    (re.compile(r'\bfiir\b'), 'für'),
    (re.compile(r'tibertrag'), 'übertrag'),
]


def korrigiere(text):
    for muster, ersatz in OCR_KORREKTUREN:
        text = muster.sub(ersatz, text)
    return text


def ocr_zeilen(bild):
    """OCR einer Seite, liefert Zeilen mit Text und Position (Anteile 0..1)."""
    path = ASSETS / f'hilfsmittel-{bild}-300.jpg'
    tess = os.environ.get('TESSERACT', 'tesseract')
    out = subprocess.run([tess, str(path), '-', '-l', 'deu+eng', '--psm', '3', 'tsv'],
                         capture_output=True, text=True, check=True).stdout
    rows = list(csv.DictReader(io.StringIO(out), delimiter='\t', quoting=csv.QUOTE_NONE))
    breite = hoehe = None
    zeilen = {}
    for r in rows:
        if r['level'] == '1':
            breite, hoehe = int(r['width']), int(r['height'])
        if r['level'] != '5':
            continue
        wort = r['text'].strip()
        if not wort or float(r['conf']) < 30:
            continue
        key = (r['block_num'], r['par_num'], r['line_num'])
        x, y, w, h = (int(r[k]) for k in ('left', 'top', 'width', 'height'))
        z = zeilen.setdefault(key, {'woerter': [], 'ws': [], 'x0': x, 'y0': y,
                                    'x1': x + w, 'y1': y + h})
        z['woerter'].append(wort)
        z['ws'].append([round(x / breite, 4), round(w / breite, 4)])
        z['x0'], z['y0'] = min(z['x0'], x), min(z['y0'], y)
        z['x1'], z['y1'] = max(z['x1'], x + w), max(z['y1'], y + h)
    ergebnis = []
    for z in zeilen.values():
        text = korrigiere(' '.join(z['woerter']))
        # Zeilen ohne einen Buchstaben oder eine Zahl mit 2+ Zeichen sind meist Formelreste
        if not re.search(r'[A-Za-zÄÖÜäöüß]{3}|\d{2}', text):
            continue
        ergebnis.append({
            'bild': bild,
            'text': text,
            'x': round(z['x0'] / breite, 4),
            'y': round(z['y0'] / hoehe, 4),
            'w': round((z['x1'] - z['x0']) / breite, 4),
            'h': round((z['y1'] - z['y0']) / hoehe, 4),
            # Position und Breite jedes Wortes (in derselben Reihenfolge wie
            # im Text), damit sich genau die gesuchten Wörter markieren lassen
            'ws': z['ws'],
        })
    ergebnis.sort(key=lambda e: (e['y'], e['x']))
    return ergebnis


def norm(s):
    s = unicodedata.normalize('NFKD', s.lower())
    s = ''.join(c for c in s if not unicodedata.combining(c))
    return re.sub(r'[^a-z0-9]', '', s)


def _woerter(zeile):
    return list(zip(zeile['text'].split(' '), zeile['ws']))


def finde_box(titel, pos, zeilen, dx_max=0.08):
    """Box [x, y, w, h] der Überschrift [titel] nahe [pos] aus den Wortpositionen
    der OCR-Zeilen einer Seite, oder None. Mehrzeilige Überschriften werden in
    der Zeile direkt darunter (gleiche Spalte) fortgesetzt; ein von der
    Texterkennung verschlucktes Wort darf fehlen."""
    tokens = [norm(korrigiere(t)) for t in titel.split()]
    tokens = [t for t in tokens if t]
    ziel = ''.join(tokens)
    grenzen = {}
    n = 0
    for t in tokens:
        grenzen[n] = t
        n += len(t)

    def weiter(li, wi):
        acc, boxen, ausgelassen = '', [], 0
        z = zeilen[li]
        while True:
            woerter = _woerter(z)
            for wort, (x, w) in woerter[wi:]:
                nw = norm(korrigiere(wort))
                if not nw:
                    continue
                if ziel[len(acc):].startswith(nw):
                    acc += nw
                elif not acc:
                    return None
                elif ausgelassen == 0 and len(acc) in grenzen and \
                        ziel[len(acc) + len(grenzen[len(acc)]):].startswith(nw):
                    acc += grenzen[len(acc)] + nw
                    ausgelassen = 1
                else:
                    break
                boxen.append((x, z['y'], x + w, z['y'] + z['h']))
                if acc == ziel:
                    return boxen
            else:
                # Zeile zu Ende: Fortsetzung in der Zeile darunter, gleiche Spalte
                darunter = [k for k in zeilen
                            if abs(k['x'] - z['x']) < 0.03 and 0 < k['y'] - z['y'] < 0.05]
                if darunter:
                    z = min(darunter, key=lambda k: k['y'])
                    wi = 0
                    continue
            # zuletzt fehlt nur ein Wort, das die Texterkennung verschluckt hat
            if acc and ausgelassen == 0 and len(acc) in grenzen and \
                    acc + grenzen[len(acc)] == ziel:
                return boxen
            return None

    beste, abstand = None, None
    for li, z in enumerate(zeilen):
        for wi, (wort, (x, w)) in enumerate(_woerter(z)):
            dx, dy = abs(x - pos[0]), abs(z['y'] - pos[1])
            if dx > dx_max or dy > 0.05:
                continue
            boxen = weiter(li, wi)
            if boxen and (abstand is None or dx + dy < abstand):
                beste, abstand = boxen, dx + dy
    if not beste:
        return None
    x0 = min(b[0] for b in beste)
    y0 = min(b[1] for b in beste)
    x1 = max(b[2] for b in beste)
    y1 = max(b[3] for b in beste)
    return [round(x0, 4), round(y0, 4), round(x1 - x0, 4), round(y1 - y0, 4)]


def pruefe_abschnitte(index):
    """Jeder Abschnitt muss per Texterkennung an seiner Position gefunden werden."""
    probleme = 0
    for e in index['abschnitte']:
        seite = e['bild'] - OFFSET
        if 'box' not in e:
            print(f'  ?     S. {seite} {e["text"]!r}: Überschrift nicht gefunden')
            continue
        dy = e['box'][1] - e['y']
        if abs(dy) > TOLERANZ_Y:
            probleme += 1
            print(f'  FEHLER S. {seite} {e["text"]!r}: y={e["y"]} in der Tabelle, '
                  f'Überschrift bei y={e["box"][1]:.3f}')
    return probleme


def lade_abschnitte():
    with open(ABSCHNITTE_PATH, encoding='utf-8') as f:
        return json.load(f)['seiten']


def lade_anker():
    with open(ABSCHNITTE_PATH, encoding='utf-8') as f:
        return json.load(f).get('anker', {})


def abschnitte_fuer_index(seiten, zeilen=()):
    """Abschnitte aus der Tabelle; mit [zeilen] (OCR) auch die genaue Box
    der Überschrift zum Hervorheben."""
    pro_bild = {}
    for z in zeilen:
        pro_bild.setdefault(z['bild'], []).append(z)
    anker = lade_anker()
    eintraege = []
    for seite, abschnitte in seiten.items():
        for titel, pos in abschnitte.items():
            bild = int(seite) + OFFSET
            gedruckt = anker.get(seite, {}).get(titel, titel)
            eintrag = {'bild': bild, 'text': titel, 'x': pos[0], 'y': pos[1]}
            if len(pos) > 2:
                eintrag['w'] = pos[2]
            # Ersatztexte (z. B. Tabellenköpfe) stehen oft nicht bündig links
            box = finde_box(gedruckt, pos, pro_bild.get(bild, []),
                            dx_max=0.08 if gedruckt == titel else 0.15)
            if box:
                eintrag['box'] = box
            eintraege.append(eintrag)
    eintraege.sort(key=lambda e: (e['bild'], e['y'], e['x']))
    return eintraege


def schreibe_index(zeilen, schreiben=True):
    index = {
        '_info': 'Erzeugt von scripts/hilfsmittel_index.py. bild: Bilddatei '
                 'assets/hilfsmittel-<bild>-*.jpg (gedruckte Seite + 2); x, y, w, h: '
                 'Anteile von Seitenbreite und -höhe.',
        'abschnitte': abschnitte_fuer_index(lade_abschnitte(), zeilen),
        'zeilen': zeilen,
    }
    if not schreiben:
        return index
    # Ein Eintrag pro Zeile, damit Änderungen im Diff lesbar bleiben
    def dumps(o):
        return json.dumps(o, ensure_ascii=False, separators=(',', ':'))
    teile = [f'"_info":{dumps(index["_info"])}']
    for key in ('abschnitte', 'zeilen'):
        teile.append(f'"{key}":[\n' + ',\n'.join(dumps(e) for e in index[key]) + '\n]')
    with open(INDEX_PATH, 'w', encoding='utf-8') as f:
        f.write('{' + ',\n'.join(teile) + '}\n')
    print(f'{len(index["abschnitte"])} Abschnitte und {len(zeilen)} Zeilen '
          f'nach {INDEX_PATH.relative_to(ROOT)} geschrieben')
    return index


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pruefen', action='store_true', help='Index nicht schreiben')
    ap.add_argument('--abschnitte', action='store_true',
                    help='nur die Abschnitte im vorhandenen Index erneuern')
    args = ap.parse_args(argv)

    if args.abschnitte or args.pruefen:
        # ohne neue Texterkennung, mit den Zeilen aus dem vorhandenen Index
        with open(INDEX_PATH, encoding='utf-8') as f:
            zeilen = json.load(f)['zeilen']
    else:
        zeilen = []
        for bild in BILDER:
            neu = ocr_zeilen(bild)
            print(f'Bild {bild}: {len(neu)} Zeilen', file=sys.stderr)
            zeilen += neu
    index = schreibe_index(zeilen, schreiben=not args.pruefen)
    return 1 if pruefe_abschnitte(index) else 0


if __name__ == '__main__':
    sys.exit(main())
