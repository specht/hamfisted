// Darstellung: Textgröße und Breite der Inhaltsspalte.
import 'package:flutter/material.dart';

import 'data.dart';

/// Liegt über allen Seiten (MaterialApp.builder). Wer [watch] aufruft, wird
/// neu gebaut, wenn sich die Darstellung ändert.
class DisplaySettingsScope extends InheritedNotifier<ValueNotifier<int>> {
  DisplaySettingsScope({super.key, required super.child})
      : super(notifier: displaySettingsChanged);

  static void watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DisplaySettingsScope>();
}

const PopupMenuItem<String> displaySettingsMenuItem = PopupMenuItem<String>(
  value: 'display_settings',
  child: ListTile(
    title: Text('Darstellung'),
    visualDensity: VisualDensity.compact,
    leading: Icon(Icons.format_size),
  ),
);

/// Einstellungen als Blatt am unteren Rand; die Seite dahinter ändert sich
/// sofort mit.
Future<void> showDisplaySettings(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    barrierColor: Colors.black12,
    showDragHandle: true,
    builder: (context) => const _DisplaySettingsSheet(),
  );
}

class _DisplaySettingsSheet extends StatelessWidget {
  const _DisplaySettingsSheet();

  static String _widthLabel(double w) =>
      const {480: 'Schmal', 640: 'Mittel', 800: 'Breit', 1000: 'Sehr breit'}[
          w.round()] ??
      '${w.round()}';

  @override
  Widget build(BuildContext context) {
    DisplaySettingsScope.watch(context);
    final double screenWidth = MediaQuery.sizeOf(context).width;
    // Breiten, die auf diesen Bildschirm passen (plus die nächstgrößere,
    // die dann die volle Breite bedeutet)
    final List<double> widths = [];
    for (final double w in COLUMN_WIDTHS) {
      widths.add(w);
      if (w >= screenWidth) break;
    }
    final double current = textColumnWidth;
    final double selected =
        widths.lastWhere((w) => w <= current, orElse: () => widths.first);
    final TextTheme theme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Textgröße', style: theme.titleMedium),
            Row(children: [
              const Icon(Icons.text_decrease, size: 20),
              Expanded(
                child: Slider(
                  value: textScale.clamp(0.8, 1.6),
                  min: 0.8,
                  max: 1.6,
                  divisions: 8,
                  label: '${(textScale * 100).round()} %',
                  onChanged: (v) =>
                      setDisplaySettings(scale: (v * 10).round() / 10),
                ),
              ),
              const Icon(Icons.text_increase, size: 24),
            ]),
            if (widths.length > 1) ...[
              const SizedBox(height: 8),
              Text('Textbreite', style: theme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<double>(
                showSelectedIcon: false,
                segments: [
                  for (final double w in widths)
                    ButtonSegment(
                        value: w,
                        label: Text(w >= screenWidth
                            ? 'Voll'
                            : _widthLabel(w))),
                ],
                selected: {selected},
                onSelectionChanged: (s) =>
                    setDisplaySettings(columnWidth: s.first),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () =>
                    setDisplaySettings(scale: 1.0, columnWidth: CONTENT_MAX_WIDTH),
                child: const Text('Zurücksetzen'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
