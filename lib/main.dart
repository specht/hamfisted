import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'icons.dart';

import 'about.dart';
import 'aid.dart';
import 'data.dart';
import 'display_settings.dart';
import 'exam.dart';
import 'exam_overview.dart';
import 'overview.dart';
import 'quiz.dart';
import 'screenshot_mode.dart';
import 'starred.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Schriften liegen in assets/google_fonts: offline nutzbar und ohne
  // Verbindung zu Google-Servern.
  GoogleFonts.config.allowRuntimeFetching = false;
  // Buchstaben und Ziffern in Formeln in der Schrift des Texts
  MathTextFont.family = 'AlegreyaSans';
  MathTextFont.features = const [FontFeature.liningFigures()];
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Alegreya Sans'],
        await rootBundle.loadString('assets/google_fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks(['Tabler Icons'],
        await rootBundle.loadString('assets/fonts/tabler-icons-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(['Roboto'],
        await rootBundle.loadString('assets/fonts/Roboto-LICENSE.txt'));
  });
  await GlobalData.instance.launchGlobalData;
  if (kScreenshotMode) await prepareScreenshotMode();
  runApp(
    ChangeNotifierProvider.value(
      value: GlobalData.instance,
      child: const Hamfisted(),
    ),
  );
  if (kScreenshotMode) runScreenshotScene();
}

class Hamfisted extends StatelessWidget {
  const Hamfisted({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // Neu bauen, wenn sich Hell/Dunkel in den Einstellungen ändert
    return ValueListenableBuilder<int>(
      valueListenable: displaySettingsChanged,
      builder: (context, _, __) => MaterialApp(
      title: 'Amateurfunkprüfung',
      debugShowCheckedModeBanner: false,
      navigatorKey: kScreenshotMode ? screenshotNavigator : null,
      themeMode: kScreenshotMode ? _screenshotTheme : themeMode,
      theme: _theme(Brightness.light, textTheme),
      darkTheme: _theme(Brightness.dark, textTheme),
      builder: (context, child) => DisplaySettingsScope(child: child!),
      home: const Overview(),
      routes: {
        '/overview': (context) => const Overview(),
        '/quiz': (context) => const Quiz(),
        '/starred': (context) => const Starred(),
        '/exam_overview': (context) => const ExamOverview(),
        '/exam': (context) => const Exam(),
        '/about': (context) => const About(),
        '/aid': (context) => const Aid(),
      },
    ),
    );
  }
}

/// Bildschirmfotos: ?theme=dark
ThemeMode get _screenshotTheme =>
    Uri.base.queryParameters['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;

ThemeData _theme(Brightness b, TextTheme base) {
  final bool dark = b == Brightness.dark;
  final ColorScheme scheme =
      ColorScheme.fromSeed(seedColor: PRIMARY, brightness: b).copyWith(
    surface: dark ? DARK_BASE : null,
    // Karten, Menüs, Blätter
    // hell: weiße Karten, die sich klar von der getönten Fläche abheben
    surfaceContainerLow: dark ? const Color(0xff1d252d) : Colors.white,
    surfaceContainer: dark ? const Color(0xff1f2830) : null,
    surfaceContainerHigh: dark ? const Color(0xff232d36) : null,
  );
  return ThemeData(
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor:
        Color.lerp(PRIMARY, dark ? DARK_BASE : Colors.white, 0.9),
    textTheme: _withLineHeight(GoogleFonts.alegreyaSansTextTheme(
        dark ? ThemeData(brightness: b).textTheme : base)),
    // Tabler-Icons auch dort, wo Flutter selbst Symbole setzt
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) => const Icon(AppIcons.arrow_left),
      closeButtonIconBuilder: (context) => const Icon(AppIcons.x),
    ),
  );
}

/// Fließtext überall mit demselben Zeilenabstand ([LINE_HEIGHT]).
TextTheme _withLineHeight(TextTheme t) => t.copyWith(
      bodyLarge: t.bodyLarge?.copyWith(height: LINE_HEIGHT),
      bodyMedium: t.bodyMedium?.copyWith(height: LINE_HEIGHT),
      bodySmall: t.bodySmall?.copyWith(height: LINE_HEIGHT),
    );
