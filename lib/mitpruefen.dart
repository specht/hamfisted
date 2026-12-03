// Mitprüfen: Lernende, die sich auskennen, beurteilen Erklärungen, die noch
// nicht bestätigt sind. Erst die Frage beantworten (nur dann zählt die Stimme
// für die Bestätigung), dann die Erklärung lesen und abstimmen.

import 'dart:math';

import 'package:flutter/material.dart';

import 'app_menu.dart';
import 'crowd.dart';
import 'data.dart';
import 'explanation.dart' hide displayQid;
import 'icons.dart';
import 'question_text.dart';
import 'screenshot_mode.dart' show kScreenshotMode;
import 'question_search.dart' show QuestionSearchIndex;
import 'vote_panel.dart' show defaultCrowdClient;
import 'srs.dart';

/// Vom Nutzer gewählte Fachgebiete (Kapitel-IDs), oben in der Übersicht.
const String _AREAS_KEY = 'mitpruefen_fachgebiete';

/// Wie CROWD_MIN_OK in scripts/check_explanations.py: so viele gültige
/// „stimmt“ ohne offenen Einwand, dann wird die Erklärung bestätigt.
const int CROWD_MIN_OK = 5;

/// Hinweis auf den Prüfmodus gezeigt und weggetippt: nie wieder zeigen.
const String _INVITE_KEY = 'mitpruefen_eingeladen';

/// Ab so vielen Fragen und diesem Anteil auf Anhieb richtig gilt jemand als
/// sattelfest genug für die Einladung.
const int INVITE_MIN_QUESTIONS = 50;
const double INVITE_MIN_SHARE = 0.85;

/// Die Fragen, die zum ersten Mal beantwortet wurden, und davon auf Anhieb
/// sicher gewusst (richtig, ohne „unsicher“). Aus dem Antwortprotokoll.
(int, int) firstTryStats() {
  final Map<String, int> first = {};
  for (final entry in GlobalData.reviewLog?.values ?? const []) {
    if (entry is! List || entry.length < 3) continue;
    first.putIfAbsent(entry[0] as String, () => entry[2] as int);
  }
  final int known = first.values.where((r) => r >= Rating.good.value).length;
  return (first.length, known);
}

bool get shouldInviteToCheck {
  if (GlobalData.configBox.get(_INVITE_KEY) == true) return false;
  final (int seen, int known) = firstTryStats();
  return seen >= INVITE_MIN_QUESTIONS && known / seen >= INVITE_MIN_SHARE;
}

Future<void> _inviteAnswered() => GlobalData.configBox.put(_INVITE_KEY, true);

final PopupMenuItem<String> checkMenuItem =
    menuEntry('mitpruefen', AppIcons.clipboard_check, 'Erklärungen prüfen');

void openCheckExplanations(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => const CheckExplanationsPage()));

