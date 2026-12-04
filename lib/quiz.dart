import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_menu.dart';
import 'icons.dart';

import 'data.dart';
import 'my_votes.dart';
import 'display_settings.dart';
import 'explanation.dart';
import 'screenshot_mode.dart';
import 'srs.dart';

class Quiz extends StatefulWidget {
  const Quiz({super.key});

  @override
  State<Quiz> createState() => _QuizState();
}

/// Eine schon gestellte Frage, so wie sie verlassen wurde: zum Zurückblättern.
class _PastQuestion {
  final String qid;
  final List<int> answerIndex;
  final List<Color> answerColor;
  final bool foundCorrect;
  bool explanationExpanded;
  _PastQuestion(this.qid, this.answerIndex, this.answerColor, this.foundCorrect,
      this.explanationExpanded);
}

class _QuizState extends State<Quiz> with TickerProviderStateMixin {
  String? hid;
  String? qid;
  bool unsure = false;
  List<Color> answerColor = [];
  List<int> answerIndex = [];
  bool guessedWrong = false;
  bool foundCorrect = false;
  bool animationPhase1 = false;
  bool animationPhase2 = false;
  bool animationPhase3 = false;
  bool solvedAll = false;
  // Kapitel beim Öffnen schon geschafft? Dann keine Glückwünsche, wenn es
  // geschafft bleibt; sonst einmal, sobald es geschafft ist.
  bool? _solvedAtStart;
  bool _congratulated = false;
  bool explanationExpanded = false;
  bool _screenshotDone = false;
  // zuletzt gezeigte Fragen, damit eine Frage nicht sofort wiederkommt
  final List<String> recentQuestions = [];

  /// In diesem Quiz beantwortete Fragen: nur deren Lernschritte haben Vorrang
  final Set<String> sessionQuestions = {};
  // schon gestellte Fragen, neueste zuerst; Seite 0 ist die aktuelle Frage,
  // nach rechts wischen blättert zurück
  final List<_PastQuestion> history = [];
  static const int maxHistory = 30;
  final PageController _pageController = PageController();
  int _page = 0;
  final GlobalKey _explanationKey = GlobalKey();
  // Erklärung vor dem Antworten geöffnet: zählt nicht als gewusst
  bool peeked = false;
  bool emptyChapter = false;
  Timer? _timer;
  final ScrollController _listController = ScrollController();
  // double overallProgress = 0.0;
  // double? overallProgressFirst;

