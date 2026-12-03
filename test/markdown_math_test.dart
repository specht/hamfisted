// Formeln in Erklärungen (Markdown): auf der Schriftlinie, und Zeilen mit
// hohen Formeln (Brüche) wachsen mit, statt in die Nachbarzeilen zu ragen.
// Gemessen an gezeichneten Pixeln mit den echten Schriften.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/explanation.dart';

Future<void> _load(String family, List<String> files) async {
  final FontLoader loader = FontLoader(family);
  for (final String f in files) {
    loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

const int _ratio = 8;

/// Rendert [md] und liefert je Pixelspalte bzw. -zeile, ob dort Tinte ist.
Future<(int, int, bool Function(int x, int y))> _render(
    WidgetTester tester, String md, double scale) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'AlegreyaSans'),
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!),
    home: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: key,
        child: Container(
          color: Colors.white,
          width: 360,
          child: Material(color: Colors.white, child: MarkdownWithMath(md)),
        ),
      ),
    ),
  ));
  final RenderRepaintBoundary ro =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final ui.Image? img = await tester
      .runAsync(() => ro.toImage(pixelRatio: _ratio.toDouble()));
  final ByteData? bytes = await tester.runAsync<ByteData?>(
      () => img!.toByteData(format: ui.ImageByteFormat.rawRgba));
  final int w = img!.width, h = img.height;
  return (w, h, (int x, int y) => bytes!.getUint8((y * w + x) * 4) < 100);
}

void main() {
  testWidgets('Formeln in Erklärungen', (tester) async {
    await tester.runAsync(() async {
      await _load('AlegreyaSans', [
        'fonts/AlegreyaSans-Regular.ttf',
        'fonts/AlegreyaSans-Italic.ttf',
      ]);
      const String k = 'third_party/flutter_math_fork/lib/katex_fonts/fonts';
      for (final String f in Directory(k).listSync().map((e) => e.path)) {
        final String name = f.split('/').last.replaceAll('.ttf', '');
        await _load('packages/flutter_math_fork/${name.split('-').first}', [f]);
      }
    });
    MathTextFont.family = 'AlegreyaSans';
    MathTextFont.features = [const FontFeature.liningFigures()];

    for (final double scale in [1.0, 1.1, 1.15, 1.3, 1.5]) {
    // Grundlinie: Unterkante der Tinte von Text und Formel (beide ohne
    // Unterlänge) in der einzigen Zeile
    {
      final (int w, int h, bool Function(int, int) ink) =
          await _render(tester, r'nnnn $n$ nnnn $XX$ nnnn', scale);
      final List<int> bottoms = [];
      int x = 0;
      int col(int x) {
        int b = -1;
        for (int y = 0; y < h; y++) {
          if (ink(x, y)) b = y;
        }
        return b;
      }

      final List<int> cols = [for (int x = 0; x < w; x++) col(x)];
      while (x < w) {
        if (cols[x] < 0) {
          x++;
          continue;
        }
        int b = 0;
        while (x < w && cols[x] >= 0) {
          b = b > cols[x] ? b : cols[x];
          x++;
        }
        bottoms.add(b);
      }
      final int text = bottoms.first;
      for (final int b in bottoms) {
        expect((b - text).abs(), lessThanOrEqualTo(2),
            reason: 'Schrift ×$scale, Unterkanten in 1/$_ratio px: $bottoms');
      }
    }

    // Zeile mit Bruch wächst mit: der Absatz wird höher als derselbe
    // Absatz mit einem einfachen Buchstaben statt des Bruchs
    const String fill = 'nnnn nnnn nnnn nnnn nnnn nnnn nnnn nnnn ';
    final (_, int plain, _) =
        await _render(tester, '$fill\$x\$ $fill', scale);
    final (_, int frac, _) = await _render(
        tester, '$fill\$\\frac{I \\cdot N}{l_\\text{m}}\$ $fill', scale);
    expect(frac - plain, greaterThan(4 * _ratio),
        reason: 'Schrift ×$scale: Zeile mit Bruch wächst nicht mit '
            '($plain → $frac in 1/$_ratio px)');
    }
  });
}
