import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/common.dart';
import '../widgets/kid_player.dart';

/// Swipe-up vertical player for short videos.
class ShortsScreen extends StatefulWidget {
  final List<VideoItem>? startWith;
  const ShortsScreen({super.key, this.startWith});

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> {
  final _page = PageController();
  int _index = 0;
  List<VideoItem>? _items;
  bool? _offlineMode;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Freeze the order once shown so the list doesn't reshuffle mid-swipe,
    // but rebuild it when switching between online and offline.
    if (_offlineMode != state.offline) {
      _offlineMode = state.offline;
      if (widget.startWith == null && _items != null) {
        _items = null;
        _index = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_page.hasClients) _page.jumpToPage(0);
        });
      }
    }
    _items ??= widget.startWith ?? state.shortsFeed(seed: DateTime.now().day);
    if (_items!.isEmpty) {
      final fresh = state.shortsFeed(seed: DateTime.now().day);
      if (fresh.isNotEmpty) {
        _items = fresh;
      }
    }
    final items = _items!;

    if (items.isEmpty) {
      return Container(
        color: Colors.black,
        child: EmptyMessage(
          icon: Icons.bolt_rounded,
          title: state.offline ? 'No saved Shorts yet' : (state.refreshing ? 'Loading Shorts…' : 'No Shorts yet'),
          body: state.offline ? 'Shorts you watch while online are saved here for later.' : null,
        ),
      );
    }

    return Container(
      color: Colors.black,
      child: PageView.builder(
        controller: _page,
        scrollDirection: Axis.vertical,
        itemCount: items.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) {
          final v = items[i];
          // Only build players next to the visible page to save memory.
          if ((i - _index).abs() > 1) return const ColoredBox(color: Colors.black);
          return Stack(fit: StackFit.expand, children: [
            KidPlayer(
              key: ValueKey('short-${v.id}'),
              video: v,
              looping: true,
              active: i == _index,
              showControls: false,
              fit: BoxFit.cover,
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 40, 72, 24),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      ChannelAvatar(channelId: v.channelId, radius: 14),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(v.channelTitle,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(v.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 15)),
                    const SizedBox(height: 6),
                    SaveBadge(videoId: v.id),
                  ]),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
