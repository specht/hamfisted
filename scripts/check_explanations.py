#!/usr/bin/env python3
"""
Prüft die Erklärungen in explanations/2024/*.md gegen den Fragenkatalog
der BNetzA (bnetza-2024/fragenkatalog3b.json) und exportiert sie optional
nach data/explanations.json für die App.

Aufruf:
    python3 scripts/check_explanations.py            # nur prüfen
    python3 scripts/check_explanations.py --export   # prüfen und exportieren
    python3 scripts/check_explanations.py AB205      # nur einzelne Fragen

Format einer Erklärung siehe explanations/README.md.

Keine Abhängigkeiten außer der Python-Standardbibliothek.
"""

import argparse
import functools
import hashlib
import json
import math
import re
import sys
import typing
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG_PATH = ROOT / 'bnetza-2024' / 'fragenkatalog3b.json'
EXPLANATIONS_DIR = ROOT / 'explanations' / '2024'
EXPORT_PATH = ROOT / 'data' / 'explanations.json'
ABSCHNITTE_PATH = ROOT / 'explanations' / 'hilfsmittel_abschnitte.json'
# Von scripts/hilfsmittel_index.py: Lage der gedruckten Überschriften
HILFSMITTEL_INDEX_PATH = ROOT / 'data' / 'hilfsmittel_index.json'
# Bilddatei assets/hilfsmittel-<n>-*.jpg zu gedruckter Seite s: n = s + 2
HILFSMITTEL_BILD_OFFSET = 2

TYPEN = {'rechnung', 'verstaendnis', 'vorschrift'}
STATUS = {'entwurf', 'bestaetigt', 'geprueft'}
# Ab wie vielen „stimmt“ ohne offenen Einwand eine Erklärung als von
# Lernenden bestätigt gilt (status: bestaetigt, gesetzt von crowd_annahme.py)
CROWD_MIN_OK = 5
# Standard-Toleranz beim Vergleich von Rechenergebnis und Antwortoption
# (relativ). Zusätzlich gilt immer die halbe letzte angezeigte Stelle.
DEFAULT_RTOL = 0.02
OPTIONEN = ['a', 'b', 'c', 'd']

# Konstanten aus den BNetzA-Hilfsmitteln (Formelsammlung, S. 19-21).
# Die Python-Blöcke sollen diese verwenden statt eigener Werte.
KONSTANTEN = {
    'c0': 3e8,             # m/s
    'k_B': 1.38e-23,       # Ws/K
    'Z_F0': 120 * math.pi, # Ohm
    'rho_Cu': 0.018,       # Ohm mm²/m
    'rho_Al': 0.028,
    'rho_Ag': 0.016,
    'rho_Au': 0.022,
}

PRAEFIXE = {
    'p': 1e-12, 'n': 1e-9, 'u': 1e-6, 'm': 1e-3, 'c': 1e-2,
    'k': 1e3, 'M': 1e6, 'G': 1e9, 'T': 1e12,
}


class Fehler(Exception):
    pass


# ---------------------------------------------------------------------------
# Katalog
# ---------------------------------------------------------------------------

def text_hash(md):
    return hashlib.sha256(md.encode('utf-8')).hexdigest()[:16]


def lade_katalog(path=CATALOG_PATH):
    with open(path, encoding='utf-8') as f:
        data = json.load(f)
    fragen = {}

    def walk(section):
        for q in section.get('questions', []):
            fragen[q['number']] = q
        for s in section.get('sections', []):
            walk(s)

    walk(data)
    return fragen


# ---------------------------------------------------------------------------
# Datei-Format: Frontmatter (kleine YAML-Teilmenge) + Markdown + Prüfblock
# ---------------------------------------------------------------------------

def _skalar(s):
    s = s.strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in '"\'':
        return s[1:-1]
    if s.startswith('[') and s.endswith(']'):
        inner = s[1:-1].strip()
        if not inner:
            return []
        return [_skalar(x) for x in inner.split(',')]
    return s


def parse_frontmatter(text):
    """Liest eine kleine YAML-Teilmenge: `key: wert`, `key: [a, b]` und
    Block-Listen (`key:` gefolgt von `  - eintrag`)."""
    result = {}
    current_list = None
    for nr, line in enumerate(text.split('\n'), 1):
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        m = re.match(r'^\s+-\s+(.*)$', line)
        if m:
            if current_list is None:
                raise Fehler(f'Frontmatter Zeile {nr}: Listeneintrag ohne Schlüssel')
            current_list.append(_skalar(m.group(1)))
            continue
        m = re.match(r'^([a-z_]+):\s*(.*)$', line)
        if not m:
            raise Fehler(f'Frontmatter Zeile {nr}: nicht lesbar: {line!r}')
        key, value = m.group(1), m.group(2)
        if value == '':
            result[key] = []
            current_list = result[key]
        else:
            result[key] = _skalar(value)
            current_list = None
    return result


PRUEFBLOCK_RE = re.compile(r'^```python pruefung\n(.*?)^```\s*$', re.M | re.S)


