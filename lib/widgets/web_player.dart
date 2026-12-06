import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../app_state.dart';
import '../models.dart';

/// Browser playback uses YouTube's official embedded player, since browsers
/// can't fetch the raw video streams. Nothing is saved for offline on web.
class WebPlayer extends StatefulWidget {
  final VideoItem video;
  final bool looping;
  final bool active;
  final bool showControls;
  final VoidCallback? onEnded;

  const WebPlayer({
    super.key,
    required this.video,
    this.looping = false,
    this.active = true,
    this.showControls = true,
    this.onEnded,
  });

  @override
  State<WebPlayer> createState() => _WebPlayerState();
}

class _WebPlayerState extends State<WebPlayer> {
  late final YoutubePlayerController _c;
  bool _recorded = false;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _c = YoutubePlayerController.fromVideoId(
      videoId: widget.video.id,
      autoPlay: widget.active,
      params: YoutubePlayerParams(
        showControls: widget.showControls,
        loop: widget.looping,
        mute: false,
        strictRelatedVideos: true, // end screen suggestions stay on this channel
        showVideoAnnotations: false,
        enableCaption: false,
        playsInline: true,
      ),
    );
    _c.listen((v) {
      if (!_recorded && v.playerState == PlayerState.playing) {
        _recorded = true;
        if (mounted) context.read<AppState>().onWatched(widget.video);
      }
      if (v.playerState == PlayerState.ended && !_ended && !widget.looping) {
        _ended = true;
        widget.onEnded?.call();
      }
    });
  }

  @override
  void didUpdateWidget(covariant WebPlayer old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      widget.active ? _c.playVideo() : _c.pauseVideo();
    }
  }

  @override
  void dispose() {
    _c.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Colors.black,
        child: Center(child: YoutubePlayer(controller: _c, aspectRatio: 16 / 9)),
      );
}
