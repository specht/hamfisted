// Nachschlage-Listen (Buchstabieralphabet, Q-Gruppen, Betriebsabkürzungen,
// Landeskenner): eigene Zusammenstellungen nach den ITU-Originalen, erzeugt
// von scripts/listen.py nach data/listen/.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';

class LookupList {
  final String slug;
  final String title;
  final String summary;
  final String note;
  final String sourceText;
  final String sourceUrl;
  final List<String> columns;
  final List<List<String>> rows;
  final List<String> remarks;

  const LookupList({
    required this.slug,
    required this.title,
    required this.summary,
    required this.note,
    required this.sourceText,
    required this.sourceUrl,
    required this.columns,
    required this.rows,
    required this.remarks,
  });

  factory LookupList.fromJson(Map<String, dynamic> j) => LookupList(
        slug: j['slug'],
        title: j['titel'],
        summary: j['kurz'] ?? '',
        note: j['hinweis'] ?? '',
        sourceText: j['quelle']['text'],
        sourceUrl: j['quelle']['url'],
        columns: [for (final c in j['spalten']) c as String],
        rows: [
          for (final r in j['zeilen']) [for (final c in r) c as String]
        ],
        remarks: [for (final a in j['anmerkungen'] ?? const []) a as String],
      );

  /// Spalte mit ITU-Rufzeichenreihen (Landeskenner), sonst -1.
  int get seriesColumn => columns.indexOf('ITU-Reihe');

  /// Zeilen, die zur Suche passen. Bei Landeskennern zählt auch ein ganzes
  /// Rufzeichen oder ein Kenner, der in einer Reihe liegt (VE → VA–VG).
  List<int> filter(String query) {
    final String q = query.trim().toUpperCase();
    if (q.isEmpty) return [for (int i = 0; i < rows.length; i++) i];
    final int sc = seriesColumn;
    final List<int> out = [];
    for (int i = 0; i < rows.length; i++) {
      final List<String> r = rows[i];
      final bool text = r.any((c) => c.toUpperCase().contains(q));
      final bool series = sc >= 0 && seriesContains(r[sc], q);
      if (text || series) out.add(i);
    }
    return out;
  }
}

const String _order = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

int _compare(String a, String b) {
  for (int i = 0; i < a.length && i < b.length; i++) {
    final int c = _order.indexOf(a[i]).compareTo(_order.indexOf(b[i]));
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

/// Landeskenner eines Rufzeichens: Im Amateurfunk folgen auf den Kenner
/// (ein oder zwei Zeichen) eine Ziffer und das Suffix, z. B. HB9ABC → HB,
/// 4X1AB → 4X, K3LR → K. Kürzere Eingaben gelten selbst als Kenner.
String callPrefix(String query) {
  final String q = query.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (q.length < 3) return q;
  bool digit(String c) => c.compareTo('0') >= 0 && c.compareTo('9') <= 0;
  for (int i = 2; i >= 1; i--) {
    if (digit(q[i]) && !q.substring(i + 1).split('').any(digit)) {
      return q.substring(0, i);
    }
  }
  return q.length == 3 ? q : '';
}

/// Liegt ein Rufzeichen oder Landeskenner in der ITU-Reihe „DAA–DRZ“?
/// Ein Kenner mit ein oder zwei Zeichen muss mit allen Fortsetzungen in der
/// Reihe liegen (VE → VEA…VEZ in VAA–VGZ).
bool seriesContains(String series, String query) {
  final List<String> p = series.split(RegExp('[–-]'));
  if (p.length != 2) return false;
  final String k = callPrefix(query);
  if (k.isEmpty || k.length > 3) return false;
  final String lo = k.padRight(3, 'A');
  final String hi = k.padRight(3, 'Z');
  return _compare(p[0], lo) <= 0 && _compare(hi, p[1]) <= 0;
}

class ListLibrary {
  static List<(String, String, String)>? _index;
  static final Map<String, LookupList> _cache = {};

  /// (slug, Titel, Kurzbeschreibung)
  static Future<List<(String, String, String)>> index() async =>
      _index ??= [
        for (final e
            in jsonDecode(await rootBundle.loadString('data/listen/index.json')))
          (e['slug'] as String, e['titel'] as String, e['kurz'] as String)
      ];

  static Future<LookupList> load(String slug) async => _cache[slug] ??=
      LookupList.fromJson(
          jsonDecode(await rootBundle.loadString('data/listen/$slug.json')));
}

/// Menüeintrag „Listen“ (Wert 'show_lists').
const PopupMenuItem<String> listsMenuItem = PopupMenuItem<String>(
  value: 'show_lists',
  child: ListTile(
    title: Text('Listen'),
    visualDensity: VisualDensity.compact,
    leading: Icon(TablerIcons.table),
  ),
);

void openLists(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (context) => const ListsPage()));

void openList(BuildContext context, String slug, {String? row}) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (context) => LookupListPage(slug: slug, highlightRow: row)));

AppBar _appBar(String title) => AppBar(
      backgroundColor: PRIMARY,
      foregroundColor: Colors.white,
      title: Text(title),
    );

