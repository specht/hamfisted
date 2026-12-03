// Suche in den Prüfungsfragen: Wörter aus Frage, Antworten und Erklärung
// oder eine Fragennummer (AC108) bzw. ein Kapitelkürzel (AC1).
import 'dart:math';

import 'package:flutter/material.dart';
import 'icons.dart';

import 'aid_search.dart' show normalizeForSearch, foldAe;
import 'data.dart';
import 'question_detail.dart';
import 'question_text.dart';

/// Formeltext ohne TeX-Befehle, damit „U = R \cdot I“ als „U R I“ und
/// „\text{Ohm}“ als „Ohm“ gefunden wird.
String plainForSearch(String s) => s
    .replaceAll(RegExp(r'</?u>'), ' ')
    .replaceAll(RegExp(r'\\[A-Za-z]+'), ' ')
    .replaceAll(RegExp(r'[{}_^$\\\[\]]'), ' ');

String _key(String s) => foldAe(normalizeForSearch(plainForSearch(s)));

class _Entry {
  final String qid;
  final String number; // AC108, klein geschrieben
  final String question;
  final String correct;
  final String others;
  final String explanation;
  _Entry(this.qid, this.number, this.question, this.correct, this.others,
      this.explanation);
}

class QuestionSearchHit {
  final String qid;

  /// Nur in der Erklärung gefunden, nicht in Frage oder Antworten.
  final bool onlyInExplanation;
  const QuestionSearchHit(this.qid, {this.onlyInExplanation = false});
}

class QuestionSearchIndex {
  final List<_Entry> _entries;
  QuestionSearchIndex._(this._entries);

  factory QuestionSearchIndex.build(
      Map<String, dynamic> questions, Map<String, dynamic> explanations) {
    final List<_Entry> entries = [];
    for (final MapEntry(key: qid, value: q) in questions.entries) {
      final List answers = (q['answers'] ?? const []) as List;
      entries.add(_Entry(
        qid,
        displayQid(qid).toLowerCase(),
        _key(q['question'] as String? ?? ''),
        answers.isEmpty ? '' : _key(answers.first as String),
        _key(answers.skip(1).join(' ')),
        _key((explanations[qid]?['md'] as String?) ?? ''),
      ));
    }
    return QuestionSearchIndex._(entries);
  }

  static QuestionSearchIndex? _instance;
  static QuestionSearchIndex get instance => _instance ??=
      QuestionSearchIndex.build(GlobalData.questions!['questions'],
          GlobalData.explanations);

  /// Ob [word] (aus dem Text einer Frage) zu einem Suchwort passt.
  static bool Function(String) matcher(String query) {
    final List<String> words = queryWords(query);
    return (String word) {
      final String k = foldAe(normalizeForSearch(word));
      return k.isNotEmpty && words.any((w) => k.contains(w));
    };
  }

  static List<String> queryWords(String query) => foldAe(
          normalizeForSearch(query))
      .split(RegExp(r'[\s,.]+'))
      .where((w) => w.isNotEmpty)
      .toList();

  /// Treffer, beste zuerst. [area]: erster Buchstabe der Fragennummer
  /// (N, E, A, B, V) oder null für alle.
  List<QuestionSearchHit> search(String query, {String? area}) {
    final String q = query.trim().toLowerCase().replaceAll(' ', '');
    final List<String> words = queryWords(query);
    if (words.isEmpty) return const [];
    // Fragennummer oder Kapitelkürzel: AC108, ac1, VD7
    final bool numberLike = RegExp(r'^[nebav][a-k]\d{0,3}$').hasMatch(q);

    final List<(int, QuestionSearchHit)> scored = [];
    for (final _Entry e in _entries) {
      if (area != null && !e.number.startsWith(area.toLowerCase())) continue;
      if (numberLike && e.number.startsWith(q)) {
        scored.add((e.number == q ? 1000 : 500, QuestionSearchHit(e.qid)));
        continue;
      }
      int score = 0;
      bool inText = false;
      bool all = true;
      for (final String w in words) {
        int s = 0;
        if (e.question.contains(w)) s += _starts(e.question, w) ? 4 : 3;
        if (e.correct.contains(w)) s += _starts(e.correct, w) ? 3 : 2;
        if (e.others.contains(w)) s += 1;
        if (s > 0) inText = true;
        if (e.explanation.contains(w)) s += 1;
        if (s == 0) {
          all = false;
          break;
        }
        score += s;
      }
      if (!all) continue;
      scored.add((
        score,
        QuestionSearchHit(e.qid, onlyInExplanation: !inText),
      ));
    }
    // Treffer nur in der Erklärung immer hinter Treffern in Frage/Antworten
    scored.sort((a, b) {
      if (a.$2.onlyInExplanation != b.$2.onlyInExplanation) {
        return a.$2.onlyInExplanation ? 1 : -1;
      }
      return b.$1 != a.$1 ? b.$1.compareTo(a.$1) : a.$2.qid.compareTo(b.$2.qid);
    });
    return [for (final s in scored) s.$2];
  }

