"""Tests für den Suchindex der Hilfsmittel (ohne OCR).

    python3 -m unittest discover -s scripts
"""

import json
import unittest

import hilfsmittel_index as hi


class TestIndex(unittest.TestCase):
    def setUp(self):
        with open(hi.INDEX_PATH, encoding='utf-8') as f:
            self.index = json.load(f)

    def test_abschnitte_aktuell(self):
        """Nach Änderungen an hilfsmittel_abschnitte.json:
        python3 scripts/hilfsmittel_index.py --abschnitte"""
        self.assertEqual(self.index['abschnitte'],
                         hi.abschnitte_fuer_index(hi.lade_abschnitte(),
                                             self.index['zeilen']))

    def test_zeilen_plausibel(self):
        zeilen = self.index['zeilen']
        self.assertGreater(len(zeilen), 500)
        bilder = {z['bild'] for z in zeilen}
        self.assertEqual(bilder, set(hi.BILDER))
        for z in zeilen:
            self.assertTrue(z['text'].strip())
            for k in ('x', 'y', 'w', 'h'):
                self.assertTrue(0 <= z[k] <= 1, z)
            self.assertLessEqual(z['x'] + z['w'], 1.001, z)

    def test_bekannte_inhalte(self):
        texte = [z['text'] for z in self.index['zeilen']]
        for erwartet in ('IARU Bandplan 2m', 'Kabeldämpfungsdiagramm', 'Rücklaufende Leistung'):
            self.assertTrue(any(erwartet in t for t in texte), erwartet)


class TestKorrektur(unittest.TestCase):
    def test_umlaute(self):
        self.assertEqual(hi.korrigiere('Riicklaufende Leistung fiir'), 'Rücklaufende Leistung für')
        self.assertEqual(hi.korrigiere('Datentibertragungsrate'), 'Datenübertragungsrate')
        self.assertEqual(hi.korrigiere('Linie'), 'Linie')


if __name__ == '__main__':
    unittest.main()
