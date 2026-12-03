#!/usr/bin/env python3
"""Stimmen aus der App auswerten: Erklärungen als von Lernenden bestätigt
markieren oder zurücksetzen, Einwände für die Überarbeitung sammeln.

    python3 scripts/crowd_annahme.py --stimmen https://hamfisted.nhcham.org --commit
    python3 scripts/crowd_annahme.py --stimmen dev --probe
    python3 scripts/crowd_annahme.py --stimmen antwort.json

Getrennt vom Build: Das Skript läuft dort, wo die Stimmen erreichbar sind
(Admin-Token, siehe stimmen.py), und schreibt seine Entscheidungen in die
Erklärungen und nach data/explanations.json. Mit --commit landen genau diese
Dateien als Commit „Crowd-Stand vom …“ im Repository. Builds, auch in der
Cloud, lesen nur diesen Stand und brauchen keinen Zugriff auf die Stimmen.

Regel für `status: bestaetigt`:

- mindestens CROWD_MIN_OK Stimmen „stimmt“ zur aktuellen Fassung (Hash des
  Textes), jede von einem eigenen Gerät, das die Frage vorher richtig
  beantwortet hatte; je Netz (IP-Hash bei der Geräteanmeldung) zählen
  höchstens MAX_JE_NETZ Geräte, damit niemand mit vielen Geräten bestätigt;
- kein offener Einwand („fehlerhaft“) zur aktuellen Fassung. Einwände, die
  wir begründet abgelehnt haben, stehen in explanations/einwaende_abgelehnt.json
  und zählen nicht mehr.

Eigene Prüfung: Ein „stimmt“ von einem Gerät aus explanations/pruefgeraete.json
zur aktuellen Fassung setzt `status: geprueft` (ohne Namen, mit dem Hash der
geprüften Fassung). Das eigene Gerät findet man mit --geraete: kurz vorher in
der App bei einer Erklärung abstimmen und die gekürzte Geräte-ID eintragen.

Eine bestätigte Erklärung fällt auf `entwurf` zurück, sobald die Regel nicht
mehr erfüllt ist (neuer Einwand, geänderter Text, zurückgezogene Stimmen); eine
geprüfte nur, wenn sich ihr Text geändert hat.

Offene Einwände mit Begründung schreibt das Skript nach .lokal/einwaende.md
(nicht im Repository: die Texte stammen von Nutzern). Danach exportiert es
data/explanations.json neu.
"""
import argparse
import subprocess
import sys
from collections import defaultdict
from datetime import datetime, timezone

import check_explanations as ce
from stimmen import (CROWD_MIN_OK, bewerte, lade_abgelehnt, lade_pruefgeraete, load_votes,
                     short, von_pruefgeraet)

ROOT = ce.ROOT
ERKLAERUNGEN = ROOT / 'explanations' / '2024'
# Lokale Arbeitsdateien, nicht im Repository und nicht im Build-Verzeichnis
EINWAENDE_PATH = ROOT / '.lokal' / 'einwaende.md'
EXPORT_PATH = ROOT / 'data' / 'explanations.json'


STATUSFELDER = ('bestaetigt_stimmen:', 'bestaetigt_hash:', 'geprueft_hash:')


def setze_status(text, status, stimmen=None, text_hash=None):
    """Ändert status und die zugehörigen Felder im Frontmatter. Bei
    `geprueft` fällt ein `unsicher:`-Hinweis weg: Die Prüfung hat ihn erledigt."""
    kopf, rest = text.split('\n---\n', 1)
    weg = STATUSFELDER + (('unsicher:',) if status == 'geprueft' else ())
    out = []
    for z in kopf.split('\n'):
        if z.startswith(weg):
            continue
        if z.startswith('status:'):
            z = f'status: {status}'
        if z.startswith('geprueft_von:') and status != 'geprueft':
            z = 'geprueft_von: []'
        out.append(z)
        if z.startswith('status:') and status == 'bestaetigt':
            out.append(f'bestaetigt_stimmen: {stimmen}')
            out.append(f'bestaetigt_hash: {text_hash}')
        if z.startswith('status:') and status == 'geprueft':
            out.append(f'geprueft_hash: {text_hash}')
    return '\n'.join(out) + '\n---\n' + rest


def auswerten(dateien, votes, abgelehnt, pruefgeraete=frozenset()):
    """Liefert (Änderungen [(pfad, neuer_text, beschreibung)], offene Einwände).

    Reihenfolge: Ein „stimmt“ von einem Prüfgerät zur aktuellen Fassung macht
    die Erklärung zu `geprueft`. Sonst gilt die Crowd-Regel für `bestaetigt`.
    Eine geprüfte oder bestätigte Erklärung, deren Text sich geändert hat,
    fällt auf `entwurf` zurück. Einwände landen in jedem Fall in der Liste."""
    by_qid = defaultdict(list)
    for v in votes:
        by_qid[v['qid']].append(v)
    aenderungen, einwaende = [], []
    for path in dateien:
        meta, anzeige, _ = ce.lade_erklaerung(path)
        status = meta.get('status')
        qid = f'2024_{path.stem}'
        h = ce.text_hash(anzeige)
        votes_q = by_qid.get(qid, [])
        ok, offen = bewerte(votes_q, h, abgelehnt)
        einwaende += offen
        text = path.read_text(encoding='utf-8')

        if status == 'geprueft' and meta.get('geprueft_hash') == h:
            continue
        if von_pruefgeraet(votes_q, h, pruefgeraete):
            aenderungen.append((path, setze_status(text, 'geprueft', text_hash=h),
                                f'{path.stem}: geprüft'))
            continue
        if ok >= CROWD_MIN_OK and not offen:
            alt = meta.get('bestaetigt_stimmen')
            if status != 'bestaetigt' or str(alt) != str(ok) \
                    or meta.get('bestaetigt_hash') != h:
                neu = setze_status(text, 'bestaetigt', ok, h)
                was = 'bestätigt' if status != 'bestaetigt' else f'Stimmen {alt} → {ok}'
                aenderungen.append((path, neu, f'{path.stem}: {was} ({ok}× stimmt)'))
        elif status == 'geprueft':
            aenderungen.append((path, setze_status(text, 'entwurf'),
                                f'{path.stem}: zurück auf entwurf (Text seit der Prüfung geändert)'))
        elif status == 'bestaetigt':
            grund = (f'{len(offen)} Einwand/Einwände' if offen
                     else f'nur noch {ok}× stimmt zur aktuellen Fassung')
            aenderungen.append((path, setze_status(text, 'entwurf'),
                                f'{path.stem}: zurück auf entwurf ({grund})'))
    return aenderungen, einwaende


