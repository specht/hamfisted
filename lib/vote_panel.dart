// „Stimmt diese Erklärung?“ – Abstimmung unter einer Erklärung.
import 'package:flutter/material.dart';
import 'icons.dart';
import 'package:http/http.dart' as http;

import 'crowd.dart';
import 'data.dart';
import 'explanation.dart';
import 'my_votes.dart';

class HiveDeviceStore implements DeviceStore {
  @override
  String? get deviceId => GlobalData.configBox.get('crowd_device_id');

  @override
  String? get deviceToken => GlobalData.configBox.get('crowd_device_token');

  @override
  Future<void> save(String id, String token) async {
    await GlobalData.configBox.put('crowd_device_id', id);
    await GlobalData.configBox.put('crowd_device_token', token);
  }

  @override
  Future<void> clear() async {
    await GlobalData.configBox.delete('crowd_device_id');
    await GlobalData.configBox.delete('crowd_device_token');
  }
}

/// Auf dem Gerät gemerkte Kontaktangaben (zuletzt an den Server gesendet).
abstract class ContactStore {
  Contact get contact;
  Future<void> save(Contact c);

  /// Ob von diesem Gerät schon eine Stimme bekannt ist (dann gibt es im
  /// Menü die Übersicht „Deine Stimmen“).
  bool get hasVoted;
  Future<void> rememberVoted();

  /// Server kennt keine Stimme dieses Geräts (mehr): Menüeintrag ausblenden.
  Future<void> forgetVoted();
}

class HiveContactStore implements ContactStore {
  @override
  Contact get contact => Contact(
        name: GlobalData.configBox.get('contact_name') ?? '',
        email: GlobalData.configBox.get('contact_email') ?? '',
        credit: GlobalData.configBox.get('contact_credit') == true,
      );

  @override
  Future<void> save(Contact c) async {
    await GlobalData.configBox.put('contact_name', c.name);
    await GlobalData.configBox.put('contact_email', c.email);
    await GlobalData.configBox.put('contact_credit', c.credit);
  }

  @override
  bool get hasVoted => GlobalData.configBox.get('crowd_voted') == true;

  @override
  Future<void> rememberVoted() async {
    if (!hasVoted) await GlobalData.configBox.put('crowd_voted', true);
  }

  @override
  Future<void> forgetVoted() async {
    if (hasVoted) await GlobalData.configBox.delete('crowd_voted');
  }
}

CrowdClient? _defaultClient;
CrowdClient get defaultCrowdClient =>
    _defaultClient ??= CrowdClient(http.Client(), HiveDeviceStore());

/// Daumen hoch (grün) oder runter (rot), überall gleich für eine Stimme.
Widget voteIcon(Vote vote, {bool muted = false, double size = 20}) =>
    Builder(
      builder: (context) => Icon(
        vote == Vote.ok ? AppIcons.thumb_up : AppIcons.thumb_down,
        color: muted
            ? Colors.grey
            : (vote == Vote.ok ? context.green : context.red),
        size: size,
      ),
    );

/// Textknopf ohne Innenabstand an den Seiten: steht bündig mit dem Text
/// darüber statt eingerückt.
Widget flushTextButton(String label, VoidCallback? onPressed,
    {IconData? icon}) {
  final ButtonStyle style = TextButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size(0, 44),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  if (icon == null) {
    return TextButton(onPressed: onPressed, style: style, child: Text(label));
  }
  return TextButton.icon(
      onPressed: onPressed,
      style: style,
      icon: Icon(icon, size: 18),
      label: Text(label));
}

class VotePanel extends StatefulWidget {
  final String qid;

  /// Fassung der Erklärung, die angezeigt wird.
  final String hash;
  final CrowdClient? client;
  final ContactStore? contactStore;

  /// Frage schon richtig beantwortet (geht mit der Stimme an den Server).
  final bool answered;

  /// Verweis auf die Übersicht aller eigenen Stimmen zeigen (nicht in der
  /// Übersicht selbst).
  final bool linkToAllVotes;

  /// Volle Abstimmung („Ja, stimmt“ / „Nein, Fehler gefunden“), nur im
  /// Prüfmodus und bei den eigenen Stimmen. Sonst (beim Lernen) nur ein
  /// Link „Fehler gefunden?“: Bestätigen soll man bewusst, Fehler melden
  /// überall.
  final bool confirm;

  const VotePanel(
      {super.key,
      required this.qid,
      required this.hash,
      this.answered = false,
      this.linkToAllVotes = true,
      this.confirm = true,
      this.client,
      this.contactStore});

  @override
  State<VotePanel> createState() => _VotePanelState();
}

class _VotePanelState extends State<VotePanel> {
  VoteState? _state;
  String? _error;
  bool _busy = true;
  bool _changing = false;