  late final AnimationController _animationController = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationController2 = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  late final AnimationController _animationController3 = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );

  // late final PlatformWebViewControllerCreationParams params;
  // late final WebViewController wvController;

  @override
  void initState() {
    super.initState();
//     if (WebViewPlatform.instance is WebKitWebViewPlatform) {
//       params = WebKitWebViewControllerCreationParams(
//         allowsInlineMediaPlayback: true,
//         mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
//       );
//     } else {
//       params = const PlatformWebViewControllerCreationParams();
//     }

//     wvController = WebViewController.fromPlatformCreationParams(params);
//     wvController
//       ..setJavaScriptMode(JavaScriptMode.unrestricted)
//       ..setBackgroundColor(const Color(0x00000000))
//       ..setNavigationDelegate(
//         NavigationDelegate(
//           onProgress: (int progress) {
//             debugPrint('WebView is loading (progress : $progress%)');
//           },
//           onPageStarted: (String url) {
//             debugPrint('Page started loading: $url');
//           },
//           onPageFinished: (String url) {
//             debugPrint('Page finished loading: $url');
//           },
//           onWebResourceError: (WebResourceError error) {
//             debugPrint('''
// Page resource error:
//   code: ${error.errorCode}
//   description: ${error.description}
//   errorType: ${error.errorType}
//   isForMainFrame: ${error.isForMainFrame}
//           ''');
//           },
//           onNavigationRequest: (NavigationRequest request) {
//             if (request.url.startsWith('https://www.youtube.com/')) {
//               debugPrint('blocking navigation to ${request.url}');
//               return NavigationDecision.prevent;
//             }
//             debugPrint('allowing navigation to ${request.url}');
//             return NavigationDecision.navigate;
//           },
//           onUrlChange: (UrlChange change) {
//             debugPrint('url change to ${change.url}');
//           },
//         ),
//       )
//       ..addJavaScriptChannel(
//         'Toaster',
//         onMessageReceived: (JavaScriptMessage message) {
//           ScaffoldMessenger.of(context).showSnackBar(
//             SnackBar(content: Text(message.message)),
//           );
//         },
//       );

//     // #docregion platform_features
//     if (wvController.platform is AndroidWebViewController) {
//       AndroidWebViewController.enableDebugging(true);
//       (wvController.platform as AndroidWebViewController)
//           .setMediaPlaybackRequiresUserGesture(false);
//     }
//     wvController.loadHtmlString('hello');
  }

  @override
  void dispose() {
    _animationController.dispose();
    _animationController2.dispose();
    _animationController3.dispose();
    _listController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  /// Gerade das letzte Stück des Kapitels geschafft: fragen, ob es zurück
  /// zur Übersicht gehen soll, statt einfach weitere Fragen zu stellen.
  Future<void> _showChapterDone(int count) async {
    if (!mounted) return;
    final bool? back = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(AppIcons.rosette_discount_check,
            color: context.green, size: 48),
        title: const Text('Geschafft!'),
        content: Text(count == 1
            ? 'Du kannst die Frage gerade. Wenn du später wieder übst, '
                'kommt sie dran, bevor du sie vergisst.'
            : 'Du kannst gerade alle $count Fragen. Wenn du später wieder '
                'übst, kommen sie dran, bevor du sie vergisst.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Weiter üben'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Zur Übersicht'),
          ),
        ],
      ),
    );
    if (back == true && mounted) Navigator.of(context).pop();
  }

  void pickTask() {
    if (qid != null && answerIndex.isNotEmpty) {
      history.insert(
          0,
          _PastQuestion(qid!, List.of(answerIndex), List.of(answerColor),
              foundCorrect, explanationExpanded));
      if (history.length > maxHistory) history.removeLast();
    }
    guessedWrong = false;
    foundCorrect = false;
    unsure = false;
    peeked = false;
    explanationExpanded = false;
    // get all questions for this heading
    List<String> candidates = [];
    for (String x in (GlobalData.questions!['questions_for_hid'][hid] ?? [])) {
      candidates.add(x);
    }
    if (candidates.isEmpty) {
      // Kapitel ohne Fragen: nicht abstürzen, build() zeigt einen Hinweis
      emptyChapter = true;
      return;
    }

    final int now = timestamp();
    final Map<String, SrsCard> cards = {
      for (final q in candidates) q: GlobalData.instance.getCard(q)
    };
    solvedAll = candidates.every((q) =>
        recallSlot(GlobalData.scheduler.retrievability(cards[q]!, now)) == 0);
    if (_solvedAtStart == null) {
      _solvedAtStart = solvedAll;
    } else if (solvedAll && !_solvedAtStart! && !_congratulated) {
      _congratulated = true;
      final int count = candidates.length;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _showChapterDone(count));
    }
    final String? shot = _screenshotDone ? null : screenshotQid;
    _screenshotDone = true;
    final String next = shot ??
        pickNextQuestion(
          candidates,
          (q) => cards[q]!,
          GlobalData.scheduler,
          now,
          Random(),
          recent: recentQuestions,
          session: sessionQuestions,
        );
    recentQuestions.add(next);
    if (recentQuestions.length > 20) recentQuestions.removeAt(0);
    setState(() {
      qid = next;
      // if (kDebugMode) qid = "2024_AA112";
      // if (kDebugMode) qid = "2024_NA203";
      answerColor = [
        Colors.transparent,
        Colors.transparent,
        Colors.transparent,
        Colors.transparent
      ];
      answerIndex = [0, 1, 2, 3];
      answerIndex.shuffle(shot != null ? Random(shot.hashCode) : null);
    });
    if (shot != null && screenshotReveal) _revealForScreenshot();
  }

  /// Bildschirmfotos: richtige Antwort und Erklärung zeigen, auf Wunsch
  /// die Erklärung oben an den Bildschirm scrollen.
  void _revealForScreenshot() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        // „unsicher“: Die richtige Antwort bleibt stehen, statt dass gleich
        // die nächste Frage kommt.
        unsure = true;
        tapAnswer(0);
        explanationExpanded = true;
      });
      if (!screenshotScrollToExplanation) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final RenderObject? box =
            _explanationKey.currentContext?.findRenderObject();
        if (box == null || !_listController.hasClients) return;
        final double top =
            RenderAbstractViewport.of(box).getOffsetToReveal(box, 0.0).offset;
        _listController.jumpTo(
            (top - 8).clamp(0.0, _listController.position.maxScrollExtent));
      });
    });
  }

  /// Nur scrollen, wenn die Erklärung unten aus dem Bild ist: dann so weit,
  /// dass ihr Anfang sichtbar wird.
  void scrollToExplanation() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? ctx = _explanationKey.currentContext;
      if (ctx == null || !_listController.hasClients) return;
      final RenderObject? box = ctx.findRenderObject();
      if (box == null) return;
      final viewport = RenderAbstractViewport.of(box);
      final double top = viewport.getOffsetToReveal(box, 0.0).offset;
      final ScrollPosition pos = _listController.position;
      final double visibleTop = top - pos.pixels;
      if (visibleTop < pos.viewportDimension - 160) return;
      _listController.animateTo(
        (top - pos.viewportDimension * 0.5)
            .clamp(pos.minScrollExtent, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  void launchAnimation({bool quick = false}) {
    _animationController.reset();
    _animationController2.reset();
    _animationController3.reset();
    if (quick) {
      animationPhase1 = true;
      animationPhase2 = true;
      _animationController.animateTo(1.0, curve: Curves.easeInOutCubic);
      _animationController2
          .animateTo(1.0, curve: Curves.easeInOutCubic)
          .then((value) {
        animationPhase3 = true;
        setState(() {
          pickTask();
        });
        _animationController3
            .animateTo(1.0, curve: Curves.easeInOutCubic)
            .then((value) {
          setState(() {
            animationPhase1 = false;
            animationPhase2 = false;
            animationPhase3 = false;
            _animationController.reset();
            _animationController2.reset();
            _animationController3.reset();
          });
        });
      });
    } else {
      animationPhase1 = true;
      _animationController
          .animateTo(1.0, curve: Curves.easeInOutCubic)
          .then((value) {
        animationPhase1 = false;
        animationPhase2 = true;
        _animationController2
            .animateTo(1.0, curve: Curves.easeInOutCubic)
            .then((value) {
          animationPhase3 = true;
          setState(() {
            pickTask();
          });
          _animationController3
              .animateTo(1.0, curve: Curves.easeInOutCubic)
              .then((value) {
            setState(() {
              animationPhase1 = false;
              animationPhase2 = false;
              animationPhase3 = false;
              _animationController.reset();
              _animationController2.reset();
              _animationController3.reset();
            });
          });
        });
      });
    }
  }

  void tapAnswer(int i) {
    if (animationPhase1 || animationPhase2 || animationPhase3) {
      return;
    }
    if (unsure && foundCorrect && answerColor[i] != Colors.transparent) {
      launchAnimation();
      return;
    }
    if (i == 0) {
      // answer is correct
      foundCorrect = true;
      answerColor[i] = GREEN;
      sessionQuestions.add(qid!);
      if (!guessedWrong) {
        // Falsche Versuche wurden schon als „again“ verbucht.
        GlobalData.instance.reviewQuestion(
            qid!,
            ratingForAnswer(
              correct: true,
              unsure: unsure,
              peeked: peeked,
              card: GlobalData.instance.getCard(qid!),
            ));
      }
      if (!unsure) {
        launchAnimation();
      }
    } else {
      // answer is wrong
      answerColor[i] = RED;
      // nur der erste Fehlversuch zählt; nach dem Aufdecken nichts mehr
      if (!guessedWrong && !foundCorrect) {
        sessionQuestions.add(qid!);
        GlobalData.instance.questionAnsweredWrong(qid!);
      }
      guessedWrong = true;
      unsure = true;
      solvedAll = false;
    }
  }

  /// Eine Antwort als Karte; [color] ist transparent, GREEN oder RED.
  Widget _answerCard(
      {required BoxConstraints constraints,
      required String qid,
      required int ti,
      required int i,
      required Color color,
      VoidCallback? onTap,
      GestureTapDownCallback? onTapDown,
      VoidCallback? onTapCancel}) {
    final double cwidth = min(constraints.maxWidth, textColumnWidth);
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTapCancel: onTapCancel,
        onTapDown: onTapDown,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: color == Colors.transparent
                  ? Colors.transparent
                  : context.tint(color, 0.5),
              width: 1.5,
            ),
            // wie die Karte, sonst stehen die Ecken des Rands ab
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(
                  horizontal: max(0, (constraints.maxWidth - cwidth) / 2 - 15)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(7.0),
                    child: Center(
                      child: color == GREEN || color == RED
                          ? Padding(
                              // gleich groß wie der Kreis mit Rand
                              padding: const EdgeInsets.all(1.5),
                              child:
                                  answerMark(context, correct: color == GREEN),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: context.tint(color, 0.5),
                                  width: 1.5,
                                ),
                              ),
                              child: CircleAvatar(
                                backgroundColor: color == Colors.transparent
                                    ? context.tint(PRIMARY, 0.9)
                                    : context.tint(color, 0.7),
                                radius: answerBadgeRadius(context),
                                child: Text(
                                  String.fromCharCode(65 + ti),
                                  style: GoogleFonts.alegreyaSans(
                                      fontSize: answerBadgeFontSize(context),
                                      color: context.textColor,
                                      fontWeight: FontWeight.normal),
                                ),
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
  }

  @override
  Widget build(BuildContext context) {
    if (hid == null) {
      // get current heading
      if (ModalRoute.of(context) != null) {
        hid =
            (ModalRoute.of(context)!.settings.arguments ?? ROOT_HID).toString();
      }
    }
    if (qid == null && !emptyChapter) {
      pickTask();
    }
    if (emptyChapter) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: PRIMARY,
          foregroundColor: Colors.white,
          title: Text(shortHeading(hid!)),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('In diesem Abschnitt gibt es keine Fragen.',
                textAlign: TextAlign.center),
          ),
        ),
      );
    }

    // qid = '2024_AF420';

    List<Widget> cards = [];

    cards.add(
      // bündig mit der Fragekarte (Rand 4) und mit Luft zur Titelleiste,
      // wie die Balken in den Karten der Übersicht
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: ProgressBarForHid(hid: hid!),
      ),
    );

    cards.add(getQuestionWidget(qid!));

    if (kDebugMode) {
      cards.add(Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: Text(
            "${GlobalData.instance.getCard(qid!)}, R: ${(GlobalData.instance.getRecallProbabilityForQuestion(qid!) * 100).round()}%",
            textAlign: TextAlign.center),
      ));
      // cards.add(const Divider());
    }
    cards.add(const Divider());

    for (int ti = 0; ti < 4; ti++) {
      int i = answerIndex[ti];
      cards.add(
        AnimatedBuilder(
            animation: Listenable.merge([
              _animationController,
              _animationController2,
              _animationController3
            ]),
            builder: (context, child) {
              return LayoutBuilder(builder: (context, constraints) {
                Offset offset = Offset.zero;
                if (animationPhase1) {
                  if (i != 0) {
                    offset = Offset(-1 * _animationController.value, 0);
                  }
                }
                if (animationPhase2) {
                  if (i != 0 && !animationPhase1) {
                    offset = const Offset(-1, 0);
                  } else {
                    offset = Offset(-_animationController2.value, 0);
                  }
                }
                if (animationPhase3) {
                  offset = Offset(1.0 - _animationController3.value, 0);
                }
                return Transform.translate(
                  offset: offset * constraints.maxWidth,
                  child: _answerCard(
                    constraints: constraints,
                    qid: qid!,
                    ti: ti,
                    i: i,
                    color: answerColor[i],
                    onTapCancel: () => _timer?.cancel(),
                    onTapDown: (_) {
                      _timer = Timer(const Duration(milliseconds: 1500), () {
                        setState(() {
                          unsure = true;
                          tapAnswer(i);
                        });
                      });
                    },
                    onTap: () {
                      _timer?.cancel();
                      setState(() {
                        tapAnswer(i);
                      });
                    },
                  ),
                );
              });
            }),
      );
    }

    bool animating = animationPhase1 || animationPhase2 || animationPhase3;
    if (!animating &&
        explanationFor(qid!) != null &&
        (foundCorrect || explanationExpanded)) {
      cards.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: textColumnWidth),
            child: ExplanationCard(
              key: _explanationKey,
              qid: qid!,
              answered: foundCorrect,
              expanded: explanationExpanded,
              onExpansionChanged: (value) {
                setState(() => explanationExpanded = value);
              },
            ),
          ),
        ),
      ));
    }

    Switch unsureSwitch = Switch(
      value: unsure,
      // Unsicher sein gehört zum Lernen: Bernstein statt Fehler-Rot
      activeThumbColor: UNSURE_COLOR,
      onChanged: (value) {
        if (!unsure) {
          setState(() => unsure = value);
        }
      },
    );

    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        title: Text(shortHeading(hid!)),
        actions: [
          PopupMenuButton(
              icon: const Icon(AppIcons.dots_vertical),
              onSelected: (value) async {
                handleCommonMenuEntry(context, value);
              },
              itemBuilder: (itemBuilder) {
                return <PopupMenuEntry<String>>[
                  ...referenceMenuItems(),
                  const PopupMenuDivider(),
                  if (hasMyVotes) myVotesMenuItem,
                  displaySettingsMenuItem,
                ];
              })
        ],
      ),
      body: Padding(
        padding: EdgeInsets.zero,
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              // ältere Fragen liegen links: nach rechts wischen = zurück
              reverse: true,
              physics: animating
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: history.length + 1,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, page) => page == 0
                  ? ListView(
                      padding: contentPadding(context),
                      controller: _listController,
                      children: cards,
                    )
                  : _pastPage(context, page),
            ),
            if (solvedAll && _page == 0)
              Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10, right: 10),
                  child: ElevatedButton.icon(
                    style: ButtonStyle(
                      surfaceTintColor:
                          WidgetStateProperty.all(Colors.transparent),
                      padding: WidgetStateProperty.all(
                        const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 16),
                      ),
                      elevation: WidgetStateProperty.all(4),
                      shape: WidgetStateProperty.all(
                        RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(AppIcons.check),
                    label: const Text(
                      "Alle Fragen beantwortet!",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _page > 0 && _page <= history.length
          ? _pastBottomMenu(history[_page - 1])
          : QuizBottomMenu(
              qid: qid!,
              answered: foundCorrect,
              feelingUnsureWidget: unsureSwitch,
              onFeelingUnsure: () {
                unsureSwitch.onChanged!(true);
                unsure = true;
              },
              onHelp: explanationFor(qid!) == null
                  ? null
                  : () {
                      // Wer die Erklärung vor dem Antworten öffnet, bekommt die
                      // Frage nicht als gewusst angerechnet.
                      setState(() {
                        unsure = true;
                        if (!foundCorrect && !guessedWrong) peeked = true;
                        explanationExpanded = true;
                      });
                      scrollToExplanation();
                    },
              onStar: () {
                setState(() {
                  bool questionIsStarred = GlobalData.starBox.get(qid) ?? false;
                  if (questionIsStarred)
                    GlobalData.instance.unstarQuestion(qid!);
                  else
                    GlobalData.instance.starQuestion(qid!);
                });
              },
              onSkip: () {
                // Beantwortet: wie Tippen auf eine farbige Antwort
                foundCorrect ? launchAnimation() : launchAnimation(quick: true);
              },
            ),
    );
  }

  void _toCurrentQuestion() => _pageController.animateToPage(0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOutCubic);

  QuizBottomMenu _pastBottomMenu(_PastQuestion past) => QuizBottomMenu(
        qid: past.qid,
        feelingUnsureWidget: const Switch(value: false, onChanged: null),
        onHelp: explanationFor(past.qid) == null
            ? null
            : () => setState(() => past.explanationExpanded = true),
        onStar: () {
          setState(() {
            if (GlobalData.starBox.get(past.qid) ?? false) {
              GlobalData.instance.unstarQuestion(past.qid);
            } else {
              GlobalData.instance.starQuestion(past.qid);
            }
          });
        },
      );

  /// Eine schon gestellte Frage zum Nachlesen: Antworten wie verlassen, die
  /// richtige immer markiert, nichts antippbar und nichts zählt.
  Widget _pastPage(BuildContext context, int page) {
    final _PastQuestion past = history[page - 1];
    final TextTheme theme = Theme.of(context).textTheme;
    final List<Widget> children = [
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: textColumnWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 0, 0),
            child: Row(children: [
              Icon(AppIcons.history, size: 20, color: context.faint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  (page == 1 ? 'Vorherige Frage' : 'Vor $page Fragen') +
                      (past.foundCorrect ? '' : ' · übersprungen'),
                  style: theme.bodyMedium?.copyWith(color: context.faint),
                ),
              ),
              TextButton.icon(
                onPressed: _toCurrentQuestion,
                iconAlignment: IconAlignment.end,
                icon: const Icon(AppIcons.chevron_right),
                label: const Text('Zur aktuellen'),
              ),
            ]),
          ),
        ),
      ),
      getQuestionWidget(past.qid),
      const Divider(),
    ];
    for (int ti = 0; ti < 4; ti++) {
      final int i = past.answerIndex[ti];
      children.add(LayoutBuilder(
        builder: (context, constraints) => _answerCard(
          constraints: constraints,
          qid: past.qid,
          ti: ti,
          i: i,
          color: i == 0 ? GREEN : past.answerColor[i],
        ),
      ));
    }
    if (explanationFor(past.qid) != null) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: textColumnWidth),
            child: ExplanationCard(
              qid: past.qid,
              answered: past.foundCorrect,
              expanded: past.explanationExpanded,
              onExpansionChanged: (value) =>
                  setState(() => past.explanationExpanded = value),
            ),
          ),
        ),
      ));
    }
    return ListView(
      key: PageStorageKey(past),
      padding: contentPadding(context),
      children: children,
    );
  }
}