def lade_erklaerung(path):
    text = path.read_text(encoding='utf-8')
    m = re.match(r'^---\n(.*?)\n---\n(.*)$', text, re.S)
    if not m:
        raise Fehler('Frontmatter fehlt (Datei muss mit --- beginnen)')
    meta = parse_frontmatter(m.group(1))
    body = m.group(2)
    bloecke = PRUEFBLOCK_RE.findall(body)
    if body.count('```python pruefung') != len(bloecke):
        raise Fehler('```python pruefung-Block ist nicht mit ``` geschlossen')
    if body.count('```') != 2 * len(bloecke):
        raise Fehler('Codeblöcke im Text sind nicht erlaubt (nur der Prüfblock)')
    if len(bloecke) > 1:
        raise Fehler('Mehr als ein ```python pruefung-Block')
    code = bloecke[0] if bloecke else None
    anzeige = PRUEFBLOCK_RE.sub('', body).strip() + '\n'
    return meta, anzeige, code


# ---------------------------------------------------------------------------
# Quellenangaben
# ---------------------------------------------------------------------------

def lade_abschnitte(path=ABSCHNITTE_PATH):
    with open(path, encoding='utf-8') as f:
        return json.load(f)['seiten']


HILFSMITTEL_RE = re.compile(r'^Hilfsmittel S\. (\d+): (.+)$')
URL_RE = re.compile(r'^(.*?)\s*<(https://[^>\s]+)>$')


@functools.lru_cache(maxsize=1)
def lade_ueberschriften():
    """(Bild, Abschnitt) -> Box [x, y, w, h] der gedruckten Überschrift."""
    if not HILFSMITTEL_INDEX_PATH.exists():
        return {}
    with open(HILFSMITTEL_INDEX_PATH, encoding='utf-8') as f:
        index = json.load(f)
    return {(a['bild'], a['text']): a['box']
            for a in index['abschnitte'] if 'box' in a}


GESETZE_PATH = ROOT / 'data' / 'gesetze'
GESETZ_URL_RE = re.compile(r'^https://www\.gesetze-im-internet\.de/([a-z0-9_]+)/([A-Za-z0-9_]+)\.html$')
_gesetze_ids = {}


def pruefe_gesetzeslink(text, url):
    """Links auf Gesetze, die in der App liegen (scripts/gesetze.py), öffnet die
    App selbst; die Norm muss es dort geben."""
    m = GESETZ_URL_RE.match(url)
    if not m or m.group(2) == 'index':
        return
    datei = GESETZE_PATH / f'{m.group(1)}.json'
    if not datei.exists():
        return
    if m.group(1) not in _gesetze_ids:
        with open(datei, encoding='utf-8') as f:
            _gesetze_ids[m.group(1)] = {n['id'] for n in json.load(f)['normen'] if 'id' in n}
    if m.group(2) not in _gesetze_ids[m.group(1)]:
        raise Fehler(f'Quelle {text!r}: {m.group(2)} gibt es in {m.group(1)} nicht')


LISTE_RE = re.compile(r'^Liste:\s*([^:]+?)(?::\s*(.+))?$')
LISTEN_PATH = ROOT / 'data' / 'listen'


@functools.lru_cache(maxsize=None)
def lade_listen():
    """{Titel: Liste} aus data/listen/ (erzeugt von scripts/listen.py)."""
    index = json.loads((LISTEN_PATH / 'index.json').read_text(encoding='utf-8'))
    return {e['titel']: json.loads((LISTEN_PATH / f'{e["slug"]}.json').read_text(
        encoding='utf-8')) for e in index}


def parse_liste(text, titel, zeile):
    listen = lade_listen()
    if titel not in listen:
        raise Fehler(f'Quelle {text!r}: Liste {titel!r} gibt es nicht. '
                     f'Bekannt: {", ".join(listen)}')
    liste = listen[titel]
    quelle = {'text': f'Liste: {titel}', 'liste': liste['slug']}
    if zeile is not None:
        if not any(z[0] == zeile for z in liste['zeilen']):
            raise Fehler(f'Quelle {text!r}: Zeile {zeile!r} gibt es in der Liste nicht')
        quelle['text'] += f': {zeile}'
        quelle['zeile'] = zeile
    return quelle


