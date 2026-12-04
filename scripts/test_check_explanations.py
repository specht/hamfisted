"""Tests für check_explanations.py.

    python3 -m unittest discover -s scripts
"""

import tempfile
import unittest
from math import sqrt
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
        self.assertEqual([round(w.wert, 6) for w in werte], [0.001, 0.002, 0.1])

    def test_falsche_einheit(self):
        with self.assertRaises(ce.Fehler):
            ce.option_werte('0,05 Ohm', 'W')

    def test_rundungstoleranz(self):
        self.assertAlmostEqual(ce.rundungstoleranz('41,7'), 0.05)
        self.assertAlmostEqual(ce.rundungstoleranz('89'), 0.5)
        # Vorsatz wird mit umgerechnet
        self.assertAlmostEqual(ce.option_werte('15,9 kHz', 'Hz')[0][1], 50)


class TestZahlenformen(unittest.TestCase):
    def werte(self, text, ziel):
        return [(round(w.wert, 9), w.einheit) for w in ce.option_werte(text, ziel)]

    def test_verhaeltnis(self):
        self.assertEqual(self.werte('3:1 verwendet werden.', ''), [(3, '')])
        self.assertEqual(self.werte('1:7 aufweisen.', ''), [(round(1 / 7, 9), '')])
        # 1:7 ist √50 gerundet, 1:49 trifft es nicht
        self.assertTrue(ce.passt([(1 / sqrt(50), '')], ce.option_werte('1:7', ''), 0.02)[0])

    def test_potenz(self):
        self.assertEqual(self.werte('$10^2$ W.', 'W'), [(100, 'W')])
        self.assertEqual(self.werte('$10^{0{,}5}$ W.', 'W'), [(round(10 ** 0.5, 9), 'W')])
        self.assertEqual(self.werte('$10^{20}$ W.', 'W'), [(1e20, 'W')])
        self.assertEqual(self.werte('$2\\cdot 10^{3} \\Omega$.', 'Ohm'), [(2000, 'Ohm')])
        self.assertEqual(self.werte('$20\\cdot 10^{-3}$ kOhm', 'Ohm'), [(20, 'Ohm')])

    def test_bruch(self):
        self.assertEqual(self.werte('1/50 Ohm', 'Ohm'), [(0.02, 'Ohm')])
        self.assertEqual(self.werte('5/8 $\\lambda$', 'lambda'), [(0.625, 'lambda')])
        self.assertEqual(self.werte('muss eine Länge von $3/4 \\lambda$ haben.', 'lambda'),
                         [(0.75, 'lambda')])

    def test_weitere_formen(self):
        self.assertEqual(self.werte('ca. 3,41 \\milliOhm', 'Ohm'), [(0.00341, 'Ohm')])
        self.assertEqual(self.werte('150 Ohm/0,1 W', ['Ohm', 'W']), [(150, 'Ohm'), (0.1, 'W')])
        self.assertEqual(self.werte('48 Widerstände, 48 W', ['Widerstände', 'W']),
                         [(48, 'Widerstände'), (48, 'W')])
        self.assertEqual(self.werte('2 V/m', 'V/m'), [(2, 'V/m')])
        w = ce.option_werte('144,99855 MHz - 145,00145 MHz', 'Hz')
        self.assertEqual(len(w), 1)
        self.assertAlmostEqual(w[0].bis, 145001450)
        self.assertEqual(self.werte('-500 mW', 'W'), [(-0.5, 'W')])

    def test_falsche_option_mit_anderer_einheit(self):
        frage = {'answer_a': '3 dB', 'answer_b': '6 dBm', 'answer_c': '9 dB', 'answer_d': '1 dB'}
        ce.pruefe_rechnung(frage, 'ergebnis = 3\neinheit = "dB"', 0.02)
        with self.assertRaises(ce.Fehler):
            ce.pruefe_rechnung(frage, 'ergebnis = 3\neinheit = "dB"\nfalsch = {"b": 6}', 0.02)
        with self.assertRaises(ce.Fehler):
            ce.pruefe_rechnung(dict(frage, answer_a='3 dBm'), 'ergebnis = 3\neinheit = "dB"', 0.02)

    def test_s_meter(self):
        self.assertEqual(self.werte('S9+4 dB', 'S'), [(round(9 + 4 / 6, 9), 'S')])
        self.assertEqual(self.werte('S9', 'S'), [(9, 'S')])
        # ohne einheit "S" bleibt es bei dB über S9
        self.assertEqual(self.werte('S9+20 dB', 'dB'), [(20, 'dB')])


