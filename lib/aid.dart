import 'dart:developer' as developer;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'icons.dart';

import 'aid_search.dart';
import 'data.dart';
import 'lists.dart';
import 'laws.dart';

/// Ziel für einen Sprung in die Hilfsmittel, z. B. aus einer Quellenangabe.
/// [image] ist die Nummer der Bilddatei (gedruckte Seite + 2), [x] und [y]
/// die Position des Abschnitts als Anteil von Seitenbreite und -höhe.
class AidTarget {
  final int image;
  final double x;
  final double y;
  /// Sichtbare Breite als Anteil der Seitenbreite (bestimmt den Zoom).
  final double width;

  /// Gedruckter Text, der markiert wird (Anteile der Seite): die Überschrift
  /// eines Abschnitts oder die gefundenen Wörter. Leer: Zeile ab (x, y).
  final List<Rect> marks;
  const AidTarget(this.image, this.x, this.y,
      {this.width = 0.5, this.marks = const []});

  List<Rect> get highlightRects => marks.isNotEmpty
      ? marks
      : [Rect.fromLTWH(x, y, width - 0.1, 0.012)];
}

/// Markiert Text wie mit einem Textmarker: Farbe multipliziert mit dem
/// Papier, damit die Schrift schwarz bleibt; wird von links nach rechts
/// gezogen ([progress] 0..1) und blendet über [opacity] aus.
class HighlighterPainter extends CustomPainter {
  final List<Rect> rects;
  final double progress;
  final double opacity;

  HighlighterPainter(this.rects, {this.progress = 1, this.opacity = 1});

  static const Color color = Color(0xFFFFE14D);

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0 || progress <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..blendMode = BlendMode.multiply;
    for (final r in rects) {
      // Box der Schrift etwas größer: Ober- und Unterlängen, Luft links/rechts
      final double h = r.height * size.height;
      final double padY = (h * 0.35).clamp(1.0, 6.0);
      final double padX = padY * 0.8;
      final Rect full = Rect.fromLTRB(
        r.left * size.width - padX,
        r.top * size.height - padY,
        r.right * size.width + padX,
        r.bottom * size.height + padY,
      );
      final Rect drawn = Rect.fromLTWH(
          full.left, full.top, full.width * progress, full.height);
      canvas.drawRRect(
          RRect.fromRectAndRadius(drawn, Radius.circular(padY)), paint);
    }
  }

  @override
  bool shouldRepaint(HighlighterPainter old) =>
      old.rects != rects ||
      old.progress != progress ||
      old.opacity != opacity;
}

class Bookmark {
  final int page;
  final String title;

  Bookmark(this.page, this.title);
}

class Aid extends StatefulWidget {
  const Aid({super.key});

  @override
  State<Aid> createState() => _AidState();
}

