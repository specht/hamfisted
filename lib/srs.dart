// Lernlogik ohne Abhängigkeit von Hive oder Flutter, damit sie testbar ist.
import 'dart:math';

const int MS_PER_DAY = 1000 * 60 * 60 * 24;

/// Anzahl Fragen pro Prüfungsteil und wie viele davon richtig sein müssen.
const int EXAM_QUESTION_COUNT = 25;
const int EXAM_PASS_COUNT = 19;

bool isExamPassed(int correctCount) => correctCount >= EXAM_PASS_COUNT;

/// Lernstand einer Frage (Variante von SM-2).
class SrsState {
  final int repetitions;
  final int interval; // Tage
  final double easiness;
  final int lastReviewed; // ms seit Epoch, 0 = nie

  const SrsState({
    this.repetitions = 0,
    this.interval = 0,
    this.easiness = 2.5,
    this.lastReviewed = 0,
  });

  SrsState copyWith(
          {int? repetitions,
          int? interval,
          double? easiness,
          int? lastReviewed}) =>
      SrsState(
        repetitions: repetitions ?? this.repetitions,
        interval: interval ?? this.interval,
        easiness: easiness ?? this.easiness,
        lastReviewed: lastReviewed ?? this.lastReviewed,
      );

  @override
  String toString() =>
      'SrsState(r: $repetitions, i: $interval, e: $easiness, t: $lastReviewed)';
}

SrsState srsAfterCorrect(SrsState s, int now) {
  final int repetitions = s.repetitions + 1;
  final double easiness = min(max(1.3, s.easiness + 0.1), 3.0);
  final int interval = repetitions == 1
      ? 1
      : (repetitions == 2 ? 6 : (s.interval * easiness).round());
  return SrsState(
    repetitions: repetitions,
    interval: interval,
    easiness: easiness,
    lastReviewed: now,
  );
}

/// Achtung: [lastReviewed] bleibt unverändert (bisheriges Verhalten).
SrsState srsAfterWrong(SrsState s) {
  return s.copyWith(
    repetitions: 0,
    easiness: max(1.3, s.easiness - 0.2),
    interval: 1,
  );
}

/// Zeitspanne in Tagen, nach der die Erinnerung auf 1/e abgefallen ist.
double retentionSpan(SrsState s) => max(1.0, s.interval * s.easiness);

double recallProbability(SrsState s, int now) {
  final double daysSince = (now - s.lastReviewed) / MS_PER_DAY;
  return min(0.99, max(0.05, exp(-daysSince / retentionSpan(s))));
}

/// Fortschritts-Stufe 0 (sicher) bis 4 (nicht gewusst) für Balken und Auswahl.
int recallSlot(double p) {
  if (p > 0.8) return 0;
  if (p > 0.6) return 1;
  if (p > 0.4) return 2;
  if (p > 0.2) return 3;
  return 4;
}

/// Wählt aus jedem Block eine Frage, ohne die Blöcke zu verändern.
List<String> pickExamQuestions(List<dynamic> blocks, Random r) {
  return [
    for (final List<dynamic> block in blocks)
      block[r.nextInt(block.length)] as String
  ];
}
