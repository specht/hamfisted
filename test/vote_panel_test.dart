import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Hamfisted/crowd.dart';
import 'package:Hamfisted/my_votes.dart';
import 'package:Hamfisted/vote_panel.dart';

class MemoryStore implements DeviceStore {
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

class MemoryContactStore implements ContactStore {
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

/// Nachgebautes Backend mit denselben Regeln wie backend/src/ruby/main.rb.
class FakeServer {
  String hash = 'abc';
  final Map<String, Map<String, String>> votes = {}; // device -> {vote, reason}
  int devices = 0;
  final Set<String> validDevices = {};
  final List<String> log = [];
  Map<String, dynamic>? contact;
  final Map<String, bool> answered = {};

  /// Erklärung seit der Stimme überarbeitet (für „Deine Stimmen“).
  bool stale = false;

  Map<String, dynamic> stateFor(String device) {
    final mine = votes[device];
    return {
      'hash': hash,
      'counts': {
        'ok': votes.values.where((v) => v['vote'] == 'ok').length,
        'falsch': votes.values.where((v) => v['vote'] == 'falsch').length,
      },
      'mine': mine,
    };
  }

  http.Response json(Object o, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(o)), status,
          headers: {'content-type': 'application/json'});

  MockClient get client => MockClient((request) async {
        log.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/device') {
          final id = 'device-${devices++}';
          validDevices.add(id);
          return json({'device_id': id, 'token': 'token-$id'});
        }
        final device = request.headers['X-Device-Id'] ?? '';
        if (!validDevices.contains(device) ||
            request.headers['X-Device-Token'] != 'token-$device') {
          return json({'error': 'geraet_unbekannt'}, 401);
        }
        if (request.url.path == '/api/device/votes') {
          final mine = votes[device];
          return json({
            'votes': [
              if (mine != null)
                {...mine, 'qid': '2024_AB101', 'ts': 1, 'current': !stale},
            ],
          });
        }
        if (request.url.path == '/api/device/contact') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final String email = body['email'] ?? '';
          if (email.isNotEmpty && !CONTACT_EMAIL_RE.hasMatch(email)) {
            return json({'error': 'email_ungueltig'}, 400);
          }
          contact = body;
          return json(body);
        }
        if (request.method == 'PUT') {
          final body = jsonDecode(request.body);
          if (body['hash'] != hash) {
            return json({'error': 'erklaerung_geaendert'}, 409);
          }
          if (body['vote'] == 'falsch' &&
              (body['reason'] as String).length < REASON_MIN) {
            return json({'error': 'begruendung_fehlt'}, 400);
          }
          votes[device] = {'vote': body['vote'], 'reason': body['reason']};
          answered[device] = body['answered'] == true;
        } else if (request.method == 'DELETE') {
          votes.remove(device);
        }
        return json(stateFor(device));
      });
}