def parse_quelle(text, abschnitte):
    """Zerlegt eine Quellenangabe in ein Objekt für die App.

    - `Hilfsmittel S. 13: Kapazitiver Blindwiderstand` muss einen Abschnitt aus
      explanations/hilfsmittel_abschnitte.json nennen und wird zu einem Sprung
      an genau diese Stelle der Hilfsmittel.
    - `Liste: Landeskenner` (optional `Liste: Landeskenner: HB`) muss eine Liste
      aus data/listen/ nennen (und eine Zeile, deren erste Spalte so lautet) und
      öffnet sie in der App.
    - `Beliebiger Text <https://...>` wird zu einem Link.
    - Alles andere bleibt reiner Text.
    """
    m = LISTE_RE.match(text)
    if m:
        return parse_liste(text, m.group(1).strip(), (m.group(2) or '').strip() or None)
    m = HILFSMITTEL_RE.match(text)
    if m:
        seite, titel = m.group(1), m.group(2).strip()
        if seite not in abschnitte:
            raise Fehler(f'Quelle {text!r}: Seite {seite} hat keine bekannten Abschnitte')
        treffer = [t for t in abschnitte[seite] if t.lower() == titel.lower()]
        if not treffer:
            raise Fehler(f'Quelle {text!r}: Abschnitt {titel!r} gibt es auf S. {seite} nicht. '
                         f'Bekannt: {", ".join(abschnitte[seite])}')
        pos = abschnitte[seite][treffer[0]]
        x, y = pos[0], pos[1]
        w = pos[2] if len(pos) > 2 else 0.5
        bild = int(seite) + HILFSMITTEL_BILD_OFFSET
        quelle = {'text': f'Hilfsmittel S. {seite}: {treffer[0]}',
                  'hilfsmittel_bild': bild, 'x': x, 'y': y, 'w': w}
        box = lade_ueberschriften().get((bild, treffer[0]))
        if box:
            quelle['box'] = box
        return quelle
    if re.search(r'Hilfsmittel', text) and 'BNetzA' in text:
        raise Fehler(f'Quelle {text!r}: Hilfsmittel bitte als '
                     f'"Hilfsmittel S. <Seite>: <Abschnitt>" angeben')
    m = URL_RE.match(text)
    if m:
        pruefe_gesetzeslink(text, m.group(2))
        return {'text': m.group(1), 'url': m.group(2)}
    return {'text': text}


# ---------------------------------------------------------------------------
# Antwortoptionen in Zahlen mit Einheit zerlegen
# ---------------------------------------------------------------------------

def normalisiere_text(s):
    s = s.replace('$', '')
    s = re.sub(r'\\(?:textrm|mathrm|text)\{([^}]*)\}', r'\1', s)
    s = s.replace('\\Omega', 'Ohm').replace('Ω', 'Ohm')
    s = s.replace('\\milliOhm', 'mOhm').replace('\\mOhm', 'mOhm')
    s = s.replace('\\mu ', 'u').replace('\\mu', 'u')
    s = s.replace('μ', 'u').replace('µ', 'u')
    s = s.replace('\\lambda', 'lambda').replace('λ', 'lambda')
    s = s.replace('{,}', ',')
    s = re.sub(r'\\cdot|·|×', '*', s)
    s = s.replace('\\approx', '').replace('\\,', ' ').replace('~', ' ')
    s = s.replace('\u00a0', ' ')
    return s


_BUCHST = 'A-Za-zÄÖÜäöüß%°'
# Einheit oder Wort hinter der Zahl; ein "/" nur zwischen Buchstaben ("V/m",
# nicht "Ohm/0,1 W")
EINHEIT = rf'(?!bis\b)[{_BUCHST}](?:[{_BUCHST}/]*[{_BUCHST}])?'
ZAHL = r'[-+−]?\d+(?:,\d+)?'
ZAHL_RE = re.compile(rf'(?<![\w,.])({ZAHL})(?:\s*({EINHEIT}))?')
# "3,2 bis 4", "10 kHz bis 12 kHz", "10 – 12 kHz"
BEREICH_RE = re.compile(
    rf'(?<![\w,.])({ZAHL})(?:\s*({EINHEIT}))?(?:\s*(?:bis|–)\s*|\s+-\s+)({ZAHL})(?:\s*({EINHEIT}))?')
# Zahlenformen, die als ein Wert zählen (nach normalisiere_text):
# "2 * 10^{3} Ohm", "10^{0,5} W", "1/50 Ohm", "3:1" (ohne Einheit dahinter)
POTENZ_RE = re.compile(
    rf'(?<![\w,.])(?:({ZAHL})\s*\*\s*)?10\s*\^\s*\{{?\s*({ZAHL})\s*\}}?(?:\s*({EINHEIT}))?')
BRUCH_RE = re.compile(rf'(?<![\w,.])(\d+)\s*/\s*(\d+)(?![\d,])(?:\s*({EINHEIT}))?')
VERHAELTNIS_RE = re.compile(rf'(?<![\w,.:])({ZAHL})\s*:\s*({ZAHL})(?![\d,:])')
# S-Meter: "S8", "S9+20 dB"; nur mit einheit "S" (Wert in S-Stufen, 6 dB je Stufe)
S_RE = re.compile(rf'(?<!\w)S\s?(\d)(?:\s*\+\s*({ZAHL})\s*dB)?')
DB_JE_S_STUFE = 6


class Wert(typing.NamedTuple):
    """Ein Zahlenwert einer Antwortoption in Zieleinheit. Bei Bereichen ist
    `wert` die untere und `bis` die obere Grenze."""
    wert: float
    rund: float
    einheit: str = ''
    bis: float | None = None
    rund_bis: float = 0.0


