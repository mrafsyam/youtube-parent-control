import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/common.dart';
import '../widgets/kid_player.dart';

void openVideo(BuildContext context, VideoItem v, {bool replace = false}) {
  final route = MaterialPageRoute(builder: (_) => WatchScreen(video: v));
  replace ? Navigator.of(context).pushReplacement(route) : Navigator.of(context).push(route);
}

class WatchScreen extends StatelessWidget {
  final VideoItem video;
  const WatchScreen({super.key, required this.video});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final next = state.upNext(video);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(children: [
              Positioned.fill(
                child: buildPlayer(
                  key: ValueKey(video.id),
                  video: video,
                  onEnded: next.isEmpty ? null : () => openVideo(context, next.first, replace: true),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  color: Colors.white,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ]),
          ),
          Expanded(
            child: ListView(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Text(video.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  ChannelAvatar(channelId: video.channelId),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(video.channelTitle,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                  SaveBadge(videoId: video.id),
                ]),
              ),
              const Divider(),
              if (next.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Text('Up next', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              for (final v in next) VideoRow(video: v, onTap: () => openVideo(context, v, replace: true)),
            ]),
          ),
        ]),
      ),
    );
  }
}