/// Einmaliger Hinweis oben in der Übersicht für alle, die viele Fragen auf
/// Anhieb wissen: Es gibt jetzt „Erklärungen prüfen“ im Menü. [onClose] baut die Übersicht neu.
class CheckInvitationCard extends StatelessWidget {
  final VoidCallback onClose;
  const CheckInvitationCard({super.key, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final (int seen, int known) = firstTryStats();
    final TextTheme theme = Theme.of(context).textTheme;
    return Card(
      elevation: 1,
      surfaceTintColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(AppIcons.clipboard_check, color: context.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Du kennst dich aus',
                    style: theme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
              '$known von $seen Fragen hast du auf Anhieb gewusst. Die '
              'Erklärungen in der App sind KI-Entwürfe, und gerade Leute, '
              'die sich auskennen, finden ihre Fehler. Dafür gibt es im Menü '
              'jetzt „Erklärungen prüfen“.',
              style: theme.bodyMedium?.copyWith(height: LINE_HEIGHT),
            ),
            SizedBox(
              width: double.infinity,
              child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                TextButton(
                  onPressed: () async {
                    await _inviteAnswered();
                    onClose();
                  },
                  child: const Text('Später'),
                ),
                // direkt hin, statt im Menü suchen zu lassen
                FilledButton(
                  onPressed: () async {
                    // erst öffnen, solange die Karte noch steht
                    openCheckExplanations(context);
                    await _inviteAnswered();
                    onClose();
                  },
                  child: const Text('Erklärungen prüfen'),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stand der Erklärungen

/// Stand einer Erklärung aus Sicht der Prüfenden.
enum ReviewStatus {
  open('Noch zu prüfen'),
  disputed('Einwand offen'),
  enough('Genug Bestätigungen'),
  confirmed('Bestätigt'),
  mineOk('Von dir bestätigt'),
  mineWrong('Von dir gemeldet');

  final String label;
  const ReviewStatus(this.label);

  /// Lohnt einen (weiteren) Blick: noch nicht genug Stimmen oder umstritten,
  /// und man hat selbst noch nicht abgestimmt.
  bool get needsReview => this == open || this == disputed;
  bool get mine => this == mineOk || this == mineWrong;
}

/// Stimmen vom Server: je Frage gültige „stimmt“ und Einwände zur aktuellen
/// Fassung, dazu die eigenen. [online] false: Server nicht erreichbar, dann
/// zählt nur der Stand dieser App-Version.
class ReviewData {
  final Map<String, ({int ok, int falsch})> summary;
  final Map<String, Vote> mine;
  final bool online;
  const ReviewData(this.summary, this.mine, {this.online = true});
  static const ReviewData offline = ReviewData({}, {}, online: false);

  static Future<ReviewData> load([CrowdClient? client]) async {
    if (kScreenshotMode) return _screenshotData();
    final CrowdClient c = client ?? defaultCrowdClient;
    try {
      final summary = await c.summary();
      final List<MyVote> votes = await c.myVotes();
      return ReviewData(summary, {
        for (final v in votes)
          if (v.current) v.qid: v.vote
      });
    } catch (_) {
      return offline;
    }
  }

  ReviewStatus statusOf(String qid) {
    switch (mine[qid]) {
      case Vote.ok:
        return ReviewStatus.mineOk;
      case Vote.falsch:
        return ReviewStatus.mineWrong;
      case null:
    }
    final Map<String, dynamic>? e = explanationFor(qid);
    if (e != null && !_isOpen(e)) return ReviewStatus.confirmed;
    final s = summary[qid];
    if (s != null && s.falsch > 0) return ReviewStatus.disputed;
    if (s != null && s.ok >= CROWD_MIN_OK) return ReviewStatus.enough;
    return ReviewStatus.open;
  }

  /// Zum Prüfen: was noch Stimmen braucht, umstrittene zuerst, dann solche
  /// mit internem Unsicher-Hinweis (dort lohnt ein kundiger Blick am meisten).
  List<String> toReview(Iterable<String> qids) {
    int rank(String q) =>
        (statusOf(q) == ReviewStatus.disputed ? 0 : 2) +
        (explanationFor(q)?['unsicher'] != null ? 0 : 1);
    return [
      for (final q in qids)
        if (statusOf(q).needsReview) q
    ]..sort((a, b) => rank(a).compareTo(rank(b)));
  }
}

/// Bildschirmfotos: ein gleichbleibender, glaubwürdiger Stand ohne Server.
ReviewData _screenshotData() {
  final Random r = Random(1750);
  final Map<String, ({int ok, int falsch})> summary = {};
  final Map<String, Vote> mine = {};
  for (final qid in GlobalData.explanations.keys) {
    final double x = r.nextDouble();
    if (x < 0.35) continue;
    summary[qid] = (ok: r.nextInt(CROWD_MIN_OK + 2), falsch: x > 0.95 ? 1 : 0);
    if (x > 0.9 && x <= 0.95) mine[qid] = Vote.ok;
  }
  return ReviewData(summary, mine);
}

bool _isOpen(Map<String, dynamic> e) =>
    e['status'] != 'bestaetigt' && e['status'] != 'geprueft';

class _StatusLabel extends StatelessWidget {
  final ReviewStatus status;

  /// Gültige „stimmt“ bisher; null, wenn unbekannt (ohne Server).
  final int? confirmations;
  const _StatusLabel(this.status, {this.confirmations});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (status) {
      ReviewStatus.open => (AppIcons.pencil, context.accent),
      ReviewStatus.disputed => (AppIcons.alert_triangle, context.warn),
      ReviewStatus.enough => (AppIcons.users, context.mutedText),
      ReviewStatus.confirmed => (AppIcons.users, context.green),
      ReviewStatus.mineOk => (AppIcons.check, context.green),
      ReviewStatus.mineWrong => (AppIcons.flag, context.red),
    };
    final int? ok = confirmations;
    // Noch zu prüfen: wie viele Bestätigungen es schon gibt (gefüllte Punkte)
    // und wie viele noch fehlen
    if (status == ReviewStatus.open && ok != null) {
      final int missing = max(1, CROWD_MIN_OK - ok);
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (int k = 0; k < CROWD_MIN_OK; k++)
          Container(
            width: 9,
            height: 9,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: k < ok ? context.markGreen : Colors.transparent,
              border: Border.all(
                  color: k < ok ? context.markGreen : context.mutedText,
                  width: 1.2),
            ),
          ),
        const SizedBox(width: 5),
        Text(
            missing == 1
                ? 'noch 1 Bestätigung nötig'
                : 'noch $missing Bestätigungen nötig',
            style: TextStyle(fontSize: 13, color: color)),
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 4),
      Text(status.label, style: TextStyle(fontSize: 13, color: color)),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Themen

/// Bereiche zum Prüfen. Technik als ein Baum über alle Klassen (Kapitel der
/// Klasse A enthalten die Fragen von N und E).
const List<(String, String)> reviewAreas = [
  ('2024/TA', 'Technik'),
  ('2024/1', 'Betrieb'),
  ('2024/2', 'Vorschriften'),
];

List<String> _children(String hid) =>
    List<String>.from(GlobalData.questions!['children'][hid] ?? const []);

String _heading(String hid) =>
    (GlobalData.questions!['headings'][hid] ?? '') as String;

/// Fragen eines Kapitels, zu denen es eine Erklärung gibt.
List<String> _questionsOf(String hid) => [
      for (final q
          in GlobalData.questions!['questions_for_hid'][hid] ?? const [])
        if (explanationFor(q as String) != null) q
    ];

List<String> get _myAreas =>
    List<String>.from(GlobalData.configBox.get(_AREAS_KEY) ?? const []);

Future<void> _setMyArea(String hid, bool on) => GlobalData.configBox
    .put(_AREAS_KEY, [..._myAreas.where((h) => h != hid), if (on) hid]);

String _countLine(ReviewData data, List<String> qids) {
  final int todo = qids.where((q) => data.statusOf(q).needsReview).length;
  final int mine = qids.where((q) => data.statusOf(q).mine).length;
  return [
    todo == 0 ? 'nichts mehr zu prüfen' : '$todo noch zu prüfen',
    if (mine > 0) '$mine von dir',
  ].join(' · ');
}

Widget _hint(BuildContext context, String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(text,
          style: Theme.of(context)
              .textTheme
              .bodyMedium!
              .copyWith(color: context.mutedText, height: LINE_HEIGHT)),
    );

Widget _sectionTitle(BuildContext context, String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(color: context.accent, fontWeight: FontWeight.bold)),
    );

/// Eine Zeile der Textspalte: mittig, aber immer so breit wie die Spalte,
/// sonst rücken kurze Einträge (EC109) zur Mitte.
Widget _column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: textColumnWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );

/// Übersicht: Suche, eigene Fachgebiete, alle Themen mit ihrem Stand.
class CheckExplanationsPage extends StatefulWidget {
  final CrowdClient? client;
  const CheckExplanationsPage({super.key, this.client});

  @override
  State<CheckExplanationsPage> createState() => _CheckExplanationsPageState();
}

class _CheckExplanationsPageState extends State<CheckExplanationsPage> {
  ReviewData? _data;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final ReviewData d = await ReviewData.load(widget.client);
    if (mounted) setState(() => _data = d);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _reload();
  }

  void _runSearch(String term) {
    final String t = term.trim();
    if (t.isEmpty) return;
    final List<String> hits = [
      for (final h in QuestionSearchIndex.instance.search(t))
        if (explanationFor(h.qid) != null) h.qid
    ];
    _open(TopicPage(title: '„$t“', qids: hits, client: widget.client));
  }

  Widget _topicTile(ReviewData data, String hid, {bool dense = false}) {
    final List<String> qids = _questionsOf(hid);
    return ListTile(
      dense: dense,
      title: Text(_heading(hid)),
      subtitle: Text(_countLine(data, qids)),
      trailing: const Icon(AppIcons.chevron_right),
      onTap: () => _open(TopicPage(
          title: _heading(hid), qids: qids, hid: hid, client: widget.client)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ReviewData? data = _data;
    final List<Widget> children = [
      _hint(
          context,
          'Such dir Themen aus, in denen du dich auskennst. Zu jeder '
          'Erklärung beantwortest du erst die Frage und sagst dann, ob die '
          'Erklärung stimmt. Ein begründetes „Nein“ hilft genauso viel wie '
          'ein „Ja“.'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          onSubmitted: _runSearch,
          decoration: InputDecoration(
            hintText: 'Begriff suchen, z. B. Dipol, SWR, Rufzeichen',
            prefixIcon: const Icon(AppIcons.search),
            filled: true,
            fillColor: context.cardColor,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ),
    ];
    if (data == null) {
      children.add(const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ));
    } else {
      if (!data.online) {
        children.add(_hint(
            context,
            'Die Stimmen sind gerade nicht abrufbar. Du siehst den Stand '
            'dieser App-Version; abstimmen geht wieder mit Verbindung.'));
      }
      final List<String> mine = _myAreas;
      if (mine.isNotEmpty) {
        children.add(_sectionTitle(context, 'Deine Fachgebiete'));
        for (final hid in mine) {
          children.add(_topicTile(data, hid));
        }
      }
      for (final (root, name) in reviewAreas) {
        children.add(_sectionTitle(context, name));
        for (final chapter in _children(root)) {
          final List<String> subs = _children(chapter);
          if (subs.isEmpty) {
            children.add(_topicTile(data, chapter));
            continue;
          }
          children.add(ExpansionTile(
            title: Text(_heading(chapter)),
            subtitle: Text(_countLine(data, _questionsOf(chapter))),
            shape: const Border(),
            children: [
              for (final sub in subs)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: _topicTile(data, sub, dense: true),
                ),
            ],
          ));
        }
      }
    }
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        title: const Text('Erklärungen prüfen'),
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: contentPadding(context, safeBottom: true),
        children: [for (final c in children) _column(c)],
      ),
    );
  }
}

/// Ein Thema (oder Suchergebnis): jede Erklärung mit ihrem Stand, was noch
/// Stimmen braucht zuerst.
class TopicPage extends StatefulWidget {
  final String title;
  final List<String> qids;

  /// Kapitel, wenn es ein Thema ist (dann als Fachgebiet wählbar).
  final String? hid;
  final CrowdClient? client;

  const TopicPage(
      {super.key,
      required this.title,
      required this.qids,
      this.hid,
      this.client});

  @override
  State<TopicPage> createState() => _TopicPageState();
}

class _TopicPageState extends State<TopicPage> {
  /// Längere Suchergebnisse kürzen: niemand prüft 300 Einträge am Stück
  static const int maxEntries = 60;
  ReviewData? _data;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final ReviewData d = await ReviewData.load(widget.client);
    if (mounted) setState(() => _data = d);
  }

  Future<void> _review(List<String> queue) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ReviewFlowPage(queue: queue, title: widget.title)));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final ReviewData? data = _data;
    final TextTheme theme = Theme.of(context).textTheme;
    final List<Widget> children = [];
    if (widget.hid != null) {
      final bool on = _myAreas.contains(widget.hid);
      children.add(SwitchListTile(
        value: on,
        title: const Text('Mein Fachgebiet'),
        subtitle: const Text('Steht dann oben in der Übersicht'),
        onChanged: (v) async {
          await _setMyArea(widget.hid!, v);
          setState(() {});
        },
      ));
    }
    if (data == null) {
      children.add(const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ));
    } else if (widget.qids.isEmpty) {
      children.add(_hint(context, 'Keine Erklärungen gefunden.'));
    } else {
      final List<String> todo = data.toReview(widget.qids);
      final List<String> rest = [
        for (final q in widget.qids)
          if (!data.statusOf(q).needsReview) q
      ];
      if (!data.online) {
        children.add(_hint(
            context,
            'Die Stimmen sind gerade nicht abrufbar. Du siehst den Stand '
            'dieser App-Version.'));
      }
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(children: [
          Expanded(
              child:
                  Text(_countLine(data, widget.qids), style: theme.bodyMedium)),
          if (todo.isNotEmpty)
            FilledButton(
              onPressed: () => _review(todo),
              child: Text('Prüfen (${todo.length})'),
            ),
        ]),
      ));
      final List<String> shown = [...todo, ...rest];
      for (final qid in shown.take(maxEntries)) {
        children.add(InkWell(
          onTap: () => _review([qid]),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                QuestionText(
                  GlobalData.questions!['questions'][qid]['question']
                          as String? ??
                      '',
                  style: theme.bodyMedium!.copyWith(height: LINE_HEIGHT),
                  lead: TextSpan(
                      text: '${displayQid(qid)}   ',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 4),
                _StatusLabel(data.statusOf(qid),
                    confirmations:
                        data.online ? (data.summary[qid]?.ok ?? 0) : null),
              ],
            ),
          ),
        ));
        children.add(const Divider(height: 1, indent: 16, endIndent: 16));
      }
      if (shown.length > maxEntries) {
        children.add(_hint(
            context,
            '${shown.length - maxEntries} weitere Treffer. Such genauer, '
            'oder prüf erst diese.'));
      }
    }
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: contentPadding(context, safeBottom: true),
        children: [for (final c in children) _column(c)],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Prüfen: Frage beantworten, Erklärung lesen, abstimmen