class Bereich(typing.NamedTuple):
    """Ergebnis eines Prüfblocks, das einen Bereich angibt: bereich(lo, hi)."""
    lo: float
    hi: float


def in_einheit(wert, einheit, ziel):
    """Rechnet (wert, einheit) in die Zieleinheit um. Liefert None, wenn die
    Einheit nicht passt."""
    if einheit == ziel:
        return wert
    if len(einheit) > 1 and einheit[0] in PRAEFIXE and einheit[1:] == ziel:
        return wert * PRAEFIXE[einheit[0]]
    return None


def rundungstoleranz(zahl_text):
    """Halbe Einheit der letzten angezeigten Stelle, z. B. '41,7' -> 0,05."""
    if ',' in zahl_text:
        stellen = len(zahl_text.split(',')[1])
        return 0.5 * 10 ** (-stellen)
    return 0.5


def _zahl(text):
    return float(text.replace(',', '.').replace('−', '-'))


def _umrechnen(zahl_text, einheit, ziele, option):
    """(Wert, Rundungstoleranz, Zieleinheit) oder Fehler."""
    zahl = _zahl(zahl_text)
    einheit = (einheit or '').rstrip('.')
    for ziel in ziele:
        wert = in_einheit(zahl, einheit, ziel)
        if wert is not None:
            faktor = wert / zahl if zahl else 1.0
            return wert, rundungstoleranz(zahl_text) * abs(faktor), ziel
    raise Fehler(f'Option {option!r}: Einheit {einheit!r} passt nicht zu '
                 + ' / '.join(repr(z) for z in ziele))


def option_werte(text, ziel):
    """Alle Zahlen einer Option in Zieleinheit, mit Rundungstoleranz.
    `ziel` ist eine Einheit oder eine Liste erlaubter Einheiten. Bereiche
    ("3,2 bis 4") ergeben einen Wert mit Ober­grenze `bis`.
    Wirft Fehler, wenn eine Zahl eine unpassende Einheit hat."""
    ziele = list(dict.fromkeys(ziel)) if isinstance(ziel, (list, tuple)) else [ziel]
    s = normalisiere_text(text)
    funde = []
    belegt = []

    def frei(m):
        return not any(a < m.end() and m.start() < b for a, b in belegt)

    def merke(m, wert):
        funde.append((m.start(), wert))
        belegt.append(m.span())

    if 'S' in ziele:
        for m in S_RE.finditer(s):
            db = m.group(2)
            wert = int(m.group(1)) + (_zahl(db) / DB_JE_S_STUFE if db else 0)
            rund = rundungstoleranz(db) / DB_JE_S_STUFE if db else 0.5
            merke(m, Wert(wert, rund, 'S'))
    for m in POTENZ_RE.finditer(s):
        if not frei(m):
            continue
        mantisse = m.group(1) or '1'
        faktor = 10 ** _zahl(m.group(2))
        wert, rund, z = _umrechnen(mantisse, m.group(3), ziele, text)
        merke(m, Wert(wert * faktor, rund * faktor if m.group(1) else 0.0, z))
    for m in BRUCH_RE.finditer(s):
        if not frei(m) or int(m.group(2)) == 0:
            continue
        wert, _, z = _umrechnen(m.group(1), m.group(3), ziele, text)
        merke(m, Wert(wert / int(m.group(2)), 0.0, z))
    for m in VERHAELTNIS_RE.finditer(s):
        if not frei(m):
            continue
        a, b = _zahl(m.group(1)), _zahl(m.group(2))
        if b == 0 or '' not in ziele:
            continue
        # Rundung: relativ die der größeren Zahl ("1:7" ist sqrt(50) gerundet)
        groesser = m.group(1) if a >= b else m.group(2)
        rund = rundungstoleranz(groesser) / max(a, b) * (a / b)
        merke(m, Wert(a / b, rund, ''))
    for m in BEREICH_RE.finditer(s):
        if not frei(m):
            continue
        # Einheit nur hinten ("10 – 12 kHz") gilt für beide Grenzen
        e1, e2 = m.group(2), m.group(4)
        lo, rund_lo, z1 = _umrechnen(m.group(1), e1 or e2, ziele, text)
        hi, rund_hi, z2 = _umrechnen(m.group(3), e2 or e1, ziele, text)
        if z1 != z2:
            raise Fehler(f'Option {text!r}: Bereich mit verschiedenen Einheiten')
        funde.append((m.start(), Wert(lo, rund_lo, z1, hi, rund_hi)))
        belegt.append(m.span())
    for m in ZAHL_RE.finditer(s):
        if any(a <= m.start() < b for a, b in belegt):
            continue
        if m.group(2) == 'S' and 'S' in ziele:
            continue
        wert, rund, z = _umrechnen(m.group(1), m.group(2), ziele, text)
        funde.append((m.start(), Wert(wert, rund, z)))
    if not funde:
        raise Fehler(f'Option {text!r}: keine Zahl gefunden')
    return [w for _, w in sorted(funde, key=lambda f: f[0])]


