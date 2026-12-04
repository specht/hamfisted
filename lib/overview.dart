import 'dart:async';
import 'dart:math';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_menu.dart';
import 'mitpruefen.dart';
import 'icons.dart';
import 'intro_pager.dart';

import 'backup_ui.dart';
import 'data.dart';
import 'my_votes.dart';
import 'review.dart';
import 'question_search.dart';
import 'display_settings.dart';
import 'srs.dart';
import 'quiz.dart';
import 'lernziel.dart';

double calculateIntroBottom(BoxConstraints constraints, double dpr) {
  if (constraints.maxWidth < 600) {
    return 210.0;
  } else if (constraints.maxWidth < 800) {
    return 180.0;
  } else {
    return 160.0;
  }
}

class Overview extends StatefulWidget {
  const Overview({super.key});

  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview> with TickerProviderStateMixin {
  String oldTitle = "";
  String newTitle = "";
  bool animatingForward = true;
  int oldPage = 0;
  late final AnimationController _animationControllerHeading =
      AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationControllerCat = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationControllerOverview =
      AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationControllerQuiz = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationControllerExamOverview =
      AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationControllerAid = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationControllerSpotSize =
      AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  // Lichtkegel über dem unteren Menü: 0 = unsicher, 1 = merken,
  // 2 = Erklärung, 3 = überspringen
  late final AnimationController _animationControllerSpotPos =
      AnimationController(
    duration: const Duration(milliseconds: 500),
    upperBound: 3.0,
    vsync: this,
  );

  @override
  void initState() {
    resetIntro();
    super.initState();
  }

  @override
  void dispose() {
    _animationControllerHeading.dispose();
    _animationControllerCat.dispose();
    _animationControllerOverview.dispose();
    _animationControllerQuiz.dispose();
    _animationControllerExamOverview.dispose();
    _animationControllerAid.dispose();
    _animationControllerSpotSize.dispose();
    _animationControllerSpotPos.dispose();
    super.dispose();
  }

  void resetIntro() {
    oldTitle = introTitles[0];
    newTitle = introTitles[0];
    animatingForward = true;
    oldPage = 0;
    _animationControllerHeading.value = 0.0;
    _animationControllerCat.value = 1.0;
    _animationControllerOverview.value = 0.0;
    _animationControllerQuiz.value = 0.0;
    _animationControllerExamOverview.value = 0.0;
    _animationControllerAid.value = 0.0;
    _animationControllerSpotSize.value = 0.0;
    _animationControllerSpotPos.value = 0.0;
  }

  Future<void> clearProgress() async {
    String hid = ROOT_HID;
    if (ModalRoute.of(context) != null) {
      hid = (ModalRoute.of(context)!.settings.arguments ?? ROOT_HID).toString();
    }
    List<String> entries = [];
    for (String qid
        in (GlobalData.questions!['questions_for_hid'][hid] ?? [])) {
      entries.addAll(GlobalData.progressKeys(qid));
    }

    await GlobalData.box.deleteAll(entries);

    setState(() {});
  }

  Future<void> feignProgress() async {
    String hid = ROOT_HID;
    if (ModalRoute.of(context) != null) {
      hid = (ModalRoute.of(context)!.settings.arguments ?? ROOT_HID).toString();
    }
    Random random = Random(DateTime.now().millisecondsSinceEpoch);
    int daysRange = 7;
    int daysOffset = 7;
    for (String qid
        in (GlobalData.questions!['questions_for_hid'][hid] ?? [])) {
      final int last = DateTime.now().millisecondsSinceEpoch -
          random.nextInt(1000 * 60 * 60 * 24 * daysRange) -
          1000 * 60 * 60 * 24 * daysOffset;
      final double stability = 0.5 + random.nextDouble() * 30;
      GlobalData.box.put(
          "f/$qid",
          SrsCard(
            stability: stability,
            difficulty: 1 + random.nextDouble() * 9,
            lastReview: last,
            due: last + (stability * MS_PER_DAY).round(),
            phase: Phase.review,
            reps: 1 + random.nextInt(3),
          ).toList());
      GlobalData.box.put("t/$qid", last);
    }

    setState(() {});
  }

  List<Widget> getChapterCards({String hid = '', bool demo = false}) {
    return [
      for (var subhid in (GlobalData.questions!['children'][hid] ?? []))
        topicCard(subhid, demo: demo),
    ];
  }

  /// Gruppen der obersten Ebene ohne Ziel: Die Technikteile überlappen sich
  /// (E und N enthält N), darum mit Zwischenüberschriften.
  static const List<(String, List<String>)> rootGroups = [
    ('Technik', ['2024/TN', '2024/TE', '2024/TA']),
    ('Nur die neuen Fragen einer Klasse', ['2024/TE_only', '2024/TA_only']),
    ('Betrieb und Vorschriften', ['2024/1', '2024/2']),
  ];

  /// Kürzere Namen für die Technik-Abschnitte der obersten Ebene; die Namen
  /// aus dem Katalog brechen auf dem Telefon um („… der Klassen A, E / und N“).
  static const Map<String, String> rootLabels = {
    '2024/TN': 'Technik der Klasse N',
    '2024/TE': 'Technik der Klassen N und E',
    '2024/TA': 'Technik der Klassen N, E und A',
  };

  /// Oberste Ebene: mit Ziel vorn die fehlenden Prüfungsteile und alles
  /// andere zugeklappt; ohne Ziel alle Teile in Gruppen.
  List<Widget> rootCards() {
    void changed() => setState(() {});
    final List<String> all = [
      for (final h in GlobalData.questions!['children'][ROOT_HID] ?? []) h as String
    ];
    final Lernziel? goal = Lernziel.current;
    if (goal != null) {
      final Set<String> shown = {for (final s in goal.learnSections) s.$1};
      final List<String> rest = [
        for (final h in all)
          if (!shown.contains(h)) h
      ];
      return [
        GoalSummaryCard(goal: goal, onChanged: changed),
        sectionTitle(context, 'Für dein Ziel'),
        // einzelne Teile benannt wie auf der Zielseite und der Prüfungsseite
        for (final (String h, String? label) in goal.learnSections)
          topicCard(h, label: label),
        if (rest.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              title: Text('Weitere Fragen aus dem Katalog',
                  style: TextStyle(color: context.accent)),
              tilePadding: const EdgeInsets.symmetric(horizontal: 16),
              childrenPadding: EdgeInsets.zero,
              children: [for (final h in rest) topicCard(h)],
            ),
          ),
      ];
    }
    final Set<String> grouped = {for (final g in rootGroups) ...g.$2};
    return [
      if (shouldAskForGoal) GoalInvitationCard(onChanged: changed),
      for (final (String title, List<String> hids) in rootGroups) ...[
        sectionTitle(context, title),
        for (final h in hids)
          if (all.contains(h)) topicCard(h),
      ],
      // falls der Katalog einmal weitere Teile hat
      for (final h in all)
        if (!grouped.contains(h)) topicCard(h),
    ];
  }

