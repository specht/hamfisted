// Text einer Prüfungsfrage oder Antwort aus data/questions.json
// (erzeugt von scripts/parse.rb): Fließtext mit $...$-Formeln, \[...\] als
// abgesetzte Formel, <u>...</u> und Zeilenumbrüchen.
import 'package:flutter/material.dart';

import 'math_text.dart';

final RegExp _token =
    RegExp(r'\\\[(.+?)\\\]|\$([^$]+)\$|<u>|</u>|\n', dotAll: true);

class QuestionText extends StatelessWidget {
  final String text;
  final TextStyle style;

  /// Steht vor dem Text in derselben Zeile (z. B. die Fragennummer).
  final InlineSpan? lead;
  final TextAlign textAlign;

  const QuestionText(this.text,
      {super.key,
      required this.style,
      this.lead,
      this.textAlign = TextAlign.start});

  /// Alle Formeln in [text], z. B. für Tests.
  static Iterable<String> formulas(String text) =>
      _token.allMatches(text).map((m) => m[1] ?? m[2]).whereType<String>();

  @override
  Widget build(BuildContext context) {
    final List<Widget> blocks = [];
    List<InlineSpan> spans = [if (lead != null) lead!];
    bool underline = false;

    void addText(String s) {
      if (s.isEmpty) return;
      spans.add(TextSpan(
          text: keepNumbersWithUnits(s),
          style: underline
              ? const TextStyle(decoration: TextDecoration.underline)
              : null));
    }

    void flush() {
      if (spans.isEmpty) return;
      blocks.add(Text.rich(TextSpan(style: style, children: spans),
          textAlign: textAlign));
      spans = [];
    }

    int pos = 0;
    for (final Match m in _token.allMatches(text)) {
      addText(text.substring(pos, m.start));
      pos = m.end;
      final String t = m[0]!;
      if (m[1] != null) {
        flush();
        blocks.add(DisplayMath(m[1]!.trim(), style: style));
      } else if (m[2] != null) {
        spans.addAll(mathSpans(m[2]!, style));
      } else if (t == '<u>') {
        underline = true;
      } else if (t == '</u>') {
        underline = false;
      } else {
        addText('\n');
      }
    }
    addText(text.substring(pos).trimRight());
    flush();

    if (blocks.length == 1) return blocks.single;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: blocks,
    );
  }
}