def ergebnis_liste(ergebnis, einheit):
    """Normalisiert ein Ergebnis zu [(Wert oder Bereich, Einheit), …]."""
    erg = list(ergebnis) if isinstance(ergebnis, list) else [ergebnis]
    if isinstance(einheit, (list, tuple)):
        if len(einheit) != len(erg):
            raise Fehler(f'`einheit` {list(einheit)!r} und `ergebnis` müssen gleich lang sein')
        return list(zip(erg, einheit))
    return [(e, einheit) for e in erg]


def nachbar_abstaende(werte):
    """Für jede Option und Position: halber Abstand zum nächsten anderen Wert
    an derselben Stelle einer gleich langen Option. Begrenzt die Rundungs­
    toleranz, damit z. B. 2,5 nicht zugleich "2" und "3" trifft."""
    out = {}
    for o, ws in werte.items():
        grenzen = []
        for i, w in enumerate(ws):
            abst = [abs(w.wert - v[i].wert) for p, v in werte.items()
                    if p != o and len(v) == len(ws) and v[i].einheit == w.einheit
                    and v[i].bis is None and w.bis is None and v[i].wert != w.wert]
            grenzen.append(min(abst) / 2 if abst else math.inf)
        out[o] = grenzen
    return out


def passt(ergebnis, werte, rtol, grenzen=None):
    """Vergleicht ein normalisiertes Ergebnis (siehe ergebnis_liste) mit den
    Werten einer Option. Liefert (passt, größte relative Abweichung)."""
    if len(ergebnis) != len(werte):
        return False, None
    max_abw = 0.0
    for i, ((e, einheit), w) in enumerate(zip(ergebnis, werte)):
        if einheit != w.einheit:
            return False, None
        rund = min(w.rund, grenzen[i]) if grenzen else w.rund

        def tol(r, ziel):
            return max(r, rtol * abs(ziel))

        def nah(x, ziel, r=rund):
            return abs(x - ziel) <= tol(r, ziel)

        if w.bis is not None:
            if isinstance(e, Bereich):
                if not (nah(e.lo, w.wert) and nah(e.hi, w.bis, w.rund_bis)):
                    return False, None
            elif not (w.wert - tol(rund, w.wert) <= e
                      <= w.bis + tol(w.rund_bis, w.bis)):
                return False, None
            continue
        if isinstance(e, Bereich) or not nah(e, w.wert):
            return False, None
        if w.wert != 0:
            max_abw = max(max_abw, abs(e - w.wert) / abs(w.wert))
    return True, max_abw


def hat_stichwort(text, stichwort):
    woerter = [stichwort] if isinstance(stichwort, str) else list(stichwort)
    t = normalisiere_text(text).lower()
    return all(w.lower() in t for w in woerter)


# ---------------------------------------------------------------------------
# Prüfungen
# ---------------------------------------------------------------------------

def fuehre_pruefblock_aus(code):
    ns = {'__builtins__': __builtins__}
    exec('from math import *', ns)
    ns.update(KONSTANTEN)
    ns['bereich'] = Bereich
    exec(compile(code, '<pruefung>', 'exec'), ns)
    return ns


def pruefe_rechnung(frage, code, rtol):
    """Rechnet den Prüfblock nach. Liefert eine Liste von Hinweisen.
    Wirft Fehler, wenn die Rechnung nicht genau die richtige Option trifft."""
    ns = fuehre_pruefblock_aus(code)
    if 'ergebnis' not in ns:
        raise Fehler('Prüfblock setzt keine Variable `ergebnis`')
    if 'einheit' not in ns:
        raise Fehler('Prüfblock setzt keine Variable `einheit` ("" für einheitenlos)')
    einheit = ns['einheit']
    ergebnis = ergebnis_liste(ns['ergebnis'], einheit)
    rtol = ns.get('toleranz', rtol)
    stichwort = ns.get('stichwort')
    hinweise = []

    ziele = list(einheit) if isinstance(einheit, (list, tuple)) else einheit
    # Eine falsche Option mit anderer Einheit ("6 dBm" bei einheit "dB")
    # kann nicht treffen; nur die richtige muss lesbar sein.
    werte, unlesbar = {}, {}
    for o in OPTIONEN:
        try:
            werte[o] = option_werte(frage['answer_' + o], ziele)
        except Fehler as e:
            if o == 'a':
                raise
            unlesbar[o] = e
    grenzen = nachbar_abstaende(werte)
    treffer = {}
    for o in werte:
        if stichwort is not None and not hat_stichwort(frage['answer_' + o], stichwort):
            continue
        ok, abw = passt(ergebnis, werte[o], rtol, grenzen[o])
        if ok:
            treffer[o] = abw
    zeige = f'{ns["ergebnis"]!r} {einheit}'
    if 'a' not in treffer:
        raise Fehler(f'Ergebnis {zeige} trifft die richtige Antwort '
                     f'{frage["answer_a"]!r} nicht')
    falsche_treffer = [o for o in treffer if o != 'a']
    if falsche_treffer:
        raise Fehler(f'Ergebnis {zeige} trifft auch falsche Option(en): '
                     + ', '.join(f'{o}) {frage["answer_" + o]!r}' for o in falsche_treffer))
    if treffer['a'] > 0.005:
        hinweise.append(f'Abweichung zur richtigen Antwort {treffer["a"] * 100:.1f} %')

    # Optional: typische Fehler, die zu den falschen Antworten führen
    falsch = ns.get('falsch', {})
    if not isinstance(falsch, dict):
        raise Fehler('`falsch` muss ein dict {"b": wert, ...} sein')
    for o, wert in falsch.items():
        if o not in ('b', 'c', 'd'):
            raise Fehler(f'`falsch`: unbekannte Option {o!r}')
        if o in unlesbar:
            raise Fehler(f'`falsch[{o!r}]`: {unlesbar[o]}')
        wert_n = ergebnis_liste(wert, einheit)
        ok, _ = passt(wert_n, werte[o], rtol, grenzen[o])
        if not ok:
            raise Fehler(f'`falsch[{o!r}]` = {wert!r} {einheit} ergibt nicht die Option '
                         f'{frage["answer_" + o]!r}')
        ok_a, _ = passt(wert_n, werte['a'], rtol, grenzen['a'])
        if ok_a:
            raise Fehler(f'`falsch[{o!r}]` trifft auch die richtige Antwort')
    return hinweise, sorted(falsch.keys())


