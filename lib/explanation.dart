import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'icons.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'aid.dart';
import 'crowd.dart';
import 'data.dart';
import 'lists.dart';
import 'laws.dart';
import 'math_text.dart';
import 'screenshot_mode.dart';
import 'vote_panel.dart';

const String GITHUB_ISSUES_URL =
    'https://github.com/specht/hamfisted/issues/new';
const String FEEDBACK_MAIL = 'specht@gymnasiumsteglitz.de';

/// Erklärung zu einer Frage aus data/explanations.json, oder null.
Map<String, dynamic>? explanationFor(String qid) {
  return GlobalData.explanations[qid];
}

String displayQid(String qid) {
  String s = qid.replaceFirst('${ROOT_HID}_', '');
  if (s.endsWith('E') || s.endsWith('A')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

enum ExplanationState { checked, confirmed, calculationChecked, draft }

ExplanationState explanationState(Map<String, dynamic> e) {
  if (e['status'] == 'geprueft') return ExplanationState.checked;
  if (e['status'] == 'bestaetigt') return ExplanationState.confirmed;
  if (e['rechnung_geprueft'] == true) {
    return ExplanationState.calculationChecked;
  }
  return ExplanationState.draft;
}

/// `$...$` (inline) und `$$...$$` (abgesetzt) als Formeln erkennen.
class MathSyntax extends md.InlineSyntax {
  MathSyntax() : super(r'\$\$(.+?)\$\$|\$(.+?)\$');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final bool display = match[1] != null;
    final md.Element el =
        md.Element.text('math', display ? match[1]! : match[2]!);
    el.attributes['display'] = display ? '1' : '0';
    parser.addNode(el);
    return true;
  }
}

class MathBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfterWithContext(BuildContext context, md.Element element,
      TextStyle? preferredStyle, TextStyle? parentStyle) {
    final String tex = element.textContent;
    final bool display = element.attributes['display'] == '1';
    final TextStyle style = parentStyle ?? DefaultTextStyle.of(context).style;
    if (display) {
      // Umbruch an Rechenzeichen, zu breite Teile verkleinert: nie seitlich
      // scrollen
      return DisplayMath(tex, style: style);
    }
    // Als Spans zurückgeben, damit die Formel im Fließtext bleibt
    return Text.rich(TextSpan(children: mathSpans(tex, style)));
  }
}

/// Markdown mit LaTeX-Formeln.
class MarkdownWithMath extends StatelessWidget {
  final String data;
  const MarkdownWithMath(this.data, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MarkdownBody(
      data: keepNumbersWithUnitsOutsideMath(data),
      inlineSyntaxes: [MathSyntax()],
      builders: {'math': MathBuilder()},
      onTapLink: (text, href, title) {
        if (href != null) openLawUrl(context, href);
      },
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: theme.textTheme.bodyMedium
            ?.copyWith(fontSize: 15, height: LINE_HEIGHT),
        h2: theme.textTheme.titleMedium
            ?.copyWith(color: context.accent, fontWeight: FontWeight.bold),
        h2Padding: const EdgeInsets.only(top: 12),
        blockSpacing: 10,
        // Listen ohne Punkte: jeder Eintrag beginnt fett mit der Antwort und
        // steht als eigener Absatz
        listIndent: 0,
        listBulletPadding: EdgeInsets.zero,
      ),
      bulletBuilder: (_) => const SizedBox.shrink(),
    );
  }
}

class ExplanationStatusChip extends StatelessWidget {
  final Map<String, dynamic> explanation;
  const ExplanationStatusChip(this.explanation, {super.key});

