// Hamfisted-Erweiterung: Buchstaben und Ziffern in Formeln in der Schrift
// des Fließtexts setzen (wie das LaTeX-Paket mathastext). Rechenzeichen,
// griechische Buchstaben, Bruchstriche und Wurzeln bleiben KaTeX.
import 'dart:ui' show FontFeature, FontStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../ast/options.dart';

class MathTextFont {
  /// Schriftfamilie für Buchstaben und Ziffern, oder null für KaTeX.
  static String? family;

  /// OpenType-Merkmale dafür, z. B. Versalziffern statt Mediävalziffern.
  static List<FontFeature>? features;
}

// µ (Mikrozeichen U+00B5, nicht \mu = U+03BC) für Einheiten wie µF
final RegExp _textChar = RegExp(r'^[A-Za-z0-9.,\u00b5]$');

// Aufrechte griechische Großbuchstaben (Ω, Δ, Φ …): KaTeX' Ω ist deutlich
// höher als die Ziffern der Textschrift und wirkt daneben angehoben
final RegExp _uprightGreek = RegExp(r'^[\u0391-\u03a9]$');

/// Ob [character] in [font] durch [MathTextFont.family] ersetzt wird.
bool usesMathTextFont(String character, FontOptions font) =>
    MathTextFont.family != null &&
    (font.fontFamily == 'Main' || font.fontFamily == 'Math') &&
    (_textChar.hasMatch(character) ||
        (font.fontFamily == 'Main' &&
            font.fontShape == FontStyle.normal &&
            _uprightGreek.hasMatch(character)));

/// Skia zeichnet die Schrift eines Absatzes auf der auf ganze Pixel
/// gerundeten Grundlinie, meldet aber die ungerundete. Jedes Formelzeichen
/// ist ein eigener Absatz und landet so bis zu einem halben Pixel neben der
/// Grundlinie, auf die es ausgerichtet wurde. Das gleicht dieses Widget aus.
class GlyphBaselineFix extends SingleChildRenderObjectWidget {
  const GlyphBaselineFix({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlyphBaselineFix();
}

class _RenderGlyphBaselineFix extends RenderProxyBox {
  double _shift = 0;

  @override
  void performLayout() {
    super.performLayout();
    final double? b =
        child?.getDistanceToBaseline(TextBaseline.alphabetic);
    _shift = b == null ? 0 : b - b.roundToDouble();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset.translate(0, _shift));

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(0.0, _shift, 0.0, 1.0);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
          offset: Offset(0, _shift),
          position: position,
          hitTest: (result, transformed) =>
              super.hitTestChildren(result, position: transformed));
}
