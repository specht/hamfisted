import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'data.dart';
import 'screenshot_mode.dart';

/// Seiten der Einführung mit Punkten und „Nächster Tipp“ unten.
///
/// Ersetzt das Paket introduction_screen: Ab Version 5 baut es auf dem
/// eigenständigen Paket material_ui auf und sieht deshalb das Theme der App
/// nicht mehr (lila Knopf, falsche Schrift).
class IntroPager extends StatefulWidget {
  final List<Widget> pages;
  final ValueChanged<int> onChange;
  final VoidCallback onDone;

  const IntroPager({
    super.key,
    required this.pages,
    required this.onChange,
    required this.onDone,
  });

  @override
  State<IntroPager> createState() => _IntroPagerState();
}

class _IntroPagerState extends State<IntroPager> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    final int? page = screenshotIntroPage;
    if (page != null && page > 0) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _controller.jumpToPage(page));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _position {
    if (_controller.hasClients && _controller.position.haveDimensions) {
      return _controller.page ?? _page.toDouble();
    }
    return _page.toDouble();
  }

  Widget _dots(BuildContext context) {
    final Color inactive = context.isDark ? Colors.white30 : Colors.black26;
    final double position = _position;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < widget.pages.length; i++)
          Builder(builder: (context) {
            final double t = (1.0 - (position - i).abs()).clamp(0.0, 1.0);
            return Container(
              width: lerpDouble(6, 12, t),
              height: lerpDouble(6, 8, t),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: Color.lerp(inactive, context.accent, t),
                borderRadius: BorderRadius.circular(25),
              ),
            );
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool last = _page == widget.pages.length - 1;
    // Material liefert Schrift und Farbe des Themes für den Text der Seiten
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: PageView(
              controller: _controller,
              physics: const BouncingScrollPhysics(),
              onPageChanged: (page) {
                setState(() => _page = page);
                widget.onChange(page);
              },
              children: widget.pages,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Expanded(child: SizedBox()),
                  Expanded(
                    child: Center(
                      child: Semantics(
                        label: "Tipp ${_page + 1} von ${widget.pages.length}",
                        excludeSemantics: true,
                        child: AnimatedBuilder(
                          animation: _controller,
                          builder: (context, _) => _dots(context),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: last
                          ? widget.onDone
                          : () => _controller.nextPage(
                              duration: const Duration(milliseconds: 350),
                              curve: Curves.easeInOutCubic),
                      child: Text(last ? "Los geht's!" : "Nächster Tipp"),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