  CrowdClient get _client => widget.client ?? defaultCrowdClient;
  late final ContactStore _contacts = widget.contactStore ?? HiveContactStore();

  Future<void> _editContact() async {
    final Contact? saved = await showDialog<Contact>(
      context: context,
      builder: (context) =>
          ContactDialog(initial: _contacts.contact, client: _client),
    );
    if (saved == null) return;
    await _contacts.save(saved);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    if (!widget.confirm && !_client.hasDevice) {
      // Nur „Fehler gefunden?“ und noch nie abgestimmt: Es gibt keine eigene
      // Meldung zu zeigen, also den Server gar nicht erst fragen. So meldet
      // sich ein Gerät erst an, wenn jemand wirklich mitmacht.
      _state = VoteState(hash: widget.hash, ok: 0, falsch: 0);
      _busy = false;
      return;
    }
    _run(() => _client.state(widget.qid));
  }

  Future<void> _run(Future<VoteState> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final VoteState s = await action();
      if (s.mine != null) await _contacts.rememberVoted();
      if (!mounted) return;
      setState(() {
        _state = s;
        _changing = false;
        // Server kennt eine andere Fassung als die App: nicht abstimmen
        if (s.hash != widget.hash) {
          _error = const CrowdException('erklaerung_geaendert').message;
        }
      });
    } on CrowdException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = const CrowdException('').message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Begründung direkt im Kasten statt in einem Dialog: beim Schreiben kann
  // man zur Erklärung hochscrollen.
  bool _writingReason = false;
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _startWrong() {
    setState(() {
      _reason.text = _state?.myReason ?? '';
      _writingReason = true;
    });
  }

  Future<void> _sendWrong() async {
    final String reason = _reason.text.trim();
    await _run(() => _client.vote(widget.qid, widget.hash, Vote.falsch, reason,
        answered: widget.answered));
    if (mounted && _error == null) setState(() => _writingReason = false);
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle small =
        TextStyle(fontSize: 13, color: context.mutedText, height: LINE_HEIGHT);
    final VoteState? s = _state;
    final bool canVote = s != null && s.hash == widget.hash && !_busy;
    final bool showButtons =
        canVote && (s.mine == null || _changing) && !_writingReason;
    final Contact contact = _contacts.contact;
    // Noch kein Stand vom Server (lädt oder nicht erreichbar): nichts zeigen.
    // Ohne Server gibt es nichts abzustimmen, eine Fehlermeldung hilft dann
    // niemandem.
    // Beim Lernen bleibt dann wenigstens der Weg per E-Mail.
    if (s == null) {
      if (widget.confirm || _busy) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: flushTextButton('Fehler gefunden?',
            () => reportExplanationError(context, widget.qid),
            icon: AppIcons.flag),
      );
    }
    final bool full = widget.confirm;
    // Eigene Stimme hier zeigen: im Prüfmodus jede, beim Lernen nur eine
    // Fehlermeldung
    final bool showMine = s.mine != null && (full || s.mine == Vote.falsch);

