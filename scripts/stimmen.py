"""Stimmen aus der App: abrufen und nach der Annahmeregel auswerten.
Gemeinsam genutzt von fortschritt.py und crowd_annahme.py."""
import json
import os
import sys
import urllib.request
from collections import defaultdict
from pathlib import Path

from check_explanations import CROWD_MIN_OK, ROOT  # noqa: F401 (wird weitergereicht)

DEV_API = 'http://192.168.106.2:8040'
ABGELEHNT_PATH = ROOT / 'explanations' / 'einwaende_abgelehnt.json'
# Je Netz (IP-Hash bei der Geräteanmeldung) zählen höchstens so viele Geräte
MAX_JE_NETZ = 2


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


def lade_abgelehnt(path=ABGELEHNT_PATH):
    """{(qid, hash, gerät)} der abgelehnten Einwände."""
    if not path.exists():
        return set()
    return {(e['frage'], e['hash'], e['geraet']) for e in json.loads(path.read_text())}


def bewerte(votes, text_hash, abgelehnt=frozenset()):
    """Wertet die Stimmen einer Frage für die Fassung `text_hash` aus.
    Liefert (Zahl gültiger „stimmt“, offene Einwände)."""
    aktuell = [v for v in votes if v.get('hash') == text_hash]
    je_netz = defaultdict(set)
    for v in aktuell:
        if v['vote'] == 'ok' and v.get('answered'):
            je_netz[v.get('device_ip_hash') or v['device']].add(v['device'])
    ok = sum(min(len(geraete), MAX_JE_NETZ) for geraete in je_netz.values())
    offen = [v for v in aktuell if v['vote'] == 'falsch'
             and (v['qid'], text_hash, v['device']) not in abgelehnt]
    return ok, offen
