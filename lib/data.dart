import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:async/async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'backup.dart';
import 'display_settings.dart';
import 'icons.dart';
import 'lernziel.dart';
import 'question_text.dart';
import 'srs.dart';

const GREEN = Color(0xff2e9e44);
const YELLOW = Color(0xfff2c94c);
const RED = Color(0xff992413);
const PRIMARY = Color(0xff1d5479);
const GREY = Color(0xffe0e0e0);

/// Größte Breite der Inhaltsspalte (Voreinstellung); auf Tablets bleibt sie
/// mittig. Einstellbar unter „Textbreite“, siehe [textColumnWidth].
const double CONTENT_MAX_WIDTH = 640;
const List<double> COLUMN_WIDTHS = [480, 640, 800, 1000];

/// Zeilenabstand für allen Text der App (Vielfaches der Schriftgröße).
const double LINE_HEIGHT = 1.3;
const double QUESTION_FONT_SIZE = 18;
const double ANSWER_FONT_SIZE = 17;

/// Meldet Änderungen der Textbreite; die App baut dann neu.
final ValueNotifier<int> displaySettingsChanged = ValueNotifier(0);

/// Breite der Inhaltsspalte in logischen Pixeln (Einstellung).
double get textColumnWidth =>
    (GlobalData.configBox?.get('column_width') as num?)?.toDouble() ??
    CONTENT_MAX_WIDTH;

Future<void> setColumnWidth(double columnWidth) async {
  await GlobalData.configBox.put('column_width', columnWidth);
  displaySettingsChanged.value++;
}

/// Fragenbilder im dunklen Modus: Die Zeichnungen des Katalogs sind reine
/// Graustufen. Schwarz wird zur hellen Schriftfarbe, Weiß (Flächen und
/// Abdeckungen in den Zeichnungen) genau zur Kartenfarbe, Grau dazwischen.
/// Ein reines Invertieren machte weiße Flächen schwarz.
const Color _DARK_INK = Color(0xffe6e8eb);
const Color _DARK_CARD = Color(0xff1d252d);

/// Zeile der Farbmatrix für einen Kanal: 0 (schwarz) → [ink], 255 → [card]
List<double> _row(int i, double ink, double card) => [
      for (int k = 0; k < 4; k++) k == i ? -(ink - card) : 0.0,
      ink * 255,
    ];

final ColorFilter invertColors = ColorFilter.matrix([
  ..._row(0, _DARK_INK.r, _DARK_CARD.r),
  ..._row(1, _DARK_INK.g, _DARK_CARD.g),
  ..._row(2, _DARK_INK.b, _DARK_CARD.b),
  0,
  0,
  0,
  1,
  0,
]);