class TestMehrereWerte(unittest.TestCase):
    """Gemischte Einheiten, Bereiche, nahe Optionen, Stichwörter."""

    def frage(self, *antworten):
        return dict(FRAGE, **{f'answer_{o}': t for o, t in zip('abcd', antworten)})

    def rechne(self, frage, block):
        text = DATEI.replace('ergebnis = ERGEBNIS\neinheit = "Ohm"\n', block)
        return pruefe(text, frage)

    def test_gemischte_einheiten(self):
        frage = self.frage('3 V; 100 Hz', '3 V; 50 Hz',
                           '13,5 V ±1,5 V; 50 Hz', '13,5 V ±1,5 V; 100 Hz')
        eintrag, _ = self.rechne(frage, 'ergebnis = [3, 100]\neinheit = ["V", "Hz"]\n'
                                 'falsch = {"b": [3, 50]}\n')
        self.assertTrue(eintrag['rechnung_geprueft'])
        with self.assertRaisesRegex(ce.Fehler, 'richtige Antwort'):
            self.rechne(frage, 'ergebnis = [3, 50]\neinheit = ["V", "Hz"]\n')

    def test_einheiten_mit_vorsatz_gemischt(self):
        frage = self.frage('zirka 40 m, zirka 3,65 MHz', 'zirka 80 m, zirka 3,65 MHz',
                           'zirka 40 m, zirka 1,85 MHz', 'zirka 80 m, zirka 1,85 MHz')
        eintrag, _ = self.rechne(frage, 'ergebnis = [41, 3.65e6]\n'
                                 'einheit = ["m", "Hz"]\ntoleranz = 0.05\n')
        self.assertTrue(eintrag['rechnung_geprueft'])

    def test_einheitenliste_muss_passen(self):
        frage = self.frage('3 V; 100 Hz', '3 V; 50 Hz', '4 V; 50 Hz', '4 V; 100 Hz')
        with self.assertRaisesRegex(ce.Fehler, 'gleich lang'):
            self.rechne(frage, 'ergebnis = [3, 100]\neinheit = ["V"]\n')
        with self.assertRaisesRegex(ce.Fehler, 'passt nicht'):
            self.rechne(frage, 'ergebnis = [3, 100]\neinheit = ["V", "W"]\n')

    def test_bereich_in_option(self):
        werte = ce.option_werte('ca. 3,2 bis 4', '')
        self.assertEqual(len(werte), 1)
        self.assertEqual((werte[0].wert, werte[0].bis), (3.2, 4))
        werte = ce.option_werte('10 kHz bis 12 kHz', 'Hz')
        self.assertEqual((werte[0].wert, werte[0].bis), (10e3, 12e3))
        werte = ce.option_werte('10 – 12 kHz', 'Hz')
        self.assertEqual((werte[0].wert, werte[0].bis), (10e3, 12e3))

    def test_bereich_trifft(self):
        frage = self.frage('ca. 3,2 bis 4', '0,3', 'ca. 1,5 bis 2', '5,7')
        eintrag, _ = self.rechne(frage, 'ergebnis = 300 / 75\neinheit = ""\n')
        self.assertTrue(eintrag['rechnung_geprueft'])
        eintrag, _ = self.rechne(frage, 'ergebnis = bereich(240 / 75, 300 / 75)\n'
                                 'einheit = ""\n')
        self.assertTrue(eintrag['rechnung_geprueft'])
        with self.assertRaisesRegex(ce.Fehler, 'richtige Antwort'):
            self.rechne(frage, 'ergebnis = 5\neinheit = ""\n')
        # Bereich als Ergebnis muss die Grenzen treffen, nicht nur hineinfallen
        with self.assertRaisesRegex(ce.Fehler, 'richtige Antwort'):
            self.rechne(frage, 'ergebnis = bereich(3.5, 4)\neinheit = ""\n')

    def test_nahe_optionen(self):
        # 2,5 lag früher in der Rundungstoleranz (0,5) von "2" und "3"
        frage = self.frage('2,5 kHz', '1,5 kHz', '3 kHz', '2 kHz')
        eintrag, _ = self.rechne(frage, 'ergebnis = 2.5e3\neinheit = "Hz"\n')
        self.assertTrue(eintrag['rechnung_geprueft'])
        frage = self.frage('3 kHz', '1,5 kHz', '2,5 kHz', '2 kHz')
        with self.assertRaisesRegex(ce.Fehler, 'richtige Antwort'):
            self.rechne(frage, 'ergebnis = 2.6e3\neinheit = "Hz"\n')

    def test_relative_toleranz_bleibt(self):
        # Optionen innerhalb der relativen Toleranz bleiben mehrdeutig
        frage = self.frage('0,05 Ohm', '0,051 Ohm', '8,2 Ohm', '0,25 Ohm')
        with self.assertRaisesRegex(ce.Fehler, 'auch falsche'):
            self.rechne(frage, 'ergebnis = 0.05\neinheit = "Ohm"\n')

    def test_stichwort(self):
        frage = self.frage('um 3 dB geringeres SNR', 'um 3 dB höheres SNR',
                           'um 6 dB geringeres SNR', 'um 6 dB höheres SNR')
        with self.assertRaisesRegex(ce.Fehler, 'auch falsche'):
            self.rechne(frage, 'ergebnis = 10 * log10(2)\neinheit = "dB"\n')
        eintrag, _ = self.rechne(frage, 'ergebnis = 10 * log10(2)\neinheit = "dB"\n'
                                 'stichwort = "geringer"\nfalsch = {"c": 6}\n')
        self.assertTrue(eintrag['rechnung_geprueft'])
        with self.assertRaisesRegex(ce.Fehler, 'richtige Antwort'):
            self.rechne(frage, 'ergebnis = 10 * log10(2)\neinheit = "dB"\n'
                        'stichwort = "höher"\n')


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

    def test_liste(self):
        self.assertEqual(ce.parse_quelle('Liste: Landeskenner', {}),
                         {'text': 'Liste: Landeskenner', 'liste': 'landeskenner'})
        self.assertEqual(ce.parse_quelle('Liste: Landeskenner: HB', {}),
                         {'text': 'Liste: Landeskenner: HB', 'liste': 'landeskenner',
                          'zeile': 'HB'})
        with self.assertRaisesRegex(ce.Fehler, 'gibt es nicht'):
            ce.parse_quelle('Liste: Rufzeichen', {})
        with self.assertRaisesRegex(ce.Fehler, 'Zeile'):
            ce.parse_quelle('Liste: Landeskenner: HB9', {})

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
    def test_kein_antwortbuchstabe(self):
        text = DATEI.replace('ERGEBNIS', '0.05')
        pruefe(text)
        with self.assertRaisesRegex(ce.Fehler, 'Antwortbuchstaben'):
            pruefe(text.replace('---\n\n', '---\n\nIn der Prüfung zählt Antwort A.\n\n', 1)
                   if '---\n\n' in text else text + '\nIn der Prüfung zählt Antwort A.\n')

    def test_geprueft_braucht_hash_der_fassung(self):
        text = DATEI.replace('ERGEBNIS', '0.05').replace('status: entwurf', 'status: geprueft')
        with self.assertRaisesRegex(ce.Fehler, 'geprueft_hash'):
            pruefe(text)
        h = pruefe(DATEI.replace('ERGEBNIS', '0.05'))[0]['hash']
        eintrag, _ = pruefe(text.replace('geprueft_von: []',
                                         f'geprueft_von: []\ngeprueft_hash: {h}'))
        self.assertEqual(eintrag['status'], 'geprueft')
        # geänderter Text fällt auf
        with self.assertRaisesRegex(ce.Fehler, 'geprueft_hash'):
            pruefe(text.replace('geprueft_von: []', f'geprueft_von: []\ngeprueft_hash: {h}')
                   .replace('falsch.', 'falsch, anders.'))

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

    def test_unsicher(self):
        text = DATEI.replace('ERGEBNIS', '0.05').replace(
            'geprueft_von: []\n', 'geprueft_von: []\nunsicher: "Quelle nur sekundär"\n')
        eintrag, _ = pruefe(text)
        self.assertEqual(eintrag['unsicher'], 'Quelle nur sekundär')
        self.assertNotIn('unsicher', pruefe(DATEI.replace('ERGEBNIS', '0.05'))[0])
        with self.assertRaisesRegex(ce.Fehler, 'unsicher'):
            pruefe(text.replace('status: entwurf', 'status: geprueft').replace(
                'geprueft_von: []', 'geprueft_von: []\ngeprueft_hash: x'))
        with self.assertRaisesRegex(ce.Fehler, 'unsicher'):
            pruefe(text.replace('"Quelle nur sekundär"', '""'))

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


class TestWikiTitel(unittest.TestCase):
    def test_wikipedia_links(self):
        self.assertEqual(
            ce.wiki_titel('https://de.wikipedia.org/wiki/Empf%C3%A4ngerdynamik'),
            ('de.wikipedia.org', 'Empfängerdynamik'))
        self.assertEqual(
            ce.wiki_titel('https://en.wikipedia.org/wiki/Fading_(Elektrotechnik)'),
            ('en.wikipedia.org', 'Fading_(Elektrotechnik)'))

    def test_andere_links(self):
        self.assertIsNone(ce.wiki_titel('https://www.itu.int/rec/R-REC-M.1172/en'))
        self.assertIsNone(ce.wiki_titel('https://de.wikipedia.org/w/index.php?x=1'))
