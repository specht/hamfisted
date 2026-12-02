// „Deine Stimmen“: alle Erklärungen, zu denen dieses Gerät abgestimmt hat,
// zum Nachlesen und Umentscheiden. Die Stimmen liegen nur auf dem Server
// (anonym, pro Gerät); die App merkt sich lediglich, dass es welche gibt.
import 'dart:math';

import 'package:flutter/material.dart';

import 'crowd.dart';
import 'data.dart';
import 'explanation.dart' hide displayQid;
import 'question_text.dart';
import 'vote_panel.dart';

/// Menüeintrag „Deine Stimmen“; nur zeigen, wenn [hasMyVotes].
const PopupMenuItem<String> myVotesMenuItem = PopupMenuItem<String>(
  value: 'my_votes',
  child: ListTile(
    title: Text('Deine Stimmen'),
    visualDensity: VisualDensity.compact,
    leading: Icon(Icons.how_to_vote_outlined),
  ),
);

/// Ob von diesem Gerät Stimmen bekannt sind.
bool get hasMyVotes => HiveContactStore().hasVoted;

void openMyVotes(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (context) => const MyVotesPage()));

bool _checkedEarlierVotes = false;

/// Einmalig beim Server nachfragen, ob dieses Gerät schon abgestimmt hat
/// (Stimmen aus Versionen, die sich das noch nicht gemerkt haben). Liefert
/// true, wenn dadurch der Menüeintrag dazukommt.
Future<bool> checkForEarlierVotes() async {
  if (_checkedEarlierVotes) return false;
  _checkedEarlierVotes = true;
  final ContactStore contacts = HiveContactStore();
  if (contacts.hasVoted ||
      HiveDeviceStore().deviceId == null ||
      GlobalData.configBox.get('crowd_votes_checked') == true) {
    return false;
  }
  try {
    final List<MyVote> votes = await defaultCrowdClient.myVotes();
    await GlobalData.configBox.put('crowd_votes_checked', true);
    if (votes.isEmpty) return false;
    await contacts.rememberVoted();
    return true;
  } catch (_) {
    return false; // nächster Start versucht es wieder
  }
}

class MyVotesPage extends StatefulWidget {
  final CrowdClient? client;
  final ContactStore? contactStore;

  const MyVotesPage({super.key, this.client, this.contactStore});

  @override
  State<MyVotesPage> createState() => _MyVotesPageState();
}

class _MyVotesPageState extends State<MyVotesPage> {
  List<MyVote>? _votes;
  String? _error;

  CrowdClient get _client => widget.client ?? defaultCrowdClient;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final List<MyVote> votes = await _client.myVotes();
      if (mounted) setState(() => _votes = votes);
    } on CrowdException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = const CrowdException('').message);
    }
  }

  Future<void> _open(String qid) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => VoteReviewPage(
          qid: qid, client: widget.client, contactStore: widget.contactStore),
    ));
    // Stimme kann sich geändert haben
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final List<MyVote>? votes = _votes;
    final TextTheme theme = Theme.of(context).textTheme;
    final List<Widget> children = [];

    if (votes == null && _error == null) {
      children.add(const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ));
    } else if (votes == null) {
      children.addAll([
        Text(_error!, style: theme.bodyMedium?.copyWith(color: RED)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
              onPressed: _load, child: const Text('Erneut versuchen')),
        ),
      ]);
    } else if (votes.isEmpty) {
      children.add(Text(
          'Du hast noch zu keiner Erklärung abgestimmt. Unter jeder '
          'Erklärung kannst du sagen, ob sie stimmt.',
          style: theme.bodyMedium));
    } else {
      // Überarbeitete Erklärungen zuerst: dort zählt die alte Stimme nicht
      final List<MyVote> stale = [
        for (final v in votes)
          if (!v.current) v
      ];
      final List<MyVote> current = [
        for (final v in votes)
          if (v.current) v
      ];
      children.add(Text(
          'Hier siehst du alle Erklärungen, zu denen du abgestimmt hast. '
          'Tippe auf eine, um sie noch einmal zu lesen und deine Stimme zu '
          'ändern.',
          style: theme.bodyMedium));
      if (stale.isNotEmpty) {
        children
            .add(_heading(context, 'Überarbeitet – bitte noch einmal prüfen'));
        children.add(Text(
            'Diese Erklärungen wurden geändert, nachdem du abgestimmt hast. '
            'Deine Stimme gilt für die neue Fassung nicht mehr.',
            style: theme.bodySmall?.copyWith(color: Colors.grey[700])));
        children
            .addAll(stale.map((v) => _VoteTile(v, onTap: () => _open(v.qid))));
      }
      if (current.isNotEmpty) {
        if (stale.isNotEmpty) children.add(_heading(context, 'Deine Stimmen'));
        children.addAll(
            current.map((v) => _VoteTile(v, onTap: () => _open(v.qid))));
      }
    }

    return Scaffold(
      backgroundColor: Color.lerp(PRIMARY, Colors.white, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: const Text('Deine Stimmen'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(
              horizontal: max(
                  16, (MediaQuery.sizeOf(context).width - textColumnWidth) / 2),
              vertical: 16),
          children: children,
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 4),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: PRIMARY, fontWeight: FontWeight.bold)),
      );
}