class QuizBottomMenu extends StatefulWidget {
  final Function? onFeelingUnsure;
  final Widget feelingUnsureWidget;
  final Function? onHelp;
  final Function? onStar;
  final Function? onSkip;
  final String qid;

  /// Frage ist beantwortet: Aus „Frage überspringen“ wird „Nächste Frage“,
  /// hervorgehoben, damit klar ist, wie es weitergeht.
  final bool answered;

  const QuizBottomMenu(
      {super.key,
      required this.qid,
      required this.feelingUnsureWidget,
      this.answered = false,
      this.onFeelingUnsure,
      this.onSkip,
      this.onHelp,
      this.onStar});

  @override
  State<QuizBottomMenu> createState() => _QuizBottomMenuState();
}

class _QuizBottomMenuState extends State<QuizBottomMenu> {
  Widget _item(
      {required double width,
      required Function? onTap,
      required Widget icon,
      required String label,
      bool highlight = false}) {
    final bool enabled = onTap != null;
    // Hervorgehoben: getönte Fläche, 4 px eingerückt; der Inhalt rückt
    // dafür innen um 4 px zusammen, damit die Leiste nicht höher wird
    const double inset = 4;
    final Widget content = Opacity(
      opacity: enabled ? 1.0 : 0.35,
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: highlight ? 0 : 4,
            vertical: BOTTOM_MENU_ITEM_PADDING - (highlight ? inset : 0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: SizedBox(height: ICON_SIZE, child: icon),
            ),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    height: LINE_HEIGHT,
                    color: highlight ? context.accent : null,
                    fontWeight: highlight ? FontWeight.bold : null,
                  ),
                )),
          ],
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: highlight
          // getönte Fläche hinter dem nächsten Schritt
          ? Padding(
              padding: const EdgeInsets.all(inset),
              child: Material(
                color: context.tint(PRIMARY, 0.85),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: enabled ? () => onTap() : null,
                  child: content,
                ),
              ),
            )
          : InkWell(
              onTap: enabled ? () => onTap() : null,
              child: content,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool questionIsStarred = GlobalData.starBox.get(widget.qid) ?? false;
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
              final double w = constraints.maxWidth / 4;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                // Symbole oben auf einer Linie, auch bei unterschiedlich langen
                // Beschriftungen
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _item(
                    width: w,
                    onTap: widget.onFeelingUnsure,
                    icon: FittedBox(child: widget.feelingUnsureWidget),
                    label: "Ich bin mir\nunsicher",
                  ),
                  _item(
                    width: w,
                    onTap: widget.onStar,
                    icon: Icon(
                      questionIsStarred ? AppIcons.star_filled : AppIcons.star,
                      color: questionIsStarred ? Colors.yellow[700] : null,
                      size: ICON_SIZE,
                    ),
                    label: "Für später\nmerken",
                  ),
                  _item(
                    width: w,
                    onTap: widget.onHelp,
                    icon: const Icon(AppIcons.bulb, size: ICON_SIZE),
                    label: "Erklärung\nanzeigen",
                  ),
                  _item(
                    width: w,
                    onTap: widget.onSkip,
                    icon: widget.answered
                        ? Icon(AppIcons.arrow_right,
                            size: ICON_SIZE, color: context.accent)
                        : const Icon(AppIcons.player_skip_forward,
                            size: ICON_SIZE),
                    label: widget.answered
                        ? "Nächste\nFrage"
                        : "Frage\nüberspringen",
                    highlight: widget.answered,
                  ),
                ],
              );
            }),
          ),
        ));
  }
}
