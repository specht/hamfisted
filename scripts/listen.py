#!/usr/bin/env python3
"""Nachschlage-Listen für die App: Buchstabieralphabet, Q-Gruppen,
Betriebsabkürzungen und Landeskenner.

    python3 scripts/listen.py            # prüfen und data/listen/ schreiben
    python3 scripts/listen.py --nur-pruefen

Die Listen sind eigene Zusammenstellungen: Die ITU erlaubt nicht, ihre
Dokumente weiterzugeben, einzelne Fakten sind aber frei. Deshalb steht hier
nur, was die Prüfung braucht, mit eigener deutscher Übersetzung, und jede
Zeile wird gegen den Originaltext geprüft:

- Radio Regulations 2024, Band 2: Anhang 14 (Buchstabiertafel) und
  Anhang 42 (Rufzeichenreihen)
- Empfehlung ITU-R M.1172 (1995): Abschnitt I (Q-Gruppen) und
  Abschnitt II (Abkürzungen)

Die Originale lädt das Skript beim ersten Lauf von itu.int und wandelt sie
mit pdftotext (poppler-utils) in Text um; sie liegen dann unter
.lokal/itu-quellen/ und kommen nicht ins Repository.
"""
import argparse
import io
import json
import re
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QUELLEN = ROOT / '.lokal' / 'itu-quellen'
OUT = ROOT / 'data' / 'listen'

RR_ZIP = 'https://www.itu.int/dms_pub/itu-r/opb/reg/R-REG-RR-2024-ZPF-E.zip'
M1172_PDF = 'https://www.itu.int/dms_pubrec/itu-r/rec/m/R-REC-M.1172-0-199510-I!!PDF-E.pdf'
RR_URL = 'https://www.itu.int/hub/publication/r-reg-rr-2024/'
M1172_URL = 'https://www.itu.int/rec/R-REC-M.1172-0-199510-I/en'
APP42_URL = 'https://www.itu.int/en/ITU-R/terrestrial/fmd/Pages/call_sign_series.aspx'

HINWEIS = 'Eigene Zusammenstellung – kein amtliches Hilfsmittel der Prüfung.'


class Fehler(Exception):
    pass


# ---------------------------------------------------------------------------
# Inhalt (deutsch von uns) mit Prüfangaben gegen das Original
# ---------------------------------------------------------------------------

ALPHABET = [
    ('A', 'Alfa'), ('B', 'Bravo'), ('C', 'Charlie'), ('D', 'Delta'), ('E', 'Echo'),
    ('F', 'Foxtrot'), ('G', 'Golf'), ('H', 'Hotel'), ('I', 'India'), ('J', 'Juliett'),
    ('K', 'Kilo'), ('L', 'Lima'), ('M', 'Mike'), ('N', 'November'), ('O', 'Oscar'),
    ('P', 'Papa'), ('Q', 'Quebec'), ('R', 'Romeo'), ('S', 'Sierra'), ('T', 'Tango'),
    ('U', 'Uniform'), ('V', 'Victor'), ('W', 'Whiskey'), ('X', 'X-ray'), ('Y', 'Yankee'),
    ('Z', 'Zulu'),
]

