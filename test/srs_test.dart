import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/srs.dart';

void main() {
  const int t0 = 1700000000000;
  int days(num d) => (d * MS_PER_DAY).round();

  group('Bestehensgrenze', () {
    test('19 von 25 richtig', () {
      expect(EXAM_QUESTION_COUNT, 25);
      expect(isExamPassed(18), isFalse);
      expect(isExamPassed(19), isTrue);
      expect(isExamPassed(25), isTrue);
      expect(isExamPassed(0), isFalse);
    });
  });

  group('Spaced Repetition', () {
    test('neue Frage gilt als nicht gewusst', () {
      const s = SrsState();
      expect(recallProbability(s, t0), 0.05);
      expect(recallSlot(recallProbability(s, t0)), 4);
    });

    test('Intervalle 1, 6, dann Intervall mal Easiness', () {
      var s = srsAfterCorrect(const SrsState(), t0);
      expect(s.repetitions, 1);
      expect(s.interval, 1);
      expect(s.easiness, closeTo(2.6, 1e-9));
      expect(s.lastReviewed, t0);

      s = srsAfterCorrect(s, t0 + days(1));
      expect(s.interval, 6);
      expect(s.easiness, closeTo(2.7, 1e-9));

      s = srsAfterCorrect(s, t0 + days(7));
      expect(s.repetitions, 3);
      expect(s.easiness, closeTo(2.8, 1e-9));
      expect(s.interval, (6 * 2.8).round()); // 17
    });

    test('Easiness bleibt zwischen 1,3 und 3,0', () {
      var s = const SrsState();
      for (int i = 0; i < 20; i++) {
        s = srsAfterCorrect(s, t0);
      }
      expect(s.easiness, 3.0);
      for (int i = 0; i < 20; i++) {
        s = srsAfterWrong(s);
      }
      expect(s.easiness, 1.3);
    });

    test('falsche Antwort setzt Wiederholungen und Intervall zurück', () {
      var s = srsAfterCorrect(const SrsState(), t0);
      s = srsAfterCorrect(s, t0 + days(1));
      final wrong = srsAfterWrong(s);
      expect(wrong.repetitions, 0);
      expect(wrong.interval, 1);
      expect(wrong.easiness, closeTo(s.easiness - 0.2, 1e-9));
      // Bisheriges Verhalten: der Zeitpunkt der letzten Wiederholung
      // bleibt stehen.
      expect(wrong.lastReviewed, s.lastReviewed);
    });

    test('Recall fällt exponentiell mit der Retention Span', () {
      final s = srsAfterCorrect(const SrsState(), t0); // i = 1, e = 2,6
      expect(retentionSpan(s), closeTo(2.6, 1e-9));
      expect(recallProbability(s, t0), 0.99); // nach oben begrenzt
      expect(recallProbability(s, t0 + days(2.6)), closeTo(exp(-1), 1e-9));
      expect(recallProbability(s, t0 + days(1000)), 0.05); // nach unten
    });

    test('Retention Span mindestens 1 Tag', () {
      expect(retentionSpan(const SrsState(interval: 0)), 1.0);
    });

    test('Stufen für den Fortschrittsbalken', () {
      expect(recallSlot(0.99), 0);
      expect(recallSlot(0.81), 0);
      expect(recallSlot(0.8), 1);
      expect(recallSlot(0.61), 1);
      expect(recallSlot(0.41), 2);
      expect(recallSlot(0.21), 3);
      expect(recallSlot(0.2), 4);
      expect(recallSlot(0.05), 4);
    });
  });

  group('Prüfungsfragen', () {
    final Map<String, dynamic> data =
        jsonDecode(File('data/questions.json').readAsStringSync());

    test('aus jedem Block genau eine Frage, Blöcke bleiben unverändert', () {
      final blocks = [
        ['a1', 'a2', 'a3'],
        ['b1'],
        ['c1', 'c2'],
      ];
      final copy = blocks.map((b) => List.of(b)).toList();
      final picked = pickExamQuestions(blocks, Random(1));
      expect(picked.length, 3);
      for (int i = 0; i < 3; i++) {
        expect(blocks[i], contains(picked[i]));
      }
      expect(blocks, copy);
    });

    for (final exam in ['N', 'E', 'A', 'B', 'V']) {
      test('Prüfung $exam: 25 Blöcke, alle Fragen existieren', () {
        final List blocks = data['exam_questions'][exam];
        expect(blocks.length, EXAM_QUESTION_COUNT);
        final picked = pickExamQuestions(blocks, Random(42));
        expect(picked.length, EXAM_QUESTION_COUNT);
        expect(picked.toSet().length, EXAM_QUESTION_COUNT);
        for (final qid in picked) {
          expect(data['questions'], contains(qid));
        }
      });
    }
  });
}
