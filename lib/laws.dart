// Gesetze und Verordnungen zum Nachlesen: amtlicher Text von
// gesetze-im-internet.de, gebündelt von scripts/gesetze.py (data/gesetze/).
// Gesetze sind amtliche Werke ohne Urheberrechtsschutz (§ 5 Abs. 1 UrhG).
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'aid_search.dart' show normalizeForSearch, foldAe;
import 'data.dart';
import 'math_text.dart' show keepNumbersWithUnits;

/// Kürzel auf gesetze-im-internet.de, die in der App liegen
/// (wie in scripts/gesetze.py; ein Test vergleicht mit data/gesetze/index.json).
const List<String> bundledLawSlugs = [
  'afug_1997',
  'afuv_2005',
  'bemfv',
  'emvg_2016',
  'fuag',
  'tkg_2021',
  'ttdsg',
];

/// Vorschriften, die nur verlinkt werden (wenige Fragen, sehr große Tabellen).
const List<(String, String, String)> onlineOnlyLaws = [
  (
    'FreqV',
    'Frequenzverordnung (Frequenzplan)',
    'https://www.gesetze-im-internet.de/freqv/'
  ),
  (
    '26. BImSchV',
    'Verordnung über elektromagnetische Felder',
    'https://www.gesetze-im-internet.de/bimschv_26/'
  ),
];

/// Ein Block einer Norm: Absatz, Listenpunkt oder Tabelle.
sealed class LawBlock {
  const LawBlock();

  static LawBlock fromJson(Map<String, dynamic> j) {
    if (j.containsKey('li')) {
      return LawListItem(j['li'] as String,
          [for (final b in j['b'] as List) LawBlock.fromJson(b)]);
    }
    if (j.containsKey('table')) {
      return LawTable(
        [
          for (final r in j['table'] as List)
            [
              for (final c in r as List)
                c is List
                    ? (c[0] as String, (c[1] as num).toInt())
                    : (c as String, 1)
            ]
        ],
        head: (j['head'] as num?)?.toInt() ?? 0,
        title: j['title'] as String?,
      );
    }
    return LawParagraph(j['p'] as String);
  }

  /// Reiner Text für Suche und Vorschau.
  String get plain;
}

class LawParagraph extends LawBlock {
  final String text;
  const LawParagraph(this.text);
  @override
  String get plain => text;
}

class LawListItem extends LawBlock {
  final String label;
  final List<LawBlock> blocks;
  const LawListItem(this.label, this.blocks);
  @override
  String get plain => '$label ${blocks.map((b) => b.plain).join(' ')}';
}

class LawTable extends LawBlock {
  /// Zeilen aus (Text, Spaltenzahl).
  final List<List<(String, int)>> rows;
  final int head;
  final String? title;
  const LawTable(this.rows, {this.head = 0, this.title});
  @override
  String get plain => [
        if (title != null) title!,
        for (final r in rows) r.map((c) => c.$1).join(' ')
      ].join(' ');
}

/// Gliederungsüberschrift (Teil, Abschnitt) oder Norm (Paragraph, Anlage).
class LawEntry {
  final String? id; // null bei Überschriften
  final String bez; // „§ 16“ bzw. „Teil 6“
  final String title;
  final int level;
  final List<LawBlock> blocks;

  const LawEntry(
      {this.id,
      required this.bez,
      required this.title,
      this.level = 0,
      this.blocks = const []});

  bool get isHeading => id == null;

  factory LawEntry.fromJson(Map<String, dynamic> j) => j.containsKey('g')
      ? LawEntry(
          bez: j['g'] as String,
          title: j['t'] as String? ?? '',
          level: (j['level'] as num?)?.toInt() ?? 1)
      : LawEntry(
          id: j['id'] as String,
          bez: j['bez'] as String,
          title: j['t'] as String? ?? '',
          blocks: [for (final b in j['b'] as List) LawBlock.fromJson(b)]);

  String get plain => blocks.map((b) => b.plain).join(' ');
}

class Law {
  final String slug;
  final String abk;
  final String? note;
  final String title;
  final String longTitle;
  final String stand;
  final String xmlStand;
  final String url;
  final List<LawEntry> entries;

