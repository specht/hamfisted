// Hamfisted-Erweiterung: Buchstaben und Ziffern in Formeln in der Schrift
// des Fließtexts setzen (wie das LaTeX-Paket mathastext). Rechenzeichen,
// griechische Buchstaben, Bruchstriche und Wurzeln bleiben KaTeX.
import 'dart:ui' show FontFeature;

import '../../ast/options.dart';

class MathTextFont {
  /// Schriftfamilie für Buchstaben und Ziffern, oder null für KaTeX.
  static String? family;

  /// OpenType-Merkmale dafür, z. B. Versalziffern statt Mediävalziffern.
  static List<FontFeature>? features;
}

// µ (Mikrozeichen U+00B5, nicht \mu = U+03BC) für Einheiten wie µF
final RegExp _textChar = RegExp(r'^[A-Za-z0-9.,\u00b5]$');

/// Ob [character] in [font] durch [MathTextFont.family] ersetzt wird.
bool usesMathTextFont(String character, FontOptions font) =>
    MathTextFont.family != null &&
    (font.fontFamily == 'Main' || font.fontFamily == 'Math') &&
    _textChar.hasMatch(character);
