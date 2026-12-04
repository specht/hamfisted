// Lernlogik ohne Abhängigkeit von Hive oder Flutter, damit sie testbar ist.
//
// Wiederholungsplanung mit FSRS-6 (Free Spaced Repetition Scheduler,
// https://github.com/open-spaced-repetition). Formeln und Standardparameter
// wie in fsrs-rs 6.6.2 (MIT-Lizenz), Ablauf der Lernschritte wie im
// Dart-Paket fsrs 2.0.1 (MIT-Lizenz).
import 'dart:math';

const int MS_PER_DAY = 1000 * 60 * 60 * 24;

/// Anzahl Fragen pro Prüfungsteil und wie viele davon richtig sein müssen.
const int EXAM_QUESTION_COUNT = 25;
const int EXAM_PASS_COUNT = 19;

/// Wahrscheinlichkeit, eine Frage mit vier Antworten durch Raten zu treffen.
const double GUESS_PROBABILITY = 0.25;

bool isExamPassed(int correctCount) => correctCount >= EXAM_PASS_COUNT;

// ---------------------------------------------------------------------------
// FSRS

enum Rating {
  again(1),
  hard(2),
  good(3),
  easy(4);

  final int value;
  const Rating(this.value);

  bool get passed => this != Rating.again;
}

enum Phase { learning, review, relearning }

/// Standardparameter FSRS-6 (fsrs-rs 6.6.2, DEFAULT_PARAMETERS).
const List<double> FSRS_DEFAULT_PARAMETERS = [
  0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, //
  0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425,
  0.0912, 0.0658, 0.1542,
];

const double S_MIN = 0.001;
const double S_MAX = 36500;
const double D_MIN = 1;
const double D_MAX = 10;

/// Lernstand einer Frage.
class SrsCard {
  /// Tage, nach denen die Erinnerung auf 90 % gefallen ist. 0 = neu.
  final double stability;

  /// 1 (leicht) bis 10 (schwer).
  final double difficulty;

  /// ms seit Epoch, 0 = nie
  final int lastReview;

  /// Wann die Frage wieder dran ist (ms seit Epoch).
  final int due;
  final Phase phase;

  /// Aktueller Lernschritt in [Phase.learning] und [Phase.relearning].
  final int step;
  final int reps;
  final int lapses;

  const SrsCard({
    this.stability = 0,
    this.difficulty = 0,
    this.lastReview = 0,
    this.due = 0,
    this.phase = Phase.learning,
    this.step = 0,
    this.reps = 0,
    this.lapses = 0,
  });

  bool get isNew => reps == 0;

  /// Zuletzt falsch beantwortet und seitdem nicht wieder richtig: nach
  /// „again“ steht die Frage am Anfang der Lern- oder Wiederlernschritte.
  /// (In diesen Phasen vergibt die App kein „hard“, siehe [ratingForAnswer].)
  bool get lastAnswerWrong => !isNew && phase != Phase.review && step == 0;

  /// Kompakte Form zum Speichern in Hive.
  List<dynamic> toList() => [
        stability,
        difficulty,
        lastReview,
        due,
        phase.index,
        step,
        reps,
        lapses,
      ];

  static SrsCard fromList(List<dynamic> l) => SrsCard(
        stability: (l[0] as num).toDouble(),
        difficulty: (l[1] as num).toDouble(),
        lastReview: l[2] as int,
        due: l[3] as int,
        phase: Phase.values[l[4] as int],
        step: l[5] as int,
        reps: l[6] as int,
        lapses: l[7] as int,
      );

  @override
  String toString() => 'SrsCard(S: ${stability.toStringAsFixed(2)}, '
      'D: ${difficulty.toStringAsFixed(2)}, $phase/$step, reps: $reps, '
      'lapses: $lapses)';
}

class FsrsScheduler {
  final List<double> w;
  final double desiredRetention;
  final List<Duration> learningSteps;
  final List<Duration> relearningSteps;
  final int maximumInterval; // Tage
  late final double _decay = -w[20];
  late final double _factor = pow(0.9, 1 / _decay) - 1;

