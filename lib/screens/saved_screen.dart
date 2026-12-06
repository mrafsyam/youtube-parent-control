import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../widgets/common.dart';
import 'watch_screen.dart';

/// Everything saved on the phone. Works with no internet.
class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final saved = state.savedVideos.map((d) => d.video).toList();
    final inProgress = state.downloading.keys.toList();

    if (saved.isEmpty && inProgress.isEmpty) {
      return EmptyMessage(
        icon: Icons.download_for_offline_rounded,
        title: 'Nothing saved yet',
        body: state.canDownload
            ? 'Every video you watch is saved here, so you can watch it again without internet.'
            : 'Saving videos is turned off.',
      );
    }

    return ListView(children: [
      if (inProgress.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('Saving ${inProgress.length} video${inProgress.length == 1 ? '' : 's'}…',
              style: TextStyle(color: Colors.grey.shade700)),
        ),
      if (saved.isNotEmpty) ...[
        const _Header(icon: Icons.smart_display_rounded, text: 'Videos'),
        for (final v in saved) VideoRow(video: v, onTap: () => openVideo(context, v)),
      ],
      const SizedBox(height: 24),
    ]);
  }
}

class _Header extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Header({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(children: [
          Icon(icon, color: kBrandRed),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
      );
}