  @override
  Widget build(BuildContext context) {
    late final String label;
    late final IconData icon;
    late final Color color;
    switch (explanationState(explanation)) {
      case ExplanationState.checked:
        final List names = explanation['geprueft_von'] ?? [];
        label = names.isEmpty ? 'Geprüft' : 'Geprüft von ${names.join(', ')}';
        icon = AppIcons.rosette_discount_check;
        color = context.green;
      case ExplanationState.confirmed:
        label = 'Von ${explanation['bestaetigt_stimmen']} Lernenden bestätigt';
        icon = AppIcons.users;
        color = context.green;
      // Dass die Rechnung maschinell geprüft ist, setzt man bei einer
      // Erklärung voraus; die App erwähnt es nicht eigens.
      case ExplanationState.calculationChecked:
      case ExplanationState.draft:
        label = 'Entwurf · noch nicht bestätigt';
        icon = AppIcons.pencil;
        color = const Color(0xffb07d00);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label,
              style:
                  TextStyle(fontSize: 12, color: color, height: LINE_HEIGHT)),
        ),
      ],
    );
  }
}

Future<void> reportExplanationError(BuildContext context, String qid) async {
  final String nr = displayQid(qid);
  String version = '';
  try {
    final info = await PackageInfo.fromPlatform();
    version = '${info.version}+${info.buildNumber}';
  } catch (_) {}
  final String title = 'Erklärung zu $nr fehlerhaft';
  final String body = 'Frage: $nr\nApp-Version: $version\n\n'
      'Was ist falsch an der Erklärung?\n\n';
  final Uri issue = Uri.parse(GITHUB_ISSUES_URL)
      .replace(queryParameters: {'title': title, 'body': body});
  final Uri mail = Uri(
    scheme: 'mailto',
    path: FEEDBACK_MAIL,
    query: 'subject=${Uri.encodeComponent(title)}'
        '&body=${Uri.encodeComponent(body)}',
  );
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Fehler in der Erklärung zu $nr melden',
                style: Theme.of(context).textTheme.titleMedium),
          ),
          ListTile(
            leading: const Icon(AppIcons.bug),
            title: const Text('Auf GitHub melden'),
            subtitle: const Text('Öffnet ein vorausgefülltes Issue'),
            onTap: () {
              Navigator.of(context).pop();
              launchUrl(issue, mode: LaunchMode.externalApplication);
            },
          ),
          ListTile(
            leading: const Icon(AppIcons.mail),
            title: const Text('Per E-Mail melden'),
            subtitle: const Text(FEEDBACK_MAIL),
            onTap: () {
              Navigator.of(context).pop();
              launchUrl(mail);
            },
          ),
        ],
      ),
    ),
  );
}

/// Sprungziel in den Hilfsmitteln für eine exportierte Quelle mit
/// `hilfsmittel_bild`.
AidTarget aidTargetForSource(Map q) {
  final List? box = q['box'] as List?;
  return AidTarget(q['hilfsmittel_bild'], (q['x'] as num).toDouble(),
      (q['y'] as num).toDouble(),
      width: (q['w'] as num? ?? 0.5).toDouble(),
      marks: [
        if (box != null)
          Rect.fromLTWH(_d(box[0]), _d(box[1]), _d(box[2]), _d(box[3]))
      ]);
}

/// Quellenangaben; Hilfsmittel-Abschnitte und Links lassen sich antippen.
class SourceList extends StatelessWidget {
  final List quellen;
  const SourceList(this.quellen, {super.key});

  @override
  Widget build(BuildContext context) {
    final TextStyle style = TextStyle(fontSize: 13, color: context.mutedText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Quellen', style: style.copyWith(fontWeight: FontWeight.bold)),
        for (final q in quellen) _source(context, q, style),
      ],
    );
  }

  Widget _source(BuildContext context, dynamic q, TextStyle style) {
    // Ältere Exporte: reine Strings
    if (q is String) q = {'text': q};
    final String text = q['text'] ?? '';
    VoidCallback? onTap;
    IconData icon = AppIcons.notes;
    if (q['hilfsmittel_bild'] != null) {
      icon = AppIcons.book;
      final AidTarget target = aidTargetForSource(q);
      onTap = () => Navigator.of(context).pushNamed('/aid', arguments: target);
    } else if (q['liste'] != null) {
      icon = AppIcons.table;
      onTap = () => openList(context, q['liste'], row: q['zeile']);
    } else if (q['url'] != null && lawTargetForUrl(q['url']) != null) {
      // Gesetz liegt in der App: dort öffnen, auch ohne Netz
      icon = AppIcons.section_sign;
      onTap = () => openLawUrl(context, q['url']);
    } else if (q['url'] != null) {
      icon = AppIcons.external_link;
      onTap = () =>
          launchUrl(Uri.parse(q['url']), mode: LaunchMode.externalApplication);
    }
    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: onTap != null ? context.accent : Colors.grey),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: onTap == null
                  ? style
                  : style.copyWith(
                      color: context.accent,
                      decoration: TextDecoration.underline,
                      decorationColor: context.accent.withValues(alpha: 0.4)),
            ),
          ),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// Aufklappbare Karte mit der Erklärung zu einer Frage.
