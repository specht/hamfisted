import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/review.dart';

void main() {
  final Map<String, dynamic> catalog =
      jsonDecode(File('data/questions.json').readAsStringSync());
  final Map<String, dynamic> explanations =
      jsonDecode(File('data/explanations.json').readAsStringSync());
  final ReviewData data =
      ReviewData.from(catalog['questions'], explanations);

  test('Zählung passt zu data/explanations.json', () {
    expect(data.questionCount, 1750);
    expect(data.explained, explanations.length);
    expect(data.uncertain,
        explanations.values.where((e) => e['unsicher'] != null).length);
    final int perType =
        data.byType.values.fold(0, (s, l) => s + l.length);
    expect(perType, data.explained);
    for (final (typ, _) in reviewTypes) {
      expect(data.byType[typ]!.every((r) => r.typ == typ), isTrue);
    }
  });

  test('unsichere zuerst, sonst nach Nummer', () {
    final Map<String, dynamic> e = {
      '2024_AA105': {'typ': 'rechnung', 'status': 'entwurf'},
      '2024_AA104': {'typ': 'rechnung', 'status': 'geprueft'},
      '2024_AA109': {'typ': 'rechnung', 'status': 'entwurf', 'unsicher': 'x'},
      '2024_AA110': {'typ': 'rechnung', 'status': 'entwurf'},
      '2024_AA103': {'typ': 'rechnung', 'status': 'bestaetigt'},
      '2024_AA102': {'typ': 'rechnung', 'status': 'bestaetigt', 'unsicher': 'y'},
    };
    final d = ReviewData.from(catalog['questions'], e);
    expect([for (final r in d.byType['rechnung']!) r.qid],
        ['2024_AA109', '2024_AA105', '2024_AA110', '2024_AA102', '2024_AA103',
         '2024_AA104']);
    expect(d.checked, 1);
    expect(d.confirmed, 2);
    // bestätigte zählen als erledigt, auch mit altem Hinweis
    expect(d.uncertain, 1);
    expect(d.sample(Random(1)).map((r) => r.qid).toSet(),
        {'2024_AA105', '2024_AA109', '2024_AA110'});
  });

  test('Stichprobe: nur offene, höchstens 5 je Typ, zufällig', () {
    final s1 = data.sample(Random(1));
    final s2 = data.sample(Random(2));
    expect(s1.every((r) => !r.done), isTrue);
    for (final (typ, _) in reviewTypes) {
      final int n = data.byType[typ]!.where((r) => !r.done).length;
      expect(s1.where((r) => r.typ == typ).length, min(5, n));
    }
    expect(s1.map((r) => r.qid).toSet().length, s1.length);
    expect([for (final r in s1) r.qid], isNot([for (final r in s2) r.qid]));
  });

  testWidgets('Seite zeigt Fortschritt, Gruppen und Stichprobe',
      (tester) async {
    GlobalData.questions = catalog;
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: ReviewPage(data: data, random: Random(3))));
    await tester.pump();
    expect(find.textContaining('von 1750 Fragen haben eine Erklärung'),
        findsOneWidget);
    expect(find.textContaining('Rechnung ('), findsOneWidget);
    expect(find.textContaining('Stichprobe ('), findsNothing);
    await tester.tap(find.byTooltip('Stichprobe'));
    await tester.pump();
    expect(find.textContaining('Stichprobe ('), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