  FsrsScheduler({
    this.w = FSRS_DEFAULT_PARAMETERS,
    this.desiredRetention = 0.9,
    this.learningSteps = const [Duration(minutes: 1), Duration(minutes: 10)],
    this.relearningSteps = const [Duration(minutes: 10)],
    this.maximumInterval = 36500,
  }) : assert(w.length == 21);

  /// Wahrscheinlichkeit, die Frage jetzt zu wissen (0 für neue Fragen).
  /// Rechnet mit Tagesbruchteilen, damit der Wert stetig fällt.
  ///
  /// Nach einer falschen Antwort 0, bis sie wieder richtig beantwortet ist:
  /// Die Vergessenskurve beginnt bei jeder Antwort bei 100 %, sonst zählte
  /// eine eben falsch beantwortete Frage als sicher gewusst.
  double retrievability(SrsCard c, int now) {
    if (c.isNew || c.lastAnswerWrong) return 0;
    final double days = max(0, now - c.lastReview) / MS_PER_DAY;
    return _forgettingCurve(days, c.stability);
  }

  double _forgettingCurve(double days, double s) =>
      pow(1 + _factor * days / s, _decay).toDouble();

  /// Intervall in ganzen Tagen, nach dem die Erinnerung auf
  /// [desiredRetention] fällt.
  int nextIntervalDays(double s) {
    final double i = s / _factor * (pow(desiredRetention, 1 / _decay) - 1);
    return i.round().clamp(1, maximumInterval);
  }

  double _initStability(Rating r) => w[r.value - 1].clamp(S_MIN, S_MAX);

  double _initDifficulty(Rating r) => w[4] - exp(w[5] * (r.value - 1)) + 1;

  double _nextDifficulty(double d, Rating r) {
    final double deltaD = -w[6] * (r.value - 3);
    final double damped = d + (10 - d) * deltaD / 9;
    // Rückkehr zum Mittelwert
    final double reverted =
        w[7] * (_initDifficulty(Rating.easy) - damped) + damped;
    return reverted.clamp(D_MIN, D_MAX);
  }

  double _stabilityAfterSuccess(double s, double d, double r, Rating rating) {
    final double hardPenalty = rating == Rating.hard ? w[15] : 1;
    final double easyBonus = rating == Rating.easy ? w[16] : 1;
    return s *
        (exp(w[8]) *
                (11 - d) *
                pow(s, -w[9]) *
                (exp((1 - r) * w[10]) - 1) *
                hardPenalty *
                easyBonus +
            1);
  }

  double _stabilityAfterFailure(double s, double d, double r) {
    final double newS = w[11] *
        pow(d, -w[12]) *
        (pow(s + 1, w[13]) - 1) *
        exp((1 - r) * w[14]);
    return min(newS, s / exp(w[17] * w[18]));
  }

  /// Wiederholung am selben Tag.
  double _stabilityShortTerm(double s, Rating rating) {
    final double sinc = exp(w[17] * (rating.value - 3 + w[18])) * pow(s, -w[19]);
    return s * (rating.value >= 2 ? max(sinc, 1.0) : sinc);
  }

