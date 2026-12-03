// Bildschirmfotos für die Store-Einträge (scripts/store_screenshots.mjs).
//
// Nur aktiv mit --dart-define=SCREENSHOTS=true. Sonst ist [kScreenshotMode]
// eine Konstante false, und der Compiler lässt alles hier weg.
//
// Die Szene kommt aus der Adresse der Web-App, z. B.
//   ?scene=quiz&hid=2024/TN&qid=NG108&reveal
// Ist sie aufgebaut, schreibt die App SCREENSHOT_READY in die Konsole.
import 'dart:math';

import 'package:flutter/material.dart';

import 'mitpruefen.dart';
import 'data.dart';
import 'explanation.dart';
import 'lernziel.dart';
import 'lists.dart';
import 'question_detail.dart';
import 'question_search.dart';
import 'srs.dart';

const bool kScreenshotMode = bool.fromEnvironment('SCREENSHOTS');

final GlobalKey<NavigatorState> screenshotNavigator = GlobalKey();

Map<String, String> get _params => Uri.base.queryParameters;

/// Frage, die das Quiz zeigen soll (?qid=NG108), sonst null.
String? get screenshotQid {
  if (!kScreenshotMode) return null;
  final String? q = _params['qid'];
  return q == null ? null : '2024_$q';
}

/// Lösung und Erklärung aufdecken (?reveal).
bool get screenshotReveal => _params.containsKey('reveal');

/// Erklärung oben an den Bildschirm scrollen (?scroll=explanation).
bool get screenshotScrollToExplanation => _params['scroll'] == 'explanation';

/// Einführung zeigen und auf diese Seite springen (?intro=3), sonst null.
int? get screenshotIntroPage =>
    kScreenshotMode ? int.tryParse(_params['intro'] ?? '') : null;

/// Vor runApp: Einführung überspringen und einen Lernstand anlegen, wie ihn
/// jemand nach einigen Wochen Üben hat. Immer derselbe (fester Zufallswert).
Future<void> prepareScreenshotMode() async {
  if (!kScreenshotMode) return;
  await GlobalData.box.put('shown_intro', screenshotIntroPage == null);
  final Random rnd = Random(1750);
  final int now = timestamp();
  const int day = 24 * 60 * 60 * 1000;
  // Anteil geübter Fragen je Prüfungsteil (erster Buchstabe der Nummer)
  const Map<String, double> share = {
    'N': 0.9,
    'B': 0.8,
    'V': 0.7,
    'E': 0.55,
    'A': 0.2,
  };
  final Map<String, dynamic> entries = {};
  for (final String qid in GlobalData.questions!['questions'].keys) {
    final String part = qid.substring(5, 6);
    if (rnd.nextDouble() >= (share[part] ?? 0)) continue;
    SrsCard card = GlobalData.instance.getCard(qid);
    int t = now - (20 + rnd.nextInt(25)) * day;
    int lastGood = 0;
    final int reviews = 1 + rnd.nextInt(4);
    for (int i = 0; i < reviews; i++) {
      final Rating r = rnd.nextDouble() < 0.85 ? Rating.good : Rating.again;
      card = GlobalData.scheduler.review(card, r, t);
      if (r.passed) lastGood = t;
      t += (2 + rnd.nextInt(6)) * day;
      if (t > now) break;
    }
    entries['f/$qid'] = card.toList();
    if (lastGood > 0) entries['t/$qid'] = lastGood;
  }
  await GlobalData.box.putAll(entries);
  // ?ziel=E/N: Lernziel (Ziel/vorhanden); ?ziel=frage: Einladung zeigen;
  // sonst weder Ziel noch Einladung, wie in den bisherigen Store-Bildern
  final String? ziel = _params['ziel'];
  if (ziel != null && ziel.contains('/')) {
    final List<String> p = ziel.split('/');
    await Lernziel.save(Lernziel(p[0], p[1]));
  } else if (ziel != 'frage') {
    await postponeGoalQuestion();
  }
  for (final String qid in ['2024_NG108', '2024_AC108', '2024_BE203']) {
    GlobalData.instance.starQuestion(qid);
  }
  // ?scene=invite: Antwortprotokoll, das die Einladung zum Mitprüfen auslöst
  if (_params['scene'] == 'invite') {
    final List<String> qids =
        List<String>.from(GlobalData.questions!['questions'].keys)
            .take(60)
            .toList();
    for (int i = 0; i < qids.length; i++) {
      await GlobalData.reviewLog?.add([
        qids[i],
        now - day + i,
        (i % 15 == 0 ? Rating.again : Rating.good).value,
      ]);
    }
  }
}

