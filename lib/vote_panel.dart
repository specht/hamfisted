// „Stimmt diese Erklärung?“ – Abstimmung unter einer Erklärung.
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'crowd.dart';
import 'data.dart';
import 'explanation.dart';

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
}

CrowdClient? _defaultClient;
CrowdClient get defaultCrowdClient =>
    _defaultClient ??= CrowdClient(http.Client(), HiveDeviceStore());

class VotePanel extends StatefulWidget {
  final String qid;

  /// Fassung der Erklärung, die angezeigt wird.
  final String hash;
  final CrowdClient? client;
  final ContactStore? contactStore;

  const VotePanel(
      {super.key,
      required this.qid,
      required this.hash,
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
  late final ContactStore _contacts =
      widget.contactStore ?? HiveContactStore();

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
    _run(() => _client.state(widget.qid));
  }

  Future<void> _run(Future<VoteState> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final VoteState s = await action();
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

  Future<void> _voteWrong() async {
    final String? reason = await showDialog<String>(
      context: context,
      builder: (context) => _ReasonDialog(initial: _state?.myReason ?? ''),
    );
    if (reason == null) return;
    _run(() => _client.vote(widget.qid, widget.hash, Vote.falsch, reason));
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle small =
        TextStyle(fontSize: 13, color: Colors.grey[700], height: LINE_HEIGHT);
    final VoteState? s = _state;
    final bool canVote = s != null && s.hash == widget.hash && !_busy;
    final bool showButtons = canVote && (s.mine == null || _changing);
    final Contact contact = _contacts.contact;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: Color.lerp(PRIMARY, Colors.white, 0.93),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Stimmt diese Erklärung?',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 2),
          Text(
              contact.isEmpty
                  ? 'Deine Stimme ist anonym und hilft, Fehler zu finden. '
                      'Geprüft wird eine Erklärung trotzdem erst von Menschen.'
                  : 'Deine Stimme hilft, Fehler zu finden. Geprüft wird eine '
                      'Erklärung trotzdem erst von Menschen.',
              style: small),
          const SizedBox(height: 8),
          if (_busy && s == null)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          if (showButtons)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _run(() => _client.vote(
                      widget.qid, widget.hash, Vote.ok, '')),
                  icon: const Icon(Icons.check, color: GREEN),
                  label: const Text('Ja, stimmt'),
                ),
                OutlinedButton.icon(
                  onPressed: _voteWrong,
                  icon: const Icon(Icons.close, color: RED),
                  label: const Text('Nein, Fehler gefunden'),
                ),
              ],
            ),
          if (s != null && s.mine != null && !_changing) ...[
            Text.rich(TextSpan(children: [
              const TextSpan(text: 'Deine Stimme: '),
              TextSpan(
                text: s.mine == Vote.ok ? 'stimmt' : 'fehlerhaft',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (s.mine == Vote.falsch && (s.myReason ?? '').isNotEmpty)
                TextSpan(text: ' – „${s.myReason}“'),
            ])),
            Wrap(children: [
              TextButton(
                onPressed:
                    _busy ? null : () => setState(() => _changing = true),
                child: const Text('Ändern'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _client.withdraw(widget.qid)),
                child: const Text('Zurücknehmen'),
              ),
            ]),
          ],
          if (s != null && s.mine != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                  'Bisher: ${s.ok} × stimmt, ${s.falsch} × fehlerhaft',
                  style: small),
            ),
          if (s != null && s.mine != null && !_changing) ...[
            const Divider(height: 12),
            if (contact.isEmpty)
              TextButton.icon(
                onPressed: _editContact,
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: const Text('Name oder E-Mail angeben (freiwillig)'),
              )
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
                TextButton(
                    onPressed: _editContact, child: const Text('Ändern')),
              ]),
          ],
          if (_error != null) ...[
            Text(_error!, style: small.copyWith(color: RED)),
            Wrap(children: [
              if (s == null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() => _client.state(widget.qid)),
                  child: const Text('Erneut versuchen'),
                ),
              TextButton(
                onPressed: () => reportExplanationError(context, widget.qid),
                child: const Text('Fehler anders melden'),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  final String initial;
  const _ReasonDialog({required this.initial});

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool ok = _controller.text.trim().length >= REASON_MIN;
    return AlertDialog(
      title: const Text('Was ist falsch?'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: REASON_MAX,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          hintText: 'z. B. „Im zweiten Schritt muss durch 2 geteilt werden, '
              'nicht mal 2.“',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: ok
              ? () => Navigator.of(context).pop(_controller.text.trim())
              : null,
          child: const Text('Senden'),
        ),
      ],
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
        TextStyle(fontSize: 13, color: Colors.grey[700], height: LINE_HEIGHT);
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
                'Mit E-Mail-Adresse können wir dir antworten, wenn wir zu '
                'deiner Rückmeldung eine Frage haben oder einen Fehler '
                'korrigiert haben. Die Angaben gelten für alle deine Stimmen, '
                'werden nicht veröffentlicht und lassen sich hier jederzeit '
                'löschen.',
                style: small),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: CONTACT_NAME_MAX,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Name oder Rufzeichen',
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
              onChanged: hasName
                  ? (v) => setState(() => _credit = v ?? false)
                  : null,
              title: const Text(
                  'Wenn meine Rückmeldungen helfen, darf mein Name in der App '
                  'unter „Danke“ stehen.'),
            ),
            if (_error != null) Text(_error!, style: small.copyWith(color: RED)),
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
          onPressed:
              _busy || _emailProblem != null || c.isEmpty ? null : () => _save(c),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
