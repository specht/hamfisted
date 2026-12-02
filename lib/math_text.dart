// Formeln im Fließtext: LaTeX über flutter_math_fork, an Rechenzeichen
// umbrechbar und nie breiter als der verfügbare Platz.
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// Spans für eine Formel. Die Formel wird nach Relationszeichen (=, ≈, < …)
/// in Teile zerlegt, zwischen denen die Zeile umbrechen darf; ein Teil, der
/// allein zu breit ist, wird verkleinert (statt seitlich zu scrollen).
List<InlineSpan> mathSpans(String tex, TextStyle style,
    {bool display = false}) {
  tex = uprightUnitPrefixes(tex);
  // Brüche im Fließtext in voller Größe, sonst auf dem Handy kaum lesbar
  if (!display) tex = tex.replaceAll(r'\frac{', r'\dfrac{');
  // Als WidgetSpan skaliert Flutter die Formel schon mit der Schriftgröße
  // des Systems; flutter_math darf das nicht ein zweites Mal tun.
  final Math math = Math.tex(
    tex,
    mathStyle: display ? MathStyle.display : MathStyle.text,
    textStyle: style,
    textScaleFactor: 1,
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
              textScaleFactor: 1,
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
        child: InlineBaselineFix(
            style: style, child: ScaleDownToWidth(child: parts[i])),
      ),
    ],
  ];
}

// Einheiten hinter Zahlen, auch mit Vorsatz (kHz, μF, kOhm …)
final RegExp _numberUnit = RegExp(
    r'(\d) (?=(?:[pnμµmkMG]?(?:Hz|Ohm|Ω|W|Wh|V|A|Ah|F|H|J|s|m|m²|dB[imdW]?|'
    r'Bit|Baud)|%|°|ppm|UTC|MESZ|MEZ)(?![A-Za-zÄÖÜäöüß]))');

/// Zahl und Einheit bleiben in einer Zeile („3,2 mA“ nie getrennt): das
/// Leerzeichen dazwischen wird geschützt. Nur für Text außerhalb von Formeln.
String keepNumbersWithUnits(String text) =>
    text.replaceAllMapped(_numberUnit, (m) => '${m[1]}\u00a0');

final RegExp _markdownMath = RegExp(r'\$\$.+?\$\$|\$.+?\$', dotAll: true);

/// Wie [keepNumbersWithUnits], aber für Markdown: Formeln bleiben unberührt.
String keepNumbersWithUnitsOutsideMath(String markdown) {
  final StringBuffer b = StringBuffer();
  int pos = 0;
  for (final Match m in _markdownMath.allMatches(markdown)) {
    b.write(keepNumbersWithUnits(markdown.substring(pos, m.start)));
    b.write(m[0]);
    pos = m.end;
  }
  b.write(keepNumbersWithUnits(markdown.substring(pos)));
  return b.toString();
}

final RegExp _muBeforeUnit = RegExp(r'\\mu\s*\\(?:text|mathrm)\{');

/// Vorsatz µ vor einer Einheit aufrecht wie im Fließtext: TeX setzt \mu
/// kursiv, weil es griechische Kleinbuchstaben für Variablen hält.
String uprightUnitPrefixes(String tex) =>
    tex.replaceAll(_muBeforeUnit, '\\text{\u00b5');

const Set<String> _relations = {
  'approx',
  'gg',
  'll',
  'le',
  'leq',
  'ge',
  'geq',
  'neq',
  'ne',
  'equiv',
  'sim',
  'simeq',
  'to',
  'rightarrow',
  'Rightarrow',
  'propto',
};