# (Q-Gruppe, Frage deutsch, Aussage deutsch, Anfang der Frage im Original,
#  Anfang der Aussage im Original)
Q_GRUPPEN = [
    ('QRM', 'Wird meine Aussendung gestört?', 'Ihre Aussendung wird gestört.',
     'Is my transmission being interfered', 'Your transmission is being inter'),
    ('QRN', 'Haben Sie atmosphärische Störungen?', 'Ich habe atmosphärische Störungen.',
     'Are you troubled by static?', 'I am troubled by static'),
    ('QRO', 'Soll ich die Sendeleistung erhöhen?', 'Erhöhen Sie die Sendeleistung.',
     'Shall I increase transmitter power?', 'Increase transmitter power.'),
    ('QRP', 'Soll ich die Sendeleistung verringern?', 'Verringern Sie die Sendeleistung.',
     'Shall I decrease transmitter power?', 'Decrease transmitter power.'),
    ('QRT', 'Soll ich die Übermittlung einstellen?', 'Stellen Sie die Übermittlung ein.',
     'Shall I stop sending?', 'Stop sending.'),
    ('QRV', 'Sind Sie bereit?', 'Ich bin bereit.',
     'Are you ready?', 'I am ready.'),
    ('QRX', 'Wann werden Sie mich wieder rufen?',
     'Ich werde Sie um … Uhr auf … kHz (oder MHz) wieder rufen.',
     'When will you call me again?', 'I will call you again at'),
    ('QRZ', 'Von wem werde ich gerufen?', 'Sie werden von … gerufen (auf … kHz oder MHz).',
     'Who is calling me?', 'You are being called by'),
    ('QSB', 'Schwankt die Stärke meiner Zeichen?', 'Die Stärke Ihrer Zeichen schwankt.',
     'Are my signals fading?', 'Your signals are fading.'),
    ('QSL', 'Können Sie den Empfang bestätigen?', 'Ich bestätige den Empfang.',
     'Can you acknowledge receipt?', 'I am acknowledging receipt.'),
    ('QSO', 'Können Sie mit … direkt (oder über Vermittlung) verkehren?',
     'Ich kann mit … direkt (oder über Vermittlung durch …) verkehren.',
     'Can you communicate with', 'I can communicate with'),
    ('QSY', 'Soll ich zum Senden auf eine andere Frequenz wechseln?',
     'Wechseln Sie zum Senden auf eine andere Frequenz (oder auf … kHz oder MHz).',
     'Shall I change to transmission on', 'Change to transmission on another'),
    ('QTH', 'Wie ist Ihr Standort (Breite und Länge oder andere Angabe)?',
     'Mein Standort ist …',
     'What is your position in latitude', 'My position is'),
]
Q_ANMERKUNGEN = [
    'Mit Fragezeichen ist eine Q-Gruppe eine Frage (QRV? = Sind Sie bereit?), '
    'ohne Fragezeichen eine Antwort oder Aufforderung (QRV = Ich bin bereit).',
    'QRM: Der Prüfungsfragenkatalog übersetzt sinngemäß aus Sicht der '
    'empfangenden Station: QRM? = „Werden Sie gestört?“, QRM = „Ich werde gestört.“',
]

# (Abkürzung, Bedeutung deutsch, Anfang der Bedeutung im Original)
ABKUERZUNGEN = [
    ('BK', 'Signal zur Unterbrechung einer laufenden Übermittlung',
     'Signal used to interrupt a transmission in progress'),
    ('CQ', 'Allgemeiner Anruf an alle Stationen', 'General call to all stations'),
    ('DE', '„Von …“ (vor dem Namen oder Rufzeichen der rufenden Station)', '“From …”'),
    ('K', 'Aufforderung zum Senden', 'Invitation to transmit'),
    ('PSE', 'Bitte', 'Please'),
    ('R', 'Empfangen', 'Received'),
]

