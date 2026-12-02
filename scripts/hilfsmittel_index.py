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
        z = zeilen.setdefault(key, {'woerter': [], 'x0': x, 'y0': y, 'x1': x + w, 'y1': y + h})
        z['woerter'].append(wort)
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
        })
    ergebnis.sort(key=lambda e: (e['y'], e['x']))
    return ergebnis


def norm(s):
    s = unicodedata.normalize('NFKD', s.lower())
    s = ''.join(c for c in s if not unicodedata.combining(c))
    return re.sub(r'[^a-z0-9]', '', s)


def pruefe_abschnitte(zeilen_pro_bild):
    """Vergleicht die Abschnittspositionen mit den erkannten Überschriften."""
    seiten = lade_abschnitte()
    probleme = 0
    for seite, abschnitte in seiten.items():
        bild = int(seite) + OFFSET
        zeilen = zeilen_pro_bild.get(bild, [])
        for titel, pos in abschnitte.items():
            t = norm(korrigiere(titel))
            kandidaten = [z for z in zeilen if t[:12] and t[:12] in norm(z['text'])]
            if not kandidaten:
                print(f'  ?     S. {seite} {titel!r}: Überschrift per OCR nicht gefunden')
                continue
            best = min(kandidaten, key=lambda z: abs(z['y'] - pos[1]) + abs(z['x'] - pos[0]))
            dy = best['y'] - pos[1]
            if abs(dy) > TOLERANZ_Y:
                probleme += 1
                print(f'  FEHLER S. {seite} {titel!r}: y={pos[1]} in der Tabelle, '
                      f'OCR findet die Überschrift bei y={best["y"]:.3f}, x={best["x"]:.3f}')
            else:
                print(f'  ok    S. {seite} {titel!r} (Abweichung {dy:+.3f})')
    return probleme


def lade_abschnitte():
    with open(ABSCHNITTE_PATH, encoding='utf-8') as f:
        return json.load(f)['seiten']


def abschnitte_fuer_index(seiten):
    eintraege = []
    for seite, abschnitte in seiten.items():
        for titel, pos in abschnitte.items():
            eintrag = {'bild': int(seite) + OFFSET, 'text': titel, 'x': pos[0], 'y': pos[1]}
            if len(pos) > 2:
                eintrag['w'] = pos[2]
            eintraege.append(eintrag)
    eintraege.sort(key=lambda e: (e['bild'], e['y'], e['x']))
    return eintraege


def schreibe_index(zeilen):
    index = {
        '_info': 'Erzeugt von scripts/hilfsmittel_index.py. bild: Bilddatei '
                 'assets/hilfsmittel-<bild>-*.jpg (gedruckte Seite + 2); x, y, w, h: '
                 'Anteile von Seitenbreite und -höhe.',
        'abschnitte': abschnitte_fuer_index(lade_abschnitte()),
        'zeilen': zeilen,
    }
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


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pruefen', action='store_true', help='Index nicht schreiben')
    ap.add_argument('--abschnitte', action='store_true',
                    help='nur die Abschnitte im vorhandenen Index erneuern')
    args = ap.parse_args(argv)

    if args.abschnitte:
        with open(INDEX_PATH, encoding='utf-8') as f:
            schreibe_index(json.load(f)['zeilen'])
        return 0

    zeilen_pro_bild = {}
    for bild in BILDER:
        zeilen_pro_bild[bild] = ocr_zeilen(bild)
        print(f'Bild {bild}: {len(zeilen_pro_bild[bild])} Zeilen', file=sys.stderr)

    probleme = pruefe_abschnitte(zeilen_pro_bild)

    if not args.pruefen:
        schreibe_index([z for bild in BILDER for z in zeilen_pro_bild[bild]])
    return 1 if probleme else 0


if __name__ == '__main__':
    sys.exit(main())