FORMEL_RE = re.compile(r'\$\$.+?\$\$|\$.+?\$', re.S)
TEX_BEFEHL_RE = re.compile(r'\\(?:text|frac|dfrac|cdot|approx|mathrm|sqrt|Omega|Delta|mu|pi|lg|log)\b')


def pruefe_formeln(anzeige):
    """Formeln müssen vollständig sein. Fängt z. B. ab, dass eine Shell beim
    Schreiben $$ durch die Prozessnummer oder $7 durch nichts ersetzt hat."""
    if anzeige.count('$') % 2:
        raise Fehler('ungerade Anzahl $: eine Formel ist nicht geschlossen')
    ausserhalb = FORMEL_RE.sub('', anzeige)
    m = TEX_BEFEHL_RE.search(ausserhalb)
    if m:
        stelle = ausserhalb[max(0, m.start() - 30):m.end() + 10].replace('\n', ' ')
        raise Fehler(f'TeX-Befehl außerhalb einer Formel: …{stelle}…')


def pruefe_datei(path, katalog, abschnitte=None):
    """Prüft eine Erklärungsdatei. Liefert (eintrag_fuer_export, hinweise).
    Wirft Fehler bei Verstößen."""
    meta, anzeige, code = lade_erklaerung(path)
    nummer = path.stem
    if meta.get('frage') != nummer:
        raise Fehler(f'frage: {meta.get("frage")!r} passt nicht zum Dateinamen {nummer}')
    if nummer not in katalog:
        raise Fehler(f'Frage {nummer} gibt es im Katalog nicht')
    frage = katalog[nummer]

    typ = meta.get('typ')
    if typ not in TYPEN:
        raise Fehler(f'typ muss eins von {sorted(TYPEN)} sein, ist {typ!r}')
    status = meta.get('status')
    if status not in STATUS:
        raise Fehler(f'status muss eins von {sorted(STATUS)} sein, ist {status!r}')
    pruefer = meta.get('geprueft_von', [])
    if not isinstance(pruefer, list):
        raise Fehler('geprueft_von muss eine Liste sein')
    if status in ('entwurf', 'bestaetigt') and pruefer:
        raise Fehler(f'geprueft_von ist gesetzt, aber status ist {status}')
    stimmen = meta.get('bestaetigt_stimmen')
    if status == 'bestaetigt':
        try:
            stimmen = int(stimmen)
        except (TypeError, ValueError):
            raise Fehler('status: bestaetigt braucht bestaetigt_stimmen (Zahl)')
        if stimmen < CROWD_MIN_OK:
            raise Fehler(f'bestaetigt_stimmen: {stimmen} ist weniger als {CROWD_MIN_OK}')
    elif stimmen is not None or meta.get('bestaetigt_hash') is not None:
        raise Fehler('bestaetigt_stimmen/bestaetigt_hash nur bei status: bestaetigt')
    # Hinweis für unsere Prüfung: Was an dieser Erklärung unsicher ist
    unsicher = meta.get('unsicher')
    if unsicher is not None and (not isinstance(unsicher, str) or not unsicher.strip()):
        raise Fehler('unsicher muss ein kurzer Text sein')
    if unsicher and status == 'geprueft':
        raise Fehler('unsicher ist gesetzt, aber status ist geprueft: Hinweis nach der Prüfung entfernen')
    quellen = meta.get('quellen', [])
    if not isinstance(quellen, list) or not quellen:
        raise Fehler('quellen fehlt oder ist leer')
    if typ == 'vorschrift' and not any('§' in q for q in quellen):
        raise Fehler('Vorschriften-Erklärung braucht eine Quelle mit §-Angabe')
    if abschnitte is None:
        abschnitte = lade_abschnitte()
    quellen_export = [parse_quelle(q, abschnitte) for q in quellen]

    if not re.search(r'^## Warum die anderen Antworten falsch sind', anzeige, re.M):
        raise Fehler('Abschnitt "## Warum die anderen Antworten falsch sind" fehlt')
    pruefe_formeln(anzeige)
    # Die App mischt die Antworten: Buchstaben zeigen auf eine zufällige Antwort
    if m := re.search(r'\b(Antwort|Option) [A-D]\b', anzeige):
        raise Fehler(f'Verweis auf Antwortbuchstaben „{m.group(0)}“: '
                     'Antworten werden in der App gemischt, Inhalt nennen')

    if status == 'bestaetigt' and meta.get('bestaetigt_hash') != text_hash(anzeige):
        raise Fehler('Text seit der Bestätigung geändert: status: entwurf setzen '
                     'oder scripts/crowd_annahme.py laufen lassen')
    if status == 'geprueft' and meta.get('geprueft_hash') != text_hash(anzeige):
        raise Fehler('status: geprueft braucht geprueft_hash der geprüften Fassung; '
                     'Text geändert? status: entwurf setzen oder scripts/crowd_annahme.py '
                     'laufen lassen')
    if status != 'geprueft' and meta.get('geprueft_hash') is not None:
        raise Fehler('geprueft_hash nur bei status: geprueft')

    hinweise = []
    rechnung_geprueft = False
    falsch_geprueft = []
    if typ == 'rechnung':
        if code is None:
            raise Fehler('typ: rechnung braucht einen ```python pruefung-Block')
        if not re.search(r'^## Lösungsweg', anzeige, re.M):
            raise Fehler('Abschnitt "## Lösungsweg" fehlt')
        try:
            rtol = float(meta.get('toleranz', DEFAULT_RTOL))
        except ValueError:
            raise Fehler('toleranz muss eine Zahl sein')
        h, falsch_geprueft = pruefe_rechnung(frage, code, rtol)
        hinweise += h
        rechnung_geprueft = True
    elif code is not None:
        raise Fehler('Prüfblock nur bei typ: rechnung erlaubt')

    eintrag = {
        'typ': typ,
        'status': status,
        'geprueft_von': pruefer,
        'quellen': quellen_export,
        'rechnung_geprueft': rechnung_geprueft,
        'md': anzeige,
        # Kennung der Fassung; das Backend berechnet sie genauso und zählt
        # Stimmen nur für die aktuelle Fassung.
        'hash': text_hash(anzeige),
    }
    if unsicher:
        eintrag['unsicher'] = unsicher.strip()
    if status == 'bestaetigt':
        eintrag['bestaetigt_stimmen'] = stimmen
    return eintrag, hinweise