class _AidState extends State<Aid>
    with AutomaticKeepAliveClientMixin, TickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final TransformationController _transformationController =
      TransformationController();

  final List<Bookmark> bookmarks = [
    Bookmark(4, "Frequenzbereiche"),
    Bookmark(7, "Rufzeichenplan"),
    Bookmark(11, "IARU Bandplan 2m"),
    Bookmark(12, "IARU Bandplan 70cm"),
    Bookmark(13, "Formelsammlung"),
    Bookmark(21, "Formelzeichen, Konstanten und Tabellen"),
    Bookmark(24, "Kabeldämpfungsdiagramm Koaxialkabel"),
  ];

  double containerWidth = 100.0;
  double containerHeight = 100.0;
  double currentScale = 1.0;
  double currentTransformY = 0.0;
  bool _initialTargetHandled = false;
  AidTarget? _highlight;
  // 0..1 Marker ziehen, 1..2 halten, 2..3 ausblenden
  late final AnimationController _highlightController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5000),
  )..addListener(() => setState(() {}));

  @override
  void initState() {
    super.initState();

    _transformationController.addListener(() {
      final matrix = _transformationController.value;
      setState(() {
        currentScale = matrix.getMaxScaleOnAxis();
        currentTransformY = matrix.getTranslation().y;
      });
    });

    setState(() {
      double scale = GlobalData.configBox.get('aid_scale', defaultValue: 1.0);
      currentScale = scale;
      double translateX = GlobalData.configBox.get('aid_x', defaultValue: 0.0);
      double translateY = GlobalData.configBox.get('aid_y', defaultValue: 0.0);
      _transformationController.value = Matrix4.identity()
        ..scale(scale)
        ..translate(translateX / scale, translateY / scale);
    });
  }

  void _goToPage(int page) {
    const double targetScale = 1.0;
    final double pageHeight = _pageHeight;
    final double totalHeight = 24 * pageHeight + 8;
    final double pageTop = (page - 1) * pageHeight;
    developer.log(
      "Go to page $page, height: $pageHeight, total: $totalHeight, top: $pageTop",
      name: "Aid._goToPage",
    );

    double translateY;
    if (pageHeight < containerHeight) {
      translateY = (containerHeight - pageHeight) / 2 - pageTop;
    } else {
      translateY = -pageTop;
    }
    translateY -= 16.0;

    if (translateY < containerHeight - totalHeight) {
      translateY = containerHeight - totalHeight;
    } else if (translateY > 0.0) {
      translateY = 0.0;
    }

    // translateY = 0.0;

    final Matrix4 targetTransform = Matrix4.identity()
      ..scale(targetScale)
      ..translate(0.0, translateY);

    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    final animation = Matrix4Tween(
      begin: _transformationController.value,
      end: targetTransform,
    ).animate(CurvedAnimation(
      parent: controller,
      curve: Curves.easeInOut,
    ));

    animation.addListener(() {
      _transformationController.value = animation.value;
    });

    controller.forward();
  }

  /// Zoomt auf einen Abschnitt und hebt ihn kurz hervor.
  void _goToTarget(AidTarget target) {
    final double pageWidth = containerWidth - 16.0;
    final double scale =
        (containerWidth / ((target.width + 0.06) * pageWidth)).clamp(1.0, 5.0);
    final double pageImageHeight = pageWidth / (210 / 297);
    final double totalHeight = 24 * _pageHeight + 8;
    // Punkt im Inhalt, der oben links im Bild landen soll
    final double cx = 8 + target.x * pageWidth - 0.04 * pageWidth;
    final double cy = 8 +
        (target.image - 1) * _pageHeight +
        target.y * pageImageHeight -
        0.03 * pageImageHeight;
    double tx = -cx * scale;
    double ty = -cy * scale;
    tx = tx.clamp(containerWidth - containerWidth * scale, 0.0);
    ty = ty.clamp(containerHeight - totalHeight * scale, 0.0);

    final Matrix4 targetTransform = Matrix4.identity()
      ..scale(scale)
      ..translate(tx / scale, ty / scale);

    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    final animation = Matrix4Tween(
      begin: _transformationController.value,
      end: targetTransform,
    ).animate(CurvedAnimation(parent: controller, curve: Curves.easeInOut));
    animation.addListener(() {
      _transformationController.value = animation.value;
    });
    controller.forward().then((_) {
      controller.dispose();
      if (!mounted) return;
      _highlight = target;
      _highlightController.forward(from: 0);
    });
  }

  @override
  bool get wantKeepAlive => true;

  double get _pageHeight {
    const aspectRatio = 210 / 297;
    const verticalPadding = 8.0;
    final pageWidth = MediaQuery.of(context).size.width - 16.0;
    final height = pageWidth / aspectRatio;
    return height + verticalPadding;
  }

  // Zeitplan der Markierung über 5 s: 0,4 s ziehen, halten, ab 4 s ausblenden
  double get _highlightProgress =>
      Curves.easeOut.transform((_highlightController.value / 0.08).clamp(0.0, 1.0));
  double get _highlightOpacity => 1 -
      Curves.easeIn.transform(
          ((_highlightController.value - 0.8) / 0.2).clamp(0.0, 1.0));

  @override
  void dispose() {
    _highlightController.dispose();
    _transformationController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildPage(int index, double width, double dpr) {
    double previewOpacity = 1.0 - (currentScale - 1.5).clamp(0.0, 1.0);
    double svgOpacity = (currentScale - 1.2).clamp(0.0, 1.0);
    final AidTarget? highlight =
        (_highlight != null && _highlight!.image == index + 1)
            ? _highlight
            : null;

    return Stack(children: [
      Opacity(
        opacity: previewOpacity,
        child: Image.asset(
          "assets/hilfsmittel-${index + 1}-150.jpg",
        ),
      ),
      Opacity(
        opacity: svgOpacity,
        child: Image.asset(
          "assets/hilfsmittel-${index + 1}-300.jpg",
        ),
        // FutureBuilder<ScalableImage>(
        //     future: ScalableImage.fromSIAsset(
        //         rootBundle, "assets/jovial/hilfsmittel-${index + 1}-scour.si"),
        //     builder: (context, snapshot) {
        //       return snapshot.hasData
        //           ? ScalableImageWidget(si: snapshot.data!)
        //           : Container();
        //     }),
      ),
      if (highlight != null)
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: HighlighterPainter(
                highlight.highlightRects,
                progress: _highlightProgress,
                opacity: _highlightOpacity,
              ),
            ),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        title: const Text("Hilfsmittel"),
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Suchen',
            icon: const Icon(AppIcons.search),
            onPressed: () async {
              final AidSearchHit? hit = await showSearch<AidSearchHit?>(
                context: context,
                delegate: AidSearchDelegate(),
              );
              if (hit != null && mounted) _goToTarget(hit.target);
            },
          ),
          PopupMenuButton<String>(
              icon: const Icon(AppIcons.dots_vertical),
            onSelected: (value) {
              if (value.startsWith("bookmark_")) {
                int page = int.parse(value.split("_")[1]);
                _goToPage(page);
              } else if (value == 'show_laws') {
                openLaws(context);
              } else if (value == 'show_lists') {
                openLists(context);
              } else if (value == "print_pdf") {
                // Amtliches PDF liegt der App bei: Drucken geht auch offline,
                // der Systemdialog bietet zusätzlich „Als PDF speichern“.
                Printing.layoutPdf(
                  name: 'Hilfsmittel Amateurfunkprüfung',
                  onLayout: (_) async =>
                      (await rootBundle.load('assets/Hilfsmittel.pdf'))
                          .buffer
                          .asUint8List(),
                );
              } else if (value == "save_pdf") {
                launchUrl(Uri.parse(
                  "https://www.bundesnetzagentur.de/SharedDocs/Downloads/DE/Sachgebiete/Telekommunikation/Unternehmen_Institutionen/Frequenzen/Amateurfunk/AntraegeFormulare/Hilfsmittel_12062024.pdf",
                ));
              }
            },
            itemBuilder: (context) {
              return [
                ...bookmarks.map((b) => PopupMenuItem<String>(
                      value: "bookmark_${b.page}",
                      child: ListTile(
                        title: Text(b.title),
                        leading: const Icon(AppIcons.bookmark),
                        visualDensity: VisualDensity.compact,
                      ),
                    )),
                const PopupMenuDivider(),
                lawsMenuItem,
                listsMenuItem,
                const PopupMenuItem<String>(
                  value: "print_pdf",
                  child: ListTile(
                    title: Text("Drucken"),
                    visualDensity: VisualDensity.compact,
                    leading: Icon(AppIcons.printer),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: "save_pdf",
                  child: ListTile(
                    title: Text("Im Browser öffnen"),
                    visualDensity: VisualDensity.compact,
                    leading: Icon(AppIcons.world),
                  ),
                ),
              ];
            },
          )
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          containerWidth = constraints.maxWidth;
          containerHeight = constraints.maxHeight;
          if (!_initialTargetHandled) {
            _initialTargetHandled = true;
            final Object? args = ModalRoute.of(context)?.settings.arguments;
            if (args is AidTarget) {
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => _goToTarget(args));
            }
          }
          double upperLimit =
              (containerHeight * (-0.1) - currentTransformY) / currentScale;
          double lowerLimit = (containerHeight -
                  currentTransformY -
                  10 -
                  containerHeight * (-0.1)) /
              currentScale;
          final double devicePixelRatio =
              MediaQuery.of(context).devicePixelRatio;
          return InteractiveViewer(
            transformationController: _transformationController,
            maxScale: 5,
            minScale: 1,
            panEnabled: true,
            constrained: false,
            onInteractionEnd: (details) {
              final matrix = _transformationController.value;
              final double scale = matrix.getMaxScaleOnAxis();
              final double translateX = matrix.getTranslation().x;
              final double translateY = matrix.getTranslation().y;
              GlobalData.configBox.put('aid_scale', scale);
              GlobalData.configBox.put('aid_x', translateX);
              GlobalData.configBox.put('aid_y', translateY);
            },
            child: SizedBox(
              width: containerWidth,
              child: SingleChildScrollView(
                child: Column(
                  children: List.generate(
                    24,
                    (index) {
                      return Padding(
                        padding: EdgeInsets.only(
                            top: index == 0 ? 8 : 0,
                            bottom: 8,
                            left: 8,
                            right: 8),
                        child: AspectRatio(
                          aspectRatio: 210 / 297,
                          child: Container(
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(color: Colors.black12, blurRadius: 4),
                              ],
                            ),
                            child: (_pageHeight * index + 8 > lowerLimit ||
                                    _pageHeight * (index + 1) < upperLimit)
                                ? Container()
                                : _buildPage(
                                    index, containerWidth, devicePixelRatio),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
