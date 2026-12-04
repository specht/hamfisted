import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

/// Lage eines Abschnitts im Balken: linker Rand und Breite.
typedef BarSegment = ({double left, double width});

/// Teilt [width] auf die Abschnitte mit den Anteilen [values] auf.
///
/// - Zwischen sichtbaren Abschnitten liegt eine Lücke von [gap].
/// - Jeder Abschnitt mit einem Wert ab 1 ist mindestens [minWidth] breit
///   (ein Punkt), damit 1 von 1750 noch zu sehen ist; die übrigen werden
///   entsprechend schmaler.
/// - Werte zwischen 0 und 1 kommen nur beim Überblenden vor: Mindestbreite
///   und Lücke wachsen dann mit, statt zu springen.
List<BarSegment> layoutSegments(List<double> values, double width,
    {double gap = 2, double minWidth = 5}) {
  final int n = values.length;
  final List<double> v = [for (final x in values) max(0.0, x)];
  final List<double> present = [for (final x in v) x.clamp(0.0, 1.0)];
  final List<double> gaps = List.filled(n, 0.0);
  double before = 0;
  for (int i = 0; i < n; i++) {
    gaps[i] = gap * min(present[i], before);
    before = max(before, present[i]);
  }
  final double available =
      max(0.0, width - gaps.fold(0.0, (a, b) => a + b));
  final List<double> floor = [
    for (final p in present) min(minWidth * p, available)
  ];
  // Abschnitte unter ihrer Mindestbreite bekommen genau diese; der Rest
  // wird anteilig verteilt (so lange, bis keiner mehr darunter liegt).
  final List<bool> fixed = List.filled(n, false);
  final List<double> w = List.filled(n, 0.0);
  while (true) {
    double rest = available;
    double total = 0;
    for (int i = 0; i < n; i++) {
      if (fixed[i]) {
        rest -= floor[i];
      } else {
        total += v[i];
      }
    }
    rest = max(0.0, rest);
    bool changed = false;
    for (int i = 0; i < n; i++) {
      if (fixed[i]) {
        w[i] = floor[i];
        continue;
      }
      w[i] = total > 0 ? rest * v[i] / total : 0;
      if (w[i] < floor[i]) {
        fixed[i] = true;
        changed = true;
      }
    }
    if (!changed) break;
  }
  final List<BarSegment> out = [];
  double x = 0;
  for (int i = 0; i < n; i++) {
    x += gaps[i];
    out.add((left: x, width: w[i]));
    x += w[i];
  }
  return out;
}

/// Balken aus Abschnitten mit kleinen Lücken, damit man die Anteile
/// auseinanderhält. Abschnitte mit 0 fallen weg; jeder andere ist
/// mindestens so breit wie hoch. Ändern sich die Anteile, gleitet der
/// Balken zum neuen Stand.
class SegmentedBar extends StatefulWidget {
  final List<(int, Color)> parts;
  final double height;
  const SegmentedBar(this.parts, {super.key, this.height = 5});

  @override
  State<SegmentedBar> createState() => _SegmentedBarState();
}

class _SegmentedBarState extends State<SegmentedBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450));
  late final CurvedAnimation _curve =
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
  late List<double> _from = _targets;
  late List<double> _to = _targets;

  List<double> get _targets =>
      [for (final p in widget.parts) p.$1.toDouble()];

  List<double> get _current => [
        for (int i = 0; i < _to.length; i++)
          lerpDouble(_from[i], _to[i], _curve.value)!
      ];

  @override
  void didUpdateWidget(SegmentedBar old) {
    super.didUpdateWidget(old);
    final List<double> next = _targets;
    if (next.length != _to.length) {
      _from = _to = next;
      _controller.value = 1;
      return;
    }
    bool same = true;
    for (int i = 0; i < next.length; i++) {
      if (next[i] != _to[i]) same = false;
    }
    if (same) return;
    _from = _controller.isAnimating ? _current : _to;
    _to = next;
    _controller.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    _controller.value = 1;
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = [for (final p in widget.parts) p.$2];
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _curve,
        builder: (context, _) => CustomPaint(
          painter: _SegmentedBarPainter(_current, colors, widget.height),
        ),
      ),
    );
  }
}

class _SegmentedBarPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final double height;
  _SegmentedBarPainter(this.values, this.colors, this.height);

  @override
  void paint(Canvas canvas, Size size) {
    final List<BarSegment> segments =
        layoutSegments(values, size.width, minWidth: height);
    for (int i = 0; i < segments.length; i++) {
      final BarSegment s = segments[i];
      if (s.width < 0.01) continue;
      final double r = min(size.height, s.width) / 2;
      canvas.drawRRect(
        RRect.fromLTRBR(s.left, 0, s.left + s.width, size.height,
            Radius.circular(r)),
        Paint()..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_SegmentedBarPainter old) =>
      !listEquals(old.values, values) ||
      !listEquals(old.colors, colors) ||
      old.height != height;
}