# Wikimedia verlangt einen erkennbaren Client; ohne antwortet Wikipedia bei
# vielen Abrufen bald mit 429.
USER_AGENT = 'hamfisted-check/1.0 (https://github.com/specht/hamfisted)'


def wiki_titel(url):
    """(Host, Artikeltitel) eines Wikipedia-Links, sonst None."""
    import urllib.parse
    teile = urllib.parse.urlsplit(url)
    if not teile.netloc.endswith('.wikipedia.org') or \
            not teile.path.startswith('/wiki/'):
        return None
    return teile.netloc, urllib.parse.unquote(teile.path[len('/wiki/'):])


def _abrufen(url, methode='GET'):
    """Abruf mit neuen Versuchen: bei 429 nach Retry-After (höchstens 30 s),
    bei Zeitüberschreitung oder Verbindungsfehler nach kurzer Pause."""
    import time
    import urllib.error
    import urllib.request
    for versuch in range(4):
        req = urllib.request.Request(
            url, method=methode, headers={'User-Agent': USER_AGENT})
        try:
            return urllib.request.urlopen(req, timeout=30)
        except urllib.error.HTTPError as e:
            if e.code != 429 or versuch == 3:
                raise
            warte = e.headers.get('Retry-After', '')
            time.sleep(min(int(warte) if warte.isdigit() else 5 * (versuch + 1), 30))
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            if versuch == 3:
                raise
            time.sleep(3 * (versuch + 1))