    // Kein eigener Kasten: durch eine Linie abgesetzt, bündig mit der
    // Erklärung darüber
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: full ? 24 : 12),
          if (full) ...[
            const Text('Stimmt diese Erklärung?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 2),
            Text(
                'Die Erklärungen hat eine KI entworfen. Damit sie '
                'verlässlich werden, prüfen wir sie gemeinsam mit allen, die '
                'die App nutzen: Lies sie kritisch und sag uns, ob sie stimmt. '
                '${contact.isEmpty ? 'Deine Stimme ist anonym.' : 'Deine Stimme wird mit deinen Angaben gespeichert.'}',
                style: small),
            const SizedBox(height: 8),
          ] else if (canVote && !showMine && !_writingReason)
            flushTextButton('Fehler gefunden?', _startWrong,
                icon: AppIcons.flag),
          if (full && showButtons)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _run(() => _client.vote(
                      widget.qid, widget.hash, Vote.ok, '',
                      answered: widget.answered)),
                  icon: voteIcon(Vote.ok),
                  label: const Text('Ja, stimmt'),
                ),
                OutlinedButton.icon(
                  onPressed: _startWrong,
                  icon: voteIcon(Vote.falsch),
                  label: const Text('Nein, Fehler gefunden'),
                ),
              ],
            ),
          if (_writingReason) ...[
            Text('Was ist falsch?',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            TextField(
              controller: _reason,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              maxLength: REASON_MAX,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                filled: true,
                fillColor: context.cardColor,
                counterText: '',
              ),
            ),
            Wrap(alignment: WrapAlignment.end, children: [
              TextButton(
                onPressed:
                    _busy ? null : () => setState(() => _writingReason = false),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: !_busy && _reason.text.trim().length >= REASON_MIN
                    ? _sendWrong
                    : null,
                child: const Text('Senden'),
              ),
            ]),
          ],
          if (showMine && !_changing && !_writingReason) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: voteIcon(s.mine!),
              ),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Deine Stimme: '),
                  TextSpan(
                    text: s.mine == Vote.ok ? 'stimmt' : 'fehlerhaft',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (s.mine == Vote.falsch && (s.myReason ?? '').isNotEmpty)
                    TextSpan(text: ' – „${s.myReason}“'),
                ])),
              ),
            ]),
            Wrap(spacing: 20, children: [
              flushTextButton(
                  'Ändern',
                  _busy
                      ? null
                      : full
                          ? () => setState(() => _changing = true)
                          : _startWrong),
              flushTextButton(
                  'Zurücknehmen',
                  _busy
                      ? null
                      : () => _run(() => _client.withdraw(widget.qid))),
              if (widget.linkToAllVotes)
                flushTextButton(
                    'Alle deine Stimmen',
                    () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (context) => MyVotesPage(
                            client: widget.client,
                            contactStore: widget.contactStore)))),
            ]),
          ],
          if (showMine && !_changing) ...[
            const Divider(height: 12),
            if (contact.isEmpty)
              flushTextButton(
                  'Name, Rufzeichen oder E-Mail angeben (freiwillig)',
                  _editContact,
                  icon: AppIcons.user_plus)
            else
              Row(children: [
                Expanded(
                  child: Text(
                    [
                          if (contact.name.isNotEmpty) contact.name,
                          if (contact.email.isNotEmpty) contact.email,
                        ].join(' · ') +
                        (contact.credit ? ' · darf genannt werden' : ''),
                    style: small,
                  ),
                ),
                flushTextButton('Ändern', _editContact),
              ]),
          ],
          if (_error != null) ...[
            Text(_error!,
                style: small.copyWith(
                    color: isInputProblem(_error!)
                        ? context.red
                        : context.mutedText)),
            Wrap(spacing: 20, children: [
              flushTextButton('Fehler anders melden',
                  () => reportExplanationError(context, widget.qid)),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Freiwillige Angaben: Name (für eine Nennung in der App) und E-Mail (für
/// Rückfragen). Das E-Mail-Feld bietet über das Autofill des Systems die
/// Adresse des Gerätekontos an, ohne dass die App sie selbst ausliest.
class ContactDialog extends StatefulWidget {
  final Contact initial;
  final CrowdClient client;
  const ContactDialog({super.key, required this.initial, required this.client});

  @override
  State<ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<ContactDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial.name);
  late final TextEditingController _email =
      TextEditingController(text: widget.initial.email);
  late bool _credit = widget.initial.credit;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  String? get _emailProblem {
    final String e = _email.text.trim();
    if (e.isEmpty || CONTACT_EMAIL_RE.hasMatch(e)) return null;
    return 'Bitte eine gültige E-Mail-Adresse angeben';
  }

  Future<void> _save(Contact c) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Contact saved = await widget.client.saveContact(c);
      if (mounted) Navigator.of(context).pop(saved);
    } on CrowdException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = const CrowdException('').message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle small =
        TextStyle(fontSize: 13, color: context.mutedText, height: LINE_HEIGHT);
    final bool hasName = _name.text.trim().isNotEmpty;
    final Contact c = Contact(
      name: _name.text.trim(),
      email: _email.text.trim(),
      credit: _credit && hasName,
    );
    return AlertDialog(
      title: const Text('Deine Angaben (freiwillig)'),
      scrollable: true,
      content: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Die App merkt sich deine Angaben und schickt sie mit deinen '
                'Stimmen mit. Mit E-Mail-Adresse können wir dir antworten, '
                'wenn wir eine Rückfrage haben oder einen Fehler korrigiert '
                'haben. Die Angaben werden nicht veröffentlicht und lassen '
                'sich hier jederzeit löschen. Dein Lernfortschritt bleibt '
                'auf diesem Gerät.',
                style: small),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: CONTACT_NAME_MAX,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Name und/oder Rufzeichen',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _email,
              maxLength: CONTACT_EMAIL_MAX,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'E-Mail-Adresse',
                border: const OutlineInputBorder(),
                errorText: _emailProblem,
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _credit && hasName,
              onChanged:
                  hasName ? (v) => setState(() => _credit = v ?? false) : null,
              title: const Text(
                  'Wenn meine Rückmeldungen helfen, darf mein Name in der App '
                  'unter „Danke“ stehen.'),
            ),
            if (_error != null)
              Text(_error!,
                  style: small.copyWith(
                      color: isInputProblem(_error!)
                          ? context.red
                          : context.mutedText)),
          ],
        ),
      ),
      actions: [
        if (!widget.initial.isEmpty)
          TextButton(
            onPressed: _busy ? null : () => _save(const Contact()),
            child: const Text('Löschen'),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _busy || _emailProblem != null || c.isEmpty
              ? null
              : () => _save(c),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
