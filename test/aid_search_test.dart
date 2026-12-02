import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/aid_search.dart';

void main() {
  final index = AidSearchIndex.fromJson(
      jsonDecode(File('data/hilfsmittel_index.json').readAsStringSync()));

  test('Normalisierung', () {
    expect(normalizeForSearch('Dämpfung/Verluste'), 'dampfung verluste');
    expect(normalizeForSearch('  144,800 MHz '), '144,800 mhz');
  });

  test('Abschnitt kommt vor OCR-Zeilen und nur einmal', () {
    final hits = index.search('kapazitiver blindwiderstand');
    expect(hits.first.section, isTrue);
    expect(hits.first.text, 'Kapazitiver Blindwiderstand');
    expect(hits.first.printedPage, 13);
    expect(hits.where((h) => h.image == 15 && (h.y - 0.60).abs() < 0.02).length,
        1);
  });

  test('Umlaute: ä und ae finden dasselbe', () {
    final a = index.search('Dämpfung').map((h) => h.text).toList();
    final b = index.search('Daempfung').map((h) => h.text).toList();
    expect(a, isNotEmpty);
    expect(a, b);
  });

  test('Tabellen und Text sind durchsuchbar', () {
    expect(index.search('Bandplan 2m').map((h) => h.image), contains(11));
    expect(index.search('Rufzeichen'), isNotEmpty);
    expect(index.search('Kabeldämpfungsdiagramm').first.image, 24);
    final hit = index.search('rücklaufende leistung').first;
    expect(hit.section, isTrue);
    expect(hit.printedPage, 17);
  });

  test('alle Wörter müssen vorkommen, Reihenfolge egal', () {
    final hits = index.search('leistung rücklaufende');
    expect(hits, isNotEmpty);
    for (final h in hits) {
      final t = normalizeForSearch(h.text);
      expect(t, contains('leistung'));
      expect(t, contains('rucklaufende'));
    }
  });

  test('zu kurze oder leere Suche liefert nichts', () {
    expect(index.search(''), isEmpty);
    expect(index.search(' a '), isEmpty);
    expect(index.search('xyzzyquux'), isEmpty);
  });

  test('Sprungziel: OCR-Treffer mit Box auf der Seite, Abschnitt ohne', () {
    for (final h in index.search('MHz')) {
      final box = h.target.highlightBox;
      expect(box.left, greaterThanOrEqualTo(-0.02));
      expect(box.right, lessThanOrEqualTo(1.02));
      expect(box.top, greaterThanOrEqualTo(-0.02));
      expect(box.bottom, lessThanOrEqualTo(1.02));
      expect(h.target.width, inInclusiveRange(0.5, 1.0));
    }
    final s = index.search('Spiegelfrequenz').first;
    expect(s.section, isTrue);
    expect(s.target.box, isNull);
    expect(s.target.width, 0.8);
  });
}
