import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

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
    return MaterialApp(
      title: 'Amateurfunkprüfung',
      debugShowCheckedModeBanner: false,
      navigatorKey: kScreenshotMode ? screenshotNavigator : null,
      // showPerformanceOverlay: true,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: PRIMARY, brightness: Brightness.light),
        textTheme: _withLineHeight(GoogleFonts.alegreyaSansTextTheme(textTheme)),
        // Tabler-Icons auch dort, wo Flutter selbst Symbole setzt
        actionIconTheme: ActionIconThemeData(
          backButtonIconBuilder: (context) =>
              const Icon(TablerIcons.arrow_left),
          closeButtonIconBuilder: (context) => const Icon(TablerIcons.x),
        ),
      ),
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
    );
  }
}

/// Fließtext überall mit demselben Zeilenabstand ([LINE_HEIGHT]).
TextTheme _withLineHeight(TextTheme t) => t.copyWith(
      bodyLarge: t.bodyLarge?.copyWith(height: LINE_HEIGHT),
      bodyMedium: t.bodyMedium?.copyWith(height: LINE_HEIGHT),
      bodySmall: t.bodySmall?.copyWith(height: LINE_HEIGHT),
    );