class _VoteTile extends StatelessWidget {
  final MyVote vote;
  final VoidCallback onTap;
  const _VoteTile(this.vote, {required this.onTap});

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic>? q =
        GlobalData.questions?['questions']?[vote.qid];
    final TextTheme theme = Theme.of(context).textTheme;
    final bool ok = vote.vote == Vote.ok;
    final TextStyle small =
        theme.bodySmall!.copyWith(color: Colors.grey[800], height: LINE_HEIGHT);
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(top: 8),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 12),
                child: voteIcon(vote.vote, muted: !vote.current, size: 22),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    QuestionText(
                      (q?['question'] as String?) ?? '',
                      style: theme.bodyMedium!.copyWith(height: LINE_HEIGHT),
                      lead: TextSpan(
                          text: '${displayQid(vote.qid)}   ',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ok
                          ? 'Du hast gesagt: stimmt'
                          : 'Du hast gesagt: fehlerhaft – „${vote.reason}“',
                      style: small,
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.chevron_right, color: Colors.black38),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Eine Frage mit richtiger Antwort und Erklärung, darunter die Abstimmung.
class VoteReviewPage extends StatefulWidget {
  final String qid;
  final CrowdClient? client;
  final ContactStore? contactStore;

  const VoteReviewPage(
      {super.key, required this.qid, this.client, this.contactStore});

  @override
  State<VoteReviewPage> createState() => _VoteReviewPageState();
}

class _VoteReviewPageState extends State<VoteReviewPage> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final String qid = widget.qid;
    final bool known = GlobalData.questions?['questions']?[qid] != null;
    return Scaffold(
      backgroundColor: Color.lerp(PRIMARY, Colors.white, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: Text('Frage ${displayQid(qid)}'),
      ),
      body: !known
          ? const Center(child: Text('Diese Frage gibt es nicht mehr.'))
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                children: [
                  getQuestionWidget(qid),
                  _CorrectAnswer(qid),
                  if (explanationFor(qid) != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(maxWidth: textColumnWidth),
                          child: ExplanationCard(
                            qid: qid,
                            answered: true,
                            expanded: _expanded,
                            linkToAllVotes: false,
                            voteClient: widget.client,
                            contactStore: widget.contactStore,
                            onExpansionChanged: (v) =>
                                setState(() => _expanded = v),
                          ),
                        ),
                      ),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child:
                          Text('Zu dieser Frage gibt es keine Erklärung mehr.'),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Antwort A (in den Daten immer die richtige), grün markiert.
class _CorrectAnswer extends StatelessWidget {
  final String qid;
  const _CorrectAnswer(this.qid);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final double cwidth = min(constraints.maxWidth, textColumnWidth);
      return Center(
        child: SizedBox(
          width: cwidth,
          child: Card(
            elevation: 1,
            shape: RoundedRectangleBorder(
                side: BorderSide(color: Color.lerp(GREEN, Colors.white, 0.5)!),
                borderRadius: BorderRadius.circular(8)),
            surfaceTintColor: Colors.transparent,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(7.0),
                  child: CircleAvatar(
                    backgroundColor: Color.lerp(GREEN, Colors.white, 0.7),
                    radius: answerBadgeRadius(context),
                    child: Icon(Icons.check,
                        color: GREEN, size: answerBadgeRadius(context) * 1.1),
                  ),
                ),
                SizedBox(
                  width: answerTextWidth(context, cwidth),
                  child: getAnswerWidget(qid, 0),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