/// Hell, dunkel oder wie das System (Einstellung).
ThemeMode get themeMode => switch (GlobalData.configBox?.get('theme_mode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

Future<void> setThemeMode(ThemeMode mode) async {
  await GlobalData.configBox.put('theme_mode', mode.name);
  displaySettingsChanged.value++;
}

/// Hintergrund im dunklen Modus; die hellen Töne der App (Mischungen mit
/// Weiß) mischen dort mit dieser Farbe.
const Color DARK_BASE = Color(0xff11161b);

/// Farben, die vom hellen oder dunklen Modus abhängen.
extension AppColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Farbe [c] zu [t] aufgehellt (hell: mit Weiß, dunkel: mit [DARK_BASE]
  /// gemischt). tint(PRIMARY, 0.9) ist der Seitenhintergrund.
  Color tint(Color c, double t) =>
      Color.lerp(c, isDark ? DARK_BASE : Colors.white, t)!;

  /// Fläche von Karten und Kästen
  Color get cardColor => isDark ? _DARK_CARD : Colors.white;

  /// Haupttext, Nebentext (grau), schwacher Text und Symbole
  Color get textColor =>
      isDark ? Colors.white.withValues(alpha: 0.9) : Colors.black87;
  Color get mutedText => isDark ? Colors.grey[400]! : Colors.grey[700]!;
  Color get softText => isDark ? Colors.grey[300]! : Colors.grey[800]!;
  Color get faint => isDark ? Colors.white54 : Colors.black45;

  /// App-Blau für Überschriften, Links und Symbole auf der Fläche; im
  /// Dunkeln heller, sonst zu wenig Kontrast.
  Color get accent => isDark ? const Color(0xff8fc3e8) : PRIMARY;

  /// Bernstein für „Entwurf“ und „Einwand offen“: dunkel genug für kleine
  /// Schrift (mindestens 4,5:1 auf Karte und Fläche).
  Color get warn => isDark ? const Color(0xffe0a93a) : const Color(0xff8a5f00);

  /// Farbe der Fortschrittsstufe [k] (0 = sicher gewusst … 4 = unbekannt).
  /// Im Dunkeln vom hellen App-Blau zu einem gedämpften Grau, das sich noch
  /// von der Kartenfläche abhebt; sonst stünde das Unbekannte hell im
  /// Vordergrund und das Gelernte dunkel auf dunklem Grund.
  /// Grün und Rot für Symbole und Text (richtig/falsch); im Dunkeln heller,
  /// sonst steht dunkles Rot auf dunkelrot getöntem Grund
  Color get green => isDark ? Color.lerp(GREEN, Colors.white, 0.35)! : GREEN;
  Color get red => isDark ? Color.lerp(RED, Colors.white, 0.5)! : RED;

  /// Gefüllter Kreis für richtig/falsch (weißes Symbol darauf); im Dunkeln
  /// etwas heller, damit er sich vom dunklen Grund abhebt.
  Color get markGreen => isDark ? Color.lerp(GREEN, Colors.white, 0.1)! : GREEN;
  Color get markRed => isDark ? Color.lerp(RED, Colors.white, 0.2)! : RED;

  /// Stufe k des Fortschritts (0 sitzt … 4 noch nicht gekonnt). Die letzte
  /// ist durchscheinend, damit sie auf getöntem Grund (Legende) nicht als
  /// fremdes Grau absticht; auf weißen Karten wirkt sie wie bisher.
  Color progressColor(int k) {
    if (k == 4) {
      return isDark ? const Color(0x1fffffff) : const Color(0x1f000000);
    }
    return isDark
        ? Color.lerp(accent, const Color(0xff3a4653), k / 4)!
        : PROGRESS_COLORS[k];
  }

  /// Bernstein für Balken und Symbole (wie der Unsicher-Schalter); als
  /// Textfarbe auf Weiß zu hell, dafür gibt es [warn].
  Color get amber => isDark ? const Color(0xffe0a93a) : UNSURE_COLOR;
}

/// Kreis mit dem Antwortbuchstaben; wächst mit der Schriftgröße des Systems
/// wie der Buchstabe darin.
double answerBadgeRadius(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16);

/// Richtig oder falsch an einer Antwort: kräftig gefüllter Kreis mit weißem
/// Haken bzw. Kreuz, so groß wie der Buchstabenkreis. Die Antwortfläche
/// selbst bleibt ungefärbt.
Widget answerMark(BuildContext context, {required bool correct}) {
  final double r = answerBadgeRadius(context);
  return CircleAvatar(
    radius: r,
    backgroundColor: correct ? context.markGreen : context.markRed,
    child: Icon(correct ? AppIcons.check : AppIcons.x,
        color: Colors.white, size: r * 1.15),
  );
}

/// CircleAvatar schaltet die Textskalierung für seinen Inhalt ab, deshalb
/// wächst der Buchstabe hier ausdrücklich mit.
double answerBadgeFontSize(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16);

const double BOTTOM_MENU_MAX_TEXT_SCALE = 1.3;

/// Innenrand der Menüeinträge über und unter Symbol und Beschriftung.
const double BOTTOM_MENU_ITEM_PADDING = 12;

/// Schalter „Ich bin mir unsicher“: kräftiges Bernstein statt Fehler-Rot.
const Color UNSURE_COLOR = Color(0xffe69500);

/// Abstand unter den Menüleisten für Gestenleiste bzw. Home-Indikator. Der
/// untere Innenrand der Einträge zählt zum Sicherheitsbereich; beides
/// zusammen ließ die Leiste auf Geräten mit Gestenleiste zu hoch wirken.
/// Die Beschriftungen bleiben ganz über dem Sicherheitsbereich.
double bottomMenuInset(BuildContext context) => max(
    0.0, MediaQuery.of(context).viewPadding.bottom - BOTTOM_MENU_ITEM_PADDING);

/// Breite des Antworttexts neben dem Buchstaben in einer Zeile der Breite
/// [cwidth].
double answerTextWidth(BuildContext context, double cwidth) =>
    max(80.0, cwidth - 2 * answerBadgeRadius(context) - 3 - 14 - 12);

/// Innenrand für Listen: seitlich so viel, dass die Inhaltsspalte höchstens
/// [textColumnWidth] breit ist. [safeBottom] für Seiten ohne Menüleiste.
EdgeInsets contentPadding(BuildContext context,
    {bool safeBottom = false, double bottom = 0}) {
  DisplaySettingsScope.watch(context);
  final double side =
      max(0.0, (MediaQuery.sizeOf(context).width - textColumnWidth) / 2);
  return EdgeInsets.fromLTRB(side, 0, side,
      bottom + (safeBottom ? MediaQuery.of(context).viewPadding.bottom : 0));
}

const String ROOT_HID = '2024';

const ICON_SIZE = 28.0;

List<Color> PROGRESS_COLORS = [
  Color.lerp(PRIMARY, GREY, 0 / 4)!,
  Color.lerp(PRIMARY, GREY, 1 / 4)!,
  Color.lerp(PRIMARY, GREY, 2 / 4)!,
  Color.lerp(PRIMARY, GREY, 3 / 4)!,
  Color.lerp(PRIMARY, GREY, 4 / 4)!,
];

const List<String> introTitles = [
  "Lerne für deine Amateurfunkprüfung",
  "Kapitel auswählen und üben",
  "Trainiere die Fragen",
  "Unsicher?",
  "Für später merken",
  "Erklärungen",
  "Frage überspringen",
  "Prüfungssimulation",
  "Hilfsmittel",
];

const List DECAY = [
  1000 * 60 * 60 * 24 * 21,
  1000 * 60 * 60 * 24 * 14,
  1000 * 60 * 60 * 24 * 7,
  1000 * 60 * 60 * 24 * 3
];

const Map<String, int> EXAM_MINUTES = {
  'N': 45,
  'E': 45,
  'A': 60,
  'B': 45,
  'V': 45,
};

const Map<String, String> examTitle = {
  'N': 'Technische Kenntnisse der Klasse N',
  'E': 'Technische Kenntnisse der Klasse E',
  'A': 'Technische Kenntnisse der Klasse A',
  'B': 'Betriebliche Kenntnisse',
  'V': 'Kenntnisse von Vorschriften',
};

/// Kurze Namen der Prüfungsteile für Titelleisten und Zwischenüberschriften;
/// die langen Namen aus dem Katalog werden dort abgeschnitten, und zwar
/// genau an der Stelle, die die Teile unterscheidet.
const Map<String, String> shortHeadings = {
  '2024/TN': 'Technik N',
  '2024/TE': 'Technik E und N',
  '2024/TA': 'Technik A, E und N',
  '2024/TE_only': 'Technik E (ohne N)',
  '2024/TA_only': 'Technik A (ohne N und E)',
  '2024/1': 'Betrieb',
  '2024/2': 'Vorschriften',
};

/// Titel für einen Abschnitt: kurz, wo es einen kurzen Namen gibt.
String shortHeading(String hid) =>
    shortHeadings[hid] ??
    GlobalData.questions?['headings']?[hid] ??
    'Amateurfunkprüfung';

const Map<String, String> questionCountKey = {
  'N': '2024/TN',
  'E': '2024/TE_only',
  'A': '2024/TA_only',
  'B': '2024/1',
  'V': '2024/2',
};

int timestamp() {
  return DateTime.now().millisecondsSinceEpoch;
  // return DateTime.now().millisecondsSinceEpoch + 1000 * 60 * 60 * 24 * 50;
}

class GlobalData with ChangeNotifier {
  static final GlobalData _globalData = GlobalData._internal();
  GlobalData._internal();
  static GlobalData get instance => _globalData;
  static var box;
  static var starBox;
  static var configBox;
  // Protokoll aller Antworten (Frage, Zeitpunkt, Bewertung)
  static Box? reviewLog;
  // List<ScalableImage> aidScalableImages = [];

  static bool ready = false;

  static Map<String, dynamic>? questions;
  static Map<String, dynamic> explanations = {};

  final _initMemoizer = AsyncMemoizer<bool>();

  Future<bool> get launchGlobalData async {
    if (ready) return true;
    bool _ready = await _initMemoizer.runOnce(() async {
      return await _init();
    });
    return _ready;
  }

  List<MemoryImage?> previewImages = List.filled(24, null);
  List<MemoryImage?> fullImages = List.filled(24, null);

  Future<bool> _init() async {
    await Hive.initFlutter();
    box = await Hive.openBox('settings');
    starBox = await Hive.openBox('starred');
    configBox = await Hive.openBox('config');
    reviewLog = await Hive.openBox('reviews');

    questions = jsonDecode(await rootBundle.loadString("data/questions.json"));
    // Abschnitt „Mein Ziel“ eintragen, falls eins gewählt ist
    Lernziel.apply();
    try {
      explanations =
          jsonDecode(await rootBundle.loadString("data/explanations.json"));
    } catch (e) {
      developer.log('[init] Keine Erklärungen geladen: $e');
    }

    ready = true;
    developer.log('[init] GlobalData ready.');

    notifyListeners();

    return ready;
  }

  static final FsrsScheduler scheduler = FsrsScheduler();

  /// Lernstand einer Frage. Hive-Schlüssel f/<qid>; fehlt er, wird der
  /// Stand aus dem früheren Verfahren (r/, i/, e/, t/) übernommen. Die alten
  /// Schlüssel bleiben unangetastet.
  SrsCard getCard(String qid) {
    final dynamic stored = GlobalData.box.get("f/$qid");
    if (stored is List) {
      try {
        return SrsCard.fromList(stored);
      } catch (e) {
        developer.log('Lernstand für $qid unlesbar: $e');
      }
    }
    return scheduler.fromSm2(Sm2State(
      repetitions: GlobalData.box.get("r/$qid", defaultValue: 0),
      interval: GlobalData.box.get("i/$qid", defaultValue: 0),
      easiness:
          (GlobalData.box.get("e/$qid", defaultValue: 2.5) as num).toDouble(),
      lastReviewed: GlobalData.box.get("t/$qid", defaultValue: 0),
    ));
  }

  /// Antwort mit [rating] verbuchen und im Protokoll festhalten.
  void reviewQuestion(String qid, Rating rating) {
    final int now = timestamp();
    final SrsCard card = scheduler.review(getCard(qid), rating, now);
    GlobalData.box.put("f/$qid", card.toList());
    // t/: Zeitpunkt der letzten richtigen Antwort, zählt als „bearbeitet“
    if (rating.passed) GlobalData.box.put("t/$qid", now);
    // Protokoll für eine spätere Anpassung der FSRS-Parameter
    GlobalData.reviewLog?.add([qid, now, rating.value]);
  }

  /// Wurde die Frage auf diesem Gerät schon einmal richtig beantwortet?
  /// (t/ hält die letzte richtige Antwort fest, auch aus dem alten Verfahren.)
  bool answeredCorrectlyBefore(String qid) =>
      ((GlobalData.box?.get("t/$qid", defaultValue: 0) ?? 0) as num) > 0;

  void questionAnsweredCorrectly(String qid) =>
      reviewQuestion(qid, Rating.good);

  void questionAnsweredWrong(String qid) => reviewQuestion(qid, Rating.again);

  double getRecallProbabilityForQuestion(String qid) =>
      scheduler.retrievability(getCard(qid), timestamp());

  /// Hive-Schlüssel für den Lernstand einer Frage (zum Zurücksetzen).
  static List<String> progressKeys(String qid) =>
      [for (final p in PROGRESS_PREFIXES) "$p$qid"];

  void starQuestion(String qid) {
    GlobalData.starBox.put(qid, true);
  }

  void unstarQuestion(String qid) {
    GlobalData.starBox.delete(qid);
  }

  double getExamSuccessProbability(String exam) {
    final int now = timestamp();
    final List<dynamic> blocks = GlobalData.questions!['exam_questions'][exam];
    return examPassProbability([
      for (final List<dynamic> block in blocks)
        [
          for (final qid in block)
            scheduler.retrievability(getCard(qid as String), now)
        ]
    ]);
  }
}

Map<String, dynamic> _question(String qid) =>
    GlobalData.questions!['questions'][qid] as Map<String, dynamic>;

/// Fragennummer wie im Katalog (ohne Jahrgang und Klassen-Suffix).
String displayQid(String qid) {
  String s = qid;
  if (s.endsWith('E') || s.endsWith('A')) s = s.substring(0, s.length - 1);
  return s.replaceFirst('2024_', '');
}

TextStyle questionTextStyle(BuildContext context) {
  DisplaySettingsScope.watch(context);
  return Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: QUESTION_FONT_SIZE,
      height: LINE_HEIGHT,
      color: context.textColor);
}

TextStyle answerTextStyle(BuildContext context) =>
    questionTextStyle(context).copyWith(fontSize: ANSWER_FONT_SIZE);

Widget getQuestionWidget(String qid) {
  final Map<String, dynamic> q = _question(qid);
  return LayoutBuilder(builder: (context, constraints) {
    final double cwidth = min(constraints.maxWidth, textColumnWidth);
    final TextStyle style = questionTextStyle(context);
    final List<Widget> parts = [
      // volle Breite, sonst zentriert die Column kurze Fragen
      SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: QuestionText(
            q['question'] as String? ?? '',
            style: style,
            lead: TextSpan(
                text: '${displayQid(qid)}   ',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      ),
    ];

    if (q['challenge_svg'] != null) {
      final double aspect =
          q['challenge_svg_width'] / q['challenge_svg_height'];
      // Höchstens 30 % der Bildschirmhöhe, damit unter hohen Bildern die
      // Antworten noch zu sehen sind; schmaler statt verzerrt
      final double maxHeight = MediaQuery.sizeOf(context).height * 0.3;
      final double width = min(
          cwidth * min(q['challenge_svg_width'] as num, 250) / 250,
          maxHeight * aspect);
      parts.add(Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: SvgPicture.asset(
          "data/2024/${q['challenge_svg']}",
          colorFilter: context.isDark ? invertColors : null,
          width: width,
          height: width / aspect,
        ),
      ));
    }

    if (q['challenge_png'] != null) {
      parts.add(Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        // Fotos und farbige Bilder: im dunklen Modus auf hellem Grund
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: context.isDark ? Colors.white : null,
              borderRadius: BorderRadius.circular(4)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.3),
            child: Image(
                image: AssetImage("data/2024/${q['challenge_png']}"),
                fit: BoxFit.contain),
          ),
        ),
      ));
    }

    return Center(
      child: SizedBox(
        width: cwidth,
        child: Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          elevation: 2,
          surfaceTintColor: Colors.transparent,
          child: Column(children: parts),
        ),
      ),
    );
  });
}

