import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'youtube_service.dart';

/// Saves videos to the app's private storage so they play offline.
/// Not used on web (browsers can't fetch YouTube streams or keep files).
class DownloadService {
  final YoutubeService yt;
  DownloadService(this.yt);

  Directory? _dir;

  Future<Directory> _videosDir() async {
    if (_dir != null) return _dir!;
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}${Platform.pathSeparator}videos');
    if (!await d.exists()) await d.create(recursive: true);
    return _dir = d;
  }

  /// Downloads [video]; calls [onProgress] with 0..1. Writes to a .part file
  /// first so a half-finished file is never treated as playable.
  Future<DownloadedVideo> download(VideoItem video, void Function(double) onProgress) async {
    final dir = await _videosDir();
    final sep = Platform.pathSeparator;
    final finalFile = File('${dir.path}$sep${video.id}.mp4');
    final partFile = File('${finalFile.path}.part');

    final info = await yt.bestMuxedStream(video.id);
    final total = info.size.totalBytes;
    var received = 0;
    final sink = partFile.openWrite();
    try {
      await for (final chunk in yt.openStream(info)) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress((received / total).clamp(0.0, 1.0));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received == 0) {
      await partFile.delete().catchError((_) => partFile);
      throw Exception('Download was empty');
    }
    if (await finalFile.exists()) await finalFile.delete();
    await partFile.rename(finalFile.path);

    String? thumbPath;
    try {
      final bytes = await yt.fetchBytes(video.thumbnailUrl);
      final t = File('${dir.path}$sep${video.id}.jpg');
      await t.writeAsBytes(bytes);
      thumbPath = t.path;
    } catch (_) {
      // Thumbnail is nice-to-have.
    }

    return DownloadedVideo(
      video: video,
      filePath: finalFile.path,
      thumbPath: thumbPath,
      bytes: received,
      savedAt: DateTime.now(),
    );
  }

  Future<void> delete(DownloadedVideo d) async {
    for (final p in [d.filePath, '${d.filePath}.part', d.thumbPath]) {
      if (p == null) continue;
      final f = File(p);
      if (await f.exists()) await f.delete();
    }
  }

  Future<bool> exists(DownloadedVideo d) => File(d.filePath).exists();

  /// Removes leftover .part files from interrupted downloads.
  Future<void> cleanPartials() async {
    final dir = await _videosDir();
    await for (final e in dir.list()) {
      if (e is File && e.path.endsWith('.part')) await e.delete();
    }
  }
}
