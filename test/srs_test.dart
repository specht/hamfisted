import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/srs.dart';

void main() {
  const int t0 = 1700000000000;
  int days(num d) => (d * MS_PER_DAY).round();
  int minutes(num m) => (m * 60 * 1000).round();
  final scheduler = FsrsScheduler();

  group('Bestehensgrenze', () {
    test('19 von 25 richtig', () {
      expect(EXAM_QUESTION_COUNT, 25);
      expect(isExamPassed(18), isFalse);
      expect(isExamPassed(19), isTrue);
      expect(isExamPassed(25), isTrue);
      expect(isExamPassed(0), isFalse);
    });
  });

  // Sollwerte aus den Tests von fsrs-rs 6.6.2 (src/inference.rs), damit die
  // Dart-Umsetzung gegen die Referenz geprüft ist und nicht gegen sich selbst.
  group('FSRS gegen Referenz fsrs-rs', () {
    SrsCard replay(FsrsScheduler s) {
      // test_memory_state: Bewertungen 1,3,3,3,3,3 mit Abständen 0,0,1,3,8,21 Tagen
      const ratings = [Rating.again, Rating.good, Rating.good, Rating.good, Rating.good, Rating.good];
      const gaps = [0, 0, 1, 3, 8, 21];
      var card = const SrsCard();
      int now = t0;
      for (int i = 0; i < ratings.length; i++) {
        now += days(gaps[i]);
        card = s.review(card, ratings[i], now);
      }
      return card;
    }

    test('Gedächtniszustand nach einer Wiederholungsfolge', () {
      final card = replay(scheduler);
      expect(card.stability, closeTo(53.62691, 1e-3));
      expect(card.difficulty, closeTo(6.3574867, 1e-4));
    });

    test('ohne Kurzzeit-Anteil (w17..w19 = 0)', () {
      final w = List<double>.from(FSRS_DEFAULT_PARAMETERS);
      w[17] = 0;
      w[18] = 0;
      w[19] = 0;
      final card = replay(FsrsScheduler(w: w));
      expect(card.stability, closeTo(53.335106, 1e-3));
      expect(card.difficulty, closeTo(6.3574867, 1e-4));
    });

    test('Intervall je gewünschter Behaltensquote (S = 1)', () {
      final intervals = [
        for (final r in [0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9])
          FsrsScheduler(desiredRetention: r).nextIntervalDays(1.0)
      ];
      expect(intervals, [2508, 387, 90, 27, 9, 3, 1]);
    });

    test('Abrufwahrscheinlichkeit (decay 0,2)', () {
      final w = List<double>.from(FSRS_DEFAULT_PARAMETERS);
      w[20] = 0.2;
      final s = FsrsScheduler(w: w);
      const card = SrsCard(stability: 1, difficulty: 5, lastReview: t0, reps: 1, phase: Phase.review);
      expect(s.retrievability(card, t0), closeTo(1.0, 1e-6));
      expect(s.retrievability(card, t0 + days(1)), closeTo(0.9, 1e-6));
      expect(s.retrievability(card, t0 + days(2)), closeTo(0.84028935, 1e-6));
      expect(s.retrievability(card, t0 + days(3)), closeTo(0.7985001, 1e-6));
    });

    test('Übernahme aus SM-2', () {
      var c = scheduler.fromSm2(
          const Sm2State(repetitions: 3, interval: 10, easiness: 2.5, lastReviewed: t0));
      expect(c.stability, closeTo(10.0, 1e-3));
      expect(c.difficulty, closeTo(6.9140563, 1e-4));
      expect(c.phase, Phase.review);
      expect(c.isNew, isFalse);
      c = scheduler.fromSm2(
          const Sm2State(repetitions: 3, interval: 20, easiness: 1.3, lastReviewed: t0));
      expect(c.stability, closeTo(20.0, 1e-3));
      expect(c.difficulty, closeTo(10.0, 1e-4));
      // Nach der Übernahme wächst das Intervall etwa mit dem alten Faktor
      c = scheduler.fromSm2(
          const Sm2State(repetitions: 3, interval: 15, easiness: 2.0, lastReviewed: t0));
      final next = scheduler.review(c, Rating.good, t0 + days(15));
      expect(next.stability / 15, closeTo(2.0, 0.01));
    });
  });

  group('Lernschritte', () {
    test('neue Frage: falsch, dann zweimal richtig', () {
      var c = scheduler.review(const SrsCard(), Rating.again, t0);
      expect(c.phase, Phase.learning);
      expect(c.due, t0 + minutes(1));
      c = scheduler.review(c, Rating.good, t0 + minutes(1));
      expect(c.phase, Phase.learning);
      expect(c.step, 1);
      expect(c.due, t0 + minutes(11));
      c = scheduler.review(c, Rating.good, t0 + minutes(11));
      expect(c.phase, Phase.review);
      expect(c.due - (t0 + minutes(11)), greaterThanOrEqualTo(days(1)));
      expect(c.reps, 3);
      expect(c.lapses, 0);
    });

    test('Vergessen in der Wiederholung: Wiederlernen mit 10 Minuten', () {
      var c = scheduler.review(const SrsCard(), Rating.easy, t0);
      expect(c.phase, Phase.review);
      c = scheduler.review(c, Rating.again, t0 + days(10));
      expect(c.phase, Phase.relearning);
      expect(c.lapses, 1);
      expect(c.due, t0 + days(10) + minutes(10));
      c = scheduler.review(c, Rating.good, t0 + days(10) + minutes(10));
      expect(c.phase, Phase.review);
    });

    test('Abrufwahrscheinlichkeit sinkt stetig, neue Fragen 0', () {
      expect(scheduler.retrievability(const SrsCard(), t0), 0);
      final c = scheduler.review(const SrsCard(), Rating.good, t0);
      final r1 = scheduler.retrievability(c, t0 + days(0.5));
      final r2 = scheduler.retrievability(c, t0 + days(1.5));
      expect(r1, greaterThan(r2));
      // bei t = S genau 90 %
      expect(scheduler.retrievability(c, t0 + days(c.stability)), closeTo(0.9, 1e-6));
    });

    test('Falsch beantwortet: zählt nicht als gewusst', () {
      // neue Frage falsch
      var c = scheduler.review(const SrsCard(), Rating.again, t0);
      expect(scheduler.retrievability(c, t0 + minutes(1)), 0);
      expect(recallSlot(scheduler.retrievability(c, t0 + minutes(1))), 4);
      // erst gewusst, im selben Durchgang dann falsch
      c = scheduler.review(const SrsCard(), Rating.good, t0);
      c = scheduler.review(c, Rating.again, t0 + minutes(10));
      expect(scheduler.retrievability(c, t0 + minutes(11)), 0);
      // sitzt seit Tagen, jetzt vergessen
      c = scheduler.review(const SrsCard(), Rating.easy, t0);
      c = scheduler.review(c, Rating.again, t0 + days(10));
      expect(scheduler.retrievability(c, t0 + days(10) + minutes(1)), 0);
      // danach wieder richtig: zählt wieder
      c = scheduler.review(c, Rating.good, t0 + days(10) + minutes(10));
      expect(scheduler.retrievability(c, t0 + days(10) + minutes(11)),
          greaterThan(0.8));
    });

    test('Einmal richtig in den Lernschritten zählt als gewusst', () {
      final c = scheduler.review(const SrsCard(), Rating.good, t0);
      expect(c.phase, Phase.learning);
      expect(recallSlot(scheduler.retrievability(c, t0 + minutes(1))), 0);
    });

    test('Speicherform übersteht Hin- und Rückweg', () {
      final c = scheduler.review(const SrsCard(), Rating.hard, t0);
      final back = SrsCard.fromList(jsonDecode(jsonEncode(c.toList())));
      expect(back.toList(), c.toList());
    });
  });

  group('Bewertung der Antwort', () {
    final review = scheduler.review(const SrsCard(), Rating.easy, t0);
    Rating rate({bool correct = true, bool unsure = false, bool peeked = false, SrsCard card = const SrsCard()}) =>
        ratingForAnswer(correct: correct, unsure: unsure, peeked: peeked, card: card);

    test('richtig = good, falsch = again', () {
      expect(rate(), Rating.good);
      expect(rate(correct: false), Rating.again);
      expect(rate(correct: false, unsure: true, card: review), Rating.again);
    });

    test('unsicher: hard nur bei schon gelernten Fragen', () {
      expect(rate(unsure: true), Rating.again);
      expect(rate(unsure: true, card: review), Rating.hard);
    });

    test('Erklärung vorher gelesen zählt nicht als gewusst', () {
      expect(rate(peeked: true, card: review), Rating.again);
    });
  });

  group('Auswahl der nächsten Frage', () {
    final Map<String, SrsCard> cards = {
      'neu': const SrsCard(),
      'sicher': SrsCard(stability: 100, difficulty: 5, lastReview: t0, due: t0 + days(100), phase: Phase.review, reps: 3),
      'lernen': SrsCard(stability: 0.2, difficulty: 7, lastReview: t0 - minutes(2), due: t0 - minutes(1), phase: Phase.learning, reps: 1),
    };
    SrsCard card(String q) => cards[q]!;

    test('fällige Lernschritte zuerst', () {
      expect(pickNextQuestion(['neu', 'sicher', 'lernen'], card, scheduler, t0, Random(1), session: {'lernen'}), 'lernen');
    });

    test('sonst die am wenigsten sichere Frage', () {
      expect(pickNextQuestion(['neu', 'sicher'], card, scheduler, t0, Random(1)), 'neu');
    });

    test('gerade gezeigte Frage nicht sofort wieder', () {
      expect(pickNextQuestion(['neu', 'sicher', 'lernen'], card, scheduler, t0, Random(1), recent: ['lernen']), 'neu');
      expect(pickNextQuestion(['neu'], card, scheduler, t0, Random(1), recent: ['neu']), 'neu');
    });

    test('falsch beantwortete Frage erst nach 5 anderen wieder', () {
      final m = <String, SrsCard>{
        'falsch': scheduler.review(const SrsCard(), Rating.again, t0),
        for (int i = 0; i < 10; i++) 'q$i': const SrsCard(),
      };
      final later = t0 + minutes(5); // Lernschritt längst fällig
      final all = m.keys.toList();
      final shown = <String>['falsch'];
      for (int i = 0; i < 5; i++) {
        final q = pickNextQuestion(all, (q) => m[q]!, scheduler, later, Random(i), recent: shown, session: {'falsch'});
        expect(q, isNot('falsch'));
        shown.add(q);
      }
      expect(pickNextQuestion(all, (q) => m[q]!, scheduler, later, Random(9), recent: shown, session: {'falsch'}), 'falsch');
    });

    test('kleines Kapitel: Abstand so groß wie möglich', () {
      final m = {'a': const SrsCard(), 'b': const SrsCard(), 'c': const SrsCard()};
      expect(pickNextQuestion(['a', 'b', 'c'], (q) => m[q]!, scheduler, t0, Random(1), recent: ['a', 'b']), 'c');
      expect(pickNextQuestion(['a', 'b', 'c'], (q) => m[q]!, scheduler, t0, Random(1), recent: ['c', 'a', 'b']), 'c');
    });

    test('noch nicht fälliger Lernschritt wartet', () {
      final c = scheduler.review(const SrsCard(), Rating.again, t0);
      final m = {'a': c, 'b': const SrsCard()};
      expect(pickNextQuestion(['a', 'b'], (q) => m[q]!, scheduler, t0 + 1000, Random(1), session: {'a'}), 'b');
      expect(pickNextQuestion(['a', 'b'], (q) => m[q]!, scheduler, t0 + minutes(2), Random(1), session: {'a'}), 'a');
    });

    test('neues Quiz beginnt nicht mit den Fragen des letzten', () {
      // Neue Fragen, richtig beantwortet, stehen im Lernschritt (in 10 Minuten
      // fällig). Am nächsten Tag dürfen sie nicht alle vorgezogen werden.
      final m = <String, SrsCard>{};
      SrsCard c(String q) => m[q] ?? const SrsCard();
      final all = [for (int i = 0; i < 200; i++) 'q$i'];
      List<String> session(int start, int seed) {
        final r = Random(seed);
        final shown = <String>[];
        final answered = <String>{};
        for (int i = 0; i < 12; i++) {
          final q = pickNextQuestion(all, c, scheduler, start + i * 20000, r, recent: shown, session: answered);
          shown.add(q);
          answered.add(q);
          m[q] = scheduler.review(c(q), Rating.good, start + i * 20000);
        }
        return shown;
      }

      final first = session(t0, 1);
      // auch kurz danach (neues Quiz, Lernschritte schon fällig)
      final second = session(t0 + minutes(15), 2);
      expect(second.where(first.contains).length, lessThan(4));
    });

    test('Lernschritt hat nur in seiner Sitzung Vorrang', () {
      final c = scheduler.review(const SrsCard(), Rating.again, t0);
      final m = {'a': c, 'b': const SrsCard(), 'x': const SrsCard()};
      SrsCard f(String q) => m[q]!;
      final later = t0 + minutes(5);
      expect(pickNextQuestion(['a', 'b', 'x'], f, scheduler, later, Random(1), session: {'a'}), 'a');
      // neues Quiz: nicht immer 'a' zuerst
      final picks = {
        for (int i = 0; i < 50; i++) pickNextQuestion(['a', 'b', 'x'], f, scheduler, later, Random(i))
      };
      expect(picks, containsAll(['b', 'x']));
    });

    test('Stufen für den Fortschrittsbalken', () {
      expect(recallSlot(0.99), 0);
      expect(recallSlot(0.81), 0);
      expect(recallSlot(0.8), 1);
      expect(recallSlot(0.61), 1);
      expect(recallSlot(0.41), 2);
      expect(recallSlot(0.21), 3);
      expect(recallSlot(0.2), 4);
      expect(recallSlot(0), 4);
    });
  });

  group('Bestehenswahrscheinlichkeit', () {
    double binomialTail(double p) {
      double sum = 0;
      for (int k = EXAM_PASS_COUNT; k <= 25; k++) {
        double c = 1;
        for (int i = 0; i < k; i++) {
          c = c * (25 - i) / (i + 1);
        }
        sum += c * pow(p, k) * pow(1 - p, 25 - k);
      }
      return sum;
    }

    test('alles gewusst: sicher bestanden', () {
      expect(examPassProbability(List.filled(25, [1.0])), closeTo(1.0, 1e-12));
    });

    test('nichts gewusst: nur Raten (Binomialverteilung mit 1/4)', () {
      expect(examPassProbability(List.filled(25, [0.0, 0.0])), closeTo(binomialTail(0.25), 1e-12));
      expect(binomialTail(0.25), lessThan(1e-6));
    });

    test('Block mit gemischten Fragen zählt mit dem Mittelwert', () {
      // Block: halb sicher, halb unbekannt -> 0,5 * 1 + 0,5 * 0,25 = 0,625
      expect(examPassProbability(List.filled(25, [1.0, 0.0])), closeTo(binomialTail(0.625), 1e-12));
    });

    test('stimmt mit einer Simulation überein', () {
      final r = Random(7);
      final blocks = [for (int i = 0; i < 25; i++) [for (int j = 0; j < 3; j++) r.nextDouble()]];
      int pass = 0;
      const n = 200000;
      for (int t = 0; t < n; t++) {
        int correct = 0;
        for (final b in blocks) {
          if (r.nextDouble() < answerProbability(b[r.nextInt(b.length)])) correct++;
        }
        if (isExamPassed(correct)) pass++;
      }
      expect(examPassProbability(blocks), closeTo(pass / n, 0.005));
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