void main() {
  Future<void> pump(WidgetTester tester, CrowdClient client,
      {String hash = 'abc', ContactStore? contacts, bool confirm = true}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: VotePanel(
              qid: '2024_AB101',
              hash: hash,
              client: client,
              confirm: confirm,
              contactStore: contacts ?? MemoryContactStore()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('abstimmen, Ergebnis sehen, ändern mit Begründung',
      (tester) async {
    final server = FakeServer();
    final store = MemoryStore();
    final client = CrowdClient(server.client, store, base: 'http://test');
    await pump(tester, client);

    // Gerät wurde angemeldet
    expect(store.deviceId, 'device-0');
    expect(find.textContaining('Bisher'), findsNothing);

    await tester.tap(find.text('Ja, stimmt'));
    await tester.pumpAndSettle();
    expect(
        find.text('Deine Stimme: stimmt', findRichText: true), findsOneWidget);
    // Zwischenstände werden nicht gezeigt
    expect(find.textContaining('Bisher'), findsNothing);

    await tester.tap(find.text('Ändern'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nein, Fehler gefunden'));
    await tester.pumpAndSettle();
    // Begründung im Kasten, kein Dialog: die Erklärung bleibt scrollbar
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Was ist falsch?'), findsOneWidget);
    // Senden erst mit ausreichender Begründung
    final send = find.widgetWithText(FilledButton, 'Senden');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'kurz');
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(
        find.byType(TextField), 'Der Strom ist 2 A, nicht 0,5 A.');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(server.votes['device-0'],
        {'vote': 'falsch', 'reason': 'Der Strom ist 2 A, nicht 0,5 A.'});
    // ohne vorherige Antwort abgestimmt: wird so vermerkt
    expect(server.answered['device-0'], isFalse);
    expect(
        find.text(
            'Deine Stimme: fehlerhaft – „Der Strom ist 2 A, nicht 0,5 A.“',
            findRichText: true),
        findsOneWidget);

    await tester.tap(find.text('Zurücknehmen'));
    await tester.pumpAndSettle();
    expect(server.votes, isEmpty);
    expect(find.text('Ja, stimmt'), findsOneWidget);
  });

  testWidgets('nach der Stimme freiwillig Name und E-Mail angeben',
      (tester) async {
    final server = FakeServer();
    final contacts = MemoryContactStore();
    final client =
        CrowdClient(server.client, MemoryStore(), base: 'http://test');
    await pump(tester, client, contacts: contacts);

    // vor der Stimme kein Angebot
    expect(find.textContaining('freiwillig'), findsNothing);
    await tester.tap(find.text('Ja, stimmt'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.text('Name, Rufzeichen oder E-Mail angeben (freiwillig)'));
    await tester.pumpAndSettle();

    final save = find.widgetWithText(FilledButton, 'Speichern');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    // Nennung nur mit Namen möglich
    expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile))
            .onChanged,
        isNull);

    await tester.enterText(
        find.widgetWithText(TextField, 'E-Mail-Adresse'), 'anna@');
    await tester.pump();
    expect(
        find.text('Bitte eine gültige E-Mail-Adresse angeben'), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(
        find.widgetWithText(TextField, 'E-Mail-Adresse'), 'anna@example.org');
    await tester.enterText(
        find.widgetWithText(TextField, 'Name und/oder Rufzeichen'),
        'Anna DO1XYZ');
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(server.contact,
        {'name': 'Anna DO1XYZ', 'email': 'anna@example.org', 'credit': true});
    expect(contacts.contact.email, 'anna@example.org');
    expect(find.text('Anna DO1XYZ · anna@example.org · darf genannt werden'),
        findsOneWidget);

    // Löschen entfernt alles
    await tester.tap(find.text('Ändern').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(server.contact, {'name': '', 'email': '', 'credit': false});
    expect(contacts.contact.isEmpty, isTrue);
    expect(find.text('Name, Rufzeichen oder E-Mail angeben (freiwillig)'),
        findsOneWidget);
  });

  testWidgets('Übersicht „Deine Stimmen“ nach dem Abstimmen', (tester) async {
    final server = FakeServer();
    final client =
        CrowdClient(server.client, MemoryStore(), base: 'http://test');
    final contacts = MemoryContactStore();
    await pump(tester, client, contacts: contacts);
    expect(contacts.hasVoted, isFalse);
    expect(find.text('Alle deine Stimmen'), findsNothing);

    await tester.tap(find.text('Nein, Fehler gefunden'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Die Einheit stimmt nicht.');
    await tester.pump();
    await tester.tap(find.text('Senden'));
    await tester.pumpAndSettle();
    // App merkt sich, dass es Stimmen gibt (Menüeintrag)
    expect(contacts.hasVoted, isTrue);

    await tester.tap(find.text('Alle deine Stimmen'));
    await tester.pumpAndSettle();
    expect(find.byType(MyVotesPage), findsOneWidget);
    expect(
        find.text('Du hast gesagt: fehlerhaft – „Die Einheit stimmt nicht.“'),
        findsOneWidget);
    expect(find.textContaining('Überarbeitet'), findsNothing);
  });

  testWidgets('Deine Stimmen: überarbeitete Erklärungen zuerst',
      (tester) async {
    final server = FakeServer()..stale = true;
    final client =
        CrowdClient(server.client, MemoryStore(), base: 'http://test');
    await pump(tester, client);
    await tester.tap(find.text('Ja, stimmt'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(home: MyVotesPage(client: client)));
    await tester.pumpAndSettle();
    expect(
        find.text('Überarbeitet – bitte noch einmal prüfen'), findsOneWidget);
    expect(find.text('Du hast gesagt: stimmt'), findsOneWidget);
  });

  testWidgets('andere Fassung auf dem Server: keine Abstimmung',
      (tester) async {
    final server = FakeServer()..hash = 'neu';
    final client =
        CrowdClient(server.client, MemoryStore(), base: 'http://test');
    await pump(tester, client, hash: 'alt');
    expect(find.text('Ja, stimmt'), findsNothing);
    expect(find.textContaining('überarbeitet'), findsOneWidget);
    expect(find.text('Fehler anders melden'), findsOneWidget);
  });

  testWidgets('Gerät dem Server unbekannt: wird neu angemeldet',
      (tester) async {
    final server = FakeServer();
    final store = MemoryStore()
      ..deviceId = 'alt'
      ..deviceToken = 'token-alt';
    final client = CrowdClient(server.client, store, base: 'http://test');
    await pump(tester, client);
    expect(store.deviceId, 'device-0');
    expect(find.text('Ja, stimmt'), findsOneWidget);
  });

  testWidgets('Server nicht erreichbar: Abstimmung ausgeblendet',
      (tester) async {
    final client = CrowdClient(
        MockClient((_) async => throw http.ClientException('offline')),
        MemoryStore(),
        base: 'http://test');
    await pump(tester, client);
    expect(find.text('Stimmt diese Erklärung?'), findsNothing);
    expect(find.textContaining('nicht möglich'), findsNothing);
  });

  testWidgets('beim Lernen nur „Fehler gefunden?“, Meldung mit Begründung',
      (tester) async {
    final server = FakeServer();
    final client = CrowdClient(server.client, MemoryStore(), base: 'http://test');
    await pump(tester, client, confirm: false);
    expect(find.text('Stimmt diese Erklärung?'), findsNothing);
    expect(find.text('Ja, stimmt'), findsNothing);
    await tester.tap(find.text('Fehler gefunden?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Die Formel stimmt nicht.');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Senden'));
    await tester.pumpAndSettle();
    expect(server.votes.values.single['vote'], 'falsch');
    expect(find.textContaining('fehlerhaft', findRichText: true), findsOneWidget);
    expect(find.text('Fehler gefunden?'), findsNothing);
  });

  testWidgets('beim Lernen ohne Gerät: kein Kontakt zum Server bis zur Meldung',
      (tester) async {
    int requests = 0;
    final server = FakeServer();
    final client = CrowdClient(
        MockClient((r) {
          requests++;
          return server.client.send(r).then(http.Response.fromStream);
        }),
        MemoryStore(),
        base: 'http://test');
    await pump(tester, client, confirm: false);
    expect(find.text('Fehler gefunden?'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets('beim Lernen ohne Server: Fehler per E-Mail melden',
      (tester) async {
    final client = CrowdClient(
        MockClient((_) async => throw http.ClientException('offline')),
        MemoryStore(),
        base: 'http://test');
    await pump(tester, client, confirm: false);
    expect(find.text('Fehler gefunden?'), findsOneWidget);
    expect(find.textContaining('nicht möglich'), findsNothing);
  });
}
