import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';

/// Link auf der Seite, der statt einer Adresse die Lizenzübersicht öffnet
const String _LICENSES_LINK = 'app:lizenzen';

class About extends StatefulWidget {
  const About({super.key});

  @override
  State<About> createState() => _AboutState();
}

class _AboutState extends State<About> {
  String version = "n/a";
  void getVersionInfo() async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    setState(() {
      version = packageInfo.version;
    });
  }

  @override
  void initState() {
    super.initState();
    getVersionInfo();
  }

  /// Wo man die App bewerten kann; im Web beide Stores
  String get _store {
    if (kIsWeb) return 'Play Store oder App Store';
    return defaultTargetPlatform == TargetPlatform.iOS
        ? 'App Store'
        : 'Play Store';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tint(PRIMARY, 0.9),
      appBar: AppBar(
        title: const Text("Über diese App"),
        backgroundColor: PRIMARY,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: textColumnWidth),
            child: Html(
              data: "<h2>Hamfisted</h2>"
                  "<p>App zur Vorbereitung auf die Amateurfunkprüfung. "
                  "Implementiert von Michael Specht, inhaltliche Beratung von "
                  "Lars DO5VL.</p>"
                  "<h3>Fragen und Hilfsmittel</h3>"
                  "<p>Die Prüfungsfragen (3. Auflage, März 2024) und die "
                  "Hilfsmittel für die Prüfung (Stand 12.06.2024) stammen von der "
                  "<a href='https://www.bundesnetzagentur.de/DE/Fachthemen/Telekommunikation/Frequenzen/SpezielleAnwendungen/Amateurfunk/start.html'>Bundesnetzagentur</a>. "
                  "In der Prüfung gilt allein der amtliche Fragenkatalog.</p>"
                  "<h3>Erklärungen</h3>"
                  "<p>Zu jeder Frage gibt es eine Erklärung: warum die richtige "
                  "Antwort stimmt und warum die anderen nicht. Wer versteht, "
                  "warum eine Antwort richtig ist, muss weniger auswendig lernen "
                  "und erkennt die Frage auch in anderer Form wieder.</p>"
                  "<p>Die Erklärungen hat eine KI (Claude von Anthropic) "
                  "entworfen, für jede Frage einzeln und mit Quellen, die unter "
                  "jeder Erklärung stehen: vor allem die Hilfsmittel, die "
                  "Gesetzestexte und Nachschlagewerke wie Wikipedia. Einiges "
                  "wird dabei maschinell abgesichert:</p>"
                  "<ul>"
                  "<li>Jeder Rechenweg wird von einem Programm nachgerechnet und "
                  "muss die richtige Antwort ergeben.</li>"
                  "<li>Verweise auf Gesetze und Hilfsmittel müssen auf eine "
                  "vorhandene Stelle zeigen, alle Links werden abgerufen.</li>"
                  "<li>Texte aus Lehrgängen oder Lernseiten werden nicht "
                  "übernommen.</li>"
                  "</ul>"
                  "<p>Trotzdem kann eine Erklärung Fehler enthalten. Deshalb "
                  "zeigt jede Erklärung, ob sie schon bestätigt ist:</p>"
                  "<ul>"
                  "<li><b>Entwurf · noch nicht bestätigt:</b> von der KI "
                  "entworfen, noch nicht von Lernenden bestätigt. Bitte "
                  "kritisch lesen.</li>"
                  "<li><b>Von Lernenden bestätigt:</b> mindestens fünf "
                  "Lernende, die die Frage richtig beantwortet haben, fanden "
                  "die Erklärung stimmig, und es gibt keinen offenen "
                  "Einwand.</li>"
                  "</ul>"
                  "<p>Du kannst helfen: Unter jeder Erklärung kannst du einen Fehler "
                  "melden. Jeder Einwand wird gelesen und an den Quellen "
                  "geprüft. Ist er berechtigt, wird die Erklärung korrigiert, "
                  "und die Abstimmung beginnt für die neue Fassung von vorn. "
                  "Im Zweifel gilt der Fragenkatalog.</p>"
                  "<p>Bestätigt werden Erklärungen im Menü unter „Erklärungen "
                  "prüfen“: erst die Frage beantworten, dann die Erklärung "
                  "lesen und sagen, ob sie stimmt.</p>"
                  "<h3>Weitere Inhalte</h3>"
                  "<ul>"
                  "<li><b>Gesetze und Verordnungen</b> (AFuG, AFuV, BEMFV, EMVG, "
                  "FuAG, TKG, TDDDG): amtliche Texte von "
                  "<a href='https://www.gesetze-im-internet.de'>gesetze-im-internet.de</a> "
                  "(Bundesministerium der Justiz), Stand jeweils beim Gesetz "
                  "angegeben.</li>"
                  "<li><b>Q-Gruppen, Betriebsabkürzungen, Buchstabieralphabet "
                  "und Landeskenner:</b> eigene Zusammenstellung nach den "
                  "Radio Regulations der ITU und der Empfehlung ITU-R M.1172, "
                  "deutsche Übersetzungen von uns. Kein amtliches Hilfsmittel "
                  "der Prüfung.</li>"
                  "<li><b>Grafiken:</b> <a href='https://freepik.com'>freepik.com</a></li>"
                  "<li><b>Schriften und Programmbibliotheken:</b> "
                  "<a href='$_LICENSES_LINK'>Lizenzen anzeigen</a></li>"
                  "</ul>"
                  "<h3>Kontakt</h3>"
                  "<p><b>Version:</b> $version<br>"
                  "<b>Quelltext:</b> <a href='https://github.com/specht/hamfisted'>github.com/specht/hamfisted</a><br>"
                  "<b>E-Mail:</b> <a href='mailto:specht@gymnasiumsteglitz.de'>specht@gymnasiumsteglitz.de</a><br>"
                  "<a href='https://hamfisted.nhcham.org/impressum.html'>Impressum</a> · "
                  "<a href='https://hamfisted.nhcham.org/datenschutz.html'>Datenschutzerklärung</a></p>"
                  "<p>Falls du deine Prüfung mit Hilfe der App bestanden hast, "
                  "würde ich mich über eine Nachricht oder eine Bewertung im "
                  "$_store freuen!</p>",
              style: {
                'body': Style(lineHeight: const LineHeight(LINE_HEIGHT)),
                'h3': Style(color: context.accent),
                // Listen nur leicht eingerückt, Punkt bündig unter dem Text
                'ul': Style(padding: HtmlPaddings.only(left: 14)),
                'li': Style(margin: Margins.only(bottom: 4)),
              },
              onLinkTap: (url, attributes, element) {
                if (url == _LICENSES_LINK) {
                  showLicensePage(
                      context: context,
                      applicationName: 'Hamfisted',
                      applicationVersion: version);
                  return;
                }
                launchUrl(Uri.parse(url!));
              },
            ),
          ),
        ),
      ),
    );
  }
}
