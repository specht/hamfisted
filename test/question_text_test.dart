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
        const QuestionText(
            'Was ist <u>nicht</u> richtig, wenn \$U = R \\cdot I\$?',
            style: TextStyle(fontSize: 16),
            lead: TextSpan(text: 'AB101   ')));
    expect(
        find.textContaining('AB101   Was ist nicht richtig, wenn ',
            findRichText: true),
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
                width: 400,
                height: 40,
                child: Text('x', style: TextStyle(fontSize: 30))),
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
          radii.add(answerBadgeFontSize(context));
          return const SizedBox();
        }),
      ));
    }
    // Kreis und Buchstabe
    expect(radii, [16, 16, 32, 32]);
  });

  testWidgets('Formeln wachsen mit der Systemschrift genau wie der Text',
      (tester) async {
    Future<Size> measure(String text, double scale) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: QuestionText(text, style: const TextStyle(fontSize: 16)),
          ),
        ),
      ));
      // auf dem Bildschirm, also mit der Skalierung des WidgetSpans
      return tester.getRect(find.byType(Math).first).size;
    }

    // Formel im Fließtext und als eigener Absatz
    for (final t in [
      r'x $\dfrac{1}{2}\sqrt{2}$ x',
      r'\[\dfrac{1}{2}\sqrt{2}\]'
    ]) {
      final Size one = await measure(t, 1);
      final Size two = await measure(t, 2);
      expect(two.height / one.height, closeTo(2, 0.25), reason: t);
    }
  });

  test('Zahl und Einheit werden nicht getrennt', () {
    expect(keepNumbersWithUnits('3,2 mA und 7 MHz, 50 Ohm, 10 % bei 2 Minuten'),
        '3,2\u00a0mA und 7\u00a0MHz, 50\u00a0Ohm, 10\u00a0% bei 2 Minuten');
    expect(keepNumbersWithUnits('2 m-Band, 3 Antennen'),
        '2\u00a0m-Band, 3 Antennen');
    expect(keepNumbersWithUnitsOutsideMath(r'5 V an $R = 5\ \Omega$ und 1 A'),
        '5\u00a0V an \$R = 5\\ \\Omega\$ und 1\u00a0A');
  });

  test('µ vor Einheiten aufrecht, \mu als Variable bleibt', () {
    expect(uprightUnitPrefixes(r'6{,}37\ \mu\text{F} = \mu \mathrm{H}'),
        '6{,}37\\ \\text{\u00b5F} = \\text{\u00b5H}');
    expect(uprightUnitPrefixes(r'\mu_r = 1'), r'\mu_r = 1');
    expect(Math.tex(uprightUnitPrefixes(r'\mu\text{F}')).parseError, isNull);
  });

  testWidgets('kurze Fragen stehen links, nicht zentriert', (tester) async {
    final Map<String, dynamic> catalog =
        jsonDecode(File('data/questions.json').readAsStringSync());
    // Testschrift ist breit: wirklich kurzer Text, damit er nicht umbricht
    catalog['questions']['2024_NE101'] = {'question': 'Kurz?'};
    GlobalData.questions = catalog;
    addTearDown(() => GlobalData.questions = null);
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [getQuestionWidget('2024_NE101')]))));
    final Rect card = tester.getRect(find.byType(Card));
    final Rect text = tester.getRect(find.byType(RichText).first);
    expect(text.left - card.left, lessThanOrEqualTo(24));
  });

  test('Kapitelkürzel wie in den Fragennummern', () {
    GlobalData.questions =
        jsonDecode(File('data/questions.json').readAsStringSync());
    expect(chapterCode('2024/TA_only/2'), 'C');
    expect(chapterCode('2024/TA_only/2/1'), 'C1');
    expect(chapterCode('2024/TN/2'), 'C');
    // „Klassen A, E und N“ fasst AC, EC und NC zusammen: dasselbe Kürzel
    expect(chapterCode('2024/TA/2'), 'C');
    expect(chapterCode('2024/1/1/1'), 'B2');
    expect(chapterCode('2024/1'), isNull);
    expect(chapterCode('2024/TN'), isNull);
    expect(chapterCode('2024'), isNull);
    // Abschnitt, in den gemischten Katalogen je Klasse anders nummeriert
    // (AA1, EA1, NA2): kein Kürzel statt nur „A“
    expect(chapterCode('2024/TA/0/1'), isNull);
    // Jedes Kapitel hat seinen Buchstaben, in allen Katalogen
    final Map qfh = GlobalData.questions!['questions_for_hid'];
    for (final String hid in qfh.keys) {
      if (!RegExp(r'^2024/\w+/\d+$').hasMatch(hid)) continue;
      if ((qfh[hid] as List).isEmpty) continue;
      expect(chapterCode(hid), hasLength(1), reason: hid);
    }
    // In den Bäumen einer einzelnen Klasse hat jeder Abschnitt mit Fragen
    // Buchstabe und Ziffer
    for (final String hid in qfh.keys) {
      final bool single =
          RegExp(r'^2024/(TN|TE_only|TA_only|1|2)/').hasMatch(hid);
      if (!single || (qfh[hid] as List).isEmpty) continue;
      if (GlobalData.questions!['children'][hid] != null) continue;
      if (hid.split('/').length < 4) continue; // Kapitel ohne Abschnitte
      expect(chapterCode(hid), hasLength(2), reason: hid);
    }
    GlobalData.questions = null;
  });
}
