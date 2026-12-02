// Abstimmung über Erklärungen: stimmt sie oder nicht? (Backend: backend/)
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Adresse des Backends. Die Web-App fragt beim eigenen Server, die Apps beim
/// Produktionsserver; für Tests: --dart-define=HAMFISTED_API=http://…:8040
String apiBase() {
  const String defined = String.fromEnvironment('HAMFISTED_API');
  if (defined.isNotEmpty) return defined;
  if (kIsWeb) return Uri.base.origin;
  return 'https://hamfisted.nhcham.org';
}

enum Vote { ok, falsch }

/// Mindest- und Höchstlänge der Begründung (wie im Backend).
const int REASON_MIN = 10;
const int REASON_MAX = 2000;

class VoteState {
  final String hash;
  final int ok;
  final int falsch;
  final Vote? mine;
  final String? myReason;

  const VoteState({
    required this.hash,
    required this.ok,
    required this.falsch,
    this.mine,
    this.myReason,
  });

  factory VoteState.fromJson(Map<String, dynamic> j) {
    final Map<String, dynamic> counts = j['counts'] ?? {};
    final Map<String, dynamic>? mine = j['mine'];
    return VoteState(
      hash: j['hash'] as String,
      ok: (counts['ok'] ?? 0) as int,
      falsch: (counts['falsch'] ?? 0) as int,
      mine: mine == null ? null : Vote.values.byName(mine['vote'] as String),
      myReason: mine?['reason'] as String?,
    );
  }
}

class CrowdException implements Exception {
  final String code;
  const CrowdException(this.code);

  /// Meldung für die Anzeige.
  String get message => switch (code) {
        'erklaerung_geaendert' =>
          'Diese Erklärung wurde inzwischen überarbeitet. Abstimmen geht '
              'wieder, sobald die App aktualisiert ist.',
        'zu_viele_anfragen' => 'Zu viele Anfragen. Bitte später noch einmal.',
        'begruendung_fehlt' =>
          'Bitte kurz begründen, was falsch ist (mindestens $REASON_MIN Zeichen).',
        'keine_erklaerung' =>
          'Zu dieser Erklärung kann (noch) nicht abgestimmt werden.',
        _ => 'Abstimmen ist gerade nicht möglich. Bitte später noch einmal.',
      };

  @override
  String toString() => 'CrowdException($code)';
}

/// Speichert die anonyme Geräte-ID (z. B. in Hive).
abstract class DeviceStore {
  String? get deviceId;
  String? get deviceToken;
  Future<void> save(String id, String token);
  Future<void> clear();
}

class CrowdClient {
  final http.Client client;
  final DeviceStore store;
  final String base;

  CrowdClient(this.client, this.store, {String? base})
      : base = base ?? apiBase();

  Uri _uri(String path) => Uri.parse('$base$path');

  Future<Map<String, dynamic>> _decode(http.Response r) async {
    Map<String, dynamic> body = {};
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (r.statusCode != 200) {
      throw CrowdException((body['error'] ?? 'http_${r.statusCode}') as String);
    }
    return body;
  }

  Future<Map<String, String>> _headers() async {
    if (store.deviceId == null || store.deviceToken == null) {
      final r = await client
          .post(_uri('/api/device'))
          .timeout(const Duration(seconds: 10));
      final body = await _decode(r);
      await store.save(body['device_id'] as String, body['token'] as String);
    }
    return {
      'X-Device-Id': store.deviceId!,
      'X-Device-Token': store.deviceToken!,
      'Content-Type': 'application/json',
    };
  }

  /// Führt [request] aus; ist das Gerät dem Server unbekannt (z. B. nach
  /// einem Zurücksetzen der Datenbank), wird es einmal neu angemeldet.
  Future<VoteState> _withDevice(
      Future<http.Response> Function(Map<String, String> headers) request) async {
    try {
      final r = await request(await _headers())
          .timeout(const Duration(seconds: 10));
      return VoteState.fromJson(await _decode(r));
    } on CrowdException catch (e) {
      if (e.code != 'geraet_unbekannt') rethrow;
      await store.clear();
      final r = await request(await _headers())
          .timeout(const Duration(seconds: 10));
      return VoteState.fromJson(await _decode(r));
    }
  }

  Future<VoteState> state(String qid) =>
      _withDevice((h) => client.get(_uri('/api/explanation/$qid'), headers: h));

  Future<VoteState> vote(String qid, String hash, Vote vote, String reason) =>
      _withDevice((h) => client.put(
            _uri('/api/explanation/$qid/vote'),
            headers: h,
            body: jsonEncode(
                {'hash': hash, 'vote': vote.name, 'reason': reason.trim()}),
          ));

  Future<VoteState> withdraw(String qid) => _withDevice(
      (h) => client.delete(_uri('/api/explanation/$qid/vote'), headers: h));
}