# (ITU-Rufzeichenreihe, Land im Original (Anfang), Land deutsch, Erdteil)
LANDESKENNER = [
    ('AAA-ALZ', 'United States of America', 'USA', 'Nordamerika'),
    ('BAA-BZZ', 'China', 'China', 'Asien'),
    ('CAA-CEZ', 'Chile', 'Chile', 'Südamerika'),
    ('CQA-CUZ', 'Portugal', 'Portugal', 'Europa'),
    ('DAA-DRZ', 'Germany', 'Deutschland', 'Europa'),
    ('DSA-DTZ', 'Korea (Republic of)', 'Südkorea', 'Asien'),
    ('DUA-DZZ', 'Philippines', 'Philippinen', 'Asien'),
    ('EAA-EHZ', 'Spain', 'Spanien', 'Europa'),
    ('EIA-EJZ', 'Ireland', 'Irland', 'Europa'),
    ('EKA-EKZ', 'Armenia', 'Armenien', 'Asien'),
    ('EMA-EOZ', 'Ukraine', 'Ukraine', 'Europa'),
    ('ESA-ESZ', 'Estonia', 'Estland', 'Europa'),
    ('EUA-EWZ', 'Belarus', 'Belarus', 'Europa'),
    ('FAA-FZZ', 'France', 'Frankreich', 'Europa'),
    ('GAA-GZZ', 'United Kingdom', 'Vereinigtes Königreich', 'Europa'),
    ('HBA-HBZ', 'Switzerland', 'Schweiz', 'Europa'),
    ('IAA-IZZ', 'Italy', 'Italien', 'Europa'),
    ('JAA-JSZ', 'Japan', 'Japan', 'Asien'),
    ('KAA-KZZ', 'United States of America', 'USA', 'Nordamerika'),
    ('LAA-LNZ', 'Norway', 'Norwegen', 'Europa'),
    ('LOA-LWZ', 'Argentine Republic', 'Argentinien', 'Südamerika'),
    ('LXA-LXZ', 'Luxembourg', 'Luxemburg', 'Europa'),
    ('LZA-LZZ', 'Bulgaria', 'Bulgarien', 'Europa'),
    ('NAA-NZZ', 'United States of America', 'USA', 'Nordamerika'),
    ('OEA-OEZ', 'Austria', 'Österreich', 'Europa'),
    ('OFA-OJZ', 'Finland', 'Finnland', 'Europa'),
    ('OKA-OLZ', 'Czech Republic', 'Tschechien', 'Europa'),
    ('OMA-OMZ', 'Slovak Republic', 'Slowakei', 'Europa'),
    ('ONA-OTZ', 'Belgium', 'Belgien', 'Europa'),
    ('OUA-OZZ', 'Denmark', 'Dänemark', 'Europa'),
    ('PAA-PIZ', 'Netherlands', 'Niederlande', 'Europa'),
    ('PPA-PYZ', 'Brazil', 'Brasilien', 'Südamerika'),
    ('SAA-SMZ', 'Sweden', 'Schweden', 'Europa'),
    ('SNA-SRZ', 'Poland', 'Polen', 'Europa'),
    ('SVA-SZZ', 'Greece', 'Griechenland', 'Europa'),
    ('S5A-S5Z', 'Slovenia', 'Slowenien', 'Europa'),
    ('UAA-UIZ', 'Russian Federation', 'Russland', 'Europa/Asien'),
    ('URA-UZZ', 'Ukraine', 'Ukraine', 'Europa'),
    ('VAA-VGZ', 'Canada', 'Kanada', 'Nordamerika'),
    ('VHA-VNZ', 'Australia', 'Australien', 'Ozeanien'),
    ('VTA-VWZ', 'India', 'Indien', 'Asien'),
    ('WAA-WZZ', 'United States of America', 'USA', 'Nordamerika'),
    ('XAA-XIZ', 'Mexico', 'Mexiko', 'Nordamerika'),
    ('ZKA-ZMZ', 'New Zealand', 'Neuseeland', 'Ozeanien'),
    ('ZRA-ZUZ', 'South Africa', 'Südafrika', 'Afrika'),
    ('4XA-4XZ', 'Israel', 'Israel', 'Asien'),
]
LANDESKENNER_ANMERKUNGEN = [
    'Die ITU teilt jedem Land Reihen von Rufzeichenanfängen zu, z. B. DAA–DRZ '
    'für Deutschland. Der Landeskenner sind die ersten ein oder zwei Zeichen '
    '(hier DA bis DR); dahinter folgen im Amateurfunk eine Ziffer und das '
    'Suffix, z. B. DL1ABC.',
    'Nur Reihen, nach denen die Prüfung fragt. Viele Länder haben weitere '
    'Reihen. Manche im Amateurfunk übliche Kenner stehen nicht in der '
    'ITU-Tabelle, sondern beruhen auf Absprachen, z. B. GM für Schottland '
    'oder HB0 für Liechtenstein.',
    'Erdteil: eigene Angabe.',
]

# Landeskenner aus den Prüfungsfragen, die die Tabelle abdecken muss
PRUEFUNG_KENNER = [
    '4X', 'AL', 'BE', 'BY', 'CE', 'CT', 'DA', 'DO', 'DR', 'DS', 'DT', 'DU', 'DZ',
    'EA', 'EI', 'EK', 'EM', 'ES', 'EU', 'F', 'G', 'HB', 'I', 'JA', 'K', 'LA',
    'LU', 'LX', 'LZ', 'N', 'OE', 'OK', 'OM', 'ON', 'OZ', 'PA', 'PY', 'SM', 'SP',
    'SZ', 'S5', 'UA', 'US', 'VE', 'VK', 'VU', 'W', 'XE', 'ZL', 'ZS', 'AB', 'KA',
]


# ---------------------------------------------------------------------------
# Originale laden
# ---------------------------------------------------------------------------

def _pdftotext(pdf_bytes, ziel):
    tmp = ziel.with_suffix('.pdf')
    tmp.write_bytes(pdf_bytes)
    subprocess.run(['pdftotext', '-layout', str(tmp), str(ziel)], check=True)
    tmp.unlink()


def _laden(url):
    req = urllib.request.Request(url, headers={'User-Agent': 'hamfisted-listen'})
    with urllib.request.urlopen(req, timeout=300) as r:
        return r.read()


