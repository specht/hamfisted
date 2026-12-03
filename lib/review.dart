// Prüfseite für Erklärungen, nur in Dev-Builds: Fortschritt, Erklärungen nach
// Typ, unsichere zuerst, und eine zufällige Stichprobe zum Gegenlesen.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import 'data.dart';
import 'question_detail.dart';
import 'question_text.dart';

/// Dev-Builds setzen HAMFISTED_API (siehe crowd.dart); Store-Builds nicht.
const bool isDevBuild = String.fromEnvironment('HAMFISTED_API') != '';

/// Reihenfolge und Anzeige der Erklärungstypen.
const List<(String, String)> reviewTypes = [
  ('rechnung', 'Rechnung'),
  ('verstaendnis', 'Verständnis'),
  ('vorschrift', 'Vorschrift'),
];

class ReviewEntry {
  final String qid;
  final String typ;
  final bool checked;

  /// Von Lernenden bestätigt (status: bestaetigt). Gilt wie geprüft als
  /// erledigt.
  final bool confirmed;
  final String? unsicher;

  bool get done => checked || confirmed;

  const ReviewEntry(
      {required this.qid,
      required this.typ,
      required this.checked,
      this.confirmed = false,
      this.unsicher});
}

class ReviewData {
  final int questionCount;
  final Map<String, List<ReviewEntry>> byType;

  ReviewData(this.questionCount, this.byType);

  factory ReviewData.from(
      Map<String, dynamic> questions, Map<String, dynamic> explanations) {
    final Map<String, List<ReviewEntry>> byType = {
      for (final (typ, _) in reviewTypes) typ: [],
    };
    explanations.forEach((qid, e) {
      if (!questions.containsKey(qid)) return;
      final String typ = e['typ'] as String? ?? 'verstaendnis';
      final String? unsicher = e['unsicher'] as String?;
      (byType[typ] ??= []).add(ReviewEntry(
        qid: qid,
        typ: typ,
        checked: e['status'] == 'geprueft',
        confirmed: e['status'] == 'bestaetigt',
        unsicher: unsicher,
      ));
    });
    // Offene vor erledigten, darin unsichere zuerst, sonst nach Nummer
    int rank(ReviewEntry r) => r.done ? 2 : (r.unsicher != null ? 0 : 1);
    for (final list in byType.values) {
      list.sort((a, b) {
        final int c = rank(a).compareTo(rank(b));
        return c != 0 ? c : a.qid.compareTo(b.qid);
      });
    }
    return ReviewData(questions.length, byType);
  }

  Iterable<ReviewEntry> get all => byType.values.expand((l) => l);
  int get explained => all.length;
  int get checked => all.where((r) => r.checked).length;
  int get confirmed => all.where((r) => r.confirmed).length;
  int get uncertain => all.where((r) => !r.done && r.unsicher != null).length;

  /// Bis zu [perType] zufällige offene (weder geprüfte noch bestätigte)
  /// Erklärungen je Typ.
  List<ReviewEntry> sample(Random rng, {int perType = 5}) => [
        for (final (typ, _) in reviewTypes)
          ...((byType[typ] ?? const <ReviewEntry>[])
                  .where((r) => !r.done)
                  .toList()
                ..shuffle(rng))
              .take(perType),
      ];
}

const reviewMenuItem = PopupMenuItem<String>(
  value: 'review_explanations',
  child: ListTile(
    title: Text('Erklärungen prüfen'),
    visualDensity: VisualDensity.compact,
    leading: Icon(TablerIcons.clipboard_check),
  ),
);

void openReview(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (context) => const ReviewPage()));
}

class ReviewPage extends StatefulWidget {
  /// Für Tests; sonst GlobalData.
  final ReviewData? data;
  final Random? random;

  const ReviewPage({super.key, this.data, this.random});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  late final ReviewData data = widget.data ??
      ReviewData.from(
          (GlobalData.questions?['questions'] ?? const {})
              .cast<String, dynamic>(),
          GlobalData.explanations);
  late final Random rng = widget.random ?? Random();
  List<ReviewEntry>? _sample;

