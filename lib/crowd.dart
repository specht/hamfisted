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

/// Eine eigene Stimme, für die Übersicht „Deine Stimmen“.
class MyVote {
  final String qid;
  final Vote vote;
  final String reason;

  /// Zeitpunkt der letzten Änderung (Unix-Sekunden).
  final int ts;

  /// false: Die Erklärung wurde seitdem überarbeitet, die Stimme zählt für
  /// die neue Fassung nicht.
  final bool current;

  const MyVote(
      {required this.qid,
      required this.vote,
      this.reason = '',
      this.ts = 0,
      this.current = true});

  factory MyVote.fromJson(Map<String, dynamic> j) => MyVote(
        qid: j['qid'] as String,
        vote: Vote.values.byName(j['vote'] as String),
        reason: (j['reason'] ?? '') as String,
        ts: (j['ts'] ?? 0) as int,
        current: j['current'] != false,
      );
}

/// Freiwillige Kontaktangaben eines Geräts (für Rückfragen und, mit
/// Einverständnis, eine Nennung in der App).
class Contact {
  final String name;
  final String email;

  /// Darf in der App namentlich gedankt werden (nur mit Namen).
  final bool credit;

  const Contact({this.name = '', this.email = '', this.credit = false});

  bool get isEmpty => name.isEmpty && email.isEmpty;

  factory Contact.fromJson(Map<String, dynamic> j) => Contact(
        name: (j['name'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        credit: j['credit'] == true,
      );

  Map<String, dynamic> toJson() =>
      {'name': name, 'email': email, 'credit': credit && name.isNotEmpty};
}

/// Längen und Format wie im Backend.
const int CONTACT_NAME_MAX = 80;
const int CONTACT_EMAIL_MAX = 200;
final RegExp CONTACT_EMAIL_RE = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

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
        'email_ungueltig' => 'Bitte eine gültige E-Mail-Adresse angeben.',
        'name_zu_lang' => 'Der Name ist zu lang.',
        'keine_erklaerung' =>
          'Zu dieser Erklärung kann (noch) nicht abgestimmt werden.',
        _ => 'Abstimmen ist gerade nicht möglich. Bitte später noch einmal.',
      };

  @override
  String toString() => 'CrowdException($code)';
}

/// Ob [message] eine Eingabe betrifft, die man selbst korrigieren kann. Nur
/// das wird rot angezeigt; Server oder Netz nicht erreichbar bleibt ruhig grau.
bool isInputProblem(String message) =>
    const ['begruendung_fehlt', 'email_ungueltig', 'name_zu_lang']
        .any((c) => CrowdException(c).message == message);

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

  /// Ob dieses Gerät schon beim Server angemeldet ist (erst beim ersten
  /// Abstimmen, Melden oder in „Erklärungen prüfen“).
  bool get hasDevice => store.deviceId != null && store.deviceToken != null;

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
  Future<Map<String, dynamic>> _withDevice(
      Future<http.Response> Function(Map<String, String> headers)
          request) async {
    try {
      final r =
          await request(await _headers()).timeout(const Duration(seconds: 10));
      return await _decode(r);
    } on CrowdException catch (e) {
      if (e.code != 'geraet_unbekannt') rethrow;
      await store.clear();
      final r =
          await request(await _headers()).timeout(const Duration(seconds: 10));
      return await _decode(r);
    }
  }

  Future<VoteState> state(String qid) async =>
      VoteState.fromJson(await _withDevice(
          (h) => client.get(_uri('/api/explanation/$qid'), headers: h)));

  /// [answered]: Frage war beim Abstimmen schon richtig beantwortet.
  Future<VoteState> vote(String qid, String hash, Vote vote, String reason,
          {bool answered = false}) async =>
      VoteState.fromJson(await _withDevice((h) => client.put(
            _uri('/api/explanation/$qid/vote'),
            headers: h,
            body: jsonEncode({
              'hash': hash,
              'vote': vote.name,
              'reason': reason.trim(),
              'answered': answered,
            }),
          )));

  Future<VoteState> withdraw(String qid) async =>
      VoteState.fromJson(await _withDevice((h) =>
          client.delete(_uri('/api/explanation/$qid/vote'), headers: h)));

  /// Stand aller Erklärungen mit Stimmen zur aktuellen Fassung: je Frage
  /// gültige „stimmt“ (Annahmeregel des Servers) und Einwände.
  Future<Map<String, ({int ok, int falsch})>> summary() async {
    final Map<String, dynamic> j = await _withDevice((h) =>
        client.get(_uri('/api/explanations/summary'), headers: h));
    return {
      for (final MapEntry(:key, :value)
          in ((j['summary'] ?? const {}) as Map).entries)
        key as String: (
          ok: ((value as Map)['ok'] ?? 0) as int,
          falsch: (value['falsch'] ?? 0) as int,
        )
    };
  }

  /// Speichert Name und E-Mail für dieses Gerät; leere Angaben löschen sie.
  /// Alle Stimmen dieses Geräts, neueste zuerst.
  Future<List<MyVote>> myVotes() async {
    final Map<String, dynamic> j = await _withDevice(
        (h) => client.get(_uri('/api/device/votes'), headers: h));
    return [
      for (final v in (j['votes'] ?? const []) as List)
        MyVote.fromJson(v as Map<String, dynamic>)
    ];
  }

  Future<Contact> saveContact(Contact contact) async =>
      Contact.fromJson(await _withDevice((h) => client.put(
            _uri('/api/device/contact'),
            headers: h,
            body: jsonEncode(contact.toJson()),
          )));
}