  const Law(
      {required this.slug,
      required this.abk,
      this.note,
      required this.title,
      required this.longTitle,
      required this.stand,
      required this.xmlStand,
      required this.url,
      this.entries = const []});

  factory Law.fromJson(Map<String, dynamic> j) => Law(
        slug: j['slug'] as String,
        abk: j['abk'] as String,
        note: j['hinweis'] as String?,
        title: j['titel'] as String? ?? '',
        longTitle: j['lang'] as String? ?? '',
        stand: j['stand'] as String? ?? '',
        xmlStand: j['xml_stand'] as String? ?? '',
        url: j['url'] as String,
        entries: [
          for (final e in (j['normen'] is List ? j['normen'] as List : []))
            LawEntry.fromJson(e)
        ],
      );

  List<LawEntry> get norms => [
        for (final e in entries)
          if (!e.isHeading) e
      ];

  /// Gliederung über einer Norm, z. B. „Teil 6 · Frequenzordnung“.
  String sectionOf(LawEntry norm) {
    final Map<int, LawEntry> path = {};
    for (final e in entries) {
      if (identical(e, norm)) break;
      if (e.isHeading) {
        path[e.level] = e;
        path.removeWhere((level, _) => level > e.level);
      }
    }
    final List<int> levels = path.keys.toList()..sort();
    return levels.map((l) => '${path[l]!.bez} ${path[l]!.title}').join(' · ');
  }

  String normUrl(LawEntry norm) => '$url${norm.id}.html';
}

/// Lädt die gebündelten Gesetze (einmal je Gesetz).
class LawLibrary {
  static final Map<String, Future<Law>> _cache = {};
  static Future<List<Law>>? _index;

  /// Gesetze ohne Normen, für die Übersicht.
  static Future<List<Law>> index() => _index ??= rootBundle
      .loadString('data/gesetze/index.json')
      .then((s) => [for (final j in jsonDecode(s) as List) Law.fromJson(j)]);

  static Future<Law> load(String slug) => _cache[slug] ??= rootBundle
      .loadString('data/gesetze/$slug.json')
      .then((s) => Law.fromJson(jsonDecode(s)));

  static Future<List<Law>> all() =>
      Future.wait([for (final s in bundledLawSlugs) load(s)]);
}

/// (Kürzel, Norm-id) zu einem Link auf gesetze-im-internet.de, wenn das
/// Gesetz in der App liegt; Norm-id ist null für die Startseite des Gesetzes.
(String, String?)? lawTargetForUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !uri.host.endsWith('gesetze-im-internet.de')) return null;
  final List<String> seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.isEmpty || !bundledLawSlugs.contains(seg[0])) return null;
  if (seg.length == 1 || seg[1] == 'index.html') return (seg[0], null);
  final String file = seg[1];
  if (!file.endsWith('.html')) return (seg[0], null);
  return (seg[0], file.substring(0, file.length - 5));
}

/// Öffnet einen Link auf ein gebündeltes Gesetz in der App, sonst im Browser.
Future<void> openLawUrl(BuildContext context, String url) async {
  final (String, String?)? target = lawTargetForUrl(url);
  if (target == null) {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    return;
  }
  final Law law = await LawLibrary.load(target.$1);
  if (!context.mounted) return;
  final int index =
      target.$2 == null ? -1 : law.norms.indexWhere((n) => n.id == target.$2);
  Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => index < 0
          ? LawTocPage(slug: law.slug)
          : LawNormPage(law: law, initialIndex: index)));
}

void openLaws(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (context) => const LawsPage()));

/// Menüeintrag „Gesetze“ (Wert 'show_laws').
const PopupMenuItem<String> lawsMenuItem = PopupMenuItem<String>(
  value: 'show_laws',
  child: ListTile(
    title: Text('Gesetze'),
    visualDensity: VisualDensity.compact,
    leading: Icon(TablerIcons.section_sign),
  ),
);

Color _background(BuildContext context) => context.tint(PRIMARY, 0.9);

