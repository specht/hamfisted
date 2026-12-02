// Formeln im Fließtext stehen auf derselben Schriftlinie wie der Text.
// Gemessen an gezeichneten Pixeln mit den echten Schriften, denn Skia
// meldet andere Grundlinien, als es zeichnet.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/question_text.dart';

Future<void> _load(String family, List<String> files) async {
  final FontLoader loader = FontLoader(family);
  for (final String f in files) {
    loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  testWidgets('Formeln stehen auf der Schriftlinie', (tester) async {
    await tester.runAsync(() async {
      await _load('AlegreyaSans', [
        'fonts/AlegreyaSans-Regular.ttf',
        'fonts/AlegreyaSans-Italic.ttf',
      ]);
      const String k = 'third_party/flutter_math_fork/lib/katex_fonts/fonts';
      await _load('packages/flutter_math_fork/KaTeX_Main',
          ['$k/KaTeX_Main-Regular.ttf']);
      await _load('packages/flutter_math_fork/KaTeX_Math',
          ['$k/KaTeX_Math-Italic.ttf']);
    });
    MathTextFont.family = 'AlegreyaSans';
    MathTextFont.features = [const FontFeature.liningFigures()];

    for (final double fs in [15, 16, 17, 18, 21]) {
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: Colors.white,
              width: 400,
              child: QuestionText(r'nnnn $XXXX$ nnnn',
                  style: TextStyle(
                      fontFamily: 'AlegreyaSans',
                      fontSize: fs,
                      height: LINE_HEIGHT,
                      color: Colors.black)),
            ),
          ),
        ),
      ));
      final RenderRepaintBoundary ro =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      const int ratio = 8;
      final ui.Image? img =
          await tester.runAsync(() => ro.toImage(pixelRatio: ratio.toDouble()));
      final ByteData? bytes = await tester.runAsync<ByteData?>(
          () => img!.toByteData(format: ui.ImageByteFormat.rawRgba));
      // Unterkante der Tinte je zusammenhängendem Spaltenbereich:
      // nnnn, XXXX, nnnn (alle ohne Unterlänge und Überhang)
      final List<int> bottoms = [];
      int x = 0;
      int column(int x) {
        int b = -1;
        for (int y = 0; y < img!.height; y++) {
          if (bytes!.getUint8((y * img.width + x) * 4) < 100) b = y;
        }
        return b;
      }

      final List<int> cols = [for (int x = 0; x < img!.width; x++) column(x)];
      while (x < cols.length) {
        if (cols[x] < 0) {
          x++;
          continue;
        }
        int b = 0;
        while (x < cols.length && cols[x] >= 0) {
          b = b > cols[x] ? b : cols[x];
          x++;
        }
        bottoms.add(b);
      }
      final int text = bottoms.first;
      final int formula = bottoms[bottoms.length ~/ 2];
      expect((formula - text).abs(), lessThanOrEqualTo(2),
          reason: 'fs=$fs Text $text, Formel $formula (in 1/$ratio px): $bottoms');
    }
  });
}
