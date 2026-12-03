import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/lists.dart';

LookupList _load(String slug) => LookupList.fromJson(
    jsonDecode(File('data/listen/$slug.json').readAsStringSync()));

void main() {
  final List index = jsonDecode(File('data/listen/index.json').readAsStringSync());

  test('alle Listen lesbar, Zeilen so breit wie die Spalten', () {
    expect(index, isNotEmpty);
    for (final e in index) {
      final list = _load(e['slug']);
      expect(list.rows, isNotEmpty, reason: list.slug);
      expect(list.note, contains('kein amtliches Hilfsmittel'));
      for (final r in list.rows) {
        expect(r.length, list.columns.length, reason: '${list.slug} $r');
      }
    }
  });

  test('Kenner aus dem Rufzeichen', () {
    expect(callPrefix('HB9ABC'), 'HB');
    expect(callPrefix('hb9'), 'HB');
    expect(callPrefix('4X1AB'), '4X');
    expect(callPrefix('S51A'), 'S5');
    expect(callPrefix('K3LR'), 'K');
    expect(callPrefix('W0FKK'), 'W');
    expect(callPrefix('AB0GC'), 'AB');
    expect(callPrefix('S5'), 'S5');
    expect(callPrefix('DLA'), 'DLA');
  });

  test('Rufzeichenreihen', () {
    expect(seriesContains('DAA–DRZ', 'DL'), isTrue);
    expect(seriesContains('DAA–DRZ', 'DL1ABC'), isTrue);
    expect(seriesContains('DAA–DRZ', 'DS'), isFalse);
    expect(seriesContains('VAA–VGZ', 'VE'), isTrue);
    expect(seriesContains('VAA–VGZ', 'VE5VK'), isTrue);
    expect(seriesContains('KAA–KZZ', 'K'), isTrue);
    expect(seriesContains('AAA–ALZ', 'A'), isFalse);
    expect(seriesContains('AAA–ALZ', 'AB0GC'), isTrue);
    expect(seriesContains('4XA–4XZ', '4X1AB'), isTrue);
    expect(seriesContains('S5A–S5Z', 'S51A'), isTrue);
    expect(seriesContains('SAA–SMZ', 'S5'), isFalse);
    expect(seriesContains('HBA–HBZ', 'HB9ABC'), isTrue);
    expect(seriesContains('DSA–DTZ', 'DS2ABC'), isTrue);
    expect(seriesContains('DAA–DRZ', 'DS2ABC'), isFalse);
  });

  test('Suche in den Landeskennern', () {
    final list = _load('landeskenner');
    List<String> lands(String q) =>
        [for (final i in list.filter(q)) list.rows[i][1]];
    expect(lands('VE5VK'), ['Kanada']);
    expect(lands('hb9'), ['Schweiz']);
    expect(lands('DU'), ['Philippinen']);
    expect(lands('W3DZZ'), ['USA']);
    expect(lands('polen'), ['Polen']);
    expect(lands('xyz'), isEmpty);
    expect(list.filter('').length, list.rows.length);
  });

  testWidgets('Liste mit hervorgehobener Zeile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
        home: LookupListPage(slug: 'landeskenner', highlightRow: 'SN–SR')));
    await tester.runAsync(() => ListLibrary.load('landeskenner'));
    await tester.pumpAndSettle();
    expect(find.text('Landeskenner'), findsWidgets);
    expect(find.text('SN–SR'), findsOneWidget);
    expect(find.text('SN–SR').hitTestable(), findsOneWidget);
    // Seite ist zur Zeile gesprungen; zurück zum Suchfeld
    await tester.scrollUntilVisible(find.byType(TextField), -200,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byType(TextField), 'VE5VK');
    await tester.pump();
    expect(find.text('Kanada'), findsOneWidget);
    expect(find.text('Polen'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