  void _drawSample() => setState(() => _sample = data.sample(rng));

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final List<Widget> children = [_progress(theme)];
    if (_sample != null) {
      children.add(_heading(theme, 'Stichprobe (${_sample!.length})',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                tooltip: 'Neu würfeln',
                icon: const Icon(TablerIcons.refresh),
                onPressed: _drawSample),
            IconButton(
                tooltip: 'Stichprobe schließen',
                icon: const Icon(TablerIcons.x),
                onPressed: () => setState(() => _sample = null)),
          ])));
      children.addAll(_sample!.map((r) => _ReviewTile(r, showType: true)));
    }
    for (final (typ, label) in reviewTypes) {
      final List<ReviewEntry> list = data.byType[typ] ?? const [];
      if (list.isEmpty) continue;
      children.add(_heading(theme, '$label (${list.length})'));
      children.addAll(list.map((r) => _ReviewTile(r)));
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: const Text('Erklärungen prüfen'),
        actions: [
          IconButton(
            tooltip: 'Stichprobe',
            icon: const Icon(TablerIcons.dice_5),
            onPressed: _drawSample,
          ),
        ],
      ),
      body: ListView(
        padding: contentPadding(context, safeBottom: true, bottom: 16)
            .add(const EdgeInsets.symmetric(horizontal: 12)),
        children: children,
      ),
    );
  }

  Widget _progress(TextTheme theme) {
    final int n = data.questionCount;
    final int e = data.explained;
    final int c = data.checked;
    final int b = data.confirmed;
    final String percent = n == 0 ? '0' : (100 * e / n).toStringAsFixed(1).replaceAll('.', ',');
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$e von $n Fragen haben eine Erklärung ($percent %)',
            style: theme.titleMedium),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Stack(children: [
            LinearProgressIndicator(
              value: n == 0 ? 0 : e / n,
              minHeight: 8,
              color: context.accent.withValues(alpha: 0.35),
              backgroundColor:
                  context.isDark ? Colors.white12 : Colors.grey[300],
            ),
            LinearProgressIndicator(
              value: n == 0 ? 0 : (c + b) / n,
              minHeight: 8,
              color: GREEN,
              backgroundColor: Colors.transparent,
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
            '$c geprüft · $b von Lernenden bestätigt · '
            '${e - c - b} Entwurf · ${data.uncertain} unsicher',
            style: theme.bodySmall?.copyWith(color: context.mutedText)),
      ]),
    );
  }

  Widget _heading(TextTheme theme, String text, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 4),
      child: Row(children: [
        Expanded(child: Text(text, style: theme.titleSmall)),
        if (trailing != null) trailing,
      ]),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  final ReviewEntry entry;
  final bool showType;
  const _ReviewTile(this.entry, {this.showType = false});

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic>? q =
        GlobalData.questions?['questions']?[entry.qid];
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle body =
        theme.bodyMedium!.copyWith(height: LINE_HEIGHT, fontSize: 15);
    final TextStyle small = theme.bodySmall!
        .copyWith(height: LINE_HEIGHT, color: context.softText, fontSize: 13);
    final String type = reviewTypes
        .firstWhere((t) => t.$1 == entry.typ, orElse: () => (entry.typ, entry.typ))
        .$2;
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(top: 8),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (context) => QuestionDetailPage(qid: entry.qid))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            QuestionText(
              q?['question'] as String? ?? entry.qid,
              style: body,
              lead: TextSpan(
                  text: '${displayQid(entry.qid)}   ',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (entry.done || entry.unsicher != null || showType)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1, right: 6),
                        child: Icon(
                            entry.checked
                                ? TablerIcons.rosette_discount_check
                                : entry.confirmed
                                    ? TablerIcons.users
                                    : entry.unsicher != null
                                    ? TablerIcons.alert_triangle
                                    : TablerIcons.file_text,
                            size: 16,
                            color: entry.done
                                ? GREEN
                                : entry.unsicher != null
                                    ? Colors.orange[800]
                                    : context.mutedText),
                      ),
                      Expanded(
                        child: Text(
                            [
                              if (showType) type,
                              if (entry.checked) 'geprüft',
                              if (entry.confirmed) 'von Lernenden bestätigt',
                              if (!entry.done && entry.unsicher != null)
                                entry.unsicher!,
                            ].join(' · '),
                            style: small),
                      ),
                    ]),
              ),
          ]),
        ),
      ),
    );
  }
}