/// Woher die Erklärung stammt und wie weit sie geprüft ist.
String explanationOrigin(Map<String, dynamic> e) {
  switch (explanationState(e)) {
    case ExplanationState.checked:
      return 'Erklärung von einer KI entworfen und von Menschen geprüft.';
    case ExplanationState.confirmed:
      return 'Erklärung von einer KI entworfen. '
          '${e['bestaetigt_stimmen']} Lernende haben sie nach richtiger Antwort '
          'als stimmig bewertet, ohne offenen Einwand.';
    case ExplanationState.calculationChecked:
    case ExplanationState.draft:
      return 'Erklärung von einer KI entworfen und noch nicht von Menschen '
          'geprüft. '
          'Bitte kritisch lesen.';
  }
}

class ExplanationCard extends StatelessWidget {
  final String qid;
  final bool expanded;
  final ValueChanged<bool> onExpansionChanged;

  /// Ob die Frage schon richtig beantwortet ist. Abstimmen geht immer (die
  /// Erklärung verrät die Antwort ohnehin); mitgeschickt wird es als Hinweis
  /// für die Auswertung.
  final bool answered;
  final CrowdClient? voteClient;
  final ContactStore? contactStore;

  /// Siehe [VotePanel.linkToAllVotes].
  final bool linkToAllVotes;

  /// Siehe [VotePanel.confirm]: volle Abstimmung statt nur „Fehler gefunden?“.
  final bool confirm;

  const ExplanationCard({
    super.key,
    required this.qid,
    required this.expanded,
    required this.onExpansionChanged,
    this.answered = false,
    this.linkToAllVotes = true,
    this.confirm = false,
    this.voteClient,
    this.contactStore,
  });

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic>? e = explanationFor(qid);
    if (e == null) return const SizedBox.shrink();
    final List quellen = e['quellen'] ?? [];
    return Card(
      elevation: 1,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => onExpansionChanged(!expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Icon(AppIcons.bulb, color: context.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(expanded ? 'Erklärung' : 'Erklärung anzeigen',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        ExplanationStatusChip(e),
                      ],
                    ),
                  ),
                  Icon(expanded ? AppIcons.chevron_up : AppIcons.chevron_down),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: MarkdownWithMath(e['md']),
            ),
            if (quellen.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: SourceList(quellen),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(explanationOrigin(e),
                  style: TextStyle(fontSize: 13, color: context.mutedText)),
            ),
            // Store-Bilder: ohne Server zeigte die Abstimmung nur einen Fehler
            if (kScreenshotMode)
              const SizedBox(height: 16)
            else if (e['hash'] is String)
              VotePanel(
                  key: ValueKey('vote_$qid'),
                  qid: qid,
                  hash: e['hash'],
                  answered: answered,
                  linkToAllVotes: linkToAllVotes,
                  confirm: confirm,
                  client: voteClient,
                  contactStore: contactStore)
            else
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: TextButton.icon(
                    onPressed: () => reportExplanationError(context, qid),
                    icon: const Icon(AppIcons.flag, size: 18),
                    label: const Text('Erklärung falsch?'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

double _d(Object? v) => (v as num).toDouble();
