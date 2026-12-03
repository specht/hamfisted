#!/usr/bin/env python3
"""Stimmen aus der App auswerten: Erklärungen als von Lernenden bestätigt
markieren oder zurücksetzen, Einwände für die Überarbeitung sammeln.

    python3 scripts/crowd_annahme.py --stimmen dev
    python3 scripts/crowd_annahme.py --stimmen https://hamfisted.nhcham.org
    python3 scripts/crowd_annahme.py --stimmen antwort.json --probe

Vor jedem Build laufen lassen. Regel für `status: bestaetigt`:

- mindestens CROWD_MIN_OK Stimmen „stimmt“ zur aktuellen Fassung (Hash des
  Textes), jede von einem eigenen Gerät, das die Frage vorher richtig
  beantwortet hatte; je Netz (IP-Hash bei der Geräteanmeldung) zählen
  höchstens MAX_JE_NETZ Geräte, damit niemand mit vielen Geräten bestätigt;
- kein offener Einwand („fehlerhaft“) zur aktuellen Fassung. Einwände, die
  wir begründet abgelehnt haben, stehen in explanations/einwaende_abgelehnt.json
  und zählen nicht mehr.

Erklärungen mit `status: geprueft` bleiben unberührt. Eine bestätigte
Erklärung fällt auf `entwurf` zurück, sobald die Regel nicht mehr erfüllt ist
(neuer Einwand, geänderter Text, zurückgezogene Stimmen).

Offene Einwände mit Begründung schreibt das Skript nach build/einwaende.md
(nicht im Repository: die Texte stammen von Nutzern). Danach exportiert es
data/explanations.json neu.
"""
import argparse
import sys
from collections import defaultdict
from datetime import datetime, timezone

import check_explanations as ce
from stimmen import CROWD_MIN_OK, bewerte, lade_abgelehnt, load_votes, short

ROOT = ce.ROOT
ERKLAERUNGEN = ROOT / 'explanations' / '2024'
EINWAENDE_PATH = ROOT / 'build' / 'einwaende.md'


def setze_status(text, status, stimmen=None, text_hash=None):
    """Ändert status und die bestaetigt_*-Felder im Frontmatter."""
    kopf, rest = text.split('\n---\n', 1)
    zeilen = [z for z in kopf.split('\n')
              if not z.startswith(('bestaetigt_stimmen:', 'bestaetigt_hash:'))]
    out = []
    for z in zeilen:
        if z.startswith('status:'):
            z = f'status: {status}'
        out.append(z)
        if z.startswith('status:') and status == 'bestaetigt':
            out.append(f'bestaetigt_stimmen: {stimmen}')
            out.append(f'bestaetigt_hash: {text_hash}')
    return '\n'.join(out) + '\n---\n' + rest


def auswerten(dateien, votes, abgelehnt):
    """Liefert (Änderungen [(pfad, neuer_text, beschreibung)], offene Einwände)."""
    by_qid = defaultdict(list)
    for v in votes:
        by_qid[v['qid']].append(v)
    aenderungen, einwaende = [], []
    for path in dateien:
        meta, anzeige, _ = ce.lade_erklaerung(path)
        status = meta.get('status')
        if status == 'geprueft':
            continue
        qid = f'2024_{path.stem}'
        h = ce.text_hash(anzeige)
        ok, offen = bewerte(by_qid.get(qid, []), h, abgelehnt)
        einwaende += offen
        text = path.read_text(encoding='utf-8')
        bestaetigt = ok >= CROWD_MIN_OK and not offen
        if bestaetigt:
            alt = meta.get('bestaetigt_stimmen')
            if status != 'bestaetigt' or str(alt) != str(ok) \
                    or meta.get('bestaetigt_hash') != h:
                neu = setze_status(text, 'bestaetigt', ok, h)
                was = 'bestätigt' if status != 'bestaetigt' else f'Stimmen {alt} → {ok}'
                aenderungen.append((path, neu, f'{path.stem}: {was} ({ok}× stimmt)'))
        elif status == 'bestaetigt':
            grund = (f'{len(offen)} Einwand/Einwände' if offen
                     else f'nur noch {ok}× stimmt zur aktuellen Fassung')
            aenderungen.append((path, setze_status(text, 'entwurf'),
                                f'{path.stem}: zurück auf entwurf ({grund})'))
    return aenderungen, einwaende


def einwaende_md(einwaende):
    zeilen = ['# Offene Einwände', '',
              f'Stand: {datetime.now(timezone.utc):%Y-%m-%d %H:%M} UTC. '
              'Texte von Nutzern, nicht ins Repository übernehmen.', '',
              'Ablehnen: Eintrag in explanations/einwaende_abgelehnt.json mit '
              '`frage`, `hash`, `geraet`, `begruendung`, `datum`.', '']
    for v in sorted(einwaende, key=lambda v: (v['qid'], v.get('ts') or 0)):
        ts = v.get('ts')
        wann = datetime.fromtimestamp(ts, timezone.utc).strftime('%Y-%m-%d') if ts else '?'
        beantwortet = 'nach richtiger Antwort' if v.get('answered') else 'ohne richtige Antwort'
        zeilen += [f"## {short(v['qid'])}", '',
                   f"- frage: `{v['qid']}`, hash: `{v['hash']}`, geraet: `{v['device']}`",
                   f'- {wann}, {beantwortet}', '',
                   '> ' + (v.get('reason') or '').strip().replace('\n', '\n> '), '']
    return '\n'.join(zeilen)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--stimmen', required=True, help="'dev', URL des Backends oder JSON-Datei")
    ap.add_argument('--probe', action='store_true', help='nur anzeigen, nichts schreiben')
    args = ap.parse_args(argv)

    votes = load_votes(args.stimmen)
    dateien = sorted(ERKLAERUNGEN.glob('*.md'))
    aenderungen, einwaende = auswerten(dateien, votes, lade_abgelehnt())

    for _, _, was in aenderungen:
        print(was)
    if not aenderungen:
        print('Keine Statusänderung.')
    print(f'{len(einwaende)} offene Einwände'
          + (f' → {EINWAENDE_PATH.relative_to(ROOT)}' if einwaende and not args.probe else ''))
    if args.probe:
        return 0
    for path, neu, _ in aenderungen:
        path.write_text(neu, encoding='utf-8')
    EINWAENDE_PATH.parent.mkdir(exist_ok=True)
    EINWAENDE_PATH.write_text(einwaende_md(einwaende), encoding='utf-8')
    return ce.main(['--export'])


if __name__ == '__main__':
    sys.exit(main())
