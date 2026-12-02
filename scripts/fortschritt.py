#!/usr/bin/env python3
"""Fortschritt der Erklärungen: wie viele Fragen eine Erklärung haben, wie
viele nachgerechnet, von der Crowd bestätigt oder von uns geprüft sind, und
welche Meldungen offen sind.

    python3 scripts/fortschritt.py                 # nur Erklärungen
    python3 scripts/fortschritt.py --kapitel       # zusätzlich je Kapitel
    python3 scripts/fortschritt.py --stimmen dev   # mit Stimmen vom Dev-Backend
    python3 scripts/fortschritt.py --stimmen dev --meldungen
    python3 scripts/fortschritt.py --stimmen https://hamfisted.nhcham.org

Stimmen kommen von /api/admin/votes. Das Token steht in der Umgebung
(HAMFISTED_ADMIN_TOKEN) oder, für dev, in backend/data/secrets/secrets.json.
Statt eines Servers geht auch eine gespeicherte Antwort: --stimmen datei.json

Bewertet wird immer die aktuelle Fassung einer Erklärung: Stimmen zu einer
älteren Fassung zählen nicht (die App zeigt sie als „überarbeitet“).

Nur Standardbibliothek.
"""
import argparse
import json
import os
import sys
import urllib.request
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEV_API = 'http://192.168.106.2:8040'

# Ab wie vielen „stimmt“ (von Leuten, die die Frage selbst richtig
# beantwortet hatten) und ohne offene Meldung eine Erklärung als von der
# Crowd bestätigt gilt. Siehe docs/erklaerungen-pruefplan.md.
CROWD_MIN_OK = 5

AREAS = [
    ('N', 'Technik N'),
    ('E', 'Technik E'),
    ('A', 'Technik A'),
    ('B', 'Betrieb'),
    ('V', 'Vorschriften'),
]


def short(qid):
    s = qid.replace('2024_', '')
    return s[:-1] if s[-1] in 'EA' and len(s) > 5 else s


def load_votes(source):
    if source is None:
        return None
    if os.path.exists(source):
        return json.loads(Path(source).read_text())
    base = DEV_API if source == 'dev' else source.rstrip('/')
    token = os.environ.get('HAMFISTED_ADMIN_TOKEN')
    if not token and source == 'dev':
        secrets = ROOT / 'backend' / 'data' / 'secrets' / 'secrets.json'
        token = json.loads(secrets.read_text())['admin_token']
    if not token:
        sys.exit('Kein Token: HAMFISTED_ADMIN_TOKEN setzen')
    req = urllib.request.Request(f'{base}/api/admin/votes',
                                 headers={'Authorization': f'Bearer {token}'})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.loads(r.read())


def state(e, votes):
    """Stand einer Frage: ohne, entwurf, nachgerechnet, gemeldet,
    crowd, geprueft."""
    if e is None:
        return 'ohne'
    if e.get('status') == 'geprueft':
        return 'geprueft'
    current = [v for v in votes if v.get('current')]
    if any(v['vote'] == 'falsch' for v in current):
        return 'gemeldet'
    ok = [v for v in current if v['vote'] == 'ok' and v.get('answered')]
    if len(ok) >= CROWD_MIN_OK:
        return 'crowd'
    return 'nachgerechnet' if e.get('rechnung_geprueft') else 'entwurf'


COLUMNS = [
    ('Fragen', None),
    ('Erklärung', None),
    ('nachger.', 'nachgerechnet'),
    ('gemeldet', 'gemeldet'),
    ('Crowd ok', 'crowd'),
    ('geprüft', 'geprueft'),
]


