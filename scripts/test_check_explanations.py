"""Tests für check_explanations.py.

    python3 -m unittest discover -s scripts
"""

import tempfile
import unittest
from pathlib import Path

import check_explanations as ce

FRAGE = {
    'number': 'XX101',
    'question': 'Test',
    'answer_a': '0,05 Ohm',
    'answer_b': '8,2 Ohm',
    'answer_c': '0,17 Ohm',
    'answer_d': '0,25 Ohm',
}

DATEI = """---
frage: XX101
typ: rechnung
status: entwurf
geprueft_von: []
quellen:
  - "Hilfsmittel S. 11: Innenwiderstand"
---
**Richtige Antwort: 0,05 Ω**

## Lösungsweg

$$R = 0{,}05\\ \\Omega$$

## Warum die anderen Antworten falsch sind

- **8,2 Ω**: falsch.

```python pruefung
ergebnis = ERGEBNIS
einheit = "Ohm"
```
"""


def pruefe(text, frage=FRAGE):
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / f'{frage["number"]}.md'
        path.write_text(text, encoding='utf-8')
        return ce.pruefe_datei(path, {frage['number']: frage})


class TestFrontmatter(unittest.TestCase):
    def test_skalare_und_listen(self):
        meta = ce.parse_frontmatter(
            'frage: AB205\nstatus: entwurf\ngeprueft_von: []\n'
            'quellen:\n  - "a: b"\n  - c\nleer: [x, "y"]')
        self.assertEqual(meta['frage'], 'AB205')
        self.assertEqual(meta['geprueft_von'], [])
        self.assertEqual(meta['quellen'], ['a: b', 'c'])
        self.assertEqual(meta['leer'], ['x', 'y'])

    def test_unlesbar(self):
        with self.assertRaises(ce.Fehler):
            ce.parse_frontmatter('Frage = AB205')


class TestOptionen(unittest.TestCase):
    def test_vorsaetze(self):
        self.assertAlmostEqual(ce.option_werte('ca. 6,37 μF', 'F')[0][0], 6.37e-6)
        self.assertAlmostEqual(ce.option_werte('10 m$\\Omega$', 'Ohm')[0][0], 0.01)
        self.assertAlmostEqual(ce.option_werte('ca. 27,3 kOhm', 'Ohm')[0][0], 27300)
        self.assertAlmostEqual(ce.option_werte('1,01 kWh', 'Wh')[0][0], 1010)
        self.assertAlmostEqual(ce.option_werte('$|Z|$ = 188 Ohm', 'Ohm')[0][0], 188)

    def test_db_ist_kein_dezi(self):
        self.assertEqual(ce.option_werte('16 dB.', 'dB')[0][0], 16)
        with self.assertRaises(ce.Fehler):
            ce.option_werte('40 dBm', 'dB')

    def test_meter_und_milli(self):
        self.assertEqual(ce.option_werte('41,7 m', 'm')[0][0], 41.7)
        self.assertAlmostEqual(ce.option_werte('30 mA', 'A')[0][0], 0.03)

    def test_mehrere_werte(self):
        werte = ce.option_werte('1 mW, 2 mW, 100 mW', 'W')
        self.assertEqual([round(w, 6) for w, _ in werte], [0.001, 0.002, 0.1])

    def test_falsche_einheit(self):
        with self.assertRaises(ce.Fehler):
            ce.option_werte('0,05 Ohm', 'W')

    def test_rundungstoleranz(self):
        self.assertAlmostEqual(ce.rundungstoleranz('41,7'), 0.05)
        self.assertAlmostEqual(ce.rundungstoleranz('89'), 0.5)
        # Vorsatz wird mit umgerechnet
        self.assertAlmostEqual(ce.option_werte('15,9 kHz', 'Hz')[0][1], 50)


