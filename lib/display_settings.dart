// Darstellung: hell/dunkel und Breite der Inhaltsspalte auf Tablets und im
// Querformat.
// Die Schriftgröße kommt aus den Einstellungen des Systems.
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import 'data.dart';

/// Liegt über allen Seiten (MaterialApp.builder). Wer [watch] aufruft, wird
/// neu gebaut, wenn sich die Textbreite ändert.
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
    leading: Icon(TablerIcons.sun_moon),
  ),
);

/// Auswahl als Blatt am unteren Rand; die Seite dahinter ändert sich sofort
/// mit.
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
      const {
        480: 'Schmal',
        640: 'Mittel',
        800: 'Breit',
        1000: 'Sehr breit'
      }[w.round()] ??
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
            Text('Farben', style: theme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(TablerIcons.sun),
                    label: Text('Hell')),
                ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(TablerIcons.moon),
                    label: Text('Dunkel')),
                ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(TablerIcons.device_mobile),
                    label: Text('Wie Gerät')),
              ],
              selected: {themeMode},
              onSelectionChanged: (s) => setThemeMode(s.first),
            ),
            const SizedBox(height: 20),
            if (widths.length > 1) ...[
              Text('Textbreite', style: theme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<double>(
                showSelectedIcon: false,
                segments: [
                  for (final double w in widths)
                    ButtonSegment(
                        value: w,
                        label:
                            Text(w >= screenWidth ? 'Voll' : _widthLabel(w))),
                ],
                selected: {selected},
                onSelectionChanged: (s) => setColumnWidth(s.first),
              ),
            ],
            const SizedBox(height: 12),
            Text(
                'Die Schriftgröße richtet sich nach den Einstellungen deines '
                'Geräts.',
                style: theme.bodySmall?.copyWith(color: context.mutedText)),
            const SizedBox(height: 8),
            if (widths.length > 1)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setColumnWidth(CONTENT_MAX_WIDTH),
                  child: const Text('Breite zurücksetzen'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
