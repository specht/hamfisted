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

CrowdClient? _defaultClient;
CrowdClient get defaultCrowdClient =>
    _defaultClient ??= CrowdClient(http.Client(), HiveDeviceStore());

class VotePanel extends StatefulWidget {
  final String qid;

  /// Fassung der Erklärung, die angezeigt wird.
  final String hash;
  final CrowdClient? client;

  const VotePanel(
      {super.key, required this.qid, required this.hash, this.client});

  @override
  State<VotePanel> createState() => _VotePanelState();
}

class _VotePanelState extends State<VotePanel> {
  VoteState? _state;
  String? _error;
  bool _busy = true;
  bool _changing = false;

  CrowdClient get _client => widget.client ?? defaultCrowdClient;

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
              'Deine Stimme ist anonym und hilft, Fehler zu finden. '
              'Geprüft wird eine Erklärung trotzdem erst von Menschen.',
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