double _side(BuildContext context, [double min = 8]) =>
    max(min, (MediaQuery.sizeOf(context).width - textColumnWidth) / 2);

AppBar _appBar(String title, {List<Widget>? actions}) => AppBar(
      backgroundColor: PRIMARY,
      foregroundColor: Colors.white,
      title: Text(title),
      actions: actions,
    );

// ---------------------------------------------------------------------------
// Übersicht
// ---------------------------------------------------------------------------

class LawsPage extends StatelessWidget {
  const LawsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle grey =
        theme.bodySmall!.copyWith(color: context.mutedText, height: LINE_HEIGHT);
    return Scaffold(
      backgroundColor: _background(context),
      appBar: _appBar('Gesetze und Verordnungen', actions: [
        IconButton(
          tooltip: 'In den Gesetzen suchen',
          icon: const Icon(TablerIcons.search),
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (context) => const LawSearchPage())),
        ),
      ]),
      body: FutureBuilder<List<Law>>(
        future: LawLibrary.index(),
        builder: (context, snapshot) {
          final List<Law>? laws = snapshot.data;
          if (laws == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(_side(context), 8, _side(context), 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Text(
                    'Der amtliche Text der Vorschriften, nach denen in der '
                    'Prüfung gefragt wird, zum Nachlesen auch ohne Netz.',
                    style: theme.bodyMedium),
              ),
              for (final law in laws) _LawCard(law),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 20, 8, 4),
                child: Text('Nur online',
                    style: theme.titleSmall?.copyWith(
                        color: context.accent, fontWeight: FontWeight.bold)),
              ),
              for (final (abk, title, url) in onlineOnlyLaws)
                _card(
                  context,
                  onTap: () => launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication),
                  title: abk,
                  subtitle: title,
                  trailing: Icon(TablerIcons.external_link,
                      size: 18, color: context.faint),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
                child: Text(
                    'Quelle: gesetze-im-internet.de (Bundesministerium der '
                    'Justiz). Maßgeblich ist der im Bundesgesetzblatt '
                    'verkündete Text. Die Prüfungsfragen beziehen sich auf '
                    'den Stand ihrer Veröffentlichung (2024); spätere '
                    'Änderungen sind hier schon enthalten.',
                    style: grey),
              ),
            ],
          );
        },
      ),
    );
  }
}

Widget _card(BuildContext context,
    {required VoidCallback onTap,
    required String title,
    required String subtitle,
    String? small,
    Widget? trailing}) {
  final TextTheme theme = Theme.of(context).textTheme;
  return Card(
    elevation: 1,
    margin: const EdgeInsets.only(top: 8),
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: theme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                Text(subtitle, style: theme.bodyMedium),
                if (small != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(small,
                        style:
                            theme.bodySmall?.copyWith(color: context.mutedText)),
                  ),
              ],
            ),
          ),
          trailing ?? Icon(TablerIcons.chevron_right, color: context.faint),
        ]),
      ),
    ),
  );
}

class _LawCard extends StatelessWidget {
  final Law law;
  const _LawCard(this.law);

  @override
  Widget build(BuildContext context) => _card(
        context,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (context) => LawTocPage(slug: law.slug))),
        title: law.note == null ? law.abk : '${law.abk} (${law.note})',
        subtitle: law.title,
        small: law.stand.split(';').first,
      );
}

// ---------------------------------------------------------------------------
// Inhaltsverzeichnis eines Gesetzes
// ---------------------------------------------------------------------------

