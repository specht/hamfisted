import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:async/async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:jovial_svg/jovial_svg.dart';

import 'backup.dart';
import 'srs.dart';

const GREEN = Color(0xff73a946);
const YELLOW = Color(0xfff2c94c);
const RED = Color(0xff992413);
const PRIMARY = Color(0xff1d5479);
const GREY = Color(0xffe0e0e0);
// Größte Breite der Fragen- und Antwortbilder (auf Handys die Bildschirmbreite)
const double MAX_WIDTH = 480;

/// Größte Breite der Inhaltsspalte; auf Tablets bleibt sie mittig.
const double CONTENT_MAX_WIDTH = 640;

/// Innenrand für Listen: seitlich so viel, dass die Inhaltsspalte höchstens
/// [CONTENT_MAX_WIDTH] breit ist. [safeBottom] für Seiten ohne Menüleiste.
EdgeInsets contentPadding(BuildContext context,
    {bool safeBottom = false, double bottom = 0}) {
  final double side =
      max(0.0, (MediaQuery.sizeOf(context).width - CONTENT_MAX_WIDTH) / 2);
  return EdgeInsets.fromLTRB(
      side,
      0,
      side,
      bottom + (safeBottom ? MediaQuery.of(context).viewPadding.bottom : 0));
}

const String ROOT_HID = '2024';

/// Testversion (HAMFISTED_DEV=1 … --dart-define=HAMFISTED_DEV=true) oder
/// Debug-Build: zusätzliche Schalter im Menü.
const bool DEV_BUILD = bool.fromEnvironment('HAMFISTED_DEV') || kDebugMode;

/// Nur Testversion: im Übungsmodus nur Fragen mit Erklärung.
bool get devOnlyExplained =>
    DEV_BUILD && GlobalData.configBox.get('dev_only_explained') == true;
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
  "Trainiere die Fragen",
  "Trainiere die Fragen",
  "Trainiere die Fragen",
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
      easiness: (GlobalData.box.get("e/$qid", defaultValue: 2.5) as num)
          .toDouble(),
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

  void questionAnsweredCorrectly(String qid) => reviewQuestion(qid, Rating.good);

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

// Vorgerenderte Formelbilder (.si) werden einmal geladen und dann aus dem
// Speicher gezeichnet. Vorher entstand bei jedem Build (im Quiz: jedem
// Animations-Frame) ein neues Future, die Bilder flackerten und luden neu.
const int _TEX_CACHE_SIZE = 400;
final LinkedHashMap<String, ScalableImage> _texLoaded = LinkedHashMap();
final Map<String, Future<ScalableImage>> _texLoading = {};

Future<ScalableImage> loadTexImage(String name) {
  final ScalableImage? done = _texLoaded[name];
  if (done != null) return Future.value(done);
  return _texLoading.putIfAbsent(name, () async {
    try {
      final si = await ScalableImage.fromSIAsset(
          rootBundle, "data/2024/tex/$name.si");
      _texLoaded[name] = si;
      while (_texLoaded.length > _TEX_CACHE_SIZE) {
        _texLoaded.remove(_texLoaded.keys.first);
      }
      return si;
    } finally {
      _texLoading.remove(name);
    }
  });
}

/// Lädt die Formelbilder einer Frage vorab (z. B. während der Animation).
void prefetchQuestionImages(String qid) {
  final q = GlobalData.questions?['questions'][qid];
  if (q == null) return;
  if (q['challenge_tex'] != null) loadTexImage(q['challenge_tex']);
  for (final name in (q['answers_tex'] ?? [])) {
    loadTexImage(name);
  }
}

class TexImage extends StatelessWidget {
  final String name;
  const TexImage(this.name, {super.key});

  @override
  Widget build(BuildContext context) {
    final ScalableImage? si = _texLoaded[name];
    if (si != null) return ScalableImageWidget(si: si);
    return FutureBuilder<ScalableImage>(
      future: loadTexImage(name),
      builder: (context, snapshot) {
        if (snapshot.hasData) return ScalableImageWidget(si: snapshot.data!);
        if (snapshot.hasError) {
          return const Center(child: Icon(Icons.broken_image_outlined));
        }
        return const SizedBox.expand();
      },
    );
  }
}

