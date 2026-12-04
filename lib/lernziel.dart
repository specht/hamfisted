// Lernziel: welche Klasse jemand anstrebt und welche er schon hat. Daraus
// folgen die Prüfungsteile, die noch fehlen; die Übersicht zeigt vorn nur
// diese, alles andere bleibt unter „Weitere Fragen aus dem Katalog“.
//
// Gespeichert in GlobalData.configBox unter 'lernziel': 'E/N' heißt Ziel E,
// vorhanden N; 'E/' Ziel E ohne Zulassung; 'kein' = bewusst ohne Ziel.
// Fehlt der Eintrag, ist noch nicht gefragt worden.
import 'package:flutter/material.dart';

import 'data.dart';
import 'icons.dart';

/// Prüfungsteile je Klasse (Buchstaben wie in [examTitle]); '' = keine.
/// Für A braucht es alle drei Technikteile, Betrieb und Vorschriften gelten
/// für alle Klassen.
const Map<String, List<String>> partsForClass = {
  '': [],
  'N': ['N', 'B', 'V'],
  'E': ['N', 'E', 'B', 'V'],
  'A': ['N', 'E', 'A', 'B', 'V'],
};

/// Abschnitt, der die Fragen aller noch fehlenden Teile zusammenfasst
/// (fürs Üben über die untere Leiste).
const String GOAL_HID = 'ziel';

const String _KEY = 'lernziel';

class Lernziel {
  /// angestrebte Klasse: N, E oder A
  final String target;

  /// vorhandene Klasse: '', N oder E
  final String held;

  const Lernziel(this.target, this.held);

  /// Prüfungsteile, die noch fehlen, in der Reihenfolge der Prüfung.
  List<String> get exams => [
        for (final String p in partsForClass[target]!)
          if (!partsForClass[held]!.contains(p)) p
      ];

  bool get valid => exams.isNotEmpty;

  String get title =>
      held.isEmpty ? 'Klasse $target' : 'Aufstieg von $held nach $target';

  List<String> get hids => [for (final e in exams) questionCountKey[e]!];

  /// Abschnitte zum Lernen: Wer N und E (und A) noch vor sich hat, lernt
  /// Technik besser in einem Baum nach Themen (Katalog: „E und N“ bzw.
  /// „A, E und N“); geprüft wird trotzdem in getrennten Teilen. Für einen
  /// Aufstieg gibt es keinen gemeinsamen Abschnitt ohne N, dort einzeln.
  /// (Abschnitt, Name; null = Name aus dem Katalog)
  List<(String, String?)> get learnSections {
    final Set<String> tech = {
      for (final e in exams)
        if (['N', 'E', 'A'].contains(e)) e
    };
    final String? combined = tech.containsAll(['N', 'E', 'A'])
        ? '2024/TA'
        : tech.containsAll(['N', 'E'])
            ? '2024/TE'
            : null;
    return [
      if (combined != null)
        (
          combined,
          combined == '2024/TA'
              ? 'Technik der Klassen N, E und A'
              : 'Technik der Klassen N und E'
        ),
      for (final e in exams)
        if (combined == null || !tech.contains(e))
          (questionCountKey[e]!, examTitle[e]),
    ];
  }

  List<String> get qids => [
        for (final h in hids)
          for (final q in GlobalData.questions!['questions_for_hid'][h] ?? [])
            q as String
      ];

  /// Chance, alle fehlenden Teile zu bestehen (Teile als unabhängig
  /// angenommen).
  double get passProbability => exams.fold(
      1.0, (p, e) => p * GlobalData.instance.getExamSuccessProbability(e));

  /// Das gespeicherte Ziel, null ohne Ziel.
  static Lernziel? get current {
    final dynamic s = GlobalData.configBox?.get(_KEY);
    if (s is! String || !s.contains('/')) return null;
    final List<String> parts = s.split('/');
    final Lernziel z = Lernziel(parts[0], parts[1]);
    return partsForClass.containsKey(z.target) &&
            partsForClass.containsKey(z.held) &&
            z.valid
        ? z
        : null;
  }

  /// Schon entschieden, mit oder ohne Ziel?
  static bool get decided => GlobalData.configBox?.get(_KEY) != null;

  /// [z] == null: bewusst ohne Ziel.
  static Future<void> save(Lernziel? z) async {
    await GlobalData.configBox.put(_KEY, z == null ? 'kein' : '${z.target}/${z.held}');
    apply();
  }

  /// [GOAL_HID] in den Katalog eintragen bzw. entfernen; nach dem Laden der
  /// Fragen und nach jeder Änderung.
  static void apply() {
    final Map<String, dynamic>? q = GlobalData.questions;
    if (q == null) return;
    final Lernziel? z = current;
    if (z == null) {
      q['questions_for_hid'].remove(GOAL_HID);
      q['headings'].remove(GOAL_HID);
    } else {
      q['questions_for_hid'][GOAL_HID] = z.qids;
      // kurz genug für die Titelleiste
      q['headings'][GOAL_HID] = z.title;
    }
  }
}

/// Zwei Fragen: welche Klasse, und welche schon vorhanden. Darunter, was
/// damit noch zu lernen ist.
class LernzielPage extends StatefulWidget {
  const LernzielPage({super.key});

  @override
  State<LernzielPage> createState() => _LernzielPageState();
}

class _LernzielPageState extends State<LernzielPage> {
  late String _target;
  late String _held;

  @override
  void initState() {
    super.initState();
    final Lernziel? z = Lernziel.current;
    _target = z?.target ?? 'N';
    _held = z?.held ?? '';
  }