class LawTocPage extends StatelessWidget {
  final String slug;
  const LawTocPage({super.key, required this.slug});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Law>(
      future: LawLibrary.load(slug),
      builder: (context, snapshot) {
        final Law? law = snapshot.data;
        if (law == null) {
          return Scaffold(
              backgroundColor: _background(context),
              appBar: _appBar(''),
              body: const Center(child: CircularProgressIndicator()));
        }
        final TextTheme theme = Theme.of(context).textTheme;
        final List<LawEntry> norms = law.norms;
        return Scaffold(
          backgroundColor: _background(context),
          appBar: _appBar(law.abk, actions: [
            IconButton(
              tooltip: 'In den Gesetzen suchen',
              icon: const Icon(TablerIcons.search),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (context) => LawSearchPage(only: law.slug))),
            ),
          ]),
          body: ListView.builder(
            padding: EdgeInsets.fromLTRB(_side(context), 8, _side(context), 24),
            itemCount: law.entries.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return _LawHeader(law);
              final LawEntry e = law.entries[i - 1];
              if (e.isHeading) {
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                      8.0 + 12 * (e.level - 1), e.level == 1 ? 20 : 12, 8, 4),
                  child: Text('${e.bez}  ${e.title}',
                      style:
                          (e.level == 1 ? theme.titleSmall : theme.bodyMedium)
                              ?.copyWith(
                                  color: context.accent, fontWeight: FontWeight.bold)),
                );
              }
              return InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (context) => LawNormPage(
                        law: law,
                        initialIndex:
                            norms.indexWhere((n) => identical(n, e))))),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  // ohne Titel (Eingangsformel) steht die Bezeichnung allein
                  child: e.title.isEmpty
                      ? Text(e.bez,
                          style: theme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.bold))
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: MediaQuery.textScalerOf(context).scale(72),
                              child: Text(e.bez,
                                  style: theme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.bold)),
                            ),
                            Expanded(
                                child: Text(e.title, style: theme.bodyMedium)),
                          ],
                        ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _LawHeader extends StatelessWidget {
  final Law law;
  const _LawHeader(this.law);

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle grey =
        theme.bodySmall!.copyWith(color: context.mutedText, height: LINE_HEIGHT);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(law.title,
              style: theme.titleLarge?.copyWith(color: context.accent, height: 1.2)),
          if (law.longTitle.isNotEmpty && law.longTitle != law.title)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(law.longTitle, style: theme.bodyMedium),
            ),
          if (law.note != null)
            Text('${law.abk}, ${law.note}', style: theme.bodyMedium),
          const SizedBox(height: 8),
          Text(law.stand.replaceAll('; ', '\n'), style: grey),
          _sourceLink(context, law.url, grey),
        ],
      ),
    );
  }
}

Widget _sourceLink(BuildContext context, String url, TextStyle style) =>
    InkWell(
      onTap: () =>
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Quelle: gesetze-im-internet.de',
              style: style.copyWith(
                  color: context.accent,
                  decoration: TextDecoration.underline,
                  decorationColor: context.accent.withValues(alpha: 0.4))),
          const SizedBox(width: 4),
          Icon(TablerIcons.external_link, size: 14, color: context.accent),
        ]),
      ),
    );

// ---------------------------------------------------------------------------
// Eine Norm; nach links/rechts wischen blättert
// ---------------------------------------------------------------------------

class LawNormPage extends StatefulWidget {
  final Law law;
  final int initialIndex;

  /// Hebt Wörter hervor (aus der Suche).
  final String? query;

  const LawNormPage(
      {super.key, required this.law, required this.initialIndex, this.query});

  @override
  State<LawNormPage> createState() => _LawNormPageState();
}

class _LawNormPageState extends State<LawNormPage> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<LawEntry> norms = widget.law.norms;
    return Scaffold(
      backgroundColor: _background(context),
      appBar: _appBar('${norms[_index].bez} ${widget.law.abk}', actions: [
        IconButton(
          tooltip: 'Inhaltsverzeichnis',
          icon: const Icon(TablerIcons.list_details),
          onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                  builder: (context) => LawTocPage(slug: widget.law.slug))),
        ),
      ]),
      body: PageView.builder(
        controller: _controller,
        itemCount: norms.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => _NormView(
          law: widget.law,
          norm: norms[i],
          highlight: widget.query == null ? null : lawMatcher(widget.query!),
        ),
      ),
    );
  }
}