def lade_quellen(verzeichnis=QUELLEN):
    """(Text RR Band 2, Text M.1172); lädt bei Bedarf herunter."""
    verzeichnis.mkdir(parents=True, exist_ok=True)
    rr = verzeichnis / 'rr2024_vol2.txt'
    m = verzeichnis / 'm1172.txt'
    if not rr.exists():
        print('Lade Radio Regulations 2024 (ca. 70 MB) …', file=sys.stderr)
        with zipfile.ZipFile(io.BytesIO(_laden(RR_ZIP))) as z:
            name = next(n for n in z.namelist() if 'Vol 2' in n and n.endswith('.pdf'))
            _pdftotext(z.read(name), rr)
    if not m.exists():
        print('Lade Empfehlung ITU-R M.1172 …', file=sys.stderr)
        _pdftotext(_laden(M1172_PDF), m)
    return rr.read_text(encoding='utf-8'), m.read_text(encoding='utf-8')


# ---------------------------------------------------------------------------
# Prüfung gegen die Originale
# ---------------------------------------------------------------------------

def _abschnitt(text, anfang, ende):
    i = text.index(anfang)
    j = text.index(ende, i + len(anfang))
    return text[i:j]


def pruefe_alphabet(rr):
    tafel = _abschnitt(rr, 'letter spelling table shall be used', 'The syllables to be emphasized')
    for buchstabe, wort in ALPHABET:
        if not re.search(rf'^\s+{buchstabe}\s+{re.escape(wort)}\s', tafel, re.M):
            raise Fehler(f'Anhang 14: {buchstabe} {wort} nicht gefunden')


def app42_reihen(rr):
    """[(von, bis, Land)] aus Anhang 42."""
    i = rr.index('Table of allocation of international call sign series\n')
    reihen = []
    for m in re.finditer(r'^\s*\*?([A-Z0-9]{3})-([A-Z0-9]{3})\s{2,}(\S.*?)\s*$',
                         rr[i:i + 120_000], re.M):
        reihen.append((m.group(1), m.group(2), m.group(3)))
    if len(reihen) < 300:
        raise Fehler(f'Anhang 42: nur {len(reihen)} Reihen gelesen')
    return reihen


ZEICHEN = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'


def _schluessel(s):
    return [ZEICHEN.index(c) for c in s]


def in_reihe(kenner, von, bis):
    """Liegen alle Rufzeichen, die mit `kenner` beginnen, in der Reihe?"""
    k = kenner[:3]
    lo = k + 'A' * (3 - len(k))
    hi = k + 'Z' * (3 - len(k))
    return _schluessel(von) <= _schluessel(lo) and _schluessel(hi) <= _schluessel(bis)


def pruefe_landeskenner(rr):
    reihen = {(v, b): land for v, b, land in app42_reihen(rr)}
    for reihe, land_en, _, _ in LANDESKENNER:
        von, bis = reihe.split('-')
        land = reihen.get((von, bis))
        if land is None:
            raise Fehler(f'Anhang 42: Reihe {reihe} nicht gefunden')
        if not land.startswith(land_en):
            raise Fehler(f'Anhang 42: {reihe} gehört zu {land!r}, nicht zu {land_en!r}')
    for kenner in PRUEFUNG_KENNER:
        if not any(in_reihe(kenner, *r.split('-')) for r, *_ in LANDESKENNER):
            raise Fehler(f'Landeskenner {kenner} aus der Prüfung fehlt in der Tabelle')


def _zeilen_mit(text, code):
    return [z for z in text.split('\n') if re.match(rf'^\s*{code}\s{{2,}}', z)]


def pruefe_q_gruppen(m):
    abschnitt = _abschnitt(m, 'Section I. Q Code', 'Section II. Miscellaneous')
    for code, _, _, frage, aussage in Q_GRUPPEN:
        zeilen = _zeilen_mit(abschnitt, code)
        if not any(frage in z and aussage in z for z in zeilen):
            raise Fehler(f'M.1172: {code} mit {frage!r} / {aussage!r} nicht gefunden')


def pruefe_abkuerzungen(m):
    abschnitt = m[m.index('Section II. Miscellaneous'):]
    for abk, _, original in ABKUERZUNGEN:
        if not any(original in z for z in _zeilen_mit(abschnitt, abk)):
            raise Fehler(f'M.1172 Abschnitt II: {abk} {original!r} nicht gefunden')


