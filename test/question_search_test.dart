import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/question_search.dart';

void main() {
  final Map<String, dynamic> catalog =
      jsonDecode(File('data/questions.json').readAsStringSync());
  final Map<String, dynamic> explanations =
      jsonDecode(File('data/explanations.json').readAsStringSync());
  final QuestionSearchIndex index =
      QuestionSearchIndex.build(catalog['questions'], explanations);

  List<String> ids(String query, {String? area}) =>
      [for (final h in index.search(query, area: area)) displayQid(h.qid)];

  test('Fragennummer und Kapitelkürzel', () {
    expect(ids('AC108').first, 'AC108');
    expect(ids('ac 108').first, 'AC108');
    final List<String> ac1 = ids('AC1');
    expect(ac1, isNotEmpty);
    expect(ac1.every((id) => id.startsWith('AC1')), isTrue);
  });

  test('alle Wörter müssen vorkommen, Umlaute egal', () {
    final List<String> a = ids('Dämpfung');
    expect(a, contains('AD806'));
    expect(ids('Daempfung'), a);
    expect(ids('dampfung'), a);
    final List<String> both = ids('Kondensator Wechselspannung');
    expect(both, contains('AC108'));
    expect(both.length, lessThan(ids('Kondensator').length));
    expect(ids('Kondensator xyzzyq'), isEmpty);
  });

  test('Treffer in der Frage vor Treffern nur in der Erklärung', () {
    final List<QuestionSearchHit> hits = index.search('Landeskenner');
    expect(hits, isNotEmpty);
    final int firstOnlyExplanation =
        hits.indexWhere((h) => h.onlyInExplanation);
    if (firstOnlyExplanation >= 0) {
      expect(
          hits.skip(firstOnlyExplanation).every((h) => h.onlyInExplanation),
          isTrue);
    }
    expect(hits.first.onlyInExplanation, isFalse);
  });

  test('Bereichsfilter', () {
    final List<String> b = ids('Landeskenner', area: 'B');
    expect(b, isNotEmpty);
    expect(b.every((id) => id.startsWith('B')), isTrue);
    expect(ids('AC108', area: 'B'), isEmpty);
  });

  test('Formeln werden als Text durchsucht', () {
    expect(plainForSearch(r'$500\,\text{Ohm}$'), contains('Ohm'));
    expect(plainForSearch(r'$500\,\text{Ohm}$'), isNot(contains('text')));
  });

  test('Hervorhebung passt zu den Suchwörtern', () {
    final bool Function(String) m = QuestionSearchIndex.matcher('dämpf kond');
    expect(m('Dämpfung'), isTrue);
    expect(m('Kondensator'), isTrue);
    expect(m('Spannung'), isFalse);
  });

  testWidgets('Suchseite zeigt Treffer', (tester) async {
    GlobalData.questions = catalog;
    GlobalData.explanations = explanations;
    addTearDown(() => GlobalData.questions = null);
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(home: QuestionSearchPage()));
    expect(find.textContaining('Fragennummer wie AC108'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'AC108');
    await tester.pump();
    expect(find.text('1 Frage'), findsOneWidget);
    expect(find.textContaining('AC108', findRichText: true), findsWidgets);

    await tester.enterText(find.byType(TextField), 'xyzzyq');
    await tester.pump();
    expect(find.text('Keine Frage gefunden.'), findsOneWidget);
  });
}