class _NormView extends StatelessWidget {
  final Law law;
  final LawEntry norm;
  final bool Function(String)? highlight;
  const _NormView({required this.law, required this.norm, this.highlight});

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle body =
        theme.bodyMedium!.copyWith(fontSize: 15, height: LINE_HEIGHT);
    final TextStyle grey =
        theme.bodySmall!.copyWith(color: context.mutedText, height: LINE_HEIGHT);
    final String section = law.sectionOf(norm);
    // Ohne seitlichen Rand, damit breite Tabellen beim Scrollen die ganze
    // Breite nutzen; Text und Tabellenanfang stehen trotzdem eingerückt
    final double side = _side(context, 16);
    Widget inset(Widget child) =>
        Padding(padding: EdgeInsets.symmetric(horizontal: side), child: child);
    return ListView(
      padding: const EdgeInsets.only(top: 16, bottom: 32),
      children: [
        for (final w in [
          if (section.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(section, style: grey),
            ),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: '${norm.bez}  ',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              ...highlighted(norm.title, highlight),
            ]),
            style: theme.titleMedium?.copyWith(color: context.accent, height: 1.25),
          ),
        ])
          inset(w),
        const SizedBox(height: 12),
        LawBlocks(norm.blocks, style: body, highlight: highlight, inset: side),
        const SizedBox(height: 24),
        inset(Text('${law.abk} · ${law.stand.split(';').first}', style: grey)),
        inset(_sourceLink(context, law.normUrl(norm), grey)),
      ],
    );
  }
}

/// Text mit hervorgehobenen Wörtern.
List<TextSpan> highlighted(String text, bool Function(String)? highlight) {
  text = keepNumbersWithUnits(text);
  if (highlight == null) return [TextSpan(text: text)];
  final List<TextSpan> spans = [];
  int pos = 0;
  for (final m in RegExp(r'[A-Za-zÄÖÜäöüß0-9]+').allMatches(text)) {
    if (!highlight(m[0]!)) continue;
    if (m.start > pos) spans.add(TextSpan(text: text.substring(pos, m.start)));
    spans.add(TextSpan(
        text: m[0],
        style: const TextStyle(backgroundColor: Color(0x66FFE14D))));
    pos = m.end;
  }
  if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
  return spans;
}

class LawBlocks extends StatelessWidget {
  final List<LawBlock> blocks;
  final TextStyle style;
  final bool Function(String)? highlight;

  /// Seitlicher Rand für Text. Tabellen nutzen beim Scrollen auch den Rand.
  final double inset;
  const LawBlocks(this.blocks,
      {super.key, required this.style, this.highlight, this.inset = 0});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, b) in blocks.indexed)
          Padding(
            padding: EdgeInsets.fromLTRB(b is LawTable ? 0 : inset,
                i == 0 ? 0 : 8, b is LawTable ? 0 : inset, 0),
            child: _block(context, b),
          ),
      ],
    );
  }

  Widget _block(BuildContext context, LawBlock b) => switch (b) {
        LawParagraph(:final text) => Text.rich(
            TextSpan(children: highlighted(text, highlight)),
            style: style),
        LawListItem(:final label, :final blocks) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                    minWidth: MediaQuery.textScalerOf(context).scale(28)),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(label, style: style),
                ),
              ),
              Expanded(
                  child: LawBlocks(blocks, style: style, highlight: highlight)),
            ],
          ),
        LawTable() =>
          LawTableView(b, style: style.copyWith(fontSize: 13), inset: inset),
      };
}

/// Tabelle mit verbundenen Zellen; seitlich scrollbar, wenn sie zu breit ist.
class LawTableView extends StatelessWidget {
  final LawTable table;
  final TextStyle style;

  /// Rand links und rechts innerhalb des seitlichen Scrollbereichs.
  final double inset;
  const LawTableView(this.table,
      {super.key, required this.style, this.inset = 0});

  static const double _pad = 6;
  static const double _maxColumn = 220;

  @override
  Widget build(BuildContext context) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final int ncols =
        table.rows.map((r) => r.fold<int>(0, (s, c) => s + c.$2)).fold(0, max);
    double measure(String text, TextStyle s) {
      final TextPainter tp = TextPainter(
          text: TextSpan(text: text, style: s),
          textDirection: TextDirection.ltr,
          textScaler: scaler)
        ..layout();
      final double w = tp.maxIntrinsicWidth;
      tp.dispose();
      return min(w, scaler.scale(_maxColumn)) + 2 * _pad + 1;
    }