def pruefe(rr, m):
    pruefe_alphabet(rr)
    pruefe_landeskenner(rr)
    pruefe_q_gruppen(m)
    pruefe_abkuerzungen(m)


# ---------------------------------------------------------------------------
# Ausgabe
# ---------------------------------------------------------------------------

def kurzform(reihe):
    """'DAA-DRZ' -> 'DA–DR', 'FAA-FZZ' -> 'F', 'HBA-HBZ' -> 'HB'."""
    von, bis = reihe.split('-')
    if von[1:] == 'AA' and bis[1:] == 'ZZ' and von[0] == bis[0]:
        return von[0]
    a, b = von[:2], bis[:2]
    return a if a == b else f'{a}–{b}'


def listen():
    landeskenner = sorted(LANDESKENNER, key=lambda r: _schluessel(r[0][:3]))
    return [
        {
            'slug': 'buchstabieralphabet',
            'titel': 'Buchstabieralphabet',
            'kurz': 'Codewörter für die Buchstaben A bis Z',
            'hinweis': HINWEIS,
            'quelle': {'text': 'ITU Radio Regulations (2024), Anhang 14', 'url': RR_URL},
            'spalten': ['Buchstabe', 'Codewort'],
            'zeilen': [list(r) for r in ALPHABET],
            'anmerkungen': [],
        },
        {
            'slug': 'q-gruppen',
            'titel': 'Q-Gruppen',
            'kurz': 'Die Q-Gruppen aus der Prüfung, deutsch übersetzt',
            'hinweis': HINWEIS + ' Deutsche Übersetzung von uns.',
            'quelle': {'text': 'Empfehlung ITU-R M.1172 (1995), Abschnitt I', 'url': M1172_URL},
            'spalten': ['Q-Gruppe', 'Frage (mit ?)', 'Antwort oder Aufforderung'],
            'zeilen': [[c, f, a] for c, f, a, _, _ in Q_GRUPPEN],
            'anmerkungen': Q_ANMERKUNGEN,
        },
        {
            'slug': 'abkuerzungen',
            'titel': 'Betriebsabkürzungen',
            'kurz': 'BK, CQ, DE, K, PSE, R',
            'hinweis': HINWEIS + ' Deutsche Übersetzung von uns.',
            'quelle': {'text': 'Empfehlung ITU-R M.1172 (1995), Abschnitt II', 'url': M1172_URL},
            'spalten': ['Abkürzung', 'Bedeutung'],
            'zeilen': [[a, b] for a, b, _ in ABKUERZUNGEN],
            'anmerkungen': ['Weitere im Amateurfunk übliche Abkürzungen wie DX, TX, RX '
                            'oder TRX stehen nicht in M.1172 und deshalb nicht hier.'],
        },
        {
            'slug': 'landeskenner',
            'titel': 'Landeskenner',
            'kurz': 'Rufzeichenanfänge der Länder aus der Prüfung',
            'hinweis': HINWEIS,
            'quelle': {'text': 'ITU Radio Regulations (2024), Anhang 42', 'url': APP42_URL},
            'spalten': ['Landeskenner', 'Land', 'Erdteil', 'ITU-Reihe'],
            'zeilen': [[kurzform(r), de, teil, r.replace('-', '–')]
                       for r, _, de, teil in landeskenner],
            'anmerkungen': LANDESKENNER_ANMERKUNGEN,
        },
    ]


def schreibe(daten, out=OUT):
    out.mkdir(parents=True, exist_ok=True)
    index = [{k: d[k] for k in ('slug', 'titel', 'kurz')} for d in daten]
    (out / 'index.json').write_text(json.dumps(index, ensure_ascii=False, indent=1) + '\n',
                                    encoding='utf-8')
    for d in daten:
        (out / f'{d["slug"]}.json').write_text(
            json.dumps(d, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--nur-pruefen', action='store_true')
    ap.add_argument('--quellen', type=Path, default=QUELLEN,
                    help='Verzeichnis mit rr2024_vol2.txt und m1172.txt')
    args = ap.parse_args(argv)
    try:
        pruefe(*lade_quellen(args.quellen))
    except Fehler as e:
        print(f'FEHLER: {e}', file=sys.stderr)
        return 1
    print('Alle Einträge stimmen mit den ITU-Originalen überein.')
    if not args.nur_pruefen:
        schreibe(listen())
        print(f'Geschrieben: {OUT.relative_to(ROOT)}/')
    return 0


if __name__ == '__main__':
    sys.exit(main())
