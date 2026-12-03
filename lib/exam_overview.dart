import 'data.dart';
import 'icons.dart';
import 'lernziel.dart';
import 'srs.dart';
import 'package:flutter/material.dart';

class ExamOverview extends StatefulWidget {
  const ExamOverview({super.key});

  @override
  State<ExamOverview> createState() => _ExamOverviewState();
}

class _ExamOverviewState extends State<ExamOverview> {
  Map<String, double> examSuccessProbability = {};

  void recalculateProbabilities() {
    for (String exam in ['N', 'E', 'A', 'B', 'V']) {
      examSuccessProbability[exam] =
          GlobalData.instance.getExamSuccessProbability(exam);
    }
  }

  void _start(String exam) {
    Navigator.of(context)
        .pushNamed('/exam', arguments: exam)
        .then((_) => setState(() {
              recalculateProbabilities();
            }));
  }

  /// Ein Prüfungsteil: Name, Umfang, Lernstand und, groß rechts, die
  /// geschätzte Chance zu bestehen. Antippen startet die Simulation.
  Widget _examCard(String exam) {
    final TextTheme theme = Theme.of(context).textTheme;
    final int percent = (examSuccessProbability[exam]! * 100).round();
    final int count = GlobalData
        .questions!['questions_for_hid'][questionCountKey[exam]].length;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _start(exam),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(examTitle[exam]!,
                        style: theme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text('25 Fragen aus $count · ${EXAM_MINUTES[exam]} Minuten',
                        style: theme.bodyMedium
                            ?.copyWith(color: context.mutedText)),
                    const SizedBox(height: 10),
                    ProgressBarForHid(hid: questionCountKey[exam]!),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Semantics(
                label: 'Geschätzte Chance zu bestehen: $percent Prozent',
                excludeSemantics: true,
                // feste Breite, damit alle Balken gleich lang sind
                child: SizedBox(
                  width: 76,
                  child: Column(
                    children: [
                      Text('$percent %',
                          style: theme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      Text('Chance',
                          style: theme.bodySmall
                              ?.copyWith(color: context.mutedText)),
                    ],
                  ),
                ),
              ),
              Icon(AppIcons.chevron_right, color: context.faint),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    recalculateProbabilities();
    const List<String> allExams = ['N', 'E', 'A', 'B', 'V'];
    final Lernziel? goal = Lernziel.current;
    final TextStyle? muted = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(color: context.mutedText);
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: const Text("Prüfungssimulation"),
      ),
      body: ListView(
        padding: contentPadding(context, safeBottom: true),
        children: [
          // mit Ziel: die fehlenden Teile zuerst
          if (goal == null)
            for (String exam in allExams) _examCard(exam)
          else ...[
            sectionTitle(context, 'Für dein Ziel: ${goal.title}'),
            for (String exam in goal.exams) _examCard(exam),
            sectionTitle(context, 'Weitere Prüfungsteile'),
            for (String exam in allExams)
              if (!goal.exams.contains(exam)) _examCard(exam),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
                'Die Chance ist geschätzt: wie wahrscheinlich du den '
                'Prüfungsteil mit deinem jetzigen Lernstand bestehst.',
                style: muted),
          ),
          Theme(
            // ohne die Trennlinien, die ExpansionTile sonst zieht
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              title: Text('Wie wird das berechnet?',
                  style: TextStyle(color: context.accent)),
              tilePadding: const EdgeInsets.symmetric(horizontal: 16),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              expandedAlignment: Alignment.topLeft,
              children: [
                Text(
                    'Die Prüfung zieht aus 25 Themenblöcken je eine Frage. Für '
                    'jede Frage wird aus deinen bisherigen Antworten (im '
                    'Training und in Simulationen) geschätzt, wie '
                    'wahrscheinlich du sie gerade richtig beantwortest, '
                    'gewusst oder geraten. Daraus ergibt sich die Chance, '
                    'mindestens $EXAM_PASS_COUNT der 25 Fragen richtig zu '
                    'haben. Wie viele Simulationen du schon bestanden hast, '
                    'spielt keine direkte Rolle.',
                    style: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