    // Spaltenbreiten aus den einfachen Zellen; verbundene Zellen verteilen,
    // was ihnen noch fehlt, auf ihre Spalten
    final List<double> widths = List.filled(ncols, scaler.scale(24));
    for (final (ri, r) in table.rows.indexed) {
      final TextStyle s = ri < table.head ? _headStyle : style;
      int c = 0;
      for (final (text, span) in r) {
        if (span == 1 && c < ncols) {
          widths[c] = max(widths[c], measure(text, s));
        }
        c += span;
      }
    }
    for (final (ri, r) in table.rows.indexed) {
      final TextStyle s = ri < table.head ? _headStyle : style;
      int c = 0;
      for (final (text, span) in r) {
        if (span > 1 && c + span <= ncols) {
          final double have =
              widths.sublist(c, c + span).fold(0.0, (a, b) => a + b);
          final double want =
              min(measure(text, s), scaler.scale(_maxColumn) * span);
          if (want > have) {
            for (int k = c; k < c + span; k++) {
              widths[k] += (want - have) / span;
            }
          }
        }
        c += span;
      }
    }

    final BorderSide side = BorderSide(color: Colors.grey[400]!, width: 0.5);
    final List<Widget> rows = [];
    for (final (ri, r) in table.rows.indexed) {
      final bool head = ri < table.head;
      final List<Widget> cells = [];
      int c = 0;
      for (final (text, span) in r) {
        if (c >= ncols) break;
        final double w =
            widths.sublist(c, min(ncols, c + span)).fold(0.0, (a, b) => a + b);
        cells.add(Container(
          width: w,
          padding: const EdgeInsets.symmetric(horizontal: _pad, vertical: 4),
          decoration: BoxDecoration(
            color: head ? Colors.black.withValues(alpha: 0.04) : null,
            border: Border(right: side, bottom: side),
          ),
          child: Text(keepNumbersWithUnits(text),
              style: head ? _headStyle : style,
              textAlign: span > 1 ? TextAlign.center : TextAlign.start),
        ));
        c += span;
      }
      rows.add(IntrinsicHeight(
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: cells),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (table.title != null)
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 0, inset, 4),
            child: Text(table.title!,
                style: style.copyWith(fontWeight: FontWeight.bold)),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Container(
            decoration: BoxDecoration(border: Border(top: side, left: side)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: rows),
          ),
        ),
      ],
    );
  }

  TextStyle get _headStyle => style.copyWith(fontWeight: FontWeight.bold);
}

// ---------------------------------------------------------------------------
// Suche
// ---------------------------------------------------------------------------

List<String> lawQueryWords(String query) => foldAe(normalizeForSearch(query))
    .split(RegExp(r'[\s,.]+'))
    .where((w) => w.isNotEmpty)
    .toList();

bool Function(String) lawMatcher(String query) {
  final List<String> words = lawQueryWords(query);
  return (String word) {
    final String k = foldAe(normalizeForSearch(word));
    return k.isNotEmpty && words.any((w) => k.contains(w));
  };
}

class LawHit {
  final Law law;
  final LawEntry norm;
  final int index; // in law.norms
  final String snippet;
  const LawHit(this.law, this.norm, this.index, this.snippet);
}

/// Durchsucht die Normen. „§ 16 AFuV“ oder „16 afuv“ findet die Norm direkt.
List<LawHit> searchLaws(List<Law> laws, String query) {
  final List<String> words = lawQueryWords(query);
  if (words.isEmpty) return const [];
  final Match? direct = RegExp(r'^\s*(?:§\s*)?(\d+[a-z]?)\s+([A-Za-z]+)\s*$')
      .firstMatch(query.replaceAll('§', ' '));
  final List<(int, LawHit)> scored = [];
  for (final Law law in laws) {
    final List<LawEntry> norms = law.norms;
    for (final (i, n) in norms.indexed) {
      if (direct != null &&
          n.id == '__${direct[1]!.toLowerCase()}' &&
          law.abk.toLowerCase() == direct[2]!.toLowerCase()) {
        scored.add((10000, LawHit(law, n, i, _snippet(n, words))));
        continue;
      }
      final String head =
          foldAe(normalizeForSearch('${n.bez} ${n.title} ${law.abk}'));
      final String body = foldAe(normalizeForSearch(n.plain));
      int score = 0;
      bool all = true;
      for (final w in words) {
        final int s = (head.contains(w) ? 5 : 0) +
            (body.contains(w) ? 1 + min(3, w.allMatches(body).length) : 0);
        if (s == 0) {
          all = false;
          break;
        }
        score += s;
      }
      if (all) scored.add((score, LawHit(law, n, i, _snippet(n, words))));
    }
  }
  scored.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final s in scored) s.$2];
}