def geraete_liste(votes, pruefgeraete=frozenset()):
    """Geräte mit ihren letzten Stimmen, um das eigene Gerät zu finden."""
    je = defaultdict(list)
    for v in votes:
        je[v['device']].append(v)
    zeilen = []
    for geraet, vs in sorted(je.items(), key=lambda kv: -max(v.get('ts') or 0 for v in kv[1])):
        vs.sort(key=lambda v: -(v.get('ts') or 0))
        letzte = ', '.join(f"{short(v['qid'])} {'stimmt' if v['vote'] == 'ok' else 'Einwand'}"
                           for v in vs[:3])
        wann = vs[0].get('ts')
        datum = datetime.fromtimestamp(wann, timezone.utc).strftime('%Y-%m-%d %H:%M') if wann else '?'
        merk = ' [Prüfgerät]' if geraet in pruefgeraete else ''
        name = f" ({v_name})" if (v_name := vs[0].get('name')) else ''
        zeilen.append(f'{geraet}{merk}{name}: {len(vs)} {'Stimme' if len(vs) == 1 else 'Stimmen'}, zuletzt {datum} UTC: {letzte}')
    return zeilen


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


def commit_nachricht(aenderungen, datum=None):
    datum = datum or datetime.now(timezone.utc).strftime('%Y-%m-%d')
    geprueft = sum(1 for *_, was in aenderungen if was.endswith(': geprüft'))
    neu = sum(1 for *_, was in aenderungen if ': bestätigt' in was)
    zurueck = sum(1 for *_, was in aenderungen if 'zurück auf entwurf' in was)
    teile = [f'{geprueft} geprüft'] if geprueft else []
    if neu:
        teile.append(f'{neu} bestätigt')
    if zurueck:
        teile.append(f'{zurueck} zurück auf Entwurf')
    rest = len(aenderungen) - geprueft - neu - zurueck
    if rest:
        teile.append(f'{rest} mit neuer Stimmenzahl')
    kopf = f'Crowd-Stand vom {datum}: ' + ', '.join(teile)
    return kopf + '\n\n' + '\n'.join(f'- {was}' for *_, was in aenderungen) + '\n'


def _git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, check=True,
                          capture_output=True, text=True).stdout


def unsaubere_dateien(pfade):
    """Dateien unter `pfade` mit nicht committeten Änderungen."""
    rel = [str(p.relative_to(ROOT)) for p in pfade]
    return [z[3:] for z in _git('status', '--porcelain', '--', *rel).splitlines()]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--stimmen', required=True, help="'dev', URL des Backends oder JSON-Datei")
    ap.add_argument('--probe', action='store_true', help='nur anzeigen, nichts schreiben')
    ap.add_argument('--geraete', action='store_true',
                    help='Geräte mit ihren letzten Stimmen auflisten (eigenes Gerät finden)')
    ap.add_argument('--commit', action='store_true',
                    help='geänderte Erklärungen und den Export als eigenen Commit festhalten')
    args = ap.parse_args(argv)
    if args.commit and not args.probe:
        offen = unsaubere_dateien([ERKLAERUNGEN, EXPORT_PATH])
        if offen:
            sys.exit('Nicht committete Änderungen, erst committen oder verwerfen:\n  '
                     + '\n  '.join(offen))

    votes = load_votes(args.stimmen)
    pruefgeraete = lade_pruefgeraete()
    if args.geraete:
        print('\n'.join(geraete_liste(votes, pruefgeraete)) or 'Keine Stimmen.')
        return 0
    dateien = sorted(ERKLAERUNGEN.glob('*.md'))
    aenderungen, einwaende = auswerten(dateien, votes, lade_abgelehnt(), pruefgeraete)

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
    rc = ce.main(['--export'])
    if rc != 0 or not args.commit or not aenderungen:
        return rc
    pfade = [str(p.relative_to(ROOT)) for p, _, _ in aenderungen]
    pfade.append(str(EXPORT_PATH.relative_to(ROOT)))
    _git('add', '--', *pfade)
    _git('commit', '-q', '-m', commit_nachricht(aenderungen), '--', *pfade)
    print('Committet: ' + commit_nachricht(aenderungen).split('\n')[0])
    return 0


if __name__ == '__main__':
    sys.exit(main())
