// Sicherung des Lernstands als JSON-Datei (Export/Import), ohne Abhängigkeit
// von Hive, damit das Zusammenführen testbar ist.

const String BACKUP_APP = 'hamfisted';
const int BACKUP_FORMAT = 1;

/// Hive-Schlüssel, die zum Lernstand einer Frage gehören (siehe data.dart).
const List<String> PROGRESS_PREFIXES = ['f/', 't/', 'r/', 'i/', 'e/'];

String? progressQid(String key) {
  for (final p in PROGRESS_PREFIXES) {
    if (key.startsWith(p)) return key.substring(p.length);
  }
  return null;
}

Map<String, dynamic> buildBackup({
  required Map<dynamic, dynamic> settings,
  required Map<dynamic, dynamic> starred,
  required Iterable<dynamic> reviews,
  required DateTime now,
}) {
  return {
    'app': BACKUP_APP,
    'format': BACKUP_FORMAT,
    'exportiert': now.toUtc().toIso8601String(),
    'settings': {for (final e in settings.entries) e.key.toString(): e.value},
    'starred': [
      for (final e in starred.entries)
        if (e.value == true) e.key.toString()
    ],
    'reviews': reviews.toList(),
  };
}

/// Was beim Import geschrieben werden soll.
class BackupMerge {
  final Map<String, dynamic> settingsPut = {};
  final List<String> settingsDelete = [];
  final List<String> starredAdd = [];
  final List<List<dynamic>> reviewsAdd = [];

  /// Fragen, deren Lernstand aus der Datei übernommen wurde.
  int questionsTaken = 0;

  /// Fragen, bei denen der Stand auf diesem Gerät neuer war.
  int questionsKept = 0;
}

/// Zeitpunkt der letzten Antwort auf eine Frage nach den gespeicherten
/// Schlüsseln (f/: Liste mit lastReview an Stelle 2; t/: ms).
int lastActivity(Map<String, dynamic> keysOfQuestion, String qid) {
  int last = 0;
  final dynamic f = keysOfQuestion['f/$qid'];
  if (f is List && f.length > 2 && f[2] is int) last = f[2] as int;
  final dynamic t = keysOfQuestion['t/$qid'];
  if (t is int && t > last) last = t;
  return last;
}

Map<String, Map<String, dynamic>> _byQuestion(Map<String, dynamic> settings) {
  final Map<String, Map<String, dynamic>> result = {};
  for (final e in settings.entries) {
    final String? qid = progressQid(e.key);
    if (qid != null) (result[qid] ??= {})[e.key] = e.value;
  }
  return result;
}

/// Führt eine Sicherung mit dem Stand auf dem Gerät zusammen, ohne etwas zu
/// verlieren: pro Frage gewinnt der neuere Lernstand, markierte Fragen und
/// Antwortprotokoll werden vereinigt, sonstige Einstellungen nur ergänzt.
/// Wirft [FormatException], wenn die Datei keine Sicherung dieser App ist.
BackupMerge mergeBackup(
  dynamic backup, {
  required Map<String, dynamic> settings,
  required Set<String> starred,
  required Iterable<dynamic> reviews,
}) {
  if (backup is! Map || backup['app'] != BACKUP_APP) {
    throw const FormatException('Die Datei ist keine Hamfisted-Sicherung.');
  }
  final dynamic format = backup['format'];
  if (format is! int || format > BACKUP_FORMAT) {
    throw const FormatException(
        'Die Sicherung stammt aus einer neueren Version der App. '
        'Bitte zuerst die App aktualisieren.');
  }
  final dynamic importedSettings = backup['settings'] ?? {};
  final dynamic importedStarred = backup['starred'] ?? [];
  final dynamic importedReviews = backup['reviews'] ?? [];
  if (importedSettings is! Map ||
      importedStarred is! List ||
      importedReviews is! List) {
    throw const FormatException('Die Sicherung ist beschädigt.');
  }
  final Map<String, dynamic> imported = {
    for (final e in importedSettings.entries) e.key.toString(): e.value
  };

  final merge = BackupMerge();
  final current = _byQuestion(settings);
  _byQuestion(imported).forEach((qid, keys) {
    final Map<String, dynamic> mine = current[qid] ?? {};
    if (lastActivity(keys, qid) > lastActivity(mine, qid)) {
      merge.questionsTaken += 1;
      merge.settingsPut.addAll(keys);
      // eigene Schlüssel, die in der Sicherung fehlen, würden sonst
      // den übernommenen Stand überdecken (z. B. f/ gegenüber altem r/i/e/t)
      for (final k in mine.keys) {
        if (!keys.containsKey(k)) merge.settingsDelete.add(k);
      }
    } else if (mine.isNotEmpty) {
      merge.questionsKept += 1;
    }
  });
  for (final e in imported.entries) {
    if (progressQid(e.key) == null && !settings.containsKey(e.key)) {
      merge.settingsPut[e.key] = e.value;
    }
  }

  for (final q in importedStarred) {
    if (q is String && !starred.contains(q)) merge.starredAdd.add(q);
  }

  String reviewKey(List<dynamic> r) => '${r[0]}/${r[1]}';
  final Set<String> known = {
    for (final r in reviews)
      if (r is List && r.length >= 3) reviewKey(r)
  };
  for (final r in importedReviews) {
    if (r is List && r.length >= 3 && known.add(reviewKey(r))) {
      merge.reviewsAdd.add(List<dynamic>.from(r));
    }
  }
  return merge;
}
