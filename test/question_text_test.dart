import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/math_text.dart';
import 'package:Hamfisted/question_text.dart';

void main() {
  final Map<String, dynamic> questions =
      jsonDecode(File('data/questions.json').readAsStringSync())['questions'];

  Iterable<String> texts(Map<String, dynamic> q) sync* {
    yield q['question'] as String;
    for (final a in (q['answers'] ?? const []) as List) {
      yield a as String;
    }
  }

  test('jede Frage hat Text, Antworten als Text oder Bild', () {
    expect(questions.length, 1750);
    for (final MapEntry(key: qid, value: q) in questions.entries) {
      expect((q['question'] as String).trim(), isNotEmpty, reason: qid);
      if (q['answers_svg'] == null) {
        expect(q['answers'], hasLength(4), reason: qid);
        for (final a in q['answers']) {
          expect((a as String).trim(), isNotEmpty, reason: qid);
        }
      }
    }
  });

  test('alle Formeln lassen sich setzen', () {
    int n = 0;
    for (final MapEntry(key: qid, value: q) in questions.entries) {
      for (final t in texts(q)) {
        for (final f in QuestionText.formulas(t)) {
          final Math math = Math.tex(f);
          expect(math.parseError, isNull, reason: '$qid: $f');
          for (final piece in splitAtRelations(f)) {
            expect(Math.tex(piece).parseError, isNull,
                reason: '$qid: $f → $piece');
          }
          n++;
        }
      }
    }
    expect(n, greaterThan(600));
  });

  test('kein LaTeX außerhalb von Formeln, Anführungszeichen deutsch', () {
    final RegExp math = RegExp(r'\\\[.+?\\\]|\$[^$]+\$', dotAll: true);
    for (final MapEntry(key: qid, value: q) in questions.entries) {
      for (final t in texts(q)) {
        final String rest = t.replaceAll(math, '');
        expect(rest, isNot(contains(r'\')), reason: '$qid: $t');
        expect(rest, isNot(contains('"')), reason: '$qid: $t');
        expect(rest, isNot(contains('\$')), reason: '$qid: $t');
        expect('„'.allMatches(rest).length, '“'.allMatches(rest).length,
            reason: '$qid: $t');
      }
    }
  });

  Future<void> pumpAt(WidgetTester tester, double width, Widget child) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(child: SizedBox(width: width, child: child)),
        ),
      ),
    ));
  }

  testWidgets('schmaler Bildschirm: nichts läuft über', (tester) async {
    const style = TextStyle(fontSize: 18);
    // Formel als eigener Absatz, Zeilenumbrüche, Unterstreichung, lange
    // Formeln, Bruch im Fließtext
    for (final qid in [
      '2024_AK103',
      '2024_AC507',
      '2024_EC205',
      '2024_AD203',
      '2024_AD403',
      '2024_AJ105',
      '2024_EB401',
    ]) {
      final q = questions[qid];
      if (q == null) continue;
      for (final t in texts(q)) {
        await pumpAt(tester, 240, QuestionText(t, style: style));
        expect(tester.takeException(), isNull, reason: '$qid: $t');
      }
    }
  });

  testWidgets('Fließtext, Unterstreichung und Fragennummer', (tester) async {
    await pumpAt(
        tester,
        300,
        const QuestionText('Was ist <u>nicht</u> richtig, wenn \$U = R \\cdot I\$?',
            style: TextStyle(fontSize: 16),
            lead: TextSpan(text: 'AB101   ')));
    expect(find.textContaining('AB101   Was ist nicht richtig, wenn ', findRichText: true),
        findsOneWidget);
    final RichText rt = tester.widget(find.byType(RichText).first);
    final TextSpan root = rt.text as TextSpan;
    final underlined = <String>[];
    root.visitChildren((span) {
      if (span is TextSpan &&
          span.style?.decoration == TextDecoration.underline) {
        underlined.add(span.text!);
      }
      return true;
    });
    expect(underlined, ['nicht']);
    expect(find.byType(Math), findsWidgets);
  });

  test('auch die Formeln der Erklärungen lassen sich zerlegt setzen', () {
    final Map<String, dynamic> explanations =
        jsonDecode(File('data/explanations.json').readAsStringSync());
    final RegExp math = RegExp(r'\$\$(.+?)\$\$|\$([^$]+)\$', dotAll: true);
    for (final MapEntry(key: qid, value: e) in explanations.entries) {
      for (final m in math.allMatches(e['md'] as String)) {
        final String f = m[1] ?? m[2]!;
        expect(Math.tex(f).parseError, isNull, reason: '$qid: $f');
        for (final piece in splitAtRelations(f)) {
          expect(Math.tex(piece).parseError, isNull,
              reason: '$qid: $f → $piece');
        }
        final String? aligned = alignedTex(f);
        if (aligned != null) {
          expect(Math.tex(aligned).parseError, isNull,
              reason: '$qid: $aligned');
        }
      }
    }
  });

  test('Formeln werden nur hinter Relationszeichen getrennt', () {
    expect(splitAtRelations(r'X = \dfrac{a=b}{c} \approx 2 \cdot 3'),
        [r'X =', r' \dfrac{a=b}{c} \approx', r' 2 \cdot 3']);
    expect(splitAtRelations(r'\left( a = b \right) > c'),
        [r'\left( a = b \right) >', ' c']);
    expect(splitAtRelations(r'U_{\textrm{eff}}'), [r'U_{\textrm{eff}}']);
  });

  test('Umformungskette: Relationszeichen untereinander', () {
    expect(alignedTex(r'C = \dfrac{1}{2} \approx 6{,}37 = x'),
        r'\begin{aligned}C &= \dfrac{1}{2} \\ &\approx 6{,}37 \\ &= x\end{aligned}');
    expect(alignedTex(r'X = \dfrac{a=b}{c}'), isNull);
  });

  testWidgets('abgesetzte Formel: eine Zeile oder Kette', (tester) async {
    const tex = r'C = \dfrac{1}{2\pi \cdot 50\ \text{Hz} \cdot 500\ \Omega} '
        r'\approx 6{,}37 \cdot 10^{-6}\ \text{F} = 6{,}37\ \mu\text{F}';
    final heights = <double>[];
    for (final width in [1000.0, 250.0]) {
      await pumpAt(tester, width,
          const DisplayMath(tex, style: TextStyle(fontSize: 16)));
      expect(tester.takeException(), isNull);
      final Size size = tester.getSize(find.byType(OneLineOrElse));
      expect(size.width, lessThanOrEqualTo(width));
      heights.add(size.height);
    }
    // schmal: drei Zeilen statt einer
    expect(heights[1], greaterThan(heights[0] * 1.5));
  });

  testWidgets('zu breite Formel wird verkleinert, Grundlinie bleibt',
      (tester) async {
    await pumpAt(
        tester,
        100,
        const Align(
          alignment: Alignment.topLeft,
          child: ScaleDownToWidth(
            child: SizedBox(
                width: 400, height: 40, child: Text('x', style: TextStyle(fontSize: 30))),
          ),
        ));
    final Size size = tester.getSize(find.byType(ScaleDownToWidth));
    expect(size.width, 100);
    expect(size.height, 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Antwortkreis wächst mit der Schriftgröße des Systems',
      (tester) async {
    final radii = <double>[];
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Builder(builder: (context) {
          radii.add(answerBadgeRadius(context));
          return const SizedBox();
        }),
      ));
    }
    expect(radii, [16, 32]);
  });
}