  static bool _starts(String text, String w) =>
      text.startsWith(w) || text.contains(' $w');
}

class QuestionSearchPage extends StatefulWidget {
  /// Suchbegriff beim Öffnen (für Bildschirmfotos)
  final String initialQuery;
  const QuestionSearchPage({super.key, this.initialQuery = ''});

  @override
  State<QuestionSearchPage> createState() => _QuestionSearchPageState();
}

class _QuestionSearchPageState extends State<QuestionSearchPage> {
  late final TextEditingController _query =
      TextEditingController(text: widget.initialQuery);
  String? _area;

  static const List<(String?, String)> _areas = [
    (null, 'Alle'),
    ('N', 'Technik N'),
    ('E', 'Technik E'),
    ('A', 'Technik A'),
    ('B', 'Betrieb'),
    ('V', 'Vorschriften'),
  ];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String query = _query.text;
    final List<QuestionSearchHit> hits =
        QuestionSearchIndex.instance.search(query, area: _area);
    final bool Function(String) highlight = QuestionSearchIndex.matcher(query);
    final TextTheme theme = Theme.of(context).textTheme;
    final double side =
        max(8, (MediaQuery.sizeOf(context).width - textColumnWidth) / 2);

    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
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
            hintText: 'Fragen durchsuchen',
            hintStyle: TextStyle(color: Colors.white70),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (query.isNotEmpty)
            IconButton(
              tooltip: 'Leeren',
              icon: const Icon(AppIcons.x),
              onPressed: () => setState(() => _query.clear()),
            ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(side, 8, side, 0),
            child: Row(children: [
              for (final (area, label) in _areas)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    // Chip blendet sonst den letzten Buchstaben aus, weil
                    // die Breite um Bruchteile eines Pixels zu knapp ist
                    label: Text(label, overflow: TextOverflow.visible),
                    selected: _area == area,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _area = area),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: query.trim().isEmpty
                ? Padding(
                    padding: EdgeInsets.fromLTRB(side + 8, 24, side + 8, 0),
                    child: Text(
                        'Suche nach Wörtern aus Frage, Antworten oder '
                        'Erklärung oder nach einer Fragennummer wie AC108.',
                        style: theme.bodyMedium
                            ?.copyWith(color: context.mutedText)),
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 24),
                    itemCount: hits.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                          child: Text(
                            hits.isEmpty
                                ? 'Keine Frage gefunden.'
                                : hits.length == 1
                                    ? '1 Frage'
                                    : '${hits.length} Fragen',
                            style: theme.bodySmall
                                ?.copyWith(color: context.mutedText),
                          ),
                        );
                      }
                      return _HitTile(hits[i - 1], highlight: highlight);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _HitTile extends StatelessWidget {
  final QuestionSearchHit hit;
  final bool Function(String) highlight;
  const _HitTile(this.hit, {required this.highlight});

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> q = GlobalData.questions!['questions'][hit.qid];
    final List answers = (q['answers'] ?? const []) as List;
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle body =
        theme.bodyMedium!.copyWith(height: LINE_HEIGHT, fontSize: 15);
    final TextStyle small = theme.bodySmall!
        .copyWith(height: LINE_HEIGHT, color: context.softText, fontSize: 13);
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(top: 8),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (context) => QuestionDetailPage(qid: hit.qid))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              QuestionText(
                q['question'] as String? ?? '',
                style: body,
                highlight: highlight,
                lead: TextSpan(
                    text: '${displayQid(hit.qid)}   ',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 6),
                  child: Icon(AppIcons.check, size: 16, color: context.green),
                ),
                Expanded(
                  child: answers.isEmpty
                      ? Text('Antworten als Bild', style: small)
                      : QuestionText(answers.first as String,
                          style: small, highlight: highlight),
                ),
              ]),
              if (hit.onlyInExplanation)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Gefunden in der Erklärung',
                      style: small.copyWith(fontStyle: FontStyle.italic)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
