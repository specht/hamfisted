// Eine einzelne Frage zum Nachlesen (aus der Suche und „Deine Stimmen“).
import 'dart:math';

import 'package:flutter/material.dart';
import 'icons.dart';

import 'crowd.dart';
import 'data.dart';
import 'explanation.dart' hide displayQid;
import 'vote_panel.dart';

/// Eine Frage zum Nachlesen: Frage, richtige Antwort und Erklärung mit
/// Abstimmung. Aus „Deine Stimmen“ und der Suche.
class QuestionDetailPage extends StatefulWidget {
  final String qid;
  final CrowdClient? client;
  final ContactStore? contactStore;

  /// Volle Abstimmung (aus „Deine Stimmen“, dort ändert man seine Stimme);
  /// aus der Suche nur „Fehler gefunden?“.
  final bool confirm;

  const QuestionDetailPage(
      {super.key,
      required this.qid,
      this.client,
      this.contactStore,
      this.confirm = false});

  @override
  State<QuestionDetailPage> createState() => _QuestionDetailPageState();
}

class _QuestionDetailPageState extends State<QuestionDetailPage> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final String qid = widget.qid;
    final bool known = GlobalData.questions?['questions']?[qid] != null;
    final bool starred = GlobalData.starBox?.get(qid) ?? false;
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: Text('Frage ${displayQid(qid)}'),
        actions: [
          if (known)
            IconButton(
              tooltip: starred ? 'Nicht mehr merken' : 'Für später merken',
              icon: Icon(starred ? AppIcons.star_filled : AppIcons.star,
                  color: starred ? Colors.yellow[700] : null),
              onPressed: () => setState(() => starred
                  ? GlobalData.instance.unstarQuestion(qid)
                  : GlobalData.instance.starQuestion(qid)),
            ),
        ],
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
                    // ohne eigenen Abstand: gleich breit wie Frage und Antwort
                    Padding(
                      padding: EdgeInsets.zero,
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(maxWidth: textColumnWidth),
                          child: ExplanationCard(
                            qid: qid,
                            // Für die Crowd zählt „stimmt“ nur, wenn die
                            // Frage schon einmal richtig beantwortet wurde
                            answered: GlobalData.instance
                                .answeredCorrectlyBefore(qid),
                            expanded: _expanded,
                            linkToAllVotes: false,
                            confirm: widget.confirm,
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
                          Text('Zu dieser Frage gibt es noch keine Erklärung.'),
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
                side: BorderSide(color: context.tint(GREEN, 0.5)),
                borderRadius: BorderRadius.circular(8)),
            surfaceTintColor: Colors.transparent,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(7.0),
                  child: answerMark(context, correct: true),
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
