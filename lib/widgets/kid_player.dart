import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../models.dart';
import 'common.dart';
import 'web_player.dart';

/// Plays a video from the phone if it was saved before, otherwise streams it
/// (and the app saves it in the background for next time).
class KidPlayer extends StatefulWidget {
  final VideoItem video;
  final bool looping;
  final bool active; // false pauses (e.g. Shorts page scrolled away)
  final bool showControls;
  final BoxFit fit;
  final VoidCallback? onEnded;

  const KidPlayer({
    super.key,
    required this.video,
    this.looping = false,
    this.active = true,
    this.showControls = true,
    this.fit = BoxFit.contain,
    this.onEnded,
  });

  @override
  State<KidPlayer> createState() => _KidPlayerState();
}

/// Picks the right player: the embedded YouTube player in browsers, the
/// native player (with offline files) on phones.
Widget buildPlayer({
  Key? key,
  required VideoItem video,
  bool looping = false,
  bool active = true,
  bool showControls = true,
  BoxFit fit = BoxFit.contain,
  VoidCallback? onEnded,
}) {
  if (kIsWeb) {
    return WebPlayer(
        key: key, video: video, looping: looping, active: active, showControls: showControls, onEnded: onEnded);
  }
  return KidPlayer(
      key: key,
      video: video,
      looping: looping,
      active: active,
      showControls: showControls,
      fit: fit,
      onEnded: onEnded);
}

class _KidPlayerState extends State<KidPlayer> {
  VideoPlayerController? _c;
  String? _error;
  bool _fromPhone = false;
  bool _controlsVisible = true;
  bool _recorded = false;
  bool _ended = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final state = context.read<AppState>();
    final saved = state.savedFor(widget.video.id);
    try {
      VideoPlayerController c;
      if (saved != null && !kIsWeb && await File(saved.filePath).exists()) {
        c = VideoPlayerController.file(File(saved.filePath));
        _fromPhone = true;
      } else if (state.offline) {
        throw Exception("This video isn't saved on the phone yet.");
      } else if (kIsWeb) {
        throw Exception('Videos play in the phone app. Browsers block YouTube streams from other websites.');
      } else {
        final info = await state.yt.bestMuxedStream(widget.video.id);
        c = VideoPlayerController.networkUrl(info.url);
      }
      await c.initialize();
      if (!mounted) {
        c.dispose();
        return;
      }
      await c.setLooping(widget.looping);
      c.addListener(_tick);
      setState(() => _c = c);
      if (widget.active) _play();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _play() {
    _c?.play();
    if (!_recorded) {
      _recorded = true;
      context.read<AppState>().onWatched(widget.video);
    }
    _scheduleHide();
  }

  void _tick() {
    final c = _c;
    if (c == null) return;
    final v = c.value;
    final done = !widget.looping && v.isInitialized && v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 300) && !v.isPlaying;
    if (done && !_ended) {
      _ended = true;
      widget.onEnded?.call();
    }
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant KidPlayer old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active && _c != null) {
      widget.active ? _play() : _c!.pause();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_c?.value.isPlaying ?? false)) setState(() => _controlsVisible = false);
    });
  }

  void _togglePlay() {
    final c = _c;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
      setState(() => _controlsVisible = true);
    } else {
      if (_ended) {
        _ended = false;
        c.seekTo(Duration.zero);
      }
      _play();
    }
  }

  Future<void> _fullscreen() async {
    final c = _c;
    if (c == null) return;
    await SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _FullscreenPage(controller: c),
    ));
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _c?.removeListener(_tick);
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, color: Colors.white70, size: 48),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
        ]),
      );
    }
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return Container(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          Opacity(opacity: 0.4, child: VideoThumb(video: widget.video)),
          const Center(child: CircularProgressIndicator(color: kBrandRed)),
        ]),
      );
    }

    final video = FittedBox(
      fit: widget.fit,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: c.value.size.width,
        height: c.value.size.height,
        child: VideoPlayer(c),
      ),
    );

    if (!widget.showControls) {
      return GestureDetector(
        onTap: _togglePlay,
        child: Container(
          color: Colors.black,
          child: Stack(fit: StackFit.expand, children: [
            video,
            if (!c.value.isPlaying)
              const Center(child: Icon(Icons.play_arrow_rounded, size: 90, color: Colors.white70)),
          ]),
        ),
      );
    }

    return GestureDetector(
      onTap: () {
        setState(() => _controlsVisible = !_controlsVisible);
        if (_controlsVisible) _scheduleHide();
      },
      child: Container(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          video,
          AnimatedOpacity(
            opacity: _controlsVisible || !c.value.isPlaying ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !(_controlsVisible || !c.value.isPlaying),
              child: Container(
                color: Colors.black38,
                child: Stack(children: [
                  Center(
                    child: IconButton(
                      iconSize: 72,
                      color: Colors.white,
                      onPressed: _togglePlay,
                      icon: Icon(c.value.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                    ),
                  ),
                  if (_fromPhone)
                    const Positioned(
                      top: 8,
                      left: 8,
                      child: Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.phone_android_rounded, size: 16),
                        label: Text('Playing from phone'),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Row(children: [
                      const SizedBox(width: 10),
                      Text(_fmt(c.value.position), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: VideoProgressIndicator(
                            c,
                            allowScrubbing: true,
                            colors: const VideoProgressColors(playedColor: kBrandRed, bufferedColor: Colors.white38),
                          ),
                        ),
                      ),
                      Text(_fmt(c.value.duration), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      if (!kIsWeb)
                        IconButton(
                          color: Colors.white,
                          icon: const Icon(Icons.fullscreen_rounded),
                          onPressed: _fullscreen,
                        ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }
}

class _FullscreenPage extends StatefulWidget {
  final VideoPlayerController controller;
  const _FullscreenPage({required this.controller});

  @override
  State<_FullscreenPage> createState() => _FullscreenPageState();
}

class _FullscreenPageState extends State<_FullscreenPage> {
  bool _show = true;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(() => _show = !_show),
        child: Stack(fit: StackFit.expand, children: [
          Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
          if (_show)
            Container(
              color: Colors.black38,
              child: Stack(children: [
                Center(
                  child: ValueListenableBuilder(
                    valueListenable: c,
                    builder: (_, v, __) => IconButton(
                      iconSize: 80,
                      color: Colors.white,
                      onPressed: () => v.isPlaying ? c.pause() : c.play(),
                      icon: Icon(v.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Row(children: [
                    Expanded(
                      child: VideoProgressIndicator(c,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(playedColor: kBrandRed, bufferedColor: Colors.white38)),
                    ),
                    IconButton(
                      color: Colors.white,
                      icon: const Icon(Icons.fullscreen_exit_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ]),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