  /// Neuer Lernstand nach einer Antwort mit [rating] zum Zeitpunkt [now].
  SrsCard review(SrsCard c, Rating rating, int now) {
    double s, d;
    if (c.isNew) {
      s = _initStability(rating);
      d = _initDifficulty(rating).clamp(D_MIN, D_MAX);
    } else {
      final double elapsedDays = max(0, now - c.lastReview) / MS_PER_DAY;
      final double lastS = c.stability.clamp(S_MIN, S_MAX);
      final double lastD = c.difficulty.clamp(D_MIN, D_MAX);
      if (elapsedDays < 1) {
        s = _stabilityShortTerm(lastS, rating);
      } else {
        final double r = _forgettingCurve(elapsedDays, lastS);
        s = rating == Rating.again
            ? _stabilityAfterFailure(lastS, lastD, r)
            : _stabilityAfterSuccess(lastS, lastD, r, rating);
      }
      d = _nextDifficulty(lastD, rating);
    }
    s = s.clamp(S_MIN, S_MAX);

    Phase phase = c.phase;
    int step = c.step;
    int lapses = c.lapses;
    Duration interval;

    Duration graduate() {
      phase = Phase.review;
      step = 0;
      return Duration(days: nextIntervalDays(s));
    }

    if (c.phase == Phase.review && !c.isNew) {
      if (rating == Rating.again) {
        lapses += 1;
        if (relearningSteps.isEmpty) {
          interval = Duration(days: nextIntervalDays(s));
        } else {
          phase = Phase.relearning;
          step = 0;
          interval = relearningSteps[0];
        }
      } else {
        interval = Duration(days: nextIntervalDays(s));
      }
    } else {
      // Lernen oder Wiederlernen: feste Schritte, dann Übergang in review
      final List<Duration> steps =
          c.phase == Phase.relearning ? relearningSteps : learningSteps;
      if (steps.isEmpty || (step >= steps.length && rating.passed)) {
        interval = graduate();
      } else {
        switch (rating) {
          case Rating.again:
            step = 0;
            interval = steps[0];
          case Rating.hard:
            if (step == 0 && steps.length == 1) {
              interval = steps[0] * 1.5;
            } else if (step == 0) {
              interval = (steps[0] + steps[1]) ~/ 2;
            } else {
              interval = steps[step];
            }
          case Rating.good:
            if (step + 1 >= steps.length) {
              interval = graduate();
            } else {
              step += 1;
              interval = steps[step];
            }
          case Rating.easy:
            interval = graduate();
        }
      }
    }

    return SrsCard(
      stability: s,
      difficulty: d,
      lastReview: now,
      due: now + interval.inMilliseconds,
      phase: phase,
      step: step,
      reps: c.reps + 1,
      lapses: lapses,
    );
  }

  /// Lernstand aus dem früheren SM-2-Verfahren übernehmen
  /// (wie memory_state_from_sm2 in fsrs-rs, mit 90 % Behaltensquote).
  SrsCard fromSm2(Sm2State old) {
    if (old.lastReviewed <= 0) return const SrsCard();
    const double sm2Retention = 0.9;
    final double interval = max(old.interval, 1).toDouble();
    final double s = (interval * _factor / (pow(sm2Retention, 1 / _decay) - 1))
        .clamp(S_MIN, S_MAX);
    final double d = 11 -
        (old.easiness - 1) /
            (exp(w[8]) * pow(s, -w[9]) * (exp((1 - sm2Retention) * w[10]) - 1));
    return SrsCard(
      stability: s,
      difficulty: d.isFinite ? d.clamp(D_MIN, D_MAX) : 5.0,
      lastReview: old.lastReviewed,
      due: old.lastReviewed + (interval * MS_PER_DAY).round(),
      phase: Phase.review,
      reps: max(old.repetitions, 1),
    );
  }
}

/// Lernstand im früheren Verfahren (SM-2-Variante), nur noch zum Übernehmen
/// alter Daten. Hive-Schlüssel: r/ (Wiederholungen), i/ (Intervall in Tagen),
/// e/ (Easiness), t/ (letzte richtige Antwort, ms).
class Sm2State {
  final int repetitions;
  final int interval;
  final double easiness;
  final int lastReviewed;

  const Sm2State({
    this.repetitions = 0,
    this.interval = 0,
    this.easiness = 2.5,
    this.lastReviewed = 0,
  });
}

/// Bewertung einer Antwort im Übungsmodus.
/// - richtig, ohne Zweifel: good
/// - falsch: again
/// - richtig, aber „unsicher“ markiert: hard, wenn die Frage schon einmal
///   gewusst wurde, sonst again (bei neuen Fragen ist es oft geraten).
///   Wer vorher die Erklärung gelesen hat ([peeked]), bekommt again.
Rating ratingForAnswer({
  required bool correct,
  required bool unsure,
  required bool peeked,
  required SrsCard card,
}) {
  if (!correct || peeked) return Rating.again;
  if (!unsure) return Rating.good;
  return card.isNew || card.phase != Phase.review ? Rating.again : Rating.hard;
}

// ---------------------------------------------------------------------------
// Auswahl und Fortschritt

/// Fortschritts-Stufe 0 (sicher) bis 4 (nicht gewusst) für Balken und Auswahl.
int recallSlot(double p) {
  if (p > 0.8) return 0;
  if (p > 0.6) return 1;
  if (p > 0.4) return 2;
  if (p > 0.2) return 3;
  return 4;
}

