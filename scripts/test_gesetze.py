import unittest

import gesetze as g

XML = '''<?xml version="1.0" encoding="UTF-8" ?>
<dokumente><norm builddate="20250530220003"><metadaten><jurabk>X</jurabk>
<kurzue>Testgesetz</kurzue><langue>Gesetz zum Testen</langue>
<standangabe><standtyp>Stand</standtyp><standkommentar>Zuletzt geändert 2024</standkommentar></standangabe>
</metadaten></norm>
<norm><metadaten><gliederungseinheit><gliederungskennzahl>010</gliederungskennzahl>
<gliederungsbez>Teil 1</gliederungsbez><gliederungstitel>Allgemeines</gliederungstitel></gliederungseinheit></metadaten></norm>
<norm><metadaten><enbez>§ 2a</enbez><titel format="XML">Begriffe</titel></metadaten>
<textdaten><text format="XML"><Content><P>(1) Im Sinne dieses Gesetzes ist<DL Font="normal" Type="arabic">
<DT>1.</DT><DD><LA>Funkamateur, wer<DL><DT>a)</DT><DD><LA>prüft</LA></DD></DL></LA></DD>
<DT>2.</DT><DD><LA>Rufzeichen m<SUP>2</SUP></LA></DD></DL></P>
<table><tgroup cols="3"><colspec colname="c1"/><colspec colname="c2"/><colspec colname="c3"/>
<thead><row><entry morerows="1">Nr.</entry><entry namest="c2" nameend="c3">Leistung</entry></row>
<row><entry>A</entry><entry>E</entry></row></thead>
<tbody><row><entry>1</entry><entry>750 W</entry><entry>100 W</entry></row></tbody></tgroup></table>
</Content></text></textdaten></norm>
<norm><metadaten><enbez>Anlage 1</enbez><titel>Anhang</titel></metadaten>
<textdaten><text format="XML"><Content><P>Text<BR/>zweite Zeile</P></Content></text></textdaten></norm>
</dokumente>'''


class TestGesetze(unittest.TestCase):
    def setUp(self):
        self.law = g.parse(XML.encode(), 'test', 'TG', None)

    def test_kopf(self):
        self.assertEqual(self.law['titel'], 'Testgesetz')
        self.assertEqual(self.law['stand'], 'Zuletzt geändert 2024')
        self.assertEqual(self.law['xml_stand'], '30.05.2025')

    def test_ids(self):
        self.assertEqual(g.norm_id('§ 16'), '__16')
        self.assertEqual(g.norm_id('§ 13a'), '__13a')
        self.assertEqual(g.norm_id('Anlage 1'), 'anlage_1')
        self.assertEqual(g.norm_id('Anlage'), 'anlage')
        self.assertEqual(g.norm_id('Eingangsformel'), 'eingangsformel')
        self.assertEqual([n.get('id') for n in self.law['normen']], [None, '__2a', 'anlage_1'])

    def test_gliederung(self):
        self.assertEqual(self.law['normen'][0], {'g': 'Teil 1', 't': 'Allgemeines', 'level': 1})

    def test_listen_verschachtelt(self):
        b = self.law['normen'][1]['b']
        self.assertEqual(b[0], {'p': '(1) Im Sinne dieses Gesetzes ist'})
        self.assertEqual(b[1]['li'], '1.')
        self.assertEqual(b[1]['b'][0], {'p': 'Funkamateur, wer'})
        self.assertEqual(b[1]['b'][1], {'li': 'a)', 'b': [{'p': 'prüft'}]})
        self.assertEqual(b[2], {'li': '2.', 'b': [{'p': 'Rufzeichen m²'}]})

    def test_tabelle_verbundene_zellen(self):
        t = self.law['normen'][1]['b'][3]
        self.assertEqual(t['head'], 2)
        self.assertEqual(t['table'], [['Nr.', ['Leistung', 2]], ['', 'A', 'E'],
                                      ['1', '750 W', '100 W']])

    def test_zeilenumbruch(self):
        self.assertEqual(self.law['normen'][2]['b'], [{'p': 'Text\nzweite Zeile'}])


if __name__ == '__main__':
    unittest.main()