def table(rows, with_votes):
    cols = [c for c in COLUMNS if with_votes or c[1] not in ('gemeldet', 'crowd')]
    width = max(len(r[0]) for r in rows) + 2
    head = 'Bereich'.ljust(width) + ''.join(c[0].rjust(11) for c in cols)
    print(head)
    print('-' * len(head))
    for label, counts in rows:
        line = label.ljust(width)
        for name, key in cols:
            if name == 'Fragen':
                n = counts['fragen']
            elif name == 'Erklärung':
                n = counts['fragen'] - counts['ohne']
            elif key == 'nachgerechnet':
                # alle mit maschinell nachgerechneter Rechnung, egal wie weit
                n = counts['rechnung']
            else:
                n = counts[key]
            line += str(n).rjust(11)
        print(line)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--stimmen', help="'dev', URL des Backends oder JSON-Datei")
    ap.add_argument('--kapitel', action='store_true', help='je Kapitel aufschlüsseln')
    ap.add_argument('--meldungen', action='store_true',
                    help='offene Meldungen (aktuelle Fassung) mit Begründung')
    args = ap.parse_args()

    catalog = json.loads((ROOT / 'data' / 'questions.json').read_text())
    explanations = json.loads((ROOT / 'data' / 'explanations.json').read_text())
    md_count = len(list((ROOT / 'explanations' / '2024').glob('*.md')))
    if md_count != len(explanations):
        print(f'Hinweis: {md_count} Dateien, aber {len(explanations)} exportiert '
              '– scripts/check_explanations.py --export ausführen.\n')

    all_votes = load_votes(args.stimmen)
    by_qid = defaultdict(list)
    for v in all_votes or []:
        by_qid[v['qid']].append(v)

    headings = catalog['headings']
    # Kapitelname über die Stelle der Frage im Katalog: dritte Ebene
    # (2024/TA/2/1 → 2024/TA/2 „Elektrische und elektronische Bauteile“)
    chapter_names = {}
    for qid, hid in catalog['hid_for_question'].items():
        chapter = '/'.join(hid.split('/')[:3])
        chapter_names.setdefault(short(qid)[:2], headings.get(chapter, chapter))

    counts = defaultdict(lambda: defaultdict(int))
    for qid in catalog['questions']:
        e = explanations.get(qid)
        st = state(e, by_qid.get(qid, []))
        code = short(qid)[:2]
        for key in (code[0], code, 'gesamt'):
            c = counts[key]
            c['fragen'] += 1
            c[st] += 1
            if e is not None and e.get('rechnung_geprueft'):
                c['rechnung'] += 1

    with_votes = all_votes is not None
    rows = [(label, counts[letter]) for letter, label in AREAS]
    rows.append(('Gesamt', counts['gesamt']))
    table(rows, with_votes)

    if args.kapitel:
        print()
        chapter_rows = []
        for letter, label in AREAS:
            for code in sorted(k for k in counts if len(k) == 2 and k[0] == letter):
                name = chapter_names.get(code, '')
                chapter_rows.append((f'{code} {name[:38]}', counts[code]))
        table(chapter_rows, with_votes)

    if with_votes:
        current = [v for v in all_votes if v.get('current')]
        stale = len(all_votes) - len(current)
        devices = len({v['device'] for v in all_votes})
        print(f'\nStimmen: {len(current)} zur aktuellen Fassung, {stale} zu älteren, '
              f'von {devices} Geräten. Crowd ok = mindestens {CROWD_MIN_OK}× „stimmt“ '
              'nach richtiger Antwort, keine offene Meldung.')

    if args.meldungen:
        if not with_votes:
            sys.exit('--meldungen braucht --stimmen')
        open_reports = [v for v in all_votes if v.get('current') and v['vote'] == 'falsch']
        print(f'\nOffene Meldungen: {len(open_reports)}')
        for v in sorted(open_reports, key=lambda v: (v['qid'], v.get('ts') or 0)):
            who = v.get('name') or v.get('email') or f"Gerät {v['device']}"
            answered = 'nach richtiger Antwort' if v.get('answered') else 'ohne richtige Antwort'
            print(f"\n{short(v['qid'])}  ({who}, {answered})\n  {v.get('reason', '').strip()}")


if __name__ == '__main__':
    main()