/// Lage der Relationszeichen auf oberster Ebene (nicht in Klammern {…} oder
/// \left…\right) als (Anfang, Ende).
List<(int, int)> _relationSpans(String tex) {
  final List<(int, int)> spans = [];
  int depth = 0, leftDepth = 0, i = 0;
  while (i < tex.length) {
    final int start = i;
    final String c = tex[i];
    bool relation = false;
    if (c == r'\') {
      int j = i + 1;
      while (j < tex.length && RegExp(r'[A-Za-z]').hasMatch(tex[j])) {
        j++;
      }
      if (j == i + 1) j = i + 2; // \{, \, usw.
      if (j > tex.length) j = tex.length;
      final String name = tex.substring(i + 1, j);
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
    if (relation && depth == 0 && leftDepth == 0) spans.add((start, i));
  }
  return spans;
}

/// Zerlegt [tex] hinter jedem Relationszeichen auf oberster Ebene. Jedes
/// Stück ist für sich gültiges TeX und behält den Abstand vor dem Zeichen;
/// flutter_math_forks texBreak trennt auch an · und +, die am Stückende ihre
/// Abstände verlieren.
List<String> splitAtRelations(String tex) {
  final List<String> pieces = [];
  int start = 0;
  for (final (_, end) in _relationSpans(tex)) {
    pieces.add(tex.substring(start, end));
    start = end;
  }
  if (tex.substring(start).trim().isNotEmpty) pieces.add(tex.substring(start));
  return pieces.isEmpty ? [tex] : pieces;
}

/// Dieselbe Formel als Umformungskette: jedes weitere Relationszeichen in
/// einer neuen Zeile, alle untereinander ausgerichtet. Null bei weniger als
/// zwei Relationszeichen.
String? alignedTex(String tex) {
  final List<(int, int)> rel = _relationSpans(tex);
  if (rel.length < 2) return null;
  final StringBuffer b = StringBuffer(r'\begin{aligned}');
  b.write(tex.substring(0, rel.first.$1).trim());
  for (int i = 0; i < rel.length; i++) {
    final int end = i + 1 < rel.length ? rel[i + 1].$1 : tex.length;
    b.write(i > 0 ? r' \\ &' : ' &');
    b.write(tex.substring(rel[i].$1, end).trim());
  }
  b.write(r'\end{aligned}');
  return b.toString();
}

/// Formel als eigener, zentrierter Absatz: in einer Zeile, wenn sie passt,
/// sonst als Umformungskette mit untereinanderstehenden Gleichheitszeichen;
/// was dann noch zu breit ist, wird verkleinert.
class DisplayMath extends StatelessWidget {
  final String tex;
  final TextStyle style;
  const DisplayMath(this.tex, {super.key, required this.style});

  Widget _math(String t) => Math.tex(
        t,
        mathStyle: MathStyle.display,
        textStyle: style,
        onErrorFallback: (err) => Text(t,
            style: style.copyWith(color: Colors.red, fontFamily: 'monospace')),
      );

  @override
  Widget build(BuildContext context) {
    final String tex = uprightUnitPrefixes(this.tex);
    final String? aligned = alignedTex(tex);
    final Widget oneLine = ScaleDownToWidth(child: _math(tex));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: aligned == null || Math.tex(aligned).parseError != null
            ? oneLine
            : OneLineOrElse(
                oneLine: _math(tex),
                otherwise: ScaleDownToWidth(child: _math(aligned)),
              ),
      ),
    );
  }
}

/// Zeigt [oneLine], wenn es in natürlicher Breite passt, sonst [otherwise].
class OneLineOrElse extends MultiChildRenderObjectWidget {
  OneLineOrElse({super.key, required Widget oneLine, required Widget otherwise})
      : super(children: [oneLine, otherwise]);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOneLineOrElse();
}

