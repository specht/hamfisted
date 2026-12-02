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
  - "Quelle"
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


class TestRechnung(unittest.TestCase):
    def test_richtig(self):
        eintrag, _ = pruefe(DATEI.replace('ERGEBNIS', '0.05'))
        self.assertTrue(eintrag['rechnung_geprueft'])
        self.assertNotIn('python pruefung', eintrag['md'])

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
