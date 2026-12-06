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

  String? _progress;

  Future<void> _add() async {
    final entries = AppState.splitChannelInput(_input.text);
    if (entries.isEmpty) return;
    setState(() {
      _adding = true;
      _progress = entries.length > 1 ? 'Looking up 0 of ${entries.length}…' : null;
    });
    final state = context.read<AppState>();
    try {
      final r = await state.addChannels(entries, onProgress: (done, total) {
        if (mounted && total > 1) setState(() => _progress = 'Looking up $done of $total…');
      });
      // Keep only the entries that failed in the box, so they can be fixed.
      _input.text = r.failed.join('\n');
      if (!mounted) return;
      if (entries.length == 1 && r.failed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(r.added.isNotEmpty ? 'Added ${r.added.first}' : '${r.alreadyThere.first} is already on the list'),
        ));
      } else {
        await showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text('Added ${r.added.length} of ${entries.length}'),
            content: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (r.added.isNotEmpty) _resultGroup('Added', r.added, Colors.green.shade700),
                if (r.alreadyThere.isNotEmpty) _resultGroup('Already on the list', r.alreadyThere, Colors.grey.shade700),
                if (r.failed.isNotEmpty) ...[
                  _resultGroup("Couldn't find", r.failed, Colors.red.shade700),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('These are left in the box. Use a link like youtube.com/@name.'),
                  ),
                ],
              ]),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _adding = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _editGithubKey(AppState state) async {
    final ctl = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('GitHub key'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'On GitHub: Settings → Developer settings → Fine-grained tokens → Generate new token.\n'
              '• Repository access: only the repo with the channel list\n'
              '• Permissions: Contents → Read and write\n'
              'Then paste the token here. It stays on this phone.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctl,
              obscureText: true,
              decoration: const InputDecoration(hintText: 'github_pat_…', border: OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          if (state.hasGithubKey)
            TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove key')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    ctl.dispose();
    if (key != null) await state.setGithubKey(key);
  }

  Future<void> _editListUrl(AppState state) async {
    final ctl = TextEditingController(text: state.channelListUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Channel list file'),
        content: TextField(
          controller: ctl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'https://github.com/you/repo/blob/main/channel_list.md',
            helperText: 'A GitHub file link or any web link to a text file. Leave empty to turn off.',
            helperMaxLines: 2,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    ctl.dispose();
    if (url != null) await state.setChannelListUrl(url);
  }

  Widget _resultGroup(String title, List<String> items, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
          for (final t in items) Text('• $t'),
        ]),
      );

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
          child: Text('Home and Search only show videos from these channels (never Shorts). '
              'Paste channel links, @handles, or links to any video from each channel.'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _input,
              enabled: !_adding,
              minLines: 3,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                hintText: '@channelOne\n@channelTwo\nyoutube.com/@channelThree',
                helperText: 'Add one channel or many: put each on its own line.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              if (_progress != null)
                Expanded(child: Text(_progress!, style: TextStyle(color: Colors.grey.shade700)))
              else
                const Spacer(),
              FilledButton.icon(
                onPressed: _adding ? null : _add,
                icon: _adding
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.playlist_add_rounded),
                label: const Text('Add channels'),
              ),
            ]),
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
        const _Section('Channel list file'),
        ListTile(
          leading: const Icon(Icons.sync_rounded),
          title: Text(state.channelListUrl.isEmpty ? 'Not set' : state.channelListUrl,
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          subtitle: Text(
            'Channels added to this file are approved automatically. Checked when the app opens and every 30 minutes.'
            '${state.channelListStatus != null ? '\n${state.channelListStatus}' : ''}',
          ),
          isThreeLine: true,
          onTap: () => _editListUrl(state),
          trailing: state.syncingList
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(
                  tooltip: 'Check now',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: state.syncChannelList,
                ),
        ),
        ListTile(
          leading: Icon(state.hasGithubKey ? Icons.key_rounded : Icons.key_off_rounded),
          title: Text(state.hasGithubKey ? 'GitHub key saved' : 'GitHub key not set'),
          subtitle: const Text('Needed for a private repo, and to save channels you add here into the file.'),
          trailing: TextButton(
            onPressed: () => _editGithubKey(state),
            child: Text(state.hasGithubKey ? 'Change' : 'Add'),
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
