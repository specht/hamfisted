import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/lernziel.dart';

void main() {
  test('fehlende Prüfungsteile je Ziel und vorhandener Klasse', () {
    expect(const Lernziel('N', '').exams, ['N', 'B', 'V']);
    expect(const Lernziel('E', '').exams, ['N', 'E', 'B', 'V']);
    expect(const Lernziel('A', '').exams, ['N', 'E', 'A', 'B', 'V']);
    expect(const Lernziel('E', 'N').exams, ['E']);
    expect(const Lernziel('A', 'N').exams, ['E', 'A']);
    expect(const Lernziel('A', 'E').exams, ['A']);
  });

  test('vorhandene Klasse muss unter dem Ziel liegen', () {
    expect(const Lernziel('N', 'N').valid, isFalse);
    expect(const Lernziel('N', 'E').valid, isFalse);
    expect(const Lernziel('E', 'E').valid, isFalse);
    expect(const Lernziel('E', 'N').valid, isTrue);
  });

  test('Technik zum Lernen zusammengefasst, wo N dabei ist', () {
    List<String> h(Lernziel z) => [for (final s in z.learnSections) s.$1];
    expect(h(const Lernziel('N', '')), ['2024/TN', '2024/1', '2024/2']);
    expect(h(const Lernziel('E', '')), ['2024/TE', '2024/1', '2024/2']);
    expect(h(const Lernziel('A', '')), ['2024/TA', '2024/1', '2024/2']);
    expect(h(const Lernziel('E', 'N')), ['2024/TE_only']);
    expect(h(const Lernziel('A', 'N')), ['2024/TE_only', '2024/TA_only']);
    expect(h(const Lernziel('A', 'E')), ['2024/TA_only']);
  });

  test('Titel', () {
    expect(const Lernziel('N', '').title, 'Klasse N');
    expect(const Lernziel('A', 'E').title, 'Aufstieg von E nach A');
  });
}
