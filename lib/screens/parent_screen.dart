import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../widgets/common.dart';

/// Asks for the parent PIN (or creates one the first time), then opens
/// the parent settings.
Future<void> openParentArea(BuildContext context) async {
  final state = context.read<AppState>();
  if (!state.hasPin) {
    final pin = await _askPin(context, title: 'Create a parent PIN', confirm: true);
    if (pin == null) return;
    await state.setPin(pin);
  } else {
    final pin = await _askPin(context, title: 'Parent PIN');
    if (pin == null) return;
    if (!state.checkPin(pin)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wrong PIN')));
      }
      return;
    }
  }
  if (context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ParentScreen()));
  }
}

Future<String?> _askPin(BuildContext context, {required String title, bool confirm = false}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PinDialog(title: title, confirm: confirm),
  );
}

class _PinDialog extends StatefulWidget {
  final String title;
  final bool confirm;
  const _PinDialog({required this.title, required this.confirm});

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;

  void _submit() {
    if (_a.text.length < 4) {
      setState(() => _error = 'Use at least 4 digits');
      return;
    }
    if (widget.confirm && _a.text != _b.text) {
      setState(() => _error = "PINs don't match");
      return;
    }
    Navigator.of(context).pop(_a.text);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(labelText: label, counterText: '');
    return AlertDialog(
      title: Text(widget.title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.confirm)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Grown-ups use this PIN to choose channels and change settings.'),
          ),
        TextField(
          controller: _a,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: deco('PIN'),
          onSubmitted: (_) => widget.confirm ? null : _submit(),
        ),
        if (widget.confirm)
          TextField(
            controller: _b,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 8,
            decoration: deco('Type it again'),
            onSubmitted: (_) => _submit(),
          ),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}

class ParentScreen extends StatefulWidget {
  const ParentScreen({super.key});

  @override
  State<ParentScreen> createState() => _ParentScreenState();
}

class _ParentScreenState extends State<ParentScreen> {
  final _input = TextEditingController();
  bool _adding = false;

  Future<void> _add() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    setState(() => _adding = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ch = await context.read<AppState>().addChannel(text);
      _input.clear();
      messenger.showSnackBar(SnackBar(content: Text('Added ${ch.title}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text(kIsWeb
            ? 'Adding channels works in the phone app only.'
            : "Couldn't find that channel. Paste a link like youtube.com/@name"),
      ));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final mb = (state.savedBytes / (1024 * 1024)).toStringAsFixed(0);
    return Scaffold(
      appBar: AppBar(title: const Text('Parent settings')),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        const _Section('Approved channels'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('Home, Shorts and Search only show videos from these channels. '
              'Paste a channel link, an @handle, or a link to any video from the channel.'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                decoration: const InputDecoration(
                  hintText: 'youtube.com/@channel',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _adding ? null : _add,
              child: _adding
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Add'),
            ),
          ]),
        ),
        if (state.channels.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No channels yet.')),
        for (final c in state.channels)
          ListTile(
            leading: c.logoUrl.isEmpty
                ? const CircleAvatar(child: Icon(Icons.tv))
                : CircleAvatar(backgroundImage: CachedNetworkImageProvider(c.logoUrl)),
            title: Text(c.title),
            trailing: IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: Text('Remove ${c.title}?'),
                    content: const Text('Its videos will be hidden, including saved ones.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
                    ],
                  ),
                );
                if (ok == true) await state.removeChannel(c.id);
              },
            ),
          ),
        const Divider(height: 32),
        const _Section('Offline'),
        SwitchListTile(
          title: const Text('Save watched videos to the phone'),
          subtitle: Text(kIsWeb
              ? 'Not available in the browser version'
              : 'Every video watched online is saved so it can play without internet. '
                  'Note: YouTube’s terms don’t allow downloading outside YouTube Premium.'),
          value: state.downloadsEnabled && !kIsWeb,
          onChanged: kIsWeb ? null : state.setDownloadsEnabled,
        ),
        SwitchListTile(
          title: const Text('Offline mode'),
          subtitle: const Text('Only show saved videos, even when there is internet.'),
          value: state.forceOffline,
          onChanged: state.setForceOffline,
        ),
        ListTile(
          title: Text('${state.savedVideos.length} videos saved · $mb MB'),
          trailing: TextButton(
            onPressed: state.savedBytes == 0
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: const Text('Delete all saved videos?'),
                        content: const Text('They will need internet to watch again.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
                        ],
                      ),
                    );
                    if (ok == true) await state.deleteAllDownloads();
                  },
            child: const Text('Delete all'),
          ),
        ),
        const Divider(height: 32),
        const _Section('PIN'),
        ListTile(
          leading: const Icon(Icons.lock_reset_rounded),
          title: const Text('Change parent PIN'),
          onTap: () async {
            final pin = await _askPin(context, title: 'New parent PIN', confirm: true);
            if (pin != null) {
              await state.setPin(pin);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN changed')));
              }
            }
          },
        ),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: kBrandRed)),
      );
}
