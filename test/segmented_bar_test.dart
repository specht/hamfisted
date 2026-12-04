import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/segmented_bar.dart';

void main() {
  double right(List<BarSegment> s) =>
      s.where((x) => x.width > 0).map((x) => x.left + x.width).fold(0.0, (a, b) => a > b ? a : b);

  group('Aufteilung', () {
    test('Anteile mit Lücken füllen die Breite', () {
      final s = layoutSegments([1, 1], 102);
      expect(s[0].width, closeTo(50, 1e-9));
      expect(s[1].left, closeTo(52, 1e-9));
      expect(right(s), closeTo(102, 1e-9));
    });

    test('1 von 1750: ein Punkt, so breit wie hoch, der Rest daneben', () {
      final s = layoutSegments([1, 0, 0, 0, 1749], 340, minWidth: 5);
      expect(s[0].left, 0);
      expect(s[0].width, closeTo(5, 1e-9));
      // leere Abschnitte ohne Breite und ohne Lücke
      for (final i in [1, 2, 3]) {
        expect(s[i].width, 0);
      }
      expect(s[4].left, closeTo(7, 1e-9));
      expect(right(s), closeTo(340, 1e-9));
    });

    test('mehrere winzige Abschnitte bekommen je die Mindestbreite', () {
      final s = layoutSegments([1, 2, 1, 0, 1746], 300, minWidth: 5);
      expect(s[0].width, closeTo(5, 1e-9));
      expect(s[1].width, closeTo(5, 1e-9));
      expect(s[2].width, closeTo(5, 1e-9));
      expect(right(s), closeTo(300, 1e-9));
    });

    test('alles in einem Abschnitt: volle Breite ohne Lücke', () {
      final s = layoutSegments([0, 0, 0, 0, 1750], 300);
      expect(s[4].left, 0);
      expect(s[4].width, closeTo(300, 1e-9));
    });

    test('beim Überblenden wachsen Punkt und Lücke stetig', () {
      final a = layoutSegments([0.01, 1749.99], 340, minWidth: 5);
      final b = layoutSegments([0.5, 1749.5], 340, minWidth: 5);
      expect(a[0].width, lessThan(0.1));
      expect(a[1].left, lessThan(0.1));
      expect(b[0].width, closeTo(2.5, 0.01));
      expect(b[1].left, closeTo(3.5, 0.01));
      expect(right(b), closeTo(340, 1e-9));
    });

    test('nichts da: nichts zu zeichnen', () {
      final s = layoutSegments([0, 0], 100);
      expect(s.every((x) => x.width == 0), isTrue);
    });
  });

  testWidgets('gleitet zum neuen Stand', (tester) async {
    Widget bar(int known) => MaterialApp(
          home: Center(
            child: SizedBox(
              width: 300,
              child: SegmentedBar(
                  [(known, Colors.blue), (10 - known, Colors.grey)]),
            ),
          ),
        );
    await tester.pumpWidget(bar(0));
    await tester.pumpWidget(bar(5));
    // mitten in der Bewegung, danach fertig und ruhig
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
