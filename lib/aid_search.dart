// Volltextsuche in den Hilfsmitteln (Index aus scripts/hilfsmittel_index.py).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'aid.dart';
import 'data.dart';

class AidSearchHit {
  /// Nummer der Bilddatei (gedruckte Seite + 2).
  final int image;
  final String text;
  final double x, y, w, h;

  /// Überschrift aus der geprüften Abschnittstabelle (statt OCR-Zeile).
  final bool section;

  const AidSearchHit({
    required this.image,
    required this.text,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.section = false,
  });

  factory AidSearchHit.fromJson(Map<String, dynamic> j, {bool section = false}) {
    return AidSearchHit(
      image: j['bild'] as int,
      text: j['text'] as String,
      x: (j['x'] as num).toDouble(),
      y: (j['y'] as num).toDouble(),
      // Abschnitte haben keine Box, nur eine Anzeigebreite
      w: ((j['w'] ?? 0.5) as num).toDouble(),
      h: ((j['h'] ?? 0.03) as num).toDouble(),
      section: section,
    );
  }

  /// Seitenzahl, wie sie im Dokument gedruckt ist (Deckblatt und Hinweis haben keine).
  int? get printedPage => image > 2 ? image - 2 : null;

  AidTarget get target => section
      ? AidTarget(image, x, y, width: w)
      : AidTarget(image, x, y,
          // nicht weiter hineinzoomen als bei Abschnitten
          width: w < 0.5 ? 0.5 : w,
          box: Rect.fromLTWH(x - 0.01, y - 0.006, w + 0.02, h + 0.012));
}

/// Kleinbuchstaben, Umlaute aufgelöst, nur Buchstaben und Ziffern.
/// "Dämpfung" und "Daempfung" finden beide "dampfung".
String normalizeForSearch(String s) {
  s = s
      .toLowerCase()
      .replaceAll('ä', 'a')
      .replaceAll('ö', 'o')
      .replaceAll('ü', 'u')
      .replaceAll('ß', 'ss');
  s = s.replaceAll(RegExp(r'[^a-z0-9,.]+'), ' ');
  return s.trim();
}

String _foldAe(String s) =>
    s.replaceAll('ae', 'a').replaceAll('oe', 'o').replaceAll('ue', 'u');

class AidSearchIndex {
  final List<AidSearchHit> sections;
  final List<AidSearchHit> lines;
  final List<String> _sectionKeys;
  final List<String> _lineKeys;

  AidSearchIndex(this.sections, this.lines)
      : _sectionKeys = [for (final h in sections) normalizeForSearch(h.text)],
        _lineKeys = [for (final h in lines) normalizeForSearch(h.text)];

  factory AidSearchIndex.fromJson(Map<String, dynamic> j) {
    return AidSearchIndex(
      [
        for (final e in j['abschnitte'] as List)
          AidSearchHit.fromJson(e as Map<String, dynamic>, section: true)
      ],
      [
        for (final e in j['zeilen'] as List)
          AidSearchHit.fromJson(e as Map<String, dynamic>)
      ],
    );
  }

  static AidSearchIndex? _cached;

  static Future<AidSearchIndex> load() async {
    return _cached ??= AidSearchIndex.fromJson(
        jsonDecode(await rootBundle.loadString('data/hilfsmittel_index.json')));
  }

  /// Treffer, in denen alle Suchwörter vorkommen: Abschnitte zuerst, dann
  /// Zeilen, die mit dem Suchbegriff beginnen, dann in Seitenreihenfolge.
  List<AidSearchHit> search(String query, {int limit = 60}) {
    final List<String> words = normalizeForSearch(query)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map(_foldAe)
        .toList();
    if (words.isEmpty || words.join().length < 2) return [];

    bool matches(String key) {
      final String folded = _foldAe(key);
      return words.every((w) => folded.contains(w));
    }

    final List<AidSearchHit> result = [];
    final Set<String> seen = {};
    void add(AidSearchHit h) {
      // Überschrift aus der Tabelle und dieselbe OCR-Zeile nur einmal zeigen
      final String k =
          '${h.image}:${(h.y * 50).round()}:${normalizeForSearch(h.text)}';
      if (seen.add(k)) result.add(h);
    }

    for (int i = 0; i < sections.length; i++) {
      if (matches(_sectionKeys[i])) add(sections[i]);
    }
    final List<int> starts = [], others = [];
    for (int i = 0; i < lines.length; i++) {
      if (!matches(_lineKeys[i])) continue;
      (_foldAe(_lineKeys[i]).startsWith(words.first) ? starts : others).add(i);
    }
    for (final i in [...starts, ...others]) {
      add(lines[i]);
    }
    return result.take(limit).toList();
  }
}

class AidSearchDelegate extends SearchDelegate<AidSearchHit?> {
  AidSearchDelegate()
      : super(
          searchFieldLabel: 'In den Hilfsmitteln suchen',
          keyboardType: TextInputType.text,
        );

  @override
  ThemeData appBarTheme(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: InputBorder.none,
        hintStyle: TextStyle(color: Colors.white70),
      ),
      textTheme: theme.textTheme.copyWith(
        titleLarge: const TextStyle(color: Colors.white, fontSize: 18),
      ),
      textSelectionTheme:
          const TextSelectionThemeData(cursorColor: Colors.white),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(
            tooltip: 'Löschen',
            icon: const Icon(Icons.clear),
            onPressed: () => query = '',
          ),
      ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
        tooltip: 'Zurück',
        icon: const BackButtonIcon(),
        onPressed: () => close(context, null),
      );

  @override
  Widget buildResults(BuildContext context) => _results(context);

  @override
  Widget buildSuggestions(BuildContext context) => _results(context);

  Widget _results(BuildContext context) {
    return FutureBuilder<AidSearchIndex>(
      future: AidSearchIndex.load(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Suchindex nicht verfügbar.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (query.trim().length < 2) {
          return const _SearchHint();
        }
        final hits = snapshot.data!.search(query);
        if (hits.isEmpty) {
          return const _SearchHint(nothingFound: true);
        }
        return ListView.separated(
          itemCount: hits.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final hit = hits[i];
            final int? page = hit.printedPage;
            return ListTile(
              leading: Icon(
                hit.section ? Icons.bookmark_outline : Icons.notes,
                color: PRIMARY,
              ),
              title: Text(
                hit.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: hit.section
                    ? const TextStyle(fontWeight: FontWeight.bold)
                    : null,
              ),
              trailing: Text(page == null ? '' : 'S. $page'),
              onTap: () => close(context, hit),
            );
          },
        );
      },
    );
  }
}

class _SearchHint extends StatelessWidget {
  final bool nothingFound;
  const _SearchHint({this.nothingFound = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        nothingFound
            ? 'Nichts gefunden. Formeln selbst sind nicht durchsuchbar, '
                'nur Überschriften, Text und Tabellen – suche z. B. nach '
                '„Blindwiderstand“ statt nach „X_C“.'
            : 'Durchsucht werden Überschriften, Text und Tabellen der '
                'Hilfsmittel, z. B. „Bandplan“, „Rufzeichen“, '
                '„Dämpfung“ oder „144,8“.',
        style: TextStyle(color: Colors.grey[700]),
      ),
    );
  }
}