class ListsPage extends StatelessWidget {
  const ListsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: _appBar('Listen'),
      body: FutureBuilder<List<(String, String, String)>>(
        future: ListLibrary.index(),
        builder: (context, snapshot) {
          final lists = snapshot.data;
          if (lists == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: contentPadding(context, safeBottom: true, bottom: 24)
                .add(const EdgeInsets.symmetric(horizontal: 12)),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
                child: Text(
                    'Zum Nachschlagen: eigene Zusammenstellungen nach den '
                    'Originalen der ITU, kein amtliches Hilfsmittel der '
                    'Prüfung.',
                    style: theme.bodyMedium),
              ),
              for (final (slug, title, summary) in lists)
                Card(
                  elevation: 1,
                  margin: const EdgeInsets.only(top: 8),
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    title: Text(title),
                    subtitle: Text(summary),
                    trailing: const Icon(TablerIcons.chevron_right),
                    onTap: () => openList(context, slug),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class LookupListPage extends StatefulWidget {
  final String slug;

  /// Zeile, deren erste Spalte so lautet, wird hervorgehoben (aus einer
  /// Quellenangabe „Liste: Landeskenner: HB“).
  final String? highlightRow;

  const LookupListPage({super.key, required this.slug, this.highlightRow});

  @override
  State<LookupListPage> createState() => _LookupListPageState();
}

class _LookupListPageState extends State<LookupListPage> {
  final TextEditingController _query = TextEditingController();
  final GlobalKey _highlightKey = GlobalKey();
  bool _scrolled = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _scrollToHighlight() {
    if (_scrolled || widget.highlightRow == null) return;
    _scrolled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? c = _highlightKey.currentContext;
      if (c != null) {
        Scrollable.ensureVisible(c,
            alignment: 0.3, duration: const Duration(milliseconds: 300));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LookupList>(
      future: ListLibrary.load(widget.slug),
      builder: (context, snapshot) {
        final LookupList? list = snapshot.data;
        if (list == null) {
          return Scaffold(
              appBar: _appBar(''),
              body: const Center(child: CircularProgressIndicator()));
        }
        _scrollToHighlight();
        return Scaffold(
          appBar: _appBar(list.title),
          body: ListView(
            padding: contentPadding(context, safeBottom: true, bottom: 24)
                .add(const EdgeInsets.symmetric(horizontal: 12)),
            children: [
              _header(context, list),
              _search(list),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _query,
                builder: (context, value, _) =>
                    _table(context, list, list.filter(value.text)),
              ),
              for (final r in list.remarks)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(r,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Colors.grey[800], height: 1.35)),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, LookupList list) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(list.note,
            style: theme.bodySmall
                ?.copyWith(color: Colors.grey[800], height: 1.35)),
        const SizedBox(height: 4),
        InkWell(
          onTap: () => launchUrl(Uri.parse(list.sourceUrl),
              mode: LaunchMode.externalApplication),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              const Icon(TablerIcons.external_link, size: 16, color: PRIMARY),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Original: ${list.sourceText}',
                    style: theme.bodySmall?.copyWith(color: PRIMARY)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _search(LookupList list) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _query,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(TablerIcons.search, size: 20),
          hintText:
              list.seriesColumn >= 0 ? 'Kenner, Rufzeichen oder Land' : 'Suchen',
          border: const OutlineInputBorder(),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _query,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Suche löschen',
                    icon: const Icon(TablerIcons.x, size: 18),
                    onPressed: _query.clear),
          ),
        ),
      ),
    );
  }

  Widget _table(BuildContext context, LookupList list, List<int> shown) {
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle cell = theme.bodyMedium!.copyWith(height: 1.3);
    final TextStyle head = cell.copyWith(fontWeight: FontWeight.bold);
    if (shown.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Text('Nichts gefunden.',
            style: theme.bodySmall?.copyWith(color: Colors.grey[700])),
      );
    }
    Widget pad(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: child);
    final Color highlight = Color.lerp(PRIMARY, Colors.white, 0.82)!;
    return Table(
      columnWidths: {
        0: const IntrinsicColumnWidth(),
        for (int c = 1; c < list.columns.length; c++)
          c: const FlexColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      border: TableBorder(
          horizontalInside: BorderSide(color: Colors.grey.shade300)),
      children: [
        TableRow(
          decoration: BoxDecoration(
              border:
                  Border(bottom: BorderSide(color: Colors.grey.shade500))),
          children: [for (final c in list.columns) pad(Text(c, style: head))],
        ),
        for (final i in shown)
          TableRow(
            decoration: list.rows[i][0] == widget.highlightRow
                ? BoxDecoration(color: highlight)
                : null,
            children: [
              for (int c = 0; c < list.rows[i].length; c++)
                pad(Text(list.rows[i][c],
                    key: c == 0 && list.rows[i][0] == widget.highlightRow
                        ? _highlightKey
                        : null,
                    style: c == 0
                        ? cell.copyWith(fontWeight: FontWeight.w600)
                        : cell)),
            ],
          ),
      ],
    );
  }
}
