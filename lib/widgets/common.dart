import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';

const kBrandRed = Color(0xFFFF4B3E);
const kBrandYellow = Color(0xFFFFC83D);

/// The app's own logo: a little TV with antennas and a play button.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 30});

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size * 1.25, height: size, child: CustomPaint(painter: _LogoPainter()));
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final antenna = Paint()
      ..color = kBrandRed
      ..strokeWidth = w * 0.06
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(w * 0.5, h * 0.22), Offset(w * 0.33, h * 0.04), antenna);
    canvas.drawLine(Offset(w * 0.5, h * 0.22), Offset(w * 0.67, h * 0.04), antenna);
    final body = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, h * 0.2, w, h * 0.8), Radius.circular(h * 0.28));
    canvas.drawRRect(body, Paint()..color = kBrandRed);
    final cx = w * 0.52, cy = h * 0.6, r = h * 0.2;
    final tri = Path()
      ..moveTo(cx - r * 0.8, cy - r)
      ..lineTo(cx + r, cy)
      ..lineTo(cx - r * 0.8, cy + r)
      ..close();
    canvas.drawPath(tri, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.86, h * 0.33), h * 0.06, Paint()..color = kBrandYellow);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Thumbnail that prefers the copy saved on the phone (works offline).
class VideoThumb extends StatelessWidget {
  final VideoItem video;
  final BoxFit fit;
  const VideoThumb({super.key, required this.video, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final saved = context.select<AppState, String?>((s) => s.savedFor(video.id)?.thumbPath);
    final placeholder = Container(
      color: Colors.grey.shade300,
      child: const Center(child: Icon(Icons.smart_display_rounded, color: Colors.white, size: 40)),
    );
    if (saved != null && !kIsWeb) {
      return Image.file(File(saved), fit: fit, errorBuilder: (_, __, ___) => placeholder);
    }
    return CachedNetworkImage(
      imageUrl: video.isShort ? 'https://i.ytimg.com/vi/${video.id}/oar2.jpg' : video.thumbnailUrl,
      fit: fit,
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => video.isShort
          ? CachedNetworkImage(
              imageUrl: video.thumbnailUrl,
              fit: fit,
              errorWidget: (_, __, ___) => placeholder)
          : placeholder,
    );
  }
}

class ChannelAvatar extends StatelessWidget {
  final String channelId;
  final double radius;
  const ChannelAvatar({super.key, required this.channelId, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final ch = state.channels.where((c) => c.id == channelId).firstOrNull;
    final letter = (ch?.title.isNotEmpty ?? false) ? ch!.title[0].toUpperCase() : '?';
    final fallback = CircleAvatar(
      radius: radius,
      backgroundColor: kBrandYellow,
      child: Text(letter, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87)),
    );
    if (ch == null || ch.logoUrl.isEmpty) return fallback;
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: ch.logoUrl,
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => fallback,
        placeholder: (_, __) => fallback,
      ),
    );
  }
}

/// Small "saved" or "saving 40%" marker.
class SaveBadge extends StatelessWidget {
  final String videoId;
  const SaveBadge({super.key, required this.videoId});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final p = state.downloading[videoId];
    if (p != null) {
      return _pill(Icons.downloading_rounded, 'Saving ${(p * 100).round()}%', Colors.blueGrey);
    }
    if (state.savedFor(videoId) != null) {
      return _pill(Icons.download_done_rounded, 'Saved', Colors.green.shade700);
    }
    return const SizedBox.shrink();
  }

  Widget _pill(IconData icon, String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 3),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// Big home-feed card: thumbnail on top, avatar + title below.
class VideoCard extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onTap;
  const VideoCard({super.key, required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              VideoThumb(video: video),
              Positioned(left: 8, top: 8, child: SaveBadge(videoId: video.id)),
              if (video.durationLabel.isNotEmpty)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(4)),
                    child: Text(video.durationLabel,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ChannelAvatar(channelId: video.channelId),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(
                    [video.channelTitle, if (video.meta.isNotEmpty) video.meta].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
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

/// Compact row used for "Up next" and search results.
class VideoRow extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onTap;
  const VideoRow({super.key, required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  VideoThumb(video: video),
                  if (video.isShort)
                    const Positioned(
                        right: 4, bottom: 4, child: Icon(Icons.bolt_rounded, color: kBrandYellow, size: 22)),
                  if (video.durationLabel.isNotEmpty && !video.isShort)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        color: Colors.black87,
                        child: Text(video.durationLabel,
                            style: const TextStyle(color: Colors.white, fontSize: 11)),
                      ),
                    ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(video.channelTitle,
                  maxLines: 1, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
              const SizedBox(height: 4),
              SaveBadge(videoId: video.id),
            ]),
          ),
        ]),
      ),
    );
  }
}

class EmptyMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;
  const EmptyMessage({super.key, required this.icon, required this.title, this.body, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 72, color: kBrandRed.withValues(alpha: 0.8)),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (body != null) ...[
              const SizedBox(height: 8),
              Text(body!, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}