  /// Karte für einen Abschnitt: Name, sichere von allen Fragen, Fortschritt.
  Widget topicCard(String subhid, {bool demo = false, String? label}) {
    label ??= rootLabels[subhid] ??
        GlobalData.questions!['headings'][subhid] ??
        subhid;
    final List qids = GlobalData.questions!['questions_for_hid'][subhid] ?? [];
    final int sure = demo
        ? 0
        : qids
            .where((q) =>
                recallSlot(GlobalData.instance
                    .getRecallProbabilityForQuestion(q as String)) ==
                0)
            .length;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (demo) return;
          final bool hasChildren =
              GlobalData.questions!['children'][subhid] != null;
          Navigator.of(context)
              .pushNamed(hasChildren ? '/overview' : '/quiz',
                  arguments: subhid)
              .then((value) {
            setState(() {});
          });
        },
        child: ListTile(
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label!)),
              Padding(
                padding: const EdgeInsets.only(left: 8.0),
                child: Tooltip(
                  message: '$sure von ${qids.length} Fragen sitzen',
                  child: Container(
                      decoration: BoxDecoration(
                        color: context.tint(PRIMARY, 0.7),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        child: Text(
                            sure == 0
                                ? '${qids.length}'
                                : '$sure / ${qids.length}',
                            style: GoogleFonts.alegreyaSans(
                                fontSize: 14, color: context.textColor)),
                      )),
                ),
              ),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 8.0),
            child: ProgressBarForHid(hid: subhid, demo: demo),
          ),
        ),
      ),
    );
  }

  Widget introScreen() {
    List<Widget> cards = [];
    String qid = '2024_EI103';
    cards.add(getQuestionWidget(qid));
    cards.add(const Divider());
    // for (int i = 0; i < 4; i++) {
    //   cards.add(getAnswerWidget(qid, i));
    // }

    for (int i = 0; i < 4; i++) {
      cards.add(
        LayoutBuilder(builder: (context, constraints) {
          double cwidth = min(constraints.maxWidth, textColumnWidth);
          return Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            surfaceTintColor: Colors.transparent,
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal:
                        max(0, (constraints.maxWidth - cwidth) / 2 - 15)),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(7.0),
                        child: Center(
                          child: CircleAvatar(
                            backgroundColor:
                                context.tint(PRIMARY, 0.8),
                            radius: answerBadgeRadius(context),
                            child: Text(
                              String.fromCharCode(65 + i),
                              style: GoogleFonts.alegreyaSans(
                                  fontSize: answerBadgeFontSize(context),
                                  color: context.textColor,
                                  fontWeight: FontWeight.normal),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: answerTextWidth(context, cwidth),
                        child: getAnswerWidget(qid, i),
                      ),
                    ]),
              ),
            ),
          );
        }),
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      double introBottom = calculateIntroBottom(
          constraints, MediaQuery.of(context).devicePixelRatio);
      double headingHeight = 64.0;
      double totalBottomHeight = introBottom + headingHeight;

      return Stack(
        children: [
          Container(
            color: context.tint(PRIMARY, 0.9),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.only(bottom: totalBottomHeight),
                child: Stack(
                  children: [
                    AnimatedBuilder(
                        animation: _animationControllerCat,
                        builder: (context, child) {
                          return Opacity(
                            opacity: _animationControllerCat.value,
                            child: Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color.fromARGB(255, 109, 195, 231),
                                      Color.fromARGB(255, 248, 220, 255)
                                    ]),
                              ),
                            ),
                          );
                        }),
                    Material(
                      color: Colors.transparent,
                      child: AnimatedBuilder(
                          animation: _animationControllerOverview,
                          builder: (context, child) {
                            return Transform.translate(
                              offset: _animationControllerOverview.value < 0.5
                                  ? Offset(
                                      0,
                                      -(1.0 -
                                              _animationControllerOverview
                                                      .value *
                                                  2.0) *
                                          constraints.maxHeight)
                                  : Offset(
                                      -(_animationControllerOverview.value -
                                              0.5) *
                                          2.0 *
                                          constraints.maxWidth,
                                      0),
                              child: Scaffold(
                                backgroundColor:
                                    context.tint(PRIMARY, 0.9),
                                appBar: AppBar(
                                  backgroundColor: PRIMARY,
                                  foregroundColor: Colors.white,
                                  automaticallyImplyLeading: false,
                                  title: const Text(
                                      "Technische Kenntnisse der Klasse N"),
                                ),
                                body: Container(
                                  color: context.tint(PRIMARY, 0.9),
                                  child: SingleChildScrollView(
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    child: Column(
                                      // passend zum Titel „Klasse N“
                                      children: getChapterCards(
                                          hid: '2024/TN', demo: true),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                    ),
                    AnimatedBuilder(
                        animation: _animationControllerQuiz,
                        builder: (context, child) {
                          return Stack(
                            children: [
                              Transform.translate(
                                offset: _animationControllerQuiz.value < 0.0
                                    ? Offset(
                                        -(_animationControllerQuiz.value -
                                                0.5) *
                                            2.0 *
                                            constraints.maxWidth,
                                        0)
                                    : Offset(
                                        -(_animationControllerQuiz.value -
                                                0.5) *
                                            2.0 *
                                            constraints.maxWidth,
                                        0),
                                child: Scaffold(
                                  backgroundColor:
                                      context.tint(PRIMARY, 0.9),
                                  appBar: AppBar(
                                    backgroundColor: PRIMARY,
                                    foregroundColor: Colors.white,
                                    automaticallyImplyLeading: false,
                                    title: Text(
                                        "Technische Kenntnisse der Klasse N"),
                                  ),
                                  body: Material(
                                    color: Colors.transparent,
                                    child: SafeArea(
                                      child: Container(
                                        color: context.tint(PRIMARY, 0.9),
                                        child: SingleChildScrollView(
                                          physics:
                                              const NeverScrollableScrollPhysics(),
                                          child: Column(
                                            children: cards,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Transform.translate(
                                  offset: Offset(
                                      0,
                                      (1.0 -
                                              (0.5 -
                                                      (0.5 -
                                                              _animationControllerQuiz
                                                                  .value)
                                                          .abs()) *
                                                  2.0) *
                                          120),
                                  child: Stack(children: [
                                    QuizBottomMenu(
                                      qid: qid,
                                      // In der Einführung nur zum Zeigen, aber
                                      // nicht ausgegraut
                                      onFeelingUnsure: () {},
                                      onStar: () {},
                                      onHelp: () {},
                                      onSkip: () {},
                                      feelingUnsureWidget: Switch(
                                        value: false,
                                        activeThumbColor: UNSURE_COLOR,
                                        onChanged: (value) {},
                                      ),
                                    ),
                                    // Hervorhebung des besprochenen Felds
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: IntroMenuHighlight(
                                          position: _animationControllerSpotPos,
                                          visibility:
                                              _animationControllerSpotSize,
                                        ),
                                      ),
                                    ),
                                  ]),
                                ),
                              ),
                            ],
                          );
                        }),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LayoutBuilder(builder: (context, constraints) {
                        return AnimatedBuilder(
                            animation: _animationControllerExamOverview,
                            builder: (context, child) {
                              return Transform.translate(
                                offset:
                                    _animationControllerExamOverview.value < 0.0
                                        ? Offset(
                                            -(_animationControllerExamOverview
                                                        .value -
                                                    0.5) *
                                                2.0 *
                                                constraints.maxWidth,
                                            0)
                                        : Offset(
                                            -(_animationControllerExamOverview
                                                        .value -
                                                    0.5) *
                                                2.0 *
                                                constraints.maxWidth,
                                            0),
                                child: Scaffold(
                                  backgroundColor:
                                      context.tint(PRIMARY, 0.9),
                                  appBar: AppBar(
                                    backgroundColor: PRIMARY,
                                    foregroundColor: Colors.white,
                                    title: Text("Prüfungssimulation"),
                                  ),
                                  body: ListView(
                                    children: [
                                      for (String exam in [
                                        'N',
                                        'E',
                                        'A',
                                        'B',
                                        'V'
                                      ])
                                        Card(
                                          child: ListTile(
                                            title: Text(
                                              "${examTitle[exam]}",
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold),
                                            ),
                                            subtitle: Column(
                                              children: [
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Text(
                                                        "25 Fragen aus ${GlobalData.questions!['questions_for_hid'][questionCountKey[exam]].length}"),
                                                    Text(
                                                        "${EXAM_MINUTES[exam]} Minuten"),
                                                  ],
                                                ),
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 8, bottom: 4),
                                                  child: ProgressBarForHid(
                                                    hid:
                                                        questionCountKey[exam]!,
                                                    demo: true,
                                                    examOverviewDemo: true,
                                                  ),
                                                ),
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Text(
                                                        "Geschätzte Erfolgswahrscheinlichkeit: "),
                                                    Text(
                                                      exam == "N"
                                                          ? "90%"
                                                          : "0%",
                                                      style: TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      const Padding(
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 16, vertical: 8),
                                        child: Text(
                                          "Die Prozentangaben zeigen deine momentane Wahrscheinlichkeit an, den entsprechenden Prüfungsteil zu bestehen. Die Berechnung erfolgt aufgrund deiner bisherigen Antworten im Prüfungstraining und in Prüfungssimulationen.",
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontStyle: FontStyle.italic,
                                            fontFamily: "Alegreya Sans",
                                          ),
                                        ),
                                      ),
                                      const Padding(
                                        padding: EdgeInsets.only(
                                            left: 16, right: 16, bottom: 0),
                                        child: Text(
                                          "Dabei spielt es nicht direkt eine Rolle, wie viele Prüfungssimulationen du bereits bestanden hast. Es zählen nur deine bisherigen Antworten auf die Fragen des jeweiligen Fragenkataloges. Für die Prüfungssimulation werden 25 Fragen quer aus dem jeweiligen Fragenkatalog zufällig ausgewählt und anschließend für jede dieser Fragen geschätzt, wie wahrscheinlich es ist, dass du sie korrekt beantworten kannst. Daraus wird dann die Erfolgswahrscheinlichkeit für den jeweiligen Prüfungsteil berechnet.",
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontStyle: FontStyle.italic,
                                            fontFamily: "Alegreya Sans",
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            });
                      }),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LayoutBuilder(builder: (context, constraints) {
                        return AnimatedBuilder(
                            animation: _animationControllerAid,
                            builder: (context, child) {
                              return Transform.translate(
                                offset: _animationControllerAid.value < 0.0
                                    ? Offset(
                                        -(_animationControllerAid.value - 0.5) *
                                            2.0 *
                                            constraints.maxWidth,
                                        0)
                                    : Offset(
                                        -(_animationControllerAid.value - 0.5) *
                                            2.0 *
                                            constraints.maxWidth,
                                        0),
                                child: Scaffold(
                                  backgroundColor:
                                      context.tint(PRIMARY, 0.9),
                                  appBar: AppBar(
                                    backgroundColor: PRIMARY,
                                    foregroundColor: Colors.white,
                                    title: Text("Hilfsmittel"),
                                  ),
                                  body: LayoutBuilder(
                                    builder: (context, constraints) {
                                      double containerWidth =
                                          constraints.maxWidth;
                                      double containerHeight =
                                          constraints.maxHeight;
                                      const aspectRatio = 210 / 297;
                                      const verticalPadding = 8.0 * 2;
                                      final pageWidth =
                                          MediaQuery.of(context).size.width -
                                              16.0;
                                      final height = pageWidth / aspectRatio;
                                      double _pageHeight =
                                          height + verticalPadding;
                                      final double devicePixelRatio =
                                          MediaQuery.of(context)
                                              .devicePixelRatio;
                                      int size = (containerWidth *
                                                  devicePixelRatio)
                                              .toInt() *
                                          (containerHeight * devicePixelRatio)
                                              .toInt() *
                                          4;
                                      return ConstrainedBox(
                                        constraints: BoxConstraints(
                                          minWidth: constraints.maxWidth,
                                          maxWidth: constraints.maxWidth,
                                          minHeight: constraints.maxHeight,
                                          maxHeight: double.infinity,
                                        ),
                                        child: SingleChildScrollView(
                                          child: Column(
                                            children: [
                                              for (int i = 0; i < 24; i++)
                                                Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      vertical: 8,
                                                      horizontal: 8),
                                                  child: AspectRatio(
                                                    aspectRatio: 210 / 297,
                                                    child: Container(
                                                      decoration:
                                                          const BoxDecoration(
                                                        color: Colors.white,
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color:
                                                                Colors.black12,
                                                            blurRadius: 4.0,
                                                            offset:
                                                                Offset(0, 2),
                                                          ),
                                                        ],
                                                      ),
                                                      child: Image.asset(
                                                        "assets/hilfsmittel-13-150.jpg",
                                                        width: constraints
                                                                .maxWidth -
                                                            16,
                                                        height: _pageHeight,
                                                        fit: BoxFit.cover,
                                                      ),
                                                      // child: Stack(
                                                      //   children: [
                                                      //     // Image(
                                                      //     //   image: GlobalData.instance.previewImages[i]!,
                                                      //     // ),
                                                      //     ScalableImageWidget(
                                                      //       si: GlobalData.instance.aidScalableImages[i],
                                                      //       isComplex: true,
                                                      //     ),
                                                      //   ],
                                                      // ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              );
                            });
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              child: LayoutBuilder(builder: (context, constraints) {
                return Padding(
                  padding: EdgeInsets.only(bottom: introBottom + headingHeight),
                  child: AnimatedBuilder(
                      animation: _animationControllerCat,
                      builder: (context, child) {
                        return Transform.translate(
                          offset: Offset(
                              0,
                              (1.0 - _animationControllerCat.value) *
                                  constraints.maxHeight),
                          child: Image(
                            image:
                                const AssetImage('assets/stack_of_books.png'),
                            width: constraints.maxWidth * 0.85,
                            height: constraints.maxHeight * 0.5,
                            fit: BoxFit.contain,
                            alignment: Alignment.bottomCenter,
                          ),
                        );
                      }),
                );
              }),
            ),
          ),
          Opacity(
            opacity: 1.0,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 4,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                            stops: [0, 1],
                            colors: [Color(0x00000000), Color(0x20000000)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter),
                      ),
                    ),
                    Container(
                      color: context.cardColor,
                      height: introBottom + headingHeight,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: introBottom),
                        child: Padding(
                          padding: const EdgeInsets.only(
                              top: 28, left: 8.0, right: 8.0, bottom: 8.0),
                          child: AnimatedBuilder(
                              animation: _animationControllerHeading,
                              builder: (context, child) {
                                double direction = 1.0;
                                if (!animatingForward) direction = -1.0;
                                return Stack(
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: Transform.translate(
                                        offset: Offset(
                                            -_animationControllerHeading.value *
                                                constraints.maxWidth *
                                                direction,
                                            0),
                                        child: Text(
                                          oldTitle,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineSmall,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: double.infinity,
                                      child: Transform.translate(
                                        offset: Offset(
                                            (1.0 -
                                                    _animationControllerHeading
                                                        .value) *
                                                constraints.maxWidth *
                                                direction,
                                            0),
                                        child: Text(
                                          newTitle,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineSmall,
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              }),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IntroPager(
            onDone: () {
              setState(() {
                GlobalData.box.put('shown_intro', true);
              });
            },
            onChange: (page) {
              animatingForward = (page > oldPage);
              if (introTitles[page] != introTitles[oldPage]) {
                oldTitle = introTitles[oldPage];
                newTitle = introTitles[page];
                _animationControllerHeading.value = 0;
                _animationControllerHeading
                    .animateTo(1.0, curve: Curves.easeInOutCubic)
                    .then((value) {});
              }
              _animationControllerCat.animateTo((page == 0) ? 1.0 : 0.0,
                  curve: Curves.easeInOutCubic);
              if (page < 1) {
                _animationControllerOverview.animateTo(0.0,
                    curve: Curves.easeInOutCubic);
              } else if (page == 1) {
                _animationControllerOverview.animateTo(0.5,
                    curve: Curves.easeInOutCubic);
              } else {
                _animationControllerOverview.animateTo(1.0,
                    curve: Curves.easeInOutCubic);
              }
              _animationControllerQuiz.animateTo(
                  (page < 2) ? 0.0 : ((page >= 2 && page <= 6) ? 0.5 : 1.0),
                  curve: Curves.easeInOutCubic);
              _animationControllerExamOverview.animateTo(
                  (page < 7) ? 0.0 : ((page == 7) ? 0.5 : 1.0),
                  curve: Curves.easeInOutCubic);
              _animationControllerAid.animateTo(
                  (page < 8) ? 0.0 : ((page == 8) ? 0.5 : 1.0),
                  curve: Curves.easeInOutCubic);
              _animationControllerSpotSize.animateTo(
                  (page >= 3 && page <= 6) ? 1.0 : 0.0,
                  curve: Curves.easeInOutCubic);
              _animationControllerSpotPos.animateTo(
                  (page - 3).clamp(0, 3).toDouble(),
                  curve: Curves.easeInOutCubic);

              oldPage = page;
            },
            pages: const [
              Stack(
                children: [
                  IntroScreenColumn(
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.all(8.0),
                          child: Text(
                            "Hamfisted bereitet dich auf die Amateurfunkprüfung vor. Die App merkt sich, welche Fragen du schon kannst, und fragt sie wieder ab, kurz bevor du sie vergessen würdest (Spaced Repetition).",
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8.0),
                          child: Text(
                            "Schau dir kurz an, wie es funktioniert.",
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Such dir ein Kapitel aus und beantworte die Fragen.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Die Balken zeigen, wie sicher du die Fragen eines Kapitels schon beherrschst. Das Kürzel vor dem Kapitel steht auch am Anfang der Fragennummern.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Tippe die Antwort an, die du für richtig hältst. War sie falsch, kannst du weitere Antworten antippen, bis du die richtige gefunden hast.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Aus deinen Antworten berechnet die App, welche Fragen du als Nächstes üben solltest.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Bist du dir nicht sicher, tippe auf »Ich bin mir unsicher« (oder halte eine Antwort etwas länger gedrückt).",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Dann kannst du in Ruhe alle Antworten aufdecken. Die Frage kommt bald noch einmal.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Möchtest du dir eine Frage für später merken, tippe auf den Stern.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Alle gemerkten Fragen kannst du dir später gesammelt ansehen und üben.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Zu vielen Fragen gibt es eine Erklärung mit Lösungsweg. Tippe auf die Glühbirne, um sie zu lesen. Schaust du vor dem Antworten nach, kommt die Frage bald noch einmal.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Die Erklärungen hat eine KI entworfen. Du kannst helfen, sie zu prüfen: Unter jeder Erklärung kannst du sagen, ob sie stimmt.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Möchtest du eine Frage gerade nicht beantworten, tippe auf »Frage überspringen«. Wische nach rechts, um dir frühere Fragen noch einmal anzusehen.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Hast du genügend Fragen geübt, starte eine Prüfungssimulation: 25 Fragen quer aus dem Fragenkatalog, mit Zeitlimit wie in der echten Prüfung.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Die geschätzte Erfolgswahrscheinlichkeit steigt, je mehr Fragen du sicher beherrschst.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
              IntroScreenColumn(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Text(
                        "Die Hilfsmittel der Bundesnetzagentur liegen auch in der echten Prüfung aus. In der App kannst du jederzeit darin nachschlagen und suchen.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (GlobalData.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (await checkForEarlierVotes() && mounted) setState(() {});
      });
    }
    if (!GlobalData.ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (GlobalData.box.get('shown_intro') != true) {
      return introScreen();
    }
    String hid = ROOT_HID;
    if (ModalRoute.of(context) != null) {
      hid = (ModalRoute.of(context)!.settings.arguments ?? ROOT_HID).toString();
    }

    int solvedQuestionCount = 0;
    for (String qid
        in (GlobalData.questions!['questions_for_hid'][hid] ?? [])) {
      if (GlobalData.box.get("t/$qid") != null) {
        solvedQuestionCount += 1;
      }
    }

    var cards = hid == ROOT_HID ? rootCards() : getChapterCards(hid: hid);
    // Einmalige Einladung zum Mitprüfen für alle, die viel auf Anhieb wissen
    if (hid == ROOT_HID && shouldInviteToCheck) {
      cards.insert(0, CheckInvitationCard(onClose: () => setState(() {})));
    }

    Future<void> showMyDialog(BuildContext context) async {
      return showDialog<void>(
        context: context,
        barrierDismissible: false, // user must tap button!
        builder: (BuildContext context) {
          return AlertDialog(
            title: const Text('Fortschritt löschen'),
            content: SingleChildScrollView(
              child: ListBody(
                children: <Widget>[
                  (hid == ROOT_HID)
                      ? Text(
                          'Möchtest du deinen gesamten Fortschritt (${solvedQuestionCount} Antwort${solvedQuestionCount == 1 ? '' : 'en'}) löschen?')
                      : Text(
                          "Möchtest du deinen Fortschritt auf dieser Ebene (${solvedQuestionCount} Antwort${solvedQuestionCount == 1 ? '' : 'en'}) löschen?"),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                child: const Text('Abbrechen'),
                onPressed: () async {
                  Navigator.of(context).pop();
                },
              ),
              TextButton(
                child: const Text('Löschen'),
                onPressed: () async {
                  await clearProgress();
                  setState(() {});
                  Navigator.of(context).pop();
                },
              ),
            ],
          );
        },
      );
    }

    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Fragen durchsuchen',
            icon: const Icon(AppIcons.search),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (context) => const QuestionSearchPage())),
          ),
          PopupMenuButton(
              icon: const Icon(AppIcons.dots_vertical),onSelected: (value) async {
            if (handleCommonMenuEntry(context, value)) return;
            if (value == 'clear_progress') {
              showMyDialog(context);
            } else if (value == 'feign_progress') {
              feignProgress();
            } else if (value == 'show_intro') {
              await GlobalData.box.delete('shown_intro');
              setState(() {
                resetIntro();
              });
            } else if (value == 'lernziel') {
              openLernziel(context, () => setState(() {}));
            } else if (value == 'about') {
              Navigator.of(context).pushNamed('/about');
            } else if (value == 'review_explanations') {
              openReview(context);
            } else if (value == 'export_progress') {
              await exportProgress(context);
            } else if (value == 'import_progress') {
              if (await importProgress(context)) setState(() {});
            }
          }, itemBuilder: (itemBuilder) {
            return <PopupMenuEntry<String>>[
              // Nachschlagen
              ...referenceMenuItems(),
              const PopupMenuDivider(),
              // Mitmachen bei den Erklärungen
              checkMenuItem,
              // Erst sichtbar, wenn von diesem Gerät eine Stimme bekannt ist
              if (hasMyVotes) myVotesMenuItem,
              const PopupMenuDivider(),
              // Dein Lernstand; Löschen zuletzt
              menuEntry('export_progress', AppIcons.download,
                  'Fortschritt sichern'),
              menuEntry('import_progress', AppIcons.upload,
                  'Fortschritt laden'),
              menuEntry('clear_progress', AppIcons.trash, 'Fortschritt löschen',
                  enabled: solvedQuestionCount > 0),
              const PopupMenuDivider(),
              // App
              menuEntry('lernziel', AppIcons.flag, 'Lernziel'),
              displaySettingsMenuItem,
              menuEntry('show_intro', AppIcons.refresh,
                  'Einführung wiederholen'),
              menuEntry('about', AppIcons.info_circle, 'Über diese App'),
              // Nur in Entwicklerversionen
              if (isDevBuild || kDebugMode) const PopupMenuDivider(),
              if (isDevBuild) reviewMenuItem,
              if (kDebugMode)
                menuEntry('feign_progress', AppIcons.flask,
                    'Fortschritt simulieren'),
            ];
          })
        ],
        title: Text(
            shortHeading(hid)),
      ),
      body: Padding(
        padding: EdgeInsets.zero,
        child: ListView(
          padding: contentPadding(context),
          children: [...cards, const ProgressLegend()],
        ),
      ),
      // neu aufbauen, wenn sich das Ziel ändert (Zahl und Abschnitt beim Üben)
      bottomNavigationBar:
          OverviewBottomMenu(key: ValueKey(Lernziel.current?.title)),
    );
  }
}

class OverviewBottomMenu extends StatefulWidget {
  const OverviewBottomMenu({super.key});

  @override
  State<OverviewBottomMenu> createState() => _OverviewBottomMenuState();
}

class _OverviewBottomMenuState extends State<OverviewBottomMenu> {
  @override
  Widget build(BuildContext context) {
    String hid = ROOT_HID;
    if (ModalRoute.of(context) != null) {
      hid = (ModalRoute.of(context)!.settings.arguments ?? ROOT_HID).toString();
    }
    // Mit Ziel übt die oberste Ebene nur die Fragen der fehlenden Teile
    final String practiceHid =
        hid == ROOT_HID && Lernziel.current != null ? GOAL_HID : hid;
    final int practiceCount =
        (GlobalData.questions!['questions_for_hid'][practiceHid] ?? []).length;

    // Beschriftungen wachsen mit der Systemschrift nur begrenzt mit (wie
    // Materials NavigationBar), sonst passen sie nicht mehr unter die Symbole
    return MediaQuery.withClampedTextScaling(
        maxScaleFactor: BOTTOM_MENU_MAX_TEXT_SCALE,
        child: Container(
          // Platz für die Gestenleiste bzw. Navigationstasten des Systems
          padding: EdgeInsets.only(bottom: bottomMenuInset(context)),
          // gleiche Farbe wie das Menü, sonst bleibt unter der
          // Gestenleiste ein weißer Streifen
          decoration: BoxDecoration(
            boxShadow: const [
              BoxShadow(color: Color(0x80000000), blurRadius: 5)
            ],
            color: Theme.of(context).canvasColor,
          ),
          child: Material(
            child: LayoutBuilder(builder: (context, constraints) {
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: constraints.maxWidth / 3,
                    child: InkWell(
                      onTap: () {
                        Navigator.of(context)
                            .pushNamed('/quiz', arguments: practiceHid)
                            .then((value) {
                          setState(() {});
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: BOTTOM_MENU_ITEM_PADDING),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(bottom: 8.0),
                              child: Icon(
                                AppIcons.list,
                                size: ICON_SIZE,
                              ),
                            ),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  practiceHid == GOAL_HID
                                      ? "Meine $practiceCount Fragen\nüben"
                                      : "Alle $practiceCount Fragen\nüben",
                                  style: TextStyle(height: LINE_HEIGHT),
                                  textAlign: TextAlign.center,
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth / 3,
                    child: InkWell(
                      onTap: GlobalData.starBox.length == 0
                          ? null
                          : () {
                              Navigator.of(context)
                                  .pushNamed('/starred')
                                  .then((value) {
                                setState(() {});
                              });
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: BOTTOM_MENU_ITEM_PADDING),
                        child: Opacity(
                          opacity: GlobalData.starBox.length == 0 ? 0.5 : 1.0,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8.0),
                                child: Icon(
                                  GlobalData.starBox.length == 0
                                      ? AppIcons.star
                                      : AppIcons.star_filled,
                                  size: ICON_SIZE,
                                ),
                              ),
                              FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    GlobalData.starBox.length == 0
                                        ? "Keine gemerkten\nFragen"
                                        : "Gemerkte\nFragen (${GlobalData.starBox.length})",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(height: LINE_HEIGHT),
                                  )),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth / 3,
                    child: InkWell(
                      onTap: () {
                        Navigator.of(context).pushNamed('/exam_overview');
                      },
                      child: const Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: BOTTOM_MENU_ITEM_PADDING),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(bottom: 8.0),
                              child: Icon(
                                AppIcons.alarm,
                                size: ICON_SIZE,
                              ),
                            ),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  "Prüfungs-\nsimulation",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(height: LINE_HEIGHT),
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ));
  }
}

class IntroScreenColumn extends StatelessWidget {
  const IntroScreenColumn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      double introBottom = calculateIntroBottom(
          constraints, MediaQuery.of(context).devicePixelRatio);

      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: introBottom,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.only(top: 8, left: 8, right: 8),
              child: SizedBox(width: double.maxFinite, child: child),
            ),
          ),
        ),
      );
    });
  }
}

/// Hebt in der Einführung eines der vier Felder des unteren Menüs hervor:
/// Rahmen mit leichter Tönung, die anderen Felder treten zurück. [position]
/// läuft von 0 (unsicher) bis 3 (überspringen) und gleitet zwischen den
/// Feldern; [visibility] blendet alles ein und aus.
class IntroMenuHighlight extends AnimatedWidget {
  final Animation<double> position;
  final Animation<double> visibility;

  IntroMenuHighlight(
      {super.key, required this.position, required this.visibility})
      : super(listenable: Listenable.merge([position, visibility]));

  @override
  Widget build(BuildContext context) {
    final double v = visibility.value;
    if (v == 0) return const SizedBox.shrink();
    final double bottom = bottomMenuInset(context);
    return LayoutBuilder(builder: (context, constraints) {
      final double w = constraints.maxWidth / 4;
      final double p = position.value;
      return Stack(children: [
        // die anderen Felder abblenden, je nach Abstand zur Hervorhebung
        for (int i = 0; i < 4; i++)
          Positioned(
            left: i * w,
            width: w,
            top: 0,
            bottom: bottom,
            // mit der Farbe der Menüleiste, im Dunkeln also dunkel
            child: ColoredBox(
              color: Theme.of(context)
                  .canvasColor
                  .withValues(alpha: 0.7 * v * min(1.0, (p - i).abs())),
            ),
          ),
        Positioned(
          left: p * w + 3,
          width: w - 6,
          top: 4,
          bottom: bottom + 4,
          child: Opacity(
            opacity: v,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.accent.withValues(alpha: 0.06),
                border: Border.all(color: context.accent, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}
