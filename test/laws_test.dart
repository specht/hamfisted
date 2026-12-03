import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/laws.dart';

Law _load(String slug) => Law.fromJson(
    jsonDecode(File('data/gesetze/$slug.json').readAsStringSync()));

void main() {
  final List<Law> laws = [for (final s in bundledLawSlugs) _load(s)];

  test('gebündelte Gesetze passen zu data/gesetze/index.json', () {
    final List index =
        jsonDecode(File('data/gesetze/index.json').readAsStringSync());
    expect([for (final e in index) e['slug']], bundledLawSlugs);
    for (final law in laws) {
      expect(law.norms, isNotEmpty, reason: law.slug);
      expect(law.stand, isNotEmpty, reason: law.slug);
      final ids = law.norms.map((n) => n.id).toList();
      expect(ids.toSet().length, ids.length, reason: law.slug);
    }
  });

  test('Tabellen sind in jeder Zeile gleich breit', () {
    void check(Law law, LawEntry n, List<LawBlock> blocks) {
      for (final b in blocks) {
        if (b is LawTable) {
          final widths =
              b.rows.map((r) => r.fold<int>(0, (s, c) => s + c.$2)).toSet();
          expect(widths.length, 1, reason: '${law.abk} ${n.bez}');
        } else if (b is LawListItem) {
          check(law, n, b.blocks);
        }
      }
    }

    for (final law in laws) {
      for (final n in law.norms) {
        check(law, n, n.blocks);
      }
    }
  });

  test('Links auf gesetze-im-internet.de', () {
    expect(lawTargetForUrl(
            'https://www.gesetze-im-internet.de/afuv_2005/__13a.html'),
        ('afuv_2005', '__13a'));
    expect(lawTargetForUrl('https://www.gesetze-im-internet.de/afug_1997/'),
        ('afug_1997', null));
    expect(
        lawTargetForUrl('https://www.gesetze-im-internet.de/freqv/__1.html'),
        isNull);
    expect(lawTargetForUrl('https://example.org/afuv_2005/__1.html'), isNull);
    final afuv = laws.firstWhere((l) => l.slug == 'afuv_2005');
    expect(afuv.norms.map((n) => n.id), containsAll(['__13a', 'anlage_1']));
  });

  test('Suche: Vorschrift direkt und nach Wörtern', () {
    expect(searchLaws(laws, '§ 13a AFuV').first.norm.title, 'Remote-Betrieb');
    expect(searchLaws(laws, '13a afuv').first.norm.id, '__13a');
    final hits = searchLaws(laws, 'Fernmeldegeheimnis');
    expect(hits.map((h) => h.law.abk), contains('TDDDG'));
    expect(searchLaws(laws, 'Ausbildungsfunkbetrieb').first.law.abk, 'AFuV');
    expect(searchLaws(laws, 'xyzzyq'), isEmpty);
  });

  test('Gliederung über einer Norm', () {
    final tkg = laws.firstWhere((l) => l.slug == 'tkg_2021');
    final n = tkg.norms.firstWhere((n) => n.id == '__1');
    expect(tkg.sectionOf(n), startsWith('Teil 1'));
  });

  testWidgets('AFuV Anlage 1 mit Tabelle wird gesetzt', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final afuv = laws.firstWhere((l) => l.slug == 'afuv_2005');
    final int i = afuv.norms.indexWhere((n) => n.id == 'anlage_1');
    await tester.pumpWidget(
        MaterialApp(home: LawNormPage(law: afuv, initialIndex: i)));
    await tester.pump();
    expect(find.text('Anlage 1 AFuV'), findsOneWidget);
    expect(find.byType(LawTableView), findsOneWidget);
    expect(tester.takeException(), isNull);
    // breite Tabelle: Scrollbereich über die ganze Breite, Anfang eingerückt
    final Finder scroll = find.descendant(
        of: find.byType(LawTableView),
        matching: find.byType(SingleChildScrollView));
    final Rect area = tester.getRect(scroll);
    expect(area.left, 0);
    expect(area.right, 412);
    final Rect first = tester.getRect(find
        .descendant(of: scroll, matching: find.byType(Container))
        .first);
    final Rect text = tester.getRect(
        find.textContaining('Fundstelle', findRichText: true).first);
    expect(text.left, greaterThan(0));
    expect(first.left, text.left);
  });
}
