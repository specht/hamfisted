import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Hamfisted/crowd.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/explanation.dart';
import 'package:Hamfisted/question_detail.dart';

import 'vote_panel_test.dart' show MemoryContactStore;

/// Ersatz für die Hive-Box mit dem Lernstand.
class _FakeBox {
  final Map<String, dynamic> data;
  _FakeBox(this.data);
  dynamic get(String key, {dynamic defaultValue}) => data[key] ?? defaultValue;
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

void main() {
  const qid = '2024_AC108';
  GlobalData.questions =
      jsonDecode(File('data/questions.json').readAsStringSync());
  GlobalData.explanations =
      jsonDecode(File('data/explanations.json').readAsStringSync());
  final offline = CrowdClient(
      MockClient((_) async => throw http.ClientException('offline')),
      _MemoryDeviceStore(),
      base: 'http://test');

  tearDown(() => GlobalData.box = null);

  test('richtig beantwortet heißt: t/ gesetzt', () {
    GlobalData.box = _FakeBox({});
    expect(GlobalData.instance.answeredCorrectlyBefore(qid), isFalse);
    GlobalData.box = _FakeBox({'t/$qid': 1700000000000});
    expect(GlobalData.instance.answeredCorrectlyBefore(qid), isTrue);
    GlobalData.box = null;
    expect(GlobalData.instance.answeredCorrectlyBefore(qid), isFalse);
  });

  for (final (stand, erwartet) in [
    (<String, dynamic>{}, false),
    ({'t/$qid': 1700000000000}, true),
  ]) {
    testWidgets('Nachlesen: answered = $erwartet', (tester) async {
      GlobalData.box = _FakeBox(stand);
      await tester.pumpWidget(MaterialApp(
          home: QuestionDetailPage(
              qid: qid, client: offline, contactStore: MemoryContactStore())));
      await tester.pump();
      final card = tester.widget<ExplanationCard>(find.byType(ExplanationCard));
      expect(card.answered, erwartet);
    });
  }
}
