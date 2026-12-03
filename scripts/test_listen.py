"""Tests für listen.py. Die Prüfung gegen die ITU-Originale läuft nur, wenn
die Texte unter .lokal/itu-quellen/ liegen (sonst übersprungen)."""
import json
import unittest
from unittest import mock

import listen

HAT_QUELLEN = all((listen.QUELLEN / n).exists() for n in ('rr2024_vol2.txt', 'm1172.txt'))


class OhneQuellen(unittest.TestCase):
    def test_kurzform(self):
        self.assertEqual(listen.kurzform('DAA-DRZ'), 'DA–DR')
        self.assertEqual(listen.kurzform('FAA-FZZ'), 'F')
        self.assertEqual(listen.kurzform('HBA-HBZ'), 'HB')
        self.assertEqual(listen.kurzform('S5A-S5Z'), 'S5')
        self.assertEqual(listen.kurzform('4XA-4XZ'), '4X')

    def test_in_reihe(self):
        self.assertTrue(listen.in_reihe('DL', 'DAA', 'DRZ'))
        self.assertFalse(listen.in_reihe('DS', 'DAA', 'DRZ'))
        self.assertTrue(listen.in_reihe('K', 'KAA', 'KZZ'))
        self.assertFalse(listen.in_reihe('A', 'AAA', 'ALZ'))
        # Ziffern kommen nach den Buchstaben
        self.assertFalse(listen.in_reihe('A2', 'AAA', 'AZZ'))

    def test_daten_passen_zur_ausgabe(self):
        for d in listen.listen():
            for z in d['zeilen']:
                self.assertEqual(len(z), len(d['spalten']), d['slug'])
            self.assertIn('kein amtliches Hilfsmittel', d['hinweis'])
        index = json.loads((listen.OUT / 'index.json').read_text())
        self.assertEqual([e['slug'] for e in index], [d['slug'] for d in listen.listen()])
        for d in listen.listen():
            self.assertEqual(json.loads((listen.OUT / f'{d["slug"]}.json').read_text()), d,
                             'data/listen veraltet: scripts/listen.py ausführen')


@unittest.skipUnless(HAT_QUELLEN, 'ITU-Originale fehlen (scripts/listen.py lädt sie)')
class GegenOriginal(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rr, cls.m = listen.lade_quellen()

    def test_alles_stimmt(self):
        listen.pruefe(self.rr, self.m)

    def test_falsches_codewort(self):
        falsch = [('J', 'Juliet') if b == 'J' else (b, w) for b, w in listen.ALPHABET]
        with mock.patch.object(listen, 'ALPHABET', falsch):
            with self.assertRaisesRegex(listen.Fehler, 'Juliet'):
                listen.pruefe_alphabet(self.rr)

    def test_falsches_land(self):
        falsch = [(r, 'Austria' if r == 'OUA-OZZ' else en, de, t)
                  for r, en, de, t in listen.LANDESKENNER]
        with mock.patch.object(listen, 'LANDESKENNER', falsch):
            with self.assertRaisesRegex(listen.Fehler, 'Denmark'):
                listen.pruefe_landeskenner(self.rr)

    def test_fehlender_kenner(self):
        ohne = [r for r in listen.LANDESKENNER if r[0] != 'SNA-SRZ']
        with mock.patch.object(listen, 'LANDESKENNER', ohne):
            with self.assertRaisesRegex(listen.Fehler, 'SP'):
                listen.pruefe_landeskenner(self.rr)

    def test_vertauschte_q_gruppe(self):
        falsch = [('QRO',) + q[1:3] + ('Shall I decrease transmitter power?', q[4])
                  if q[0] == 'QRO' else q for q in listen.Q_GRUPPEN]
        with mock.patch.object(listen, 'Q_GRUPPEN', falsch):
            with self.assertRaisesRegex(listen.Fehler, 'QRO'):
                listen.pruefe_q_gruppen(self.m)

    def test_falsche_abkuerzung(self):
        falsch = [(a, b, 'Repeat' if a == 'R' else o) for a, b, o in listen.ABKUERZUNGEN]
        with mock.patch.object(listen, 'ABKUERZUNGEN', falsch):
            with self.assertRaisesRegex(listen.Fehler, 'R '):
                listen.pruefe_abkuerzungen(self.m)

    def test_reihen_gelesen(self):
        reihen = listen.app42_reihen(self.rr)
        self.assertIn(('DAA', 'DRZ', 'Germany (Federal Republic of)'), reihen)
        self.assertIn(('S5A', 'S5Z', 'Slovenia (Republic of)'), reihen)


if __name__ == '__main__':
    unittest.main()