/// Nach dem ersten Bild: die Seiten der Szene öffnen und Bescheid geben,
/// wenn alles steht.
void runScreenshotScene() {
  if (!kScreenshotMode) return;
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final NavigatorState nav = screenshotNavigator.currentState!;
    final String hid = _params['hid'] ?? ROOT_HID;
    switch (_params['scene'] ?? 'overview') {
      case 'overview':
        if (hid != ROOT_HID) nav.pushNamed('/overview', arguments: hid);
      case 'quiz':
        nav.pushNamed('/quiz', arguments: hid);
      case 'exam':
        nav.pushNamed('/exam_overview');
      case 'about':
        nav.pushNamed('/about');
      case 'lernziel':
        nav.push(MaterialPageRoute(builder: (_) => const LernzielPage()));
      case 'starred':
        // ?open=AC108: diese Frage samt Erklärung aufgeklappt
        nav.pushNamed('/starred',
            arguments:
                _params['open'] == null ? null : '2024_${_params['open']}');
      case 'aid':
        // ?source=AC108/1: zweite Quelle der Erklärung zu AC108
        final List<String> s = (_params['source'] ?? 'AC108/1').split('/');
        final Map q = Map.of(GlobalData.explanations['2024_${s[0]}']['quellen']
            [int.parse(s[1])]);
        // ?width=1: ganze Seitenbreite statt des Ausschnitts
        if (_params['width'] != null) q['w'] = double.parse(_params['width']!);
        nav.pushNamed('/aid', arguments: aidTargetForSource(q));
      case 'detail':
        nav.push(MaterialPageRoute(
            builder: (_) => QuestionDetailPage(qid: screenshotQid!)));
      case 'search':
        nav.push(MaterialPageRoute(
            builder: (_) =>
                QuestionSearchPage(initialQuery: _params['q'] ?? '')));
      case 'mitpruefen':
        nav.push(
            MaterialPageRoute(builder: (_) => const CheckExplanationsPage()));
      case 'mitpruefen_thema':
        // ?topic=2024/TA/6/0: ein Thema mit dem Stand seiner Erklärungen
        final String topic = _params['topic'] ?? '2024/TA/6/0';
        nav.push(MaterialPageRoute(
            builder: (_) => TopicPage(
                title: GlobalData.questions!['headings'][topic],
                qids: [
                  for (final q in GlobalData.questions!['questions_for_hid']
                      [topic])
                    q as String
                ],
                hid: topic)));
      case 'mitpruefen_frage':
        // ?qid=AH203&reveal: Frage im Prüfmodus, gleich richtig beantwortet
        nav.push(MaterialPageRoute(
            builder: (_) => ReviewFlowPage(
                queue: [screenshotQid ?? '2024_AH203'],
                title: 'Erklärungen prüfen',
                screenshotAnswer: screenshotReveal ? 0 : null)));
      case 'list':
        openList(nav.context, _params['slug'] ?? 'q-gruppen',
            row: _params['row']);
    }
    await Future.delayed(const Duration(milliseconds: 2500));
    // ignore: avoid_print
    print('SCREENSHOT_READY');
  });
}