Widget getQuestionWidget(String qid) {
  String qidDisplay = qid;
  if (qidDisplay.endsWith('E') || qidDisplay.endsWith('A')) {
    qidDisplay = qidDisplay.substring(0, qidDisplay.length - 1);
  }
  qidDisplay = qidDisplay.replaceFirst('2024_', '');

  return LayoutBuilder(builder: (context, constraints) {
    double cwidth = min(constraints.maxWidth, MAX_WIDTH);
    List<Widget> challengeParts = [];

    if (GlobalData.questions!['questions'][qid]['challenge'] != null) {
      challengeParts.add(Container(
        constraints: BoxConstraints(maxWidth: cwidth),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Html(
            data:
                "<b>$qidDisplay</b>&nbsp;&nbsp;&nbsp;&nbsp;${GlobalData.questions!['questions'][qid]['challenge']}",
            style: {
              'body': Style(margin: Margins.zero, fontSize: FontSize(16))
            },
          ),
        ),
      ));
    }

    if (GlobalData.questions!['questions'][qid]['challenge_tex'] != null) {
      challengeParts.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 0.0),
        child: SizedBox(
          width: cwidth,
          height: max(
              60,
              cwidth /
                  GlobalData.questions!['questions'][qid]
                      ['challenge_tex_width'] *
                  GlobalData.questions!['questions'][qid]
                      ['challenge_tex_height']),
          child: TexImage(
              GlobalData.questions!['questions'][qid]['challenge_tex']),
        ),
      ));
    }

    if (GlobalData.questions!['questions'][qid]['challenge_svg'] != null) {
      var aspect = GlobalData.questions!['questions'][qid]
              ['challenge_svg_width'] /
          GlobalData.questions!['questions'][qid]['challenge_svg_height'];
      var width = (cwidth) *
          min(GlobalData.questions!['questions'][qid]['challenge_svg_width'],
              250) /
          250;
      var height = width / aspect;
      challengeParts.add(Container(
        constraints: BoxConstraints(maxWidth: cwidth),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: SvgPicture.asset(
            "data/2024/${GlobalData.questions!['questions'][qid]['challenge_svg']}",
            width: width,
            height: height,
          ),
        ),
      ));
    }

    if (GlobalData.questions!['questions'][qid]['challenge_png'] != null) {
      challengeParts.add(Container(
        constraints: BoxConstraints(maxWidth: cwidth),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Image(
            image: AssetImage(
              "data/2024/${GlobalData.questions!['questions'][qid]['challenge_png']}",
            ),
          ),
        ),
      ));
    }

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      elevation: 2,
      surfaceTintColor: Colors.transparent,
      child: Column(children: challengeParts),
    );
  });
}

Widget getAnswerWidget(String qid, int i) {
  return LayoutBuilder(builder: (context, constraints) {
    double cwidth = min(constraints.maxWidth, MAX_WIDTH);
    return (GlobalData.questions!['questions'][qid]['answers_tex'] == null &&
            GlobalData.questions!['questions'][qid]['answers_svg'] == null)
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 13.0),
            child: Html(
              data: GlobalData.questions!['questions'][qid]['answers'][i]
                  .toString()
                  .replaceAll('*', ' ⋅ '),
              style: {
                'body': Style(
                  margin: Margins.zero,
                ),
              },
            ),
          )
        : (GlobalData.questions!['questions'][qid]['answers_svg'] == null
            ? LayoutBuilder(builder: (context, constraints) {
                return Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: SizedBox(
                      width: constraints.maxWidth,
                      height: constraints.maxWidth /
                          GlobalData.questions!['questions'][qid]
                              ['answers_tex_width'][i] *
                          GlobalData.questions!['questions'][qid]
                              ['answers_tex_height'][i],
                      child: TexImage(GlobalData.questions!['questions'][qid]
                          ['answers_tex'][i])),
                );
              })
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: SvgPicture.asset(
                  "data/2024/${GlobalData.questions!['questions'][qid]['answers_svg'][i]}",
                  width: cwidth * 0.86,
                ),
              ));
  });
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
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      for (int k = 0; k <= 4; k++)
        if (countForDuration[k] > 0)
          Flexible(
            flex: countForDuration[k],
            child: LinearProgressIndicator(
              backgroundColor: const Color(0x10000000),
              color: PROGRESS_COLORS[k],
              value: 1.0,
            ),
          ),
    ]);
  }
}
