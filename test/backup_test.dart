import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/backup.dart';
import 'package:Hamfisted/srs.dart';

void main() {
  const int t0 = 1700000000000;
  final scheduler = FsrsScheduler();
  List<dynamic> card(int at) =>
      scheduler.review(const SrsCard(), Rating.good, at).toList();

  Map<String, dynamic> roundTrip(Map<String, dynamic> m) =>
      jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

  Map<String, dynamic> backupOf(Map<String, dynamic> settings,
          {List<String> starred = const [], List<dynamic> reviews = const []}) =>
      roundTrip(buildBackup(
        settings: settings,
        starred: {for (final q in starred) q: true},
        reviews: reviews,
        now: DateTime.utc(2026, 12, 2),
      ));

  test('Sicherung enthält Kennung, Format und alle Daten', () {
    final b = backupOf({'f/2024_AA101': card(t0), 'shown_intro': true},
        starred: ['2024_AA101'], reviews: [['2024_AA101', t0, 3]]);
    expect(b['app'], 'hamfisted');
    expect(b['format'], 1);
    expect(b['settings']['shown_intro'], true);
    expect(b['starred'], ['2024_AA101']);
    expect(b['reviews'], [['2024_AA101', t0, 3]]);
    // Lernstand übersteht JSON unverändert
    expect(SrsCard.fromList(b['settings']['f/2024_AA101']).toList(), card(t0));
  });

  test('auf leeres Gerät wird alles übernommen', () {
    final b = backupOf({'f/q1': card(t0), 't/q1': t0, 'shown_intro': true},
        starred: ['q1'], reviews: [['q1', t0, 3]]);
    final m = mergeBackup(b, settings: {}, starred: {}, reviews: []);
    expect(m.questionsTaken, 1);
    expect(m.settingsPut.keys, containsAll(['f/q1', 't/q1', 'shown_intro']));
    expect(m.starredAdd, ['q1']);
    expect(m.reviewsAdd, [['q1', t0, 3]]);
    expect(m.settingsDelete, isEmpty);
  });

  test('pro Frage gewinnt der neuere Stand', () {
    final b = backupOf({
      'f/alt': card(t0),
      'f/neu': card(t0 + 1000),
    });
    final m = mergeBackup(b,
        settings: {'f/alt': card(t0 + 5000), 'f/neu': card(t0)},
        starred: {},
        reviews: []);
    expect(m.questionsTaken, 1);
    expect(m.questionsKept, 1);
    expect(m.settingsPut.keys, ['f/neu']);
  });

  test('alter SM-2-Stand in der Datei ersetzt auch das f/ auf dem Gerät', () {
    final b = backupOf({'t/q': t0 + 9000, 'r/q': 2, 'i/q': 6, 'e/q': 2.6});
    final m = mergeBackup(b,
        settings: {'f/q': card(t0), 't/q': t0}, starred: {}, reviews: []);
    expect(m.questionsTaken, 1);
    expect(m.settingsPut['t/q'], t0 + 9000);
    expect(m.settingsDelete, ['f/q']);
  });

  test('sonstige Einstellungen werden nicht überschrieben', () {
    final b = backupOf({'shown_intro': false});
    final m = mergeBackup(b,
        settings: {'shown_intro': true}, starred: {}, reviews: []);
    expect(m.settingsPut, isEmpty);
  });

  test('Protokoll und Merkliste ohne Doppelte', () {
    final b = backupOf({},
        starred: ['a', 'b'], reviews: [['a', t0, 3], ['b', t0, 1]]);
    final m = mergeBackup(b,
        settings: {}, starred: {'a'}, reviews: [['a', t0, 3]]);
    expect(m.starredAdd, ['b']);
    expect(m.reviewsAdd, [['b', t0, 1]]);
  });

  test('fremde oder zu neue Dateien werden abgelehnt', () {
    expect(() => mergeBackup({'foo': 1}, settings: {}, starred: {}, reviews: []),
        throwsFormatException);
    expect(() => mergeBackup([1, 2], settings: {}, starred: {}, reviews: []),
        throwsFormatException);
    expect(
        () => mergeBackup({'app': 'hamfisted', 'format': 99},
            settings: {}, starred: {}, reviews: []),
        throwsA(isA<FormatException>().having(
            (e) => e.message, 'message', contains('neueren Version'))));
    expect(
        () => mergeBackup({'app': 'hamfisted', 'format': 1, 'settings': []},
            settings: {}, starred: {}, reviews: []),
        throwsFormatException);
  });
}
