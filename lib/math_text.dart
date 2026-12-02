// Formeln im Fließtext: LaTeX über flutter_math_fork, an Rechenzeichen
// umbrechbar und nie breiter als der verfügbare Platz.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// Spans für eine Formel. Die Formel wird nach Relationszeichen (=, ≈, < …)
/// in Teile zerlegt, zwischen denen die Zeile umbrechen darf; ein Teil, der
/// allein zu breit ist, wird verkleinert (statt seitlich zu scrollen).
List<InlineSpan> mathSpans(String tex, TextStyle style,
    {bool display = false}) {
  final Math math = Math.tex(
    tex,
    mathStyle: display ? MathStyle.display : MathStyle.text,
    textStyle: style,
    onErrorFallback: (err) => Text(tex,
        style: style.copyWith(color: Colors.red, fontFamily: 'monospace')),
  );
  final List<String> pieces =
      math.parseError == null ? splitAtRelations(tex) : [tex];
  final List<Widget> parts = pieces.length == 1
      ? [math]
      : [
          for (final String piece in pieces)
            Math.tex(
              piece,
              mathStyle: display ? MathStyle.display : MathStyle.text,
              textStyle: style,
              onErrorFallback: (err) => Text(piece, style: style),
            ),
        ];
  // Zwischen den Teilen ein Leerzeichen: Umbruchstelle und zugleich der
  // Abstand nach dem Rechenzeichen, den die Zerlegung wegnimmt
  return [
    for (int i = 0; i < parts.length; i++) ...[
      if (i > 0) const TextSpan(text: ' '),
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: ScaleDownToWidth(child: parts[i]),
      ),
    ],
  ];
}

const Set<String> _relations = {
  'approx', 'gg', 'll', 'le', 'leq', 'ge', 'geq', 'neq', 'ne', 'equiv',
  'sim', 'simeq', 'to', 'rightarrow', 'Rightarrow', 'propto',
};

/// Zerlegt [tex] hinter jedem Relationszeichen auf oberster Ebene (nicht in
/// Klammern {…} oder \left…\right). Jedes Stück ist für sich gültiges TeX und
/// behält den Abstand vor dem Zeichen; flutter_math_forks texBreak trennt
/// auch an · und +, die am Stückende ihre Abstände verlieren.
List<String> splitAtRelations(String tex) {
  final List<String> pieces = [];
  int depth = 0, leftDepth = 0, start = 0, i = 0;
  while (i < tex.length) {
    final String c = tex[i];
    bool relation = false;
    if (c == r'\') {
      int j = i + 1;
      while (j < tex.length && RegExp(r'[A-Za-z]').hasMatch(tex[j])) {
        j++;
      }
      if (j == i + 1) j = i + 2; // \{, \, usw.
      final String name = tex.substring(i + 1, j.clamp(0, tex.length));
      if (name == 'left') leftDepth++;
      if (name == 'right') leftDepth--;
      relation = _relations.contains(name);
      i = j;
    } else {
      if (c == '{') depth++;
      if (c == '}') depth--;
      relation = c == '=' || c == '<' || c == '>';
      i++;
    }
    if (relation && depth == 0 && leftDepth == 0) {
      pieces.add(tex.substring(start, i));
      start = i;
    }
  }
  if (tex.substring(start).trim().isNotEmpty) pieces.add(tex.substring(start));
  return pieces.isEmpty ? [tex] : pieces;
}

/// Formel als eigener, zentrierter Absatz.
class DisplayMath extends StatelessWidget {
  final String tex;
  final TextStyle style;
  const DisplayMath(this.tex, {super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text.rich(
        TextSpan(children: mathSpans(tex, style, display: true)),
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// Zeigt [child] in natürlicher Größe oder, wenn es breiter als erlaubt ist,
/// gleichmäßig verkleinert. Anders als FittedBox meldet es die (skalierte)
/// Grundlinie, damit Formeln im Fließtext auf der Schriftlinie bleiben.
class ScaleDownToWidth extends SingleChildRenderObjectWidget {
  const ScaleDownToWidth({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScaleDown();
}

class _RenderScaleDown extends RenderProxyBox {
  double _scale = 1;

  static const BoxConstraints _free = BoxConstraints();

  double _scaleFor(BoxConstraints constraints, Size natural) =>
      natural.width > constraints.maxWidth && natural.width > 0
          ? max(0.01, constraints.maxWidth / natural.width)
          : 1;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    if (child == null) return constraints.smallest;
    final Size natural = child!.getDryLayout(_free);
    return constraints.constrain(natural * _scaleFor(constraints, natural));
  }

  @override
  void performLayout() {
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child!.layout(_free, parentUsesSize: true);
    _scale = _scaleFor(constraints, child!.size);
    size = constraints.constrain(child!.size * _scale);
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(double.infinity) ?? 0;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final double? b = child?.getDistanceToActualBaseline(baseline);
    return b == null ? null : b * _scale;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    if (_scale == 1) {
      context.paintChild(child!, offset);
      return;
    }
    context.pushTransform(needsCompositing, offset,
        Matrix4.diagonal3Values(_scale, _scale, 1), (context, offset) {
      context.paintChild(child!, offset);
    });
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(Matrix4.diagonal3Values(_scale, _scale, 1));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;
}