class ReviewFlowPage extends StatefulWidget {
  final List<String> queue;
  final String title;

  /// Nur für Bildschirmfotos: diese Antwort gleich antippen.
  final int? screenshotAnswer;

  const ReviewFlowPage(
      {super.key,
      required this.queue,
      required this.title,
      this.screenshotAnswer});

  @override
  State<ReviewFlowPage> createState() => _ReviewFlowPageState();
}

class _ReviewFlowPageState extends State<ReviewFlowPage> {
  final Random _random = Random();
  final ScrollController _scroll = ScrollController();
  int _index = 0;
  List<int> _order = [0, 1, 2, 3];
  int? _tapped;
  bool _explanationOpen = true;

  String? get _qid =>
      _index < widget.queue.length ? widget.queue[_index] : null;

  @override
  void initState() {
    super.initState();
    _order.shuffle(_random);
    _tapped = widget.screenshotAnswer;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _next() {
    setState(() {
      _index++;
      _order = [0, 1, 2, 3]..shuffle(_random);
      _tapped = null;
      _explanationOpen = true;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _answer(int i) {
    if (_tapped != null || _qid == null) return;
    // Zählt wie im Quiz für den Lernstand
    GlobalData.instance
        .reviewQuestion(_qid!, i == 0 ? Rating.good : Rating.again);
    setState(() => _tapped = i);
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final String? qid = _qid;
    final bool answered = _tapped != null;
    final bool correct = _tapped == 0;
    final int n = widget.queue.length;
    final List<Widget> children = [];

    if (qid == null) {
      children.add(_column(Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(n == 1 ? 'Danke fürs Prüfen!' : 'Alle $n durchgesehen. Danke!',
                style: theme.titleMedium),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Zurück zum Thema'),
            ),
          ],
        ),
      )));
    } else {
      if (n > 1) {
        children.add(_column(_hint(context, '${_index + 1} von $n')));
      }
      children.add(getQuestionWidget(qid));
      children.add(const Divider());
      for (int k = 0; k < 4; k++) {
        final int i = _order[k];
        children.add(_ChoiceCard(
          qid: qid,
          i: i,
          letter: 'ABCD'[k],
          state: !answered
              ? _Choice.open
              : i == 0
                  ? _Choice.correct
                  : i == _tapped
                      ? _Choice.wrong
                      : _Choice.other,
          onTap: () => _answer(i),
        ));
      }
      if (answered) {
        if (!correct) {
          children.add(_column(_hint(
              context,
              'Das war nicht die richtige Antwort. Du kannst trotzdem '
              'abstimmen; für die Bestätigung zählen aber nur Stimmen nach '
              'einer richtigen Antwort.')));
        }
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _column(ExplanationCard(
            qid: qid,
            answered: correct,
            expanded: _explanationOpen,
            linkToAllVotes: false,
            confirm: true,
            onExpansionChanged: (v) => setState(() => _explanationOpen = v),
          )),
        ));
      }
      final bool last = _index == n - 1;
      children.add(_column(Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Align(
          alignment: Alignment.centerRight,
          child: answered
              ? FilledButton.icon(
                  onPressed: last ? () => Navigator.of(context).pop() : _next,
                  iconAlignment: IconAlignment.end,
                  icon: Icon(last ? AppIcons.check : AppIcons.chevron_right),
                  label: Text(last ? 'Fertig' : 'Nächste Erklärung'),
                )
              : TextButton(
                  onPressed: last ? () => Navigator.of(context).pop() : _next,
                  child: const Text('Überspringen'),
                ),
        ),
      )));
    }

    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        controller: _scroll,
        padding: contentPadding(context, safeBottom: true),
        children: children,
      ),
    );
  }
}

