// Lernstand als Datei sichern und wieder laden.
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'backup.dart';
import 'data.dart';

String _backupFileName(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'hamfisted-fortschritt-${now.year}-${two(now.month)}-${two(now.day)}.json';
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));
}

Future<void> exportProgress(BuildContext context) async {
  final DateTime now = DateTime.now();
  final Map<String, dynamic> backup = buildBackup(
    settings: GlobalData.box.toMap(),
    starred: GlobalData.starBox.toMap(),
    reviews: GlobalData.reviewLog?.values ?? const [],
    now: now,
  );
  final Uint8List bytes = utf8.encode(jsonEncode(backup));
  try {
    final Uri? path = await FilePicker.saveFile(
      dialogTitle: 'Fortschritt sichern',
      fileName: _backupFileName(now),
      mimeType: 'application/json',
      bytes: bytes,
    );
    if (!context.mounted) return;
    // Im Browser gibt es keinen Pfad, die Datei landet bei den Downloads.
    if (path != null || kIsWeb) {
      _snack(context, 'Fortschritt gesichert.');
    }
  } catch (e) {
    if (context.mounted) _snack(context, 'Sichern fehlgeschlagen: $e');
  }
}

/// Gibt true zurück, wenn etwas übernommen wurde.
Future<bool> importProgress(BuildContext context) async {
  final PlatformFile? file = await FilePicker.pickFile(
    dialogTitle: 'Fortschritt laden',
  );
  if (file == null) return false;
  final Uint8List bytes;
  try {
    bytes = await file.readAsBytes();
  } catch (e) {
    if (context.mounted) _snack(context, 'Laden fehlgeschlagen: $e');
    return false;
  }

  final BackupMerge merge;
  try {
    merge = mergeBackup(
      jsonDecode(utf8.decode(bytes)),
      settings: {
        for (final e in GlobalData.box.toMap().entries)
          e.key.toString(): e.value
      },
      starred: {
        for (final e in GlobalData.starBox.toMap().entries)
          if (e.value == true) e.key.toString()
      },
      reviews: GlobalData.reviewLog?.values ?? const [],
    );
  } on FormatException catch (e) {
    if (context.mounted) _snack(context, e.message);
    return false;
  } catch (e) {
    if (context.mounted) _snack(context, 'Die Datei ist keine Hamfisted-Sicherung.');
    return false;
  }

  await GlobalData.box.deleteAll(merge.settingsDelete);
  await GlobalData.box.putAll(merge.settingsPut);
  await GlobalData.starBox.putAll({for (final q in merge.starredAdd) q: true});
  await GlobalData.reviewLog?.addAll(merge.reviewsAdd);

  if (context.mounted) {
    final List<String> parts = [
      '${merge.questionsTaken} Fragen übernommen',
      if (merge.questionsKept > 0)
        '${merge.questionsKept} hier neuer, beibehalten',
      if (merge.starredAdd.isNotEmpty)
        '${merge.starredAdd.length} gemerkte Fragen ergänzt',
    ];
    _snack(context, '${parts.join(', ')}.');
  }
  return true;
}
