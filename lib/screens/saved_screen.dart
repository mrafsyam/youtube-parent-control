import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'shorts_screen.dart';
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

    final shorts = saved.where((v) => v.isShort).toList();
    final videos = saved.where((v) => !v.isShort).toList();

    void openShort(VideoItem v) => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
            body: ShortsScreen(startWith: [v, ...shorts.where((x) => x.id != v.id)]),
          ),
        ));

    return ListView(children: [
      if (inProgress.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('Saving ${inProgress.length} video${inProgress.length == 1 ? '' : 's'}…',
              style: TextStyle(color: Colors.grey.shade700)),
        ),
      if (shorts.isNotEmpty) ...[
        const _Header(icon: Icons.bolt_rounded, text: 'Shorts'),
        SizedBox(
          height: 220,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: shorts.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => openShort(shorts[i]),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 124,
                  child: Stack(fit: StackFit.expand, children: [
                    VideoThumb(video: shorts[i]),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Text(shorts[i].title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                              shadows: [Shadow(blurRadius: 4)])),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ],
      if (videos.isNotEmpty) ...[
        const _Header(icon: Icons.smart_display_rounded, text: 'Videos'),
        for (final v in videos) VideoRow(video: v, onTap: () => openVideo(context, v)),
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
