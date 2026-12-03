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

  test('Abschnitte auf den Seiten 1 bis 10 (AFuV, Rufzeichenplan, Bandpläne)',
      () {
    for (final (query, page) in [
      ('Remotebetrieb', 8),
      ('Tabellarische Übersicht', 2),
      ('Zusätzliche Nutzungsbestimmungen', 3),
      ('IARU Bandplan 70cm', 10),
      ('Nicht zulässige Rufzeichen', 7),
    ]) {
      final hit = index.search(query).first;
      expect(hit.section, isTrue, reason: query);
      expect(hit.printedPage, page, reason: query);
    }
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

  test('Sprungziel: Markierung liegt auf der Seite, Zoom wie bei Abschnitten', () {
    for (final h in index.search('MHz')) {
      expect(h.target.marks, isNotEmpty);
      for (final box in h.target.highlightRects) {
        expect(box.left, greaterThanOrEqualTo(0));
        expect(box.right, lessThanOrEqualTo(1));
        expect(box.top, greaterThanOrEqualTo(0));
        expect(box.bottom, lessThanOrEqualTo(1));
        // ein Wort oder eine Zeile (Tabellenzellen auch zweizeilig)
        expect(box.height, lessThan(0.08));
      }
      expect(h.target.width, inInclusiveRange(0.5, 1.0));
    }
    final s = index.search('Spiegelfrequenz').first;
    expect(s.section, isTrue);
    expect(s.target.width, 0.8);
  });

  test('Abschnitt: markiert wird die gedruckte Überschrift', () {
    final s = index.search('ohmsches gesetz').first;
    expect(s.section, isTrue);
    expect(s.target.marks, hasLength(1));
    final r = s.target.marks.single;
    expect(r.left, closeTo(0.12, 0.01));
    expect(r.top, closeTo(0.518, 0.01));
    expect(r.width, inInclusiveRange(0.08, 0.15));
  });

  test('alle Abschnitte haben eine Überschriften-Box nahe ihrer Position', () {
    for (final s in index.sections) {
      expect(s.box, isNotNull, reason: s.text);
      expect((s.box!.top - s.y).abs(), lessThan(0.03), reason: s.text);
    }
  });

  test('OCR-Zeile: nur die gesuchten Wörter werden markiert', () {
    final h = index.search('Spiegelfrequenz')
        .firstWhere((h) => !h.section && h.words.length > 2);
    final marks = h.target.marks;
    expect(marks, hasLength(1));
    expect(marks.single.width, lessThan(h.w));
  });
}
