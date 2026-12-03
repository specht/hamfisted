import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import 'data.dart';
import 'srs.dart';

class Exam extends StatefulWidget {
  const Exam({super.key});

  @override
  State<Exam> createState() => _ExamState();
}

class _ExamState extends State<Exam> with TickerProviderStateMixin {
  String? exam;
  List<String> questions = [];
  Map<String, List<int>> answersIndexForQuestion = {};
  Map<String, int> selectedAnswerForQuestion = {};
  Map<String, GlobalKey> globalKeyForQuestion = {};
  bool timeout = false;
  bool showResults = false;
  bool calculatedResults = false;
  int correctCount = 0;
  int wrongCount = 0;
  int skippedCount = 0;
  bool examPassed = false;
  DateTime? examStartTime;
  DateTime? examEndTime;
  Duration? requiredTime;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  void showPopConfirmationDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Prüfung abbrechen'),
          content: const Text('Möchtest du die Prüfung wirklich abbrechen?'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(false);
              },
              child: const Text('Nein'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(true);
              },
              child: const Text('Ja'),
            ),
          ],
        );
      },
    ).then((result) {
      if (result == true) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.of(context) == null) {
      return Container();
    }
    if (exam == null) {
      exam = (ModalRoute.of(context)!.settings.arguments ?? '').toString();
      examStartTime = DateTime.now().add(const Duration(seconds: 1));
      examEndTime = examStartTime!.add(Duration(minutes: EXAM_MINUTES[exam]!));
      // Die Blöcke in GlobalData nicht verändern (früher: qp.shuffle()).
      for (String qid in pickExamQuestions(
          GlobalData.questions!['exam_questions'][exam], Random())) {
        questions.add(qid);
        answersIndexForQuestion[qid] = [0, 1, 2, 3];
        answersIndexForQuestion[qid]!.shuffle();
        globalKeyForQuestion[qid] = GlobalKey();

        // if (kDebugMode) {
        //   Random r = Random();
        //   if (r.nextDouble() < 0.8) {
        //     selectedAnswerForQuestion[qid] = 0; // r.nextInt(4);
        //   }
        //   showResults = true;
        // }
      }
      questions.shuffle();
    }

    List<Widget> cards = [];

    if (showResults) {
      if (!calculatedResults) {
        calculatedResults = true;
        for (String qid in questions) {
          if (selectedAnswerForQuestion[qid] == null) {
            skippedCount++;
            // GlobalData.instance.questionAnsweredWrong(qid);
          } else if (selectedAnswerForQuestion[qid]! == 0) {
            correctCount++;
            GlobalData.instance.questionAnsweredCorrectly(qid);
          } else {
            wrongCount++;
            GlobalData.instance.questionAnsweredWrong(qid);
          }
        }
        examPassed = isExamPassed(correctCount);
        requiredTime = DateTime.now().difference(examStartTime!);
      }
      const List<String> stateLabel = ['Korrekt', 'Falsch', 'Nicht'];
      List<Icon> stateIcon = [
        Icon(TablerIcons.check, color: context.green, size: 20),
        Icon(TablerIcons.x, color: context.red, size: 20),
        Icon(TablerIcons.help_circle, color: context.faint, size: 20),
      ];

      return Scaffold(
        backgroundColor: context.tint(PRIMARY, 0.9),
        appBar: AppBar(
          backgroundColor: PRIMARY,
          foregroundColor: Colors.white,
          title: const Text("Ergebnis der Prüfungssimulation"),
        ),
        body: Theme(
          data: Theme.of(context).copyWith(
            dividerColor: Colors.transparent, // Remove the divider color
          ),
          child: Padding(
            padding: EdgeInsets.zero,
            child: ListView(
              padding: contentPadding(context, safeBottom: true, bottom: 4),
              children: [
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text("Auswertung",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                ...[
                  for (int state = 0; state < 3; state++)
                    if ((state == 0
                            ? correctCount
                            : state == 1
                                ? wrongCount
                                : skippedCount) >
                        0)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        childrenPadding: const EdgeInsets.all(0),
                        showTrailingIcon: false,
                        title: Card(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(14.0),
                                child: stateIcon[state],
                              ),
                              Expanded(
                                child: Text.rich(
                                    TextSpan(
                                      text:
                                          "${stateLabel[state]} beantwortet: ",
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                      children: [
                                        TextSpan(
                                          text:
                                              "${state == 0 ? correctCount : state == 1 ? wrongCount : skippedCount} Frage${(state == 0 ? correctCount : state == 1 ? wrongCount : skippedCount) == 1 ? '' : 'n'}",
                                          style: const TextStyle(
                                              fontWeight: FontWeight.normal),
                                        ),
                                      ],
                                    ),
                                    style: const TextStyle(fontSize: 16)),
                              ),
                              const Padding(
                                padding: EdgeInsets.all(14.0),
                                child: Icon(
                                  TablerIcons.chevron_down, // Trailing icon
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        children: [
                          for (String qid in questions)
                            if ((state == 0 &&
                                    selectedAnswerForQuestion[qid] == 0) ||
                                (state == 1 &&
                                    selectedAnswerForQuestion[qid] != null &&
                                    selectedAnswerForQuestion[qid] != 0) ||
                                (state == 2 &&
                                    selectedAnswerForQuestion[qid] ==
                                        null)) ...[
                              const Divider(),
                              Stack(
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      getQuestionWidget(qid),
                                      for (int i = 1; i < 4; i++)
                                        if (selectedAnswerForQuestion[qid] !=
                                                null &&
                                            selectedAnswerForQuestion[qid] == i)
                                          LayoutBuilder(
                                              builder: (context, constraints) {
                                            double cwidth = min(
                                                constraints.maxWidth,
                                                textColumnWidth);
                                            return Card(
                                              elevation: 1,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                              surfaceTintColor:
                                                  Colors.transparent,
                                              child: Center(
                                                child: Container(
                                                  padding: EdgeInsets.symmetric(
                                                      horizontal: max(
                                                          0,
                                                          (constraints.maxWidth -
                                                                      cwidth) /
                                                                  2 -
                                                              15)),
                                                  child: Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisAlignment:
                                                        MainAxisAlignment.start,
                                                    children: [
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(7.0),
                                                        child: Center(
                                                          child: CircleAvatar(
                                                            backgroundColor:
                                                                Colors
                                                                    .transparent,
                                                            radius:
                                                                answerBadgeRadius(
                                                                    context),
                                                            child: Icon(
                                                                TablerIcons.x,
                                                                color: context.red,
                                                                size: answerBadgeRadius(
                                                                        context) *
                                                                    1.1),
                                                          ),
                                                        ),
                                                      ),
                                                      SizedBox(
                                                        width: answerTextWidth(
                                                            context, cwidth),
                                                        child: getAnswerWidget(
                                                            qid, i),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            );
                                          }),
                                      for (int i = 0; i < 1; i++)
                                        LayoutBuilder(
                                            builder: (context, constraints) {
                                          double cwidth = min(
                                              constraints.maxWidth,
                                              textColumnWidth);
                                          return Card(
                                            elevation: 1,
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                            surfaceTintColor:
                                                Colors.transparent,
                                            child: Center(
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                    horizontal: max(
                                                        0,
                                                        (constraints.maxWidth -
                                                                    cwidth) /
                                                                2 -
                                                            15)),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.start,
                                                  children: [
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              7.0),
                                                      child: Center(
                                                        child: CircleAvatar(
                                                          backgroundColor:
                                                              Colors
                                                                  .transparent,
                                                          radius:
                                                              answerBadgeRadius(
                                                                  context),
                                                          child: Icon(
                                                              TablerIcons.check,
                                                              color: context.green,
                                                              size: answerBadgeRadius(
                                                                      context) *
                                                                  1.1),
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: answerTextWidth(
                                                          context, cwidth),
                                                      child: getAnswerWidget(
                                                          qid, i),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                    ],
                                  ),
                                  if (globalKeyForQuestion[qid]!
                                          .currentContext !=
                                      null)
                                    Positioned(
                                      top: globalKeyForQuestion[qid]!
                                              .currentContext!
                                              .findRenderObject()!
                                              .paintBounds
                                              .height -
                                          20,
                                      right: 0,
                                      child: Container(
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black45,
                                              spreadRadius: 1,
                                              blurRadius: 5,
                                              offset: Offset(2, 2),
                                            ),
                                          ],
                                        ),
                                        child: CircleAvatar(
                                          backgroundColor: context.tint(PRIMARY, 0.9),
                                          child: IconButton(
                                            color:
                                                (GlobalData.starBox.get(qid) ??
                                                        false)
                                                    ? Colors.yellow[700]
                                                    : null,
                                            icon: Icon(
                                                (GlobalData.starBox.get(qid) ??
                                                        false)
                                                    ? TablerIcons.star_filled
                                                    : TablerIcons.star),
                                            onPressed: () {
                                              setState(() {
                                                bool questionIsStarred =
                                                    GlobalData.starBox
                                                            .get(qid) ??
                                                        false;
                                                if (questionIsStarred) {
                                                  GlobalData.instance
                                                      .unstarQuestion(qid);
                                                } else {
                                                  GlobalData.instance
                                                      .starQuestion(qid);
                                                }
                                              });
                                            },
                                          ),
                                        ),
                                      ),
                                    )
                                ],
                              )
                            ],
                        ],
                      ),
                ],
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text("Ergebnis",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                Card(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: CircleAvatar(
                            radius: 16,
                            backgroundColor: examPassed
                                ? context.tint(GREEN, 0.7)
                                : context.tint(RED, 0.7),
                            child: Icon(examPassed ? TablerIcons.check : TablerIcons.x,
                                color: examPassed ? context.green : context.red, size: 20)),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Text.rich(
                            TextSpan(
                              text: "Die Prüfung wäre somit ",
                              children: [
                                TextSpan(
                                  text: examPassed
                                      ? 'bestanden'
                                      : 'nicht bestanden',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const TextSpan(
                                  text: ".",
                                ),
                              ],
                            ),
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Text("Benötigte Zeit",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                Card(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(8.0),
                        child: CircleAvatar(
                          backgroundColor: Colors.transparent,
                          radius: 16,
                          child: Icon(TablerIcons.alarm,
                              size: 20, color: context.textColor),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Text.rich(
                            TextSpan(
                              text: "Du hast ",
                              children: [
                                TextSpan(
                                  text:
                                      "${requiredTime!.inMinutes.toString().padLeft(2, '0')}:${(requiredTime!.inSeconds % 60).toString().padLeft(2, '0')}",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                                const TextSpan(
                                  text: " benötigt.",
                                ),
                              ],
                            ),
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    for (String qid in questions) {
      cards.add(getQuestionWidget(qid));
      // cards.add(const Divider());
      for (int ti = 0; ti < 4; ti++) {
        int i = answersIndexForQuestion[qid]![ti];
        cards.add(
          LayoutBuilder(builder: (context, constraints) {
            double cwidth = min(constraints.maxWidth, textColumnWidth);
            return Card(
              elevation: 1,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              surfaceTintColor: Colors.transparent,
              child: InkWell(
                onTap: timeout
                    ? null
                    : () {
                        setState(() {
                          selectedAnswerForQuestion[qid] = i;
                        });
                      },
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: selectedAnswerForQuestion[qid] == i
                          ? PRIMARY
                          : Colors.transparent,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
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
                                    selectedAnswerForQuestion[qid] == i
                                        ? context.tint(PRIMARY, 0.7)
                                        : context.tint(PRIMARY, 0.8),
                                radius: answerBadgeRadius(context),
                                child: Text(
                                  String.fromCharCode(65 + ti),
                                  style: GoogleFonts.alegreyaSans(
                                      fontSize: answerBadgeFontSize(context),
                                      color: context.textColor,
                                      fontWeight:
                                          selectedAnswerForQuestion[qid] == i
                                              ? FontWeight.bold
                                              : FontWeight.normal),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: answerTextWidth(context, cwidth),
                            child: getAnswerWidget(qid, i),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      }
      cards.add(const Divider());
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) =>
          {if (!didPop) showPopConfirmationDialog()},
      child: Scaffold(
        backgroundColor: context.tint(PRIMARY, 0.9),
        appBar: AppBar(
          backgroundColor: PRIMARY,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: false,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Prüfungssimulation"),
              Row(
                children: [
                  IconButton(
                    onPressed: () {
                      Navigator.of(context).pushNamed('/aid');
                    },
                    icon: const Icon(TablerIcons.book),
                  ),
                  StreamBuilder(
                    stream: Stream.periodic(const Duration(milliseconds: 250)),
                    builder: (context, snapshot) {
                      Duration remainingTime =
                          examEndTime!.difference(DateTime.now());
                      if (remainingTime.isNegative) {
                        remainingTime = const Duration(seconds: 0);
                        setState(() => timeout = true);
                      }
                      return Row(
                        children: [
                          SizedBox(
                              width: 30,
                              child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(remainingTime.inMinutes
                                      .toString()
                                      .padLeft(2, '0')))),
                          const Text(':'),
                          SizedBox(
                              width: 30,
                              child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text((remainingTime.inSeconds % 60)
                                      .toString()
                                      .padLeft(2, '0')))),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          // actions: [
          //   PopupMenuButton(onSelected: (value) async {
          //     if (value == "show_aid") {
          //       Navigator.of(context).pushNamed('/aid');
          //     }
          //   }, itemBuilder: (itemBuilder) {
          //     return <PopupMenuEntry>[
          //       const PopupMenuItem<String>(
          //         value: "show_aid",
          //         child: ListTile(
          //           title: Text("Hilfsmittel"),
          //           visualDensity: VisualDensity.compact,
          //           leading: Icon(TablerIcons.book),
          //         ),
          //       ),
          //     ];
          //   })
          // ],
        ),
        body: Padding(
          padding: EdgeInsets.zero,
          child: Scrollbar(
            child: ListView(
              padding: contentPadding(context),
              children: cards,
            ),
          ),
        ),
        bottomNavigationBar: ExamBottomMenu(exam: this),
      ),
    );
  }
}

class ExamBottomMenu extends StatefulWidget {
  _ExamState exam;
  ExamBottomMenu({required this.exam, super.key});

  @override
  State<ExamBottomMenu> createState() => _ExamBottomMenuState();
}

class _ExamBottomMenuState extends State<ExamBottomMenu> {
  @override
  Widget build(BuildContext context) {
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
                      onTap: () => widget.exam.showPopConfirmationDialog(),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: BOTTOM_MENU_ITEM_PADDING),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(bottom: 8.0),
                              child: Icon(
                                TablerIcons.circle_x,
                                size: ICON_SIZE,
                              ),
                            ),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: const Text(
                                  "Prüfung\nabbrechen",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(height: LINE_HEIGHT),
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth / 3,
                    child: InkWell(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: BOTTOM_MENU_ITEM_PADDING),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8.0),
                              child: SizedBox(
                                height: ICON_SIZE,
                                child: FittedBox(
                                  child: CircularProgressIndicator(
                                    color: context.accent,
                                    backgroundColor: context.isDark
                                        ? Colors.white24
                                        : Colors.black12,
                                    value: widget.exam.selectedAnswerForQuestion
                                            .length /
                                        25,
                                  ),
                                ),
                              ),
                            ),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  "${widget.exam.selectedAnswerForQuestion.length} von 25 Fragen beantwortet",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(height: LINE_HEIGHT),
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth / 3,
                    child: InkWell(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (BuildContext context) {
                            return AlertDialog(
                              title: const Text('Prüfungbogen abgeben'),
                              content: const Text(
                                  'Möchtest du den Prüfungsbogen jetzt abgeben?'),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop(false);
                                  },
                                  child: const Text('Nein'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop(true);
                                  },
                                  child: const Text('Ja'),
                                ),
                              ],
                            );
                          },
                        ).then((result) {
                          if (result == true) {
                            setState(() {
                              widget.exam.showResults = true;
                            });
                          }
                        });
                      },
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: BOTTOM_MENU_ITEM_PADDING),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(bottom: 8.0),
                              child: Icon(
                                TablerIcons.check,
                                size: ICON_SIZE,
                              ),
                            ),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  "Prüfungsbogen abgeben",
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