enum _Choice { open, correct, wrong, other }

/// Antwortkarte im Stil des Quiz: Buchstabe, nach dem Antworten Haken bzw.
/// Kreuz in Grün bzw. Rot.
class _ChoiceCard extends StatelessWidget {
  final String qid;
  final int i;
  final String letter;
  final _Choice state;
  final VoidCallback onTap;

  const _ChoiceCard({
    required this.qid,
    required this.i,
    required this.letter,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color? base = switch (state) {
      _Choice.correct => GREEN,
      _Choice.wrong => RED,
      _ => null,
    };
    return LayoutBuilder(builder: (context, constraints) {
      final double width = min(constraints.maxWidth, textColumnWidth);
      final double r = answerBadgeRadius(context);
      // Wie im Quiz: Fläche ungefärbt, nur Rand und Kreis zeigen das Ergebnis
      return Center(
        child: SizedBox(
          width: width,
          child: Card(
            elevation: 1,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
                side: BorderSide(
                    color: base == null
                        ? Colors.transparent
                        : context.tint(base, 0.5),
                    width: 1.5),
                borderRadius: BorderRadius.circular(8)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: state == _Choice.open ? onTap : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(7),
                    child: base != null
                        ? answerMark(context, correct: state == _Choice.correct)
                        : CircleAvatar(
                            radius: r,
                            backgroundColor: context.tint(PRIMARY, 0.9),
                            child: Text(letter,
                                style: TextStyle(
                                    fontSize: answerBadgeFontSize(context),
                                    color: context.textColor)),
                          ),
                  ),
                  SizedBox(
                    width: answerTextWidth(context, width),
                    child: getAnswerWidget(qid, i),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