class _OneLineParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderOneLineOrElse extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OneLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _OneLineParentData> {
  bool _useFirst = true;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _OneLineParentData) {
      child.parentData = _OneLineParentData();
    }
  }

  RenderBox get _first => firstChild!;
  RenderBox get _second => lastChild!;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final Size natural = _first.getDryLayout(const BoxConstraints());
    if (natural.width <= constraints.maxWidth) {
      return constraints.constrain(natural);
    }
    return _second.getDryLayout(constraints.loosen());
  }

  @override
  void performLayout() {
    _first.layout(const BoxConstraints(), parentUsesSize: true);
    _useFirst = _first.size.width <= constraints.maxWidth;
    if (_useFirst) {
      size = constraints.constrain(_first.size);
    } else {
      _second.layout(constraints.loosen(), parentUsesSize: true);
      size = constraints.constrain(_second.size);
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _second.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _first.getMaxIntrinsicWidth(height);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      (_useFirst ? _first : _second).getDistanceToActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(_useFirst ? _first : _second, offset);

  // Nur das gezeigte Kind ist gelayoutet
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      visitor(_useFirst ? _first : _second);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;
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
    context.pushTransform(
        needsCompositing, offset, Matrix4.diagonal3Values(_scale, _scale, 1),
        (context, offset) {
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

/// Skia zeichnet den Fließtext auf der auf ganze Pixel gerundeten
/// Grundlinie, setzt eine Formel (Platzhalter) aber auf die ungerundete und
/// verschiebt sie bei Zeilenhöhe ≠ 1 zusätzlich. Ohne Ausgleich steht eine
/// Formel bis über einen Pixel neben der Schriftlinie. Der Versatz wird mit
/// einem TextPainter im selben Stil ermittelt (die Formel allein in einer
/// Zeile mit Text) und beim Zeichnen ausgeglichen.
class InlineBaselineFix extends SingleChildRenderObjectWidget {
  final TextStyle style;
  const InlineBaselineFix({super.key, required this.style, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderInlineBaselineFix(style, MediaQuery.textScalerOf(context));

  @override
  void updateRenderObject(
      BuildContext context, RenderInlineBaselineFix renderObject) {
    renderObject
      ..style = style
      ..scaler = MediaQuery.textScalerOf(context);
  }
}

class RenderInlineBaselineFix extends RenderProxyBox {
  RenderInlineBaselineFix(this._style, this._scaler);

  TextStyle _style;
  set style(TextStyle v) {
    if (v == _style) return;
    _style = v;
    markNeedsLayout();
  }

  TextScaler _scaler;
  set scaler(TextScaler v) {
    if (v == _scaler) return;
    _scaler = v;
    markNeedsLayout();
  }

  double _shift = 0;

  static final Map<(TextStyle, TextScaler, int, int), double> _cache = {};

  /// Versatz (in Koordinaten der Formel) zwischen gezeichneter Grundlinie
  /// des Texts und der Grundlinie des Platzhalters.
  static double _offset(
      TextStyle style, TextScaler scaler, double height, double baseline) {
    final key =
        (style, scaler, (height * 100).round(), (baseline * 100).round());
    final double? cached = _cache[key];
    if (cached != null) return cached;
    final double fs = style.fontSize ?? 14;
    final double s = fs == 0 ? 1 : scaler.scale(fs) / fs;
    final TextPainter tp = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      text: TextSpan(style: style, children: const [
        TextSpan(text: 'x'),
        WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: SizedBox.shrink()),
      ]),
    );
    tp.setPlaceholderDimensions([
      PlaceholderDimensions(
          size: Size(1, height * s),
          alignment: ui.PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          baselineOffset: baseline * s),
    ]);
    tp.layout();
    final double text =
        tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final double placeholder =
        tp.inlinePlaceholderBoxes!.first.top + baseline * s;
    tp.dispose();
    if (_cache.length > 2000) _cache.clear();
    return _cache[key] = (text.roundToDouble() - placeholder) / s;
  }

  @override
  void performLayout() {
    super.performLayout();
    final double? b =
        child?.getDistanceToBaseline(TextBaseline.alphabetic);
    _shift = b == null ? 0 : _offset(_style, _scaler, size.height, b);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset.translate(0, _shift));

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(0.0, _shift, 0.0, 1.0);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;
}