String _snippet(LawEntry n, List<String> words) {
  final String text = n.plain.replaceAll('\n', ' ');
  int at = -1;
  final RegExp word = RegExp(r'[A-Za-zÄÖÜäöüß0-9]+');
  for (final m in word.allMatches(text)) {
    final String k = foldAe(normalizeForSearch(m[0]!));
    if (words.any((w) => k.contains(w))) {
      at = m.start;
      break;
    }
  }
  if (at < 0) return text.length > 160 ? '${text.substring(0, 160)} …' : text;
  final int start = max(0, at - 60);
  final int end = min(text.length, at + 120);
  return '${start > 0 ? '… ' : ''}${text.substring(start, end).trim()}'
      '${end < text.length ? ' …' : ''}';
}

class LawSearchPage extends StatefulWidget {
  /// Nur in diesem Gesetz suchen (Kürzel), sonst in allen.
  final String? only;
  const LawSearchPage({super.key, this.only});

  @override
  State<LawSearchPage> createState() => _LawSearchPageState();
}

class _LawSearchPageState extends State<LawSearchPage> {
  final TextEditingController _query = TextEditingController();
  late final Future<List<Law>> _laws = widget.only == null
      ? LawLibrary.all()
      : LawLibrary.load(widget.only!).then((l) => [l]);

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: _background(context),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: TextField(
          controller: _query,
          autofocus: true,
          cursorColor: Colors.white,
          style: const TextStyle(color: Colors.white, fontSize: 18),
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'In den Gesetzen suchen',
            hintStyle: TextStyle(color: Colors.white70),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (_query.text.isNotEmpty)
            IconButton(
              tooltip: 'Leeren',
              icon: const Icon(TablerIcons.x),
              onPressed: () => setState(() => _query.clear()),
            ),
        ],
      ),
      body: FutureBuilder<List<Law>>(
        future: _laws,
        builder: (context, snapshot) {
          final List<Law>? laws = snapshot.data;
          if (laws == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final String query = _query.text;
          if (query.trim().isEmpty) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                  _side(context) + 8, 24, _side(context) + 8, 0),
              child: Text(
                  'Suche nach Wörtern wie „Rufzeichen“ oder „Remote“ oder '
                  'nach einer Vorschrift wie „§ 16 AFuV“.',
                  style: theme.bodyMedium?.copyWith(color: context.mutedText)),
            );
          }
          final List<LawHit> hits = searchLaws(laws, query);
          final bool Function(String) highlight = lawMatcher(query);
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(_side(context), 8, _side(context), 24),
            itemCount: hits.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  child: Text(
                      hits.isEmpty
                          ? 'Nichts gefunden.'
                          : hits.length == 1
                              ? '1 Vorschrift'
                              : '${hits.length} Vorschriften',
                      style:
                          theme.bodySmall?.copyWith(color: context.mutedText)),
                );
              }
              final LawHit h = hits[i - 1];
              return Card(
                elevation: 1,
                margin: const EdgeInsets.only(top: 8),
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (context) => LawNormPage(
                          law: h.law, initialIndex: h.index, query: query))),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(
                                text: '${h.norm.bez} ${h.law.abk}  ',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            ...highlighted(h.norm.title, highlight),
                          ]),
                          style: theme.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(children: highlighted(h.snippet, highlight)),
                          style: theme.bodySmall?.copyWith(
                              color: context.softText, height: LINE_HEIGHT),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