  /// Eine vorhandene Klasse ergibt nur Sinn unterhalb des Ziels.
  bool _heldAllowed(String held) =>
      Lernziel(_target, held).valid;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final Lernziel z = Lernziel(_target, _held);
    final int total = z.qids.length;
    Widget question(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(text,
              style: theme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        );
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: const Text('Dein Ziel'),
      ),
      body: ListView(
        padding: contentPadding(context, safeBottom: true)
            .add(const EdgeInsets.symmetric(horizontal: 12)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              'Sag der App, wofür du lernst. Dann stehen vorn nur die '
              'Prüfungsteile, die dir noch fehlen. Alle anderen Fragen '
              'bleiben erreichbar.',
              style: theme.bodyLarge?.copyWith(height: LINE_HEIGHT),
            ),
          ),
          question('Welche Klasse möchtest du?'),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'N', label: Text('Klasse N')),
              ButtonSegment(value: 'E', label: Text('Klasse E')),
              ButtonSegment(value: 'A', label: Text('Klasse A')),
            ],
            selected: {_target},
            onSelectionChanged: (s) => setState(() {
              _target = s.first;
              if (!_heldAllowed(_held)) _held = '';
            }),
          ),
          question('Hast du schon eine Zulassung?'),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: '', label: Text('Nein')),
              ButtonSegment(
                  value: 'N',
                  label: const Text('Klasse N'),
                  enabled: _heldAllowed('N')),
              ButtonSegment(
                  value: 'E',
                  label: const Text('Klasse E'),
                  enabled: _heldAllowed('E')),
            ],
            selected: {_held},
            onSelectionChanged: (s) => setState(() => _held = s.first),
          ),
          const SizedBox(height: 20),
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            surfaceTintColor: Colors.transparent,
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(z.title,
                      style: theme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                      z.exams.length == 1
                          ? 'Dir fehlt noch ein Prüfungsteil:'
                          : 'Dir fehlen noch ${z.exams.length} Prüfungsteile:',
                      style:
                          theme.bodyMedium?.copyWith(color: context.mutedText)),
                  const SizedBox(height: 8),
                  for (final String e in z.exams)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [
                        Expanded(child: Text(examTitle[e]!)),
                        Text(
                            '${(GlobalData.questions!['questions_for_hid'][questionCountKey[e]] as List).length}',
                            style: theme.bodyMedium
                                ?.copyWith(color: context.mutedText)),
                      ]),
                    ),
                  const Divider(),
                  Row(children: [
                    const Expanded(child: Text('Zusammen')),
                    Text('$total Fragen',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () async {
              await Lernziel.save(z);
              if (context.mounted) Navigator.of(context).pop(true);
            },
            child: const Text('Ziel speichern'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () async {
              await Lernziel.save(null);
              if (context.mounted) Navigator.of(context).pop(true);
            },
            child: const Text('Ohne Ziel: alle Fragen zeigen'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              'Dein Lernstand bleibt, wenn du das Ziel später änderst. '
              'Ändern kannst du es im Menü unter „Lernziel“.',
              style: theme.bodyMedium?.copyWith(color: context.mutedText),
            ),
          ),
        ],
      ),
    );
  }
}

void openLernziel(BuildContext context, VoidCallback onDone) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const LernzielPage()))
        .then((_) => onDone());

const String _LATER_KEY = 'lernziel_spaeter';

/// Einladung oben in der Übersicht, solange kein Ziel gewählt und sie nicht
/// weggeklickt ist.
bool get shouldAskForGoal =>
    !Lernziel.decided && GlobalData.configBox?.get(_LATER_KEY) != true;

/// „Später“: die Einladung nicht mehr zeigen (Ziel bleibt im Menü wählbar).
Future<void> postponeGoalQuestion() =>
    GlobalData.configBox.put(_LATER_KEY, true);

/// Karte ganz oben: das Ziel, die Chance, alles Fehlende zu bestehen, und
/// „Ändern“.
class GoalSummaryCard extends StatelessWidget {
  final Lernziel goal;
  final VoidCallback onChanged;
  const GoalSummaryCard(
      {super.key, required this.goal, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final int percent = (goal.passProbability * 100).round();
    final int n = goal.exams.length;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Icon(AppIcons.flag, color: context.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(goal.title,
                      style: theme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  Text(
                      n == 1
                          ? 'Chance, den Prüfungsteil zu bestehen: $percent %'
                          : 'Chance, alle $n Teile zu bestehen: $percent %',
                      style:
                          theme.bodyMedium?.copyWith(color: context.mutedText)),
                ],
              ),
            ),
            TextButton(
              onPressed: () => openLernziel(context, onChanged),
              child: const Text('Ändern'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Frage nach dem Ziel, für neue wie für bisherige Nutzer.
class GoalInvitationCard extends StatelessWidget {
  final VoidCallback onChanged;
  const GoalInvitationCard({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(AppIcons.flag, color: context.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Wofür lernst du?',
                    style: theme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
              'Sag der App, welche Klasse du anstrebst und ob du schon eine '
              'hast. Dann stehen hier vorn nur die Prüfungsteile, die dir '
              'noch fehlen.',
              style: theme.bodyMedium?.copyWith(height: LINE_HEIGHT),
            ),
            SizedBox(
              width: double.infinity,
              child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                TextButton(
                  onPressed: () async {
                    await postponeGoalQuestion();
                    onChanged();
                  },
                  child: const Text('Später'),
                ),
                FilledButton(
                  onPressed: () => openLernziel(context, onChanged),
                  child: const Text('Ziel wählen'),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
