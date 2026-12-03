# flutter_markdown_plus 1.0.12, angepasst für Hamfisted

Kopie von https://pub.dev/packages/flutter_markdown_plus (BSD-3-Clause,
siehe LICENSE), nur `lib/` und Metadaten. Eine Änderung:

`_buildRichText` in `lib/src/builder.dart` setzt einen erzwungenen Strut
(`forceStrutHeight: true`) für gleiche Zeilenhöhen. Enthält ein Absatz
eingebettete Widgets (bei uns: Formeln), entfällt der Strut. Sonst wächst
eine Zeile mit einem Bruch nicht mit, die Formel ragt in die Nachbarzeilen,
und die Grundlinie der Formel liegt neben der des Texts.
