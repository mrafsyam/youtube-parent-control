/// Plain data classes shared across the app.
library;

class VideoItem {
  final String id;
  final String title;
  final String channelId;
  final String channelTitle;
  final int durationSec; // 0 when unknown
  final bool isShort;
  final String meta; // e.g. "44K views · 6h ago"

  const VideoItem({
    required this.id,
    required this.title,
    required this.channelId,
    required this.channelTitle,
    this.durationSec = 0,
    this.isShort = false,
    this.meta = '',
  });

  String get thumbnailUrl => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

  String get durationLabel {
    if (durationSec <= 0) return '';
    final h = durationSec ~/ 3600;
    final m = (durationSec % 3600) ~/ 60;
    final s = durationSec % 60;
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'channelId': channelId,
        'channelTitle': channelTitle,
        'durationSec': durationSec,
        'isShort': isShort,
        'meta': meta,
      };

  factory VideoItem.fromJson(Map<String, dynamic> j) => VideoItem(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        channelId: j['channelId'] as String? ?? '',
        channelTitle: j['channelTitle'] as String? ?? '',
        durationSec: j['durationSec'] as int? ?? 0,
        isShort: j['isShort'] as bool? ?? false,
        meta: j['meta'] as String? ?? '',
      );
}

class ApprovedChannel {
  final String id; // UC...
  final String title;
  final String logoUrl;

  const ApprovedChannel({required this.id, required this.title, this.logoUrl = ''});

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'logoUrl': logoUrl};

  factory ApprovedChannel.fromJson(Map<String, dynamic> j) => ApprovedChannel(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        logoUrl: j['logoUrl'] as String? ?? '',
      );
}

/// A finished download on the device.
class DownloadedVideo {
  final VideoItem video;
  final String filePath;
  final String? thumbPath;
  final int bytes;
  final DateTime savedAt;

  const DownloadedVideo({
    required this.video,
    required this.filePath,
    this.thumbPath,
    required this.bytes,
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
        'video': video.toJson(),
        'filePath': filePath,
        'thumbPath': thumbPath,
        'bytes': bytes,
        'savedAt': savedAt.toIso8601String(),
      };

  factory DownloadedVideo.fromJson(Map<String, dynamic> j) => DownloadedVideo(
        video: VideoItem.fromJson(j['video'] as Map<String, dynamic>),
        filePath: j['filePath'] as String,
        thumbPath: j['thumbPath'] as String?,
        bytes: j['bytes'] as int? ?? 0,
        savedAt: DateTime.tryParse(j['savedAt'] as String? ?? '') ?? DateTime.now(),
      );
}
