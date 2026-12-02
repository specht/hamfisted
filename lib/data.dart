import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:async/async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:jovial_svg/jovial_svg.dart';

import 'srs.dart';

const GREEN = Color(0xff73a946);
const YELLOW = Color(0xfff2c94c);
const RED = Color(0xff992413);
const PRIMARY = Color(0xff1d5479);
const GREY = Color(0xffe0e0e0);
const double MAX_WIDTH = 400;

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

  int getLastReviewedForQuestion(String qid) {
    return GlobalData.box.get("t/$qid", defaultValue: 0);
    // return timestamp() -
    // Random.secure().nextInt(1000 * 60 * 60 * 24 * 30); // For testing
  }

  void setLastReviewedForQuestion(String qid, int timestamp) {
    GlobalData.box.put("t/$qid", timestamp);
  }

  int getRepetitionsForQuestion(String qid) {
    return GlobalData.box.get("r/$qid", defaultValue: 0);
    // return Random.secure().nextInt(10); // For testing
  }

  void setRepetitionsForQuestion(String qid, int repetitions) {
    GlobalData.box.put("r/$qid", repetitions);
  }

  int getIntervalForQuestion(String qid) {
    return GlobalData.box.get("i/$qid", defaultValue: 0);
    // return Random.secure().nextInt(30) + 1; // For testing
  }

  void setIntervalForQuestion(String qid, int interval) {
    GlobalData.box.put("i/$qid", interval);
  }

  double getEasinessForQuestion(String qid) {
    return GlobalData.box.get("e/$qid", defaultValue: 2.5);
  }

  void setEasinessForQuestion(String qid, double easiness) {
    GlobalData.box.put("e/$qid", easiness);
  }

  SrsState getSrsState(String qid) => SrsState(
        repetitions: getRepetitionsForQuestion(qid),
        interval: getIntervalForQuestion(qid),
        easiness: getEasinessForQuestion(qid),
        lastReviewed: getLastReviewedForQuestion(qid),
      );

  void _setSrsState(String qid, SrsState state) {
    setRepetitionsForQuestion(qid, state.repetitions);
    setIntervalForQuestion(qid, state.interval);
    setEasinessForQuestion(qid, state.easiness);
    setLastReviewedForQuestion(qid, state.lastReviewed);
  }

  double getRetentionSpanForQuestion(String qid) =>
      retentionSpan(getSrsState(qid));

  double getRecallProbabilityForQuestion(String qid) =>
      recallProbability(getSrsState(qid), timestamp());

  void questionAnsweredCorrectly(String qid) {
    _setSrsState(qid, srsAfterCorrect(getSrsState(qid), timestamp()));
  }

  void questionAnsweredWrong(String qid) {
    final SrsState before = getSrsState(qid);
    final SrsState after = srsAfterWrong(before);
    setRepetitionsForQuestion(qid, after.repetitions);
    setEasinessForQuestion(qid, after.easiness);
    setIntervalForQuestion(qid, after.interval);
  }

  void starQuestion(String qid) {
    GlobalData.starBox.put(qid, true);
  }

  void unstarQuestion(String qid) {
    GlobalData.starBox.delete(qid);
  }

  double getExamSuccessProbability(String exam) {
    int now = timestamp();
    int tries = 0;
    int successes = 0;
    Random r = Random(now);
    for (int i = 0; i < 1000; i++) {
      int correct = 0;
      for (String qid in pickExamQuestions(
          GlobalData.questions!['exam_questions'][exam], r)) {
        double p = GlobalData.instance.getRecallProbabilityForQuestion(qid);
        if (r.nextDouble() < p) correct += 1;
      }
      tries += 1;
      if (isExamPassed(correct)) successes += 1;
    }
    return successes / tries;
  }
}

int getDueTimestampForQuestion(String qid) {
  int lastReviewed = GlobalData.instance.getLastReviewedForQuestion(qid);
  double retentionSpan = GlobalData.instance.getRetentionSpanForQuestion(qid);
  return lastReviewed + (retentionSpan * 1000 * 60 * 60 * 24).round();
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

class ListWithDecay {
  ListWithDecay(this.decay);
  int decay = 0;
  List<String> entries = [];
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