class TestQuellen(unittest.TestCase):
    def setUp(self):
        self.abschnitte = ce.lade_abschnitte()

    def test_hilfsmittel_abschnitt(self):
        q = ce.parse_quelle('Hilfsmittel S. 13: kapazitiver Blindwiderstand', self.abschnitte)
        self.assertEqual(q['hilfsmittel_bild'], 15)
        self.assertEqual(q['text'], 'Hilfsmittel S. 13: Kapazitiver Blindwiderstand')
        # Box der gedruckten Überschrift aus data/hilfsmittel_index.json
        x, y, w, h = q['box']
        self.assertAlmostEqual(y, q['y'], delta=0.025)
        self.assertTrue(0 < w < 0.4 and 0 < h < 0.05)

    def test_falsche_seite(self):
        with self.assertRaisesRegex(ce.Fehler, 'gibt es auf S. 12 nicht'):
            ce.parse_quelle('Hilfsmittel S. 12: Kapazitiver Blindwiderstand', self.abschnitte)

    def test_altes_format_abgelehnt(self):
        with self.assertRaises(ce.Fehler):
            ce.parse_quelle('BNetzA Hilfsmittel, Formelsammlung S. 13: Kapazitiver Blindwiderstand',
                            self.abschnitte)

    def test_url(self):
        q = ce.parse_quelle('§ 16 AFuV <https://www.gesetze-im-internet.de/afuv_2005/__16.html>',
                            self.abschnitte)
        self.assertEqual(q, {'text': '§ 16 AFuV',
                             'url': 'https://www.gesetze-im-internet.de/afuv_2005/__16.html'})

    def test_url_gesetz_unbekannte_norm(self):
        with self.assertRaises(ce.Fehler):
            ce.parse_quelle('§ 99 AFuV <https://www.gesetze-im-internet.de/afuv_2005/__99.html>',
                            self.abschnitte)
        # nicht gebündelte Gesetze werden nicht geprüft
        ce.parse_quelle('§ 1 FreqV <https://www.gesetze-im-internet.de/freqv/__1.html>',
                        self.abschnitte)

    def test_text(self):
        self.assertEqual(ce.parse_quelle('IARU R.1', self.abschnitte), {'text': 'IARU R.1'})

    def test_abschnitte_plausibel(self):
        for seite, abschnitte in self.abschnitte.items():
            for titel, pos in abschnitte.items():
                x, y = pos[0], pos[1]
                self.assertTrue(0 <= x < 1 and 0 <= y < 1, f'{seite} {titel}')
                if len(pos) > 2:
                    self.assertTrue(0.3 <= pos[2] <= 1, f'{seite} {titel}')
                bild = ce.ROOT / 'assets' / f'hilfsmittel-{int(seite) + 2}-300.jpg'
                self.assertTrue(bild.exists(), bild)


class TestRechnung(unittest.TestCase):
    def test_richtig(self):
        eintrag, _ = pruefe(DATEI.replace('ERGEBNIS', '0.05'))
        self.assertTrue(eintrag['rechnung_geprueft'])
        self.assertNotIn('python pruefung', eintrag['md'])

    def test_hash_der_fassung(self):
        import hashlib
        eintrag, _ = pruefe(DATEI.replace('ERGEBNIS', '0.05'))
        self.assertEqual(eintrag['hash'],
                         hashlib.sha256(eintrag['md'].encode('utf-8')).hexdigest()[:16])

    def test_trifft_falsche_option(self):
        with self.assertRaisesRegex(ce.Fehler, 'trifft die richtige Antwort'):
            pruefe(DATEI.replace('ERGEBNIS', '0.25'))

    def test_trifft_mehrere(self):
        frage = dict(FRAGE, answer_b='0,051 Ohm')
        with self.assertRaisesRegex(ce.Fehler, 'auch falsche'):
            pruefe(DATEI.replace('ERGEBNIS', '0.05'), frage)

    def test_falsch_muss_option_treffen(self):
        text = DATEI.replace('ERGEBNIS', '0.05').replace(
            'einheit = "Ohm"\n', 'einheit = "Ohm"\nfalsch = {"c": 0.3}\n')
        with self.assertRaisesRegex(ce.Fehler, 'falsch'):
            pruefe(text)

    def test_assert_im_pruefblock(self):
        text = DATEI.replace('ERGEBNIS', '0.05\nassert 1 == 2')
        with self.assertRaises(AssertionError):
            pruefe(text)

    def test_ungeschlossener_block(self):
        text = DATEI.replace('ERGEBNIS', '0.05').rstrip().removesuffix('```')
        with self.assertRaisesRegex(ce.Fehler, 'nicht .*geschlossen'):
            pruefe(text)


class TestRegeln(unittest.TestCase):
    def test_geprueft_braucht_pruefer(self):
        text = DATEI.replace('ERGEBNIS', '0.05').replace('status: entwurf', 'status: geprueft')
        with self.assertRaisesRegex(ce.Fehler, 'geprueft_von'):
            pruefe(text)

    def test_geprueft_mit_pruefer(self):
        text = (DATEI.replace('ERGEBNIS', '0.05')
                .replace('status: entwurf', 'status: geprueft')
                .replace('geprueft_von: []', 'geprueft_von: [Anna]'))
        eintrag, _ = pruefe(text)
        self.assertEqual(eintrag['geprueft_von'], ['Anna'])

    def test_vorschrift_braucht_paragraph(self):
        text = """---
frage: XX101
typ: vorschrift
status: entwurf
geprueft_von: []
quellen:
  - "AFuV"
---
Text

## Warum die anderen Antworten falsch sind
"""
        with self.assertRaisesRegex(ce.Fehler, '§'):
            pruefe(text)
        eintrag, _ = pruefe(text.replace('"AFuV"', '"§ 16 AFuV"'))
        self.assertFalse(eintrag['rechnung_geprueft'])

    def test_dateiname_muss_passen(self):
        with self.assertRaisesRegex(ce.Fehler, 'Dateinamen'):
            pruefe(DATEI.replace('frage: XX101', 'frage: XX102'))


class TestEchteErklaerungen(unittest.TestCase):
    """Alle Erklärungen im Repo müssen gültig sein."""

    def test_alle(self):
        katalog = ce.lade_katalog()
        dateien = sorted(ce.EXPLANATIONS_DIR.glob('*.md'))
        self.assertTrue(dateien)
        for path in dateien:
            with self.subTest(frage=path.stem):
                ce.pruefe_datei(path, katalog)


if __name__ == '__main__':
    unittest.main()