Widget getAnswerWidget(String qid, int i) {
  final Map<String, dynamic> q = _question(qid);
  if (q['answers_svg'] != null) {
    return LayoutBuilder(builder: (context, constraints) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: SvgPicture.asset(
          "data/2024/${q['answers_svg'][i]}",
          colorFilter: context.isDark ? invertColors : null,
          width: constraints.maxWidth * 0.95,
        ),
      );
    });
  }
  return Builder(builder: (context) {
    // Erste Zeile mittig zum Buchstabenkreis daneben (7 Rand + 1,5 Linie +
    // Radius), damit einzeilige Antworten auf einer Linie mit A–D stehen
    final double badgeCenter = 7 + 1.5 + answerBadgeRadius(context);
    final double lineHeight =
        MediaQuery.textScalerOf(context).scale(ANSWER_FONT_SIZE) * LINE_HEIGHT;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          0, max(4.0, badgeCenter - lineHeight / 2), 10, 10),
      child: QuestionText(
        (q['answers'] as List)[i] as String,
        style: answerTextStyle(context),
      ),
    );
  });
}

/// Balken aus Abschnitten mit kleinen Lücken, damit man die Anteile
/// auseinanderhält. Abschnitte mit 0 fallen weg.
class SegmentedBar extends StatelessWidget {
  final List<(int, Color)> parts;
  final double height;
  const SegmentedBar(this.parts, {super.key, this.height = 5});

