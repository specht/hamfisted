import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_math_fork/tex.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Hamfisted/crowd.dart';
import 'package:Hamfisted/vote_panel.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/explanation.dart';

final RegExp mathRe = RegExp(r'\$\$(.+?)\$\$|\$(.+?)\$');

Map<String, dynamic> loadExplanations() =>
    jsonDecode(File('data/explanations.json').readAsStringSync());

void main() {
  final explanations = loadExplanations();

  test('es gibt Erklärungen', () {
    expect(explanations, isNotEmpty);
  });

  test('alle Formeln lassen sich mit flutter_math_fork parsen', () {
    final failures = <String>[];
    explanations.forEach((qid, e) {
      for (final m in mathRe.allMatches(e['md'])) {
        final tex = m[1] ?? m[2]!;
        try {
          TexParser(tex, const TexParserSettings()).parse();
        } catch (err) {
          failures.add('$qid: $tex\n  $err');
        }
      }
    });
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  test('Parser erkennt fehlerhafte Formeln (Gegenprobe)', () {
    expect(() => TexParser(r'\frac{1}{', const TexParserSettings()).parse(),
        throwsA(anything));
    expect(() => TexParser(r'\unbekannt', const TexParserSettings()).parse(),
        throwsA(anything));
  });

  test('keine Verweise auf Antwortbuchstaben (Antworten werden gemischt)', () {
    final re = RegExp(r'\b(Antwort|Option) [A-D]\b');
    explanations.forEach((qid, e) {
      expect(re.hasMatch(e['md']), isFalse, reason: qid);
    });
  });

  test('Status wird richtig abgeleitet', () {
    expect(explanationState({'status': 'geprueft', 'rechnung_geprueft': false}),
        ExplanationState.checked);
    expect(
        explanationState({
          'status': 'bestaetigt',
          'bestaetigt_stimmen': 12,
          'rechnung_geprueft': true
        }),
        ExplanationState.confirmed);
    expect(explanationState({'status': 'entwurf', 'rechnung_geprueft': true}),
        ExplanationState.calculationChecked);
    expect(explanationState({'status': 'entwurf', 'rechnung_geprueft': false}),
        ExplanationState.draft);
  });

  testWidgets('Statuszeile: geprüft ohne Namen, bestätigt ohne Zusatz',
      (tester) async {
    Future<void> chip(Map<String, dynamic> e) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ExplanationStatusChip(e))));
    await chip({'status': 'geprueft', 'geprueft_von': []});
    expect(find.text('Geprüft'), findsOneWidget);
    await chip({'status': 'geprueft', 'geprueft_von': ['A', 'B']});
    expect(find.text('Geprüft von A, B'), findsOneWidget);
    await chip({'status': 'bestaetigt', 'bestaetigt_stimmen': 12});
    expect(find.text('Von 12 Lernenden bestätigt'), findsOneWidget);
  });

  final offline = CrowdClient(
      MockClient((_) async => throw http.ClientException('offline')),
      _MemoryDeviceStore(),
      base: 'http://test');

  testWidgets('jede Erklärung lässt sich aufgeklappt rendern', (tester) async {
    // Handybreite: breite Tabellen oder Formeln dürfen nicht überlaufen
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    GlobalData.explanations = explanations;
    for (final qid in explanations.keys) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExplanationCard(
              qid: qid,
              expanded: true,
              onExpansionChanged: (_) {},
              voteClient: offline,
              contactStore: _MemoryContactStore(),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: qid);
      // Abstimmen auch ohne vorherige Antwort (die Erklärung verrät sie)
      expect(find.byType(VotePanel), findsOneWidget, reason: qid);
      // Server nicht erreichbar: Abstimmung ausgeblendet, keine Fehlermeldung
      expect(find.text('Stimmt diese Erklärung?'), findsNothing, reason: qid);
    }
  });

  test('Quellen sind strukturiert und Sprungziele gültig', () {
    explanations.forEach((qid, e) {
      for (final q in e['quellen']) {
        expect(q, isA<Map>(), reason: qid);
        expect(q['text'], isNotEmpty, reason: qid);
        if (q['hilfsmittel_bild'] != null) {
          final int bild = q['hilfsmittel_bild'];
          expect(File('assets/hilfsmittel-$bild-300.jpg').existsSync(), isTrue,
              reason: '$qid: $q');
        }
      }
    });
  });

  testWidgets('zugeklappt ist nur die Kopfzeile sichtbar', (tester) async {
    GlobalData.explanations = explanations;
    final qid = explanations.keys.first;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ExplanationCard(
            qid: qid, expanded: false, onExpansionChanged: (_) {}),
      ),
    ));
    expect(find.text('Erklärung anzeigen'), findsOneWidget);
    expect(find.text('Erklärung falsch?'), findsNothing);
  });
}

class _MemoryContactStore implements ContactStore {
  @override
  Contact contact = const Contact();

  @override
  Future<void> save(Contact c) async => contact = c;

  @override
  bool hasVoted = false;

  @override
  Future<void> rememberVoted() async => hasVoted = true;

  @override
  Future<void> forgetVoted() async => hasVoted = false;
}

class _MemoryDeviceStore implements DeviceStore {
  @override
  String? deviceId;
  @override
  String? deviceToken;

  @override
  Future<void> save(String id, String token) async {
    deviceId = id;
    deviceToken = token;
  }

  @override
  Future<void> clear() async {
    deviceId = null;
    deviceToken = null;
  }
}
