import shutil
import tempfile
import unittest
from pathlib import Path

import check_explanations as ce
import crowd_annahme as ca

QUELLE = ce.ROOT / 'explanations' / '2024' / 'AC108.md'


def vote(v, device, h, answered=True):
    return {'qid': '2024_AC108', 'vote': v, 'hash': h, 'answered': answered,
            'device': device, 'device_ip_hash': f'netz-{device}', 'reason': 'Grund',
            'ts': 1_800_000_000}


class AnnahmeTest(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.path = self.dir / 'AC108.md'
        shutil.copy(QUELLE, self.path)
        _, anzeige, _ = ce.lade_erklaerung(self.path)
        self.h = ce.text_hash(anzeige)
        self.katalog = ce.lade_katalog()

    def tearDown(self):
        shutil.rmtree(self.dir)

    def oks(self, n):
        return [vote('ok', f'g{i}', self.h) for i in range(n)]

    def anwenden(self, votes, abgelehnt=frozenset()):
        aenderungen, einwaende = ca.auswerten([self.path], votes, abgelehnt)
        for path, neu, _ in aenderungen:
            path.write_text(neu, encoding='utf-8')
        return aenderungen, einwaende

    def status(self):
        return ce.lade_erklaerung(self.path)[0]['status']

    def test_bestaetigt_ab_schwelle_und_gueltig(self):
        self.assertEqual(self.anwenden(self.oks(ca.CROWD_MIN_OK - 1))[0], [])
        self.anwenden(self.oks(ca.CROWD_MIN_OK))
        self.assertEqual(self.status(), 'bestaetigt')
        eintrag, _ = ce.pruefe_datei(self.path, self.katalog)
        self.assertEqual(eintrag['bestaetigt_stimmen'], ca.CROWD_MIN_OK)
        self.assertEqual(eintrag['hash'], self.h)
        # nochmal ausführen ändert nichts
        self.assertEqual(self.anwenden(self.oks(ca.CROWD_MIN_OK))[0], [])

    def test_einwand_setzt_zurueck_und_landet_in_liste(self):
        self.anwenden(self.oks(12))
        aenderungen, einwaende = self.anwenden(self.oks(12) + [vote('falsch', 'k', self.h)])
        self.assertEqual(self.status(), 'entwurf')
        self.assertEqual(len(einwaende), 1)
        self.assertIn('Grund', ca.einwaende_md(einwaende))
        ce.pruefe_datei(self.path, self.katalog)
        # abgelehnter Einwand blockiert nicht mehr
        self.anwenden(self.oks(12) + [vote('falsch', 'k', self.h)],
                      {('2024_AC108', self.h, 'k')})
        self.assertEqual(self.status(), 'bestaetigt')

    def test_geaenderter_text_faellt_beim_pruefen_auf(self):
        self.anwenden(self.oks(12))
        text = self.path.read_text(encoding='utf-8')
        self.path.write_text(text.replace('**Richtige Antwort', 'Neu. **Richtige Antwort', 1),
                             encoding='utf-8')
        with self.assertRaisesRegex(ce.Fehler, 'seit der Bestätigung'):
            ce.pruefe_datei(self.path, self.katalog)
        # alte Stimmen gehören zur alten Fassung: zurück auf entwurf
        self.anwenden(self.oks(12))
        self.assertEqual(self.status(), 'entwurf')
        ce.pruefe_datei(self.path, self.katalog)

    def test_commit_nachricht(self):
        p = Path('x')
        n = ca.commit_nachricht([(p, '', 'AC108: bestätigt (12× stimmt)'),
                                 (p, '', 'AA105: zurück auf entwurf (1 Einwand/Einwände)'),
                                 (p, '', 'AB205: Stimmen 10 → 11 (11× stimmt)')],
                                datum='2026-12-03')
        self.assertTrue(n.startswith('Crowd-Stand vom 2026-12-03: 1 bestätigt, '
                                     '1 zurück auf Entwurf, 1 mit neuer Stimmenzahl\n\n'))
        self.assertIn('- AC108: bestätigt (12× stimmt)', n)

    def test_einwaende_nicht_im_build(self):
        # flutter clean löscht build/; Arbeitsdateien liegen deshalb woanders
        self.assertNotIn('build', ca.EINWAENDE_PATH.relative_to(ce.ROOT).parts)

    def anwenden_mit(self, votes, pruefgeraete):
        aenderungen, einwaende = ca.auswerten([self.path], votes, frozenset(), pruefgeraete)
        for path, neu, _ in aenderungen:
            path.write_text(neu, encoding='utf-8')
        return aenderungen, einwaende

    def test_pruefgeraet_setzt_geprueft(self):
        text = self.path.read_text(encoding='utf-8').replace(
            'status: entwurf', 'status: entwurf\nunsicher: Test')
        self.path.write_text(text, encoding='utf-8')
        self.anwenden(self.oks(12))
        self.assertEqual(self.status(), 'bestaetigt')
        # Einwand eines anderen Geräts: Die eigene Prüfung geht vor, der
        # Einwand bleibt aber in der Liste
        votes = self.oks(12) + [vote('falsch', 'k', self.h), vote('ok', 'ich', self.h)]
        aenderungen, einwaende = self.anwenden_mit(votes, frozenset({'ich'}))
        self.assertEqual(aenderungen[0][2], 'AC108: geprüft')
        self.assertEqual(len(einwaende), 1)
        meta, _, _ = ce.lade_erklaerung(self.path)
        self.assertEqual(meta['status'], 'geprueft')
        self.assertEqual(meta['geprueft_hash'], self.h)
        for feld in ('bestaetigt_stimmen', 'bestaetigt_hash', 'unsicher'):
            self.assertNotIn(feld, meta)
        ce.pruefe_datei(self.path, self.katalog)
        # bleibt, auch ohne weitere Stimmen; Einwände werden weiter gesammelt
        aenderungen, einwaende = self.anwenden([vote('falsch', 'k', self.h)])
        self.assertEqual(aenderungen, [])
        self.assertEqual(len(einwaende), 1)

    def test_pruefgeraet_nur_fuer_aktuelle_fassung(self):
        self.anwenden_mit([vote('ok', 'ich', 'alt')], frozenset({'ich'}))
        self.assertEqual(self.status(), 'entwurf')
        self.anwenden_mit([vote('ok', 'du', self.h)], frozenset({'ich'}))
        self.assertEqual(self.status(), 'entwurf')

    def test_geprueft_faellt_bei_neuem_text_zurueck(self):
        self.anwenden_mit([vote('ok', 'ich', self.h)], frozenset({'ich'}))
        self.assertEqual(self.status(), 'geprueft')
        text = self.path.read_text(encoding='utf-8').replace(
            'Beide Messwerte sind Effektivwerte.', 'Beide Messwerte sind Effektivwerte!'
        ).replace('geprueft_von: []', 'geprueft_von: [Test]')
        self.path.write_text(text, encoding='utf-8')
        aenderungen, _ = self.anwenden_mit([vote('ok', 'ich', self.h)], frozenset({'ich'}))
        self.assertIn('Text seit der Prüfung geändert', aenderungen[0][2])
        self.assertEqual(self.status(), 'entwurf')
        ce.pruefe_datei(self.path, self.katalog)

    def test_geraete_liste(self):
        zeilen = ca.geraete_liste([vote('ok', 'ich', self.h), vote('falsch', 'du', self.h)],
                                  frozenset({'ich'}))
        self.assertEqual(len(zeilen), 2)
        self.assertTrue(any(z.startswith('ich [Prüfgerät]: 1 Stimme,') for z in zeilen))
        self.assertTrue(any('AC108 Einwand' in z for z in zeilen))

    def test_commit_nachricht_zaehlt_geprueft(self):
        n = ca.commit_nachricht([(None, '', 'AC108: geprüft'),
                                 (None, '', 'AC109: bestätigt (10× stimmt)')], '2026-12-03')
        self.assertIn('1 geprüft', n.split('\n')[0])
        self.assertIn('1 bestätigt', n.split('\n')[0])

if __name__ == '__main__':
    unittest.main()