  @override
  Widget build(BuildContext context) {
    final List<(int, Color)> shown = [
      for (final p in parts)
        if (p.$1 > 0) p
    ];
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (int i = 0; i < shown.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(
            flex: shown[i].$1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: shown[i].$2,
                borderRadius: BorderRadius.circular(height / 2),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class ProgressBarForHid extends StatefulWidget {
  final String hid;
  final bool demo;
  final bool examOverviewDemo;
  const ProgressBarForHid(
      {super.key,
      required this.hid,
      this.demo = false,
      this.examOverviewDemo = false});

  @override
  State<ProgressBarForHid> createState() => _ProgressBarForHidState();
}

class _ProgressBarForHidState extends State<ProgressBarForHid> {
  List<int> countForDuration = [0, 0, 0, 0, 0];

  @override
  Widget build(BuildContext context) {
    countForDuration = [0, 0, 0, 0, 0];
    if (widget.demo) {
      Random r = Random(0);
      countForDuration = [10, 13, 9, 2, 28];
      if (widget.examOverviewDemo) {
        countForDuration = [1, 0, 0, 0, 0];
        if (widget.hid == "2024/TN") {
          countForDuration = [0, 1, 2, 5, 30];
        }
      }
      countForDuration.shuffle(r);
    } else {
      for (String qid
          in (GlobalData.questions!['questions_for_hid'][widget.hid] ?? [])) {
        countForDuration[recallSlot(
            GlobalData.instance.getRecallProbabilityForQuestion(qid))] += 1;
      }
    }
    return SegmentedBar([
      for (int k = 0; k <= 4; k++)
        (countForDuration[k], context.progressColor(k))
    ]);
  }
}

/// Zwischenüberschrift in Listen (App-Blau, fett).
Widget sectionTitle(BuildContext context, String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(color: context.accent, fontWeight: FontWeight.bold)),
    );

/// Erklärt die Farben von [ProgressBarForHid] und die Zahl auf den Karten.
class ProgressLegend extends StatelessWidget {
  const ProgressLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(color: context.mutedText);
    Widget swatch(int k, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 6,
              decoration: BoxDecoration(
                color: context.progressColor(k),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: style),
          ],
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 16, runSpacing: 4, children: [
            swatch(0, 'sitzt'),
            swatch(2, 'wackelt'),
            swatch(4, 'noch nicht gekonnt'),
          ]),
        ],
      ),
    );
  }
}