def pruefe_wikipedia(urls):
    """Wikipedia-Artikel über die API prüfen, 50 Titel je Abruf, mit
    Weiterleitungen. Liefert {url: (ok, grund)}."""
    import urllib.parse
    ergebnis = {}
    nach_host = {}
    for url in urls:
        host, titel = wiki_titel(url)
        nach_host.setdefault(host, []).append((url, titel))
    for host, eintraege in sorted(nach_host.items()):
        for i in range(0, len(eintraege), 50):
            block = eintraege[i:i + 50]
            query = urllib.parse.urlencode({
                'action': 'query', 'format': 'json', 'formatversion': '2',
                'redirects': '1', 'titles': '|'.join(t for _, t in block)})
            try:
                with _abrufen(f'https://{host}/w/api.php?{query}') as r:
                    daten = json.load(r)['query']
            except Exception as e:
                for url, _ in block:
                    ergebnis[url] = (False, e)
                continue
            umweg = {n['from']: n['to'] for n in daten.get('normalized', [])}
            umweg.update({w['from']: w['to'] for w in daten.get('redirects', [])})
            seiten = {p['title']: p for p in daten.get('pages', []) if 'title' in p}
            for url, titel in block:
                t = titel
                for _ in range(5):  # Normalisierung, dann Weiterleitungen
                    if t not in umweg:
                        break
                    t = umweg[t]
                seite = seiten.get(t)
                if seite is None or seite.get('missing') or seite.get('invalid'):
                    ergebnis[url] = (False, f'Artikel fehlt bei {host}')
                else:
                    ergebnis[url] = (True, 'Wikipedia-API')
    return ergebnis


def pruefe_links(export):
    """Ruft jede verlinkte Quelle einmal ab. Liefert die Anzahl der Fehler."""
    import urllib.parse
    urls = sorted({q['url'].split('#')[0] for e in export.values()
                   for q in e['quellen'] if 'url' in q})
    wiki = pruefe_wikipedia([u for u in urls if wiki_titel(u)])
    fehler = 0
    for url in urls:
        if url in wiki:
            ok, grund = wiki[url]
        else:
            # Umlaute im Pfad kodieren; bei Zeitüberschreitung ein zweiter Versuch
            abruf = urllib.parse.quote(url, safe=':/?#[]@!$&\'()*+,;=%~')
            # Erst HEAD; manche Server (bfs.de) beantworten nur GET richtig
            for methode in ('HEAD', 'HEAD', 'GET'):
                try:
                    with _abrufen(abruf, methode) as r:
                        ok = r.status < 400
                        grund = f'HTTP {r.status}'
                except Exception as e:
                    ok = False
                    grund = e
                if ok:
                    break
        if ok:
            print(f'  ok    Link {url}')
        else:
            print(f'  FEHLER Link {url}: {grund}')
            fehler += 1
    return fehler


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('fragen', nargs='*', help='nur diese Fragen prüfen (z. B. AB205)')
    ap.add_argument('--links', action='store_true',
                    help='zusätzlich prüfen, ob alle verlinkten Quellen erreichbar sind')
    ap.add_argument('--export', action='store_true',
                    help=f'gültige Erklärungen nach {EXPORT_PATH.relative_to(ROOT)} schreiben')
    args = ap.parse_args(argv)

    katalog = lade_katalog()
    abschnitte = lade_abschnitte()
    dateien = sorted(EXPLANATIONS_DIR.glob('*.md'))
    if args.fragen:
        dateien = [d for d in dateien if d.stem in args.fragen]

    fehler = 0
    export = {}
    for path in dateien:
        try:
            eintrag, hinweise = pruefe_datei(path, katalog, abschnitte)
            export[f'2024_{path.stem}'] = eintrag
            zusatz = []
            if eintrag['rechnung_geprueft']:
                zusatz.append('Rechnung ok')
            zusatz.append(eintrag['status'])
            print(f'  ok    {path.stem}  ({", ".join(zusatz)})')
            for h in hinweise:
                print(f'        Hinweis: {h}')
        except Fehler as e:
            fehler += 1
            print(f'  FEHLER {path.stem}: {e}')
        except Exception as e:  # Fehler im Prüfblock selbst
            fehler += 1
            print(f'  FEHLER {path.stem}: {type(e).__name__}: {e}')

    if args.links:
        fehler += pruefe_links(export)

    # Abdeckung
    gesamt = {}
    erklaert = {}
    for nummer in katalog:
        k = nummer[0]
        gesamt[k] = gesamt.get(k, 0) + 1
        if f'2024_{nummer}' in export:
            erklaert[k] = erklaert.get(k, 0) + 1
    print()
    print('Abdeckung: ' + ', '.join(
        f'{k} {erklaert.get(k, 0)}/{gesamt[k]}' for k in sorted(gesamt)))
    print(f'{len(dateien) - fehler} von {len(dateien)} Erklärungen gültig.')

    if args.export:
        if fehler:
            print('Kein Export, solange Fehler vorhanden sind.')
        else:
            # Export sortiert und ohne Zeitstempel, damit er reproduzierbar ist
            with open(EXPORT_PATH, 'w', encoding='utf-8') as f:
                json.dump(export, f, ensure_ascii=False, indent=1, sort_keys=True)
                f.write('\n')
            print(f'Exportiert nach {EXPORT_PATH.relative_to(ROOT)}')

    return 1 if fehler else 0


if __name__ == '__main__':
    sys.exit(main())