/// Wie viele andere Fragen mindestens dazwischen liegen, bevor eine Frage
/// wiederkommt (sonst erinnert man sich nur an die eben gesehene Antwort).
const int MIN_QUESTIONS_BETWEEN = 5;

/// Nächste Frage im Übungsmodus:
/// 1. fällige Lernschritte aus dieser Sitzung ([session]: in diesem Quiz
///    beantwortete Fragen), die am längsten fällige zuerst. Lernschritte
///    (1 bzw. 10 Minuten) sind für dieselbe Sitzung gedacht; aus früheren
///    Sitzungen kämen sonst bei jedem Start dieselben Fragen zuerst;
/// 2. sonst zufällig aus der Stufe mit der geringsten Erinnerung
///    (neue Fragen zählen als nicht gewusst).
/// [recent]: zuletzt gezeigte Fragen, neueste zuletzt. Die letzten
/// [MIN_QUESTIONS_BETWEEN] kommen nicht dran, solange es andere gibt; in
/// kleinen Kapiteln wird der Abstand so weit nötig verkürzt.
String pickNextQuestion(
  List<String> candidates,
  SrsCard Function(String qid) cardFor,
  FsrsScheduler scheduler,
  int now,
  Random random, {
  List<String> recent = const [],
  Set<String> session = const {},
}) {
  assert(candidates.isNotEmpty);
  List<String> pool = candidates;
  final int keepAway = min(MIN_QUESTIONS_BETWEEN, candidates.length - 1);
  if (keepAway > 0 && recent.isNotEmpty) {
    final Set<String> blocked =
        recent.reversed.take(keepAway).toSet();
    final List<String> rest =
        candidates.where((q) => !blocked.contains(q)).toList();
    if (rest.isNotEmpty) pool = rest;
  }
  final List<String> learningDue = [
    for (final q in pool)
      if (!cardFor(q).isNew &&
          cardFor(q).phase != Phase.review &&
          cardFor(q).due <= now &&
          session.contains(q))
        q
  ]..sort((a, b) => cardFor(a).due.compareTo(cardFor(b).due));
  if (learningDue.isNotEmpty) return learningDue.first;

  int worst = -1;
  List<String> worstQuestions = [];
  for (final q in pool) {
    final SrsCard card = cardFor(q);
    // Falsch beantwortet und der Lernschritt noch nicht fällig: warten lassen
    final int slot = card.lastAnswerWrong && card.due > now
        ? 0
        : recallSlot(scheduler.retrievability(card, now));
    if (slot > worst) {
      worst = slot;
      worstQuestions = [q];
    } else if (slot == worst) {
      worstQuestions.add(q);
    }
  }
  return worstQuestions[random.nextInt(worstQuestions.length)];
}

/// Wählt aus jedem Block eine Frage, ohne die Blöcke zu verändern.
List<String> pickExamQuestions(List<dynamic> blocks, Random r) {
  return [
    for (final List<dynamic> block in blocks)
      block[r.nextInt(block.length)] as String
  ];
}

/// Wahrscheinlichkeit, eine Frage in der Prüfung richtig zu beantworten:
/// gewusst, oder nicht gewusst und richtig geraten.
double answerProbability(double recall) =>
    recall + GUESS_PROBABILITY * (1 - recall);

/// Wahrscheinlichkeit, die Prüfung zu bestehen. [blocks]: für jeden der 25
/// Blöcke die Erinnerungswerte seiner Fragen; aus jedem Block wird eine Frage
/// zufällig gezogen. Exakt per dynamischer Programmierung statt Simulation.
double examPassProbability(List<List<double>> blocks) {
  // dist[k] = Wahrscheinlichkeit für genau k richtige Antworten
  List<double> dist = [1.0];
  for (final block in blocks) {
    final double p = block.isEmpty
        ? GUESS_PROBABILITY
        : block.map(answerProbability).reduce((a, b) => a + b) / block.length;
    final List<double> next = List.filled(dist.length + 1, 0.0);
    for (int k = 0; k < dist.length; k++) {
      next[k] += dist[k] * (1 - p);
      next[k + 1] += dist[k] * p;
    }
    dist = next;
  }
  double pass = 0;
  for (int k = EXAM_PASS_COUNT; k < dist.length; k++) {
    pass += dist[k];
  }
  return pass.clamp(0.0, 1.0);
}
