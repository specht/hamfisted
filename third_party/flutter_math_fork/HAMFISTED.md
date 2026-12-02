# flutter_math_fork 0.7.4, angepasst für Hamfisted

Kopie von https://pub.dev/packages/flutter_math_fork (Apache-2.0, siehe
LICENSE), nur `lib/` und Metadaten. Änderungen:
`lib/src/render/symbols/text_font.dart` und deren Verwendung in
`make_symbol.dart`: Ist `MathTextFont.family` gesetzt, werden Buchstaben und
Ziffern (dazu das Mikrozeichen µ, U+00B5) in Formeln in dieser Schrift gesetzt (wie mathastext im früheren
LaTeX-Satz der Fragen).

Außerdem:
- Aufrechte griechische Großbuchstaben (Ω, Δ …) ebenfalls in dieser Schrift,
  damit sie nicht höher als die Ziffern daneben stehen.
- `GlyphBaselineFix` in `makeChar`: Skia zeichnet jeden Absatz auf der auf
  ganze Pixel gerundeten Grundlinie, meldet aber die ungerundete; jedes
  Formelzeichen stand dadurch bis zu einem halben Pixel zu tief.
