// Mitprüfen: Lernende, die sich auskennen, beurteilen Erklärungen, die noch
// nicht bestätigt sind. Erst die Frage beantworten (nur dann zählt die Stimme
// für die Bestätigung), dann die Erklärung lesen und abstimmen.

import 'dart:math';

import 'package:flutter/material.dart';

import 'app_menu.dart';
import 'data.dart';
import 'explanation.dart' hide displayQid;
import 'icons.dart';
import 'srs.dart';

/// Schon im Prüfmodus gezeigte Fragen; sie kommen dort nicht wieder.
const String _SEEN_KEY = 'mitpruefen_gesehen';

/// Einladung gezeigt und beantwortet (ja oder nein): nie wieder zeigen.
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

/// Einmalige Einladung oben in der Übersicht für alle, die viele Fragen auf
/// Anhieb wissen. [onClose] baut die Übersicht neu.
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
              'die sich auskennen, finden ihre Fehler. Hilfst du mit, sie '
              'zu prüfen?',
              style: theme.bodyMedium?.copyWith(height: LINE_HEIGHT),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                TextButton(
                  onPressed: () async {
                    await _inviteAnswered();
                    onClose();
                  },
                  child: const Text('Nein, danke'),
                ),
                TextButton(
                  onPressed: () async {
                    await _inviteAnswered();
                    onClose();
                    if (context.mounted) openCheckExplanations(context);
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

class CheckExplanationsPage extends StatefulWidget {
  /// Nur für Bildschirmfotos: diese Antwort gleich antippen.
  final int? screenshotAnswer;
  const CheckExplanationsPage({super.key, this.screenshotAnswer});

  @override
  State<CheckExplanationsPage> createState() => _CheckExplanationsPageState();
}

class _CheckExplanationsPageState extends State<CheckExplanationsPage> {
  final Random _random = Random();
  final ScrollController _scroll = ScrollController();
  String? _qid;
  List<int> _order = [0, 1, 2, 3];
  int? _tapped;
  bool _explanationOpen = true;

  @override
  void initState() {
    super.initState();
    _next();
    if (widget.screenshotAnswer != null) {
      _tapped = widget.screenshotAnswer;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<String> get _seen =>
      List<String>.from(GlobalData.configBox.get(_SEEN_KEY) ?? const []);

  /// Noch nicht bestätigte Erklärungen, die hier noch nicht dran waren.
  /// Solche mit einem Hinweis, was unsicher ist, kommen bevorzugt: Dort lohnt
  /// sich ein kundiger Blick am meisten.
  void _next() {
    if (_qid != null) {
      GlobalData.configBox.put(_SEEN_KEY, [..._seen, _qid!]);
    }
    final Set<String> seen = _seen.toSet();
    final List<String> open = [];
    final List<String> uncertain = [];
    final Map questions = GlobalData.questions!['questions'];
    for (final qid in questions.keys) {
      final Map<String, dynamic>? e = explanationFor(qid as String);
      if (e == null || seen.contains(qid)) continue;
      if (e['status'] == 'bestaetigt' || e['status'] == 'geprueft') continue;
      (e['unsicher'] != null ? uncertain : open).add(qid);
    }
    final List<String> pool =
        uncertain.isNotEmpty && (open.isEmpty || _random.nextBool())
            ? uncertain
            : open;
    setState(() {
      _qid = pool.isEmpty ? null : pool[_random.nextInt(pool.length)];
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
    final TextStyle hint = theme.bodyMedium!
        .copyWith(color: context.mutedText, height: LINE_HEIGHT);

    final List<Widget> children = [
      _column(Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Text(
          'Hier kommen Erklärungen, die noch niemand bestätigt hat. '
          'Beantworte die Frage, lies die Erklärung genau und sag, ob sie '
          'stimmt. Ein begründetes „Nein“ hilft genauso viel wie ein „Ja“; '
          'bestätige nur, was du selbst nachvollzogen hast.',
          style: hint,
        ),
      )),
    ];
    if (qid == null) {
      children.add(_column(Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
            'Du hast alle offenen Erklärungen gesehen. Danke fürs Prüfen!',
            style: theme.bodyLarge),
      )));
    } else {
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
          children.add(_column(Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Text(
                'Das war nicht die richtige Antwort. Du kannst trotzdem '
                'abstimmen; für die Bestätigung zählen aber nur Stimmen nach '
                'einer richtigen Antwort.',
                style: hint),
          )));
        }
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _column(ExplanationCard(
            qid: qid,
            answered: correct,
            expanded: _explanationOpen,
            linkToAllVotes: false,
            onExpansionChanged: (v) => setState(() => _explanationOpen = v),
          )),
        ));
      }
      children.add(_column(Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Align(
          alignment: Alignment.centerRight,
          child: answered
              ? FilledButton.icon(
                  onPressed: _next,
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(AppIcons.chevron_right),
                  label: const Text('Nächste Erklärung'),
                )
              : TextButton(
                  onPressed: _next,
                  child: const Text('Überspringen'),
                ),
        ),
      )));
    }

    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        title: const Text('Erklärungen prüfen'),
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

  Widget _column(Widget child) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: textColumnWidth),
          child: child,
        ),
      );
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
      return Center(
        child: SizedBox(
          width: width,
          child: Card(
            elevation: 1,
            color: base == null ? null : context.tint(base, 0.5),
            surfaceTintColor: Colors.transparent,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: state == _Choice.open ? onTap : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(7),
                    child: CircleAvatar(
                      radius: r,
                      backgroundColor: base == null
                          ? context.tint(PRIMARY, 0.9)
                          : context.tint(base, 0.7),
                      child: switch (state) {
                        _Choice.correct => Icon(AppIcons.check,
                            color: context.green, size: r * 1.1),
                        _Choice.wrong =>
                          Icon(AppIcons.x, color: context.red, size: r * 1.1),
                        _ => Text(letter,
                            style: TextStyle(color: context.textColor)),
                      },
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
