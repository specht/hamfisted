import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_menu.dart';
import 'icons.dart';

import 'data.dart';
import 'display_settings.dart';
import 'explanation.dart';

class Starred extends StatefulWidget {
  const Starred({super.key});

  @override
  State<Starred> createState() => _StarredState();
}

class _StarredState extends State<Starred> {
  /// Fragen, deren Erklärung aufgeklappt ist
  final Set<String> _explanationOpen = {};

  /// Frage, die beim Öffnen samt Erklärung aufgeklappt ist (Routenargument)
  String? _initiallyOpen;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Object? arg = ModalRoute.of(context)?.settings.arguments;
    if (_initiallyOpen == null && arg is String) {
      _initiallyOpen = arg;
      _explanationOpen.add(arg);
    }
  }

  Future<void> showMyDialog(BuildContext context) async {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Gemerkte Fragen löschen'),
          content: const SingleChildScrollView(
            child: ListBody(
              children: <Widget>[
                Text('Möchtest du deine gemerkten Fragen löschen?'),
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
                await GlobalData.starBox.clear();
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> cards = [];
    cards.add(Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Text(
        'Tippe auf eine Frage, um die Antworten und die Erklärung zu sehen.',
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: context.mutedText),
      ),
    ));
    List<dynamic> sortedKeys = GlobalData.starBox.keys.toList();
    sortedKeys.sort((a, b) {
      const order = ['N', 'E', 'A', 'B', 'V'];
      int indexA = order.indexOf(a[5]);
      int indexB = order.indexOf(b[5]);
      if (indexA == indexB) {
        return a.compareTo(b);
      }
      return indexA.compareTo(indexB);
    });
    List<String> lastHidList = [];
    for (String qid in sortedKeys) {
      List<String> hidList = [];
      String p = GlobalData.questions!['hid_for_question'][qid];
      while (p != '') {
        hidList.add(p);
        p = GlobalData.questions!['parents'][p] ?? '';
      }
      hidList = hidList.reversed.toList();
      String hid = hidList.join(' / ');

      // Prüfungsteil kurz, dann das Kapitel
      const Map<String, String> tr = {
        'TN': 'Technik N',
        'TE': 'Technik E',
        'TA': 'Technik A',
        '1': 'Betrieb',
        '2': 'Vorschriften',
      };
      for (int i = 2; i < hidList.length; i++) {
        if (hidList[i] != (i < lastHidList.length ? lastHidList[i] : '')) {
          String s = GlobalData.questions!['headings'][hidList[i]];
          if (i == 2) {
            s = "${tr[hidList[i].split('/')[1]]}: ${s}";
          }
          cards.add(Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              s,
              style: TextStyle(
                  fontSize: 16,
                  color: context.textColor,
                  fontWeight: i == 2 ? FontWeight.bold : FontWeight.normal),
            ),
          ));
        }
      }
      lastHidList = hidList;

      String qidDisplay = qid;
      if (qidDisplay.endsWith('E') || qidDisplay.endsWith('A')) {
        qidDisplay = qidDisplay.substring(0, qidDisplay.length - 1);
      }
      qidDisplay = qidDisplay.replaceFirst('2024_', '');
      List<Widget> columnChildren = [];
      for (int i = 0; i < 4; i++) {
        columnChildren.add(
          LayoutBuilder(builder: (context, constraints) {
            double cwidth = min(constraints.maxWidth, textColumnWidth);
            return Card(
              elevation: 1,
              // die richtige Antwort wie auf der Seite einer Frage umrandet
              shape: RoundedRectangleBorder(
                  side: i == 0
                      ? BorderSide(color: context.tint(GREEN, 0.5))
                      : BorderSide.none,
                  borderRadius: BorderRadius.circular(8)),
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
                            child: i == 0
                                ? Padding(
                                    padding: const EdgeInsets.all(1.5),
                                    child: answerMark(context, correct: true),
                                  )
                                : Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.transparent,
                                          width: 1.5),
                                    ),
                                    child: CircleAvatar(
                                      backgroundColor:
                                          context.tint(PRIMARY, 0.8),
                                      radius: answerBadgeRadius(context),
                                      child: Text(
                                        String.fromCharCode(65 + i),
                                        style: GoogleFonts.alegreyaSans(
                                            fontSize:
                                                answerBadgeFontSize(context),
                                            color: context.textColor,
                                            fontWeight: FontWeight.normal),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        SizedBox(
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
      if (explanationFor(qid) != null) {
        columnChildren.add(Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: textColumnWidth),
              child: ExplanationCard(
                qid: qid,
                answered: GlobalData.instance.answeredCorrectlyBefore(qid),
                expanded: _explanationOpen.contains(qid),
                onExpansionChanged: (v) => setState(() => v
                    ? _explanationOpen.add(qid)
                    : _explanationOpen.remove(qid)),
              ),
            ),
          ),
        ));
      }
      Widget widget = ExpansionTile(
        initiallyExpanded: qid == _initiallyOpen,
        shape: const Border(),
        title: getQuestionWidget(qid),
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        collapsedShape: Border(),
        dense: true,
        showTrailingIcon: false,
        children: columnChildren,
      );
      cards.add(
        Dismissible(
          key: Key(qid),
          direction: DismissDirection.startToEnd,
          dismissThresholds: const {DismissDirection.startToEnd: 0.7},
          background: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.all(8.0),
              child: Icon(AppIcons.trash, color: context.faint),
            ),
          ),
          onDismissed: (direction) {
            GlobalData.instance.unstarQuestion(qid);
            setState(() {
              if (GlobalData.starBox.keys.length == 0) {
                Navigator.of(context).pop();
              }
            });
          },
          child: widget,
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        actions: [
          PopupMenuButton(
              icon: const Icon(AppIcons.dots_vertical),onSelected: (value) async {
            if (handleCommonMenuEntry(context, value)) return;
            if (value == 'clear_all_stars') {
              await showMyDialog(context);
              if (GlobalData.starBox.keys.length == 0) {
                Navigator.of(context).pop();
              }
            }
          }, itemBuilder: (itemBuilder) {
            return <PopupMenuEntry<String>>[
              ...referenceMenuItems(),
              const PopupMenuDivider(),
              displaySettingsMenuItem,
              const PopupMenuDivider(),
              menuEntry('clear_all_stars', AppIcons.trash,
                  'Alle gemerkten Fragen löschen'),
            ];
          })
        ],
        title: const Text("Gemerkte Fragen"),
      ),
      body: ListView(
        padding: contentPadding(context, safeBottom: true),
        children: cards,
      ),
    );
  }
}
