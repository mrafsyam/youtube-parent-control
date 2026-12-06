import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models.dart';
import 'proxy_client.dart';

/// Talks to YouTube without an API key.
///
/// Channel listings are parsed from the public channel pages ourselves,
/// because youtube_explode_dart's upload-list parser currently returns empty
/// titles for regular videos. Channel lookup, search and streams use the
/// library.
class YoutubeService {
  final http.Client _http;
  final YoutubeExplode _yt;

  YoutubeService._(this._http) : _yt = YoutubeExplode(httpClient: YoutubeHttpClient(_http));
  factory YoutubeService() => YoutubeService._(ProxyAwareClient());

  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36',
    'Accept-Language': 'en-US,en;q=0.9',
    'Cookie': 'CONSENT=YES+1; SOCS=CAI',
  };

  static final _channelIdRe = RegExp(r'UC[\w-]{22}');

  /// Accepts a channel URL, @handle, channel id, or any video URL from the
  /// channel, and returns the channel.
  Future<ApprovedChannel> resolveChannel(String input) async {
    var s = input.trim();
    if (s.isEmpty) throw const FormatException('Enter a channel link or @handle');

    Channel? ch;
    final idMatch = RegExp(r'(?:^|/channel/)(UC[\w-]{22})').firstMatch(s);
    final handleMatch = RegExp(r'(?:^|youtube\.com/)(@[\w.\-]+)').firstMatch(s);
    final userMatch = RegExp(r'youtube\.com/user/([\w.\-]+)').firstMatch(s);
    final videoId = VideoId.parseVideoId(s);

    if (idMatch != null) {
      ch = await _yt.channels.get(idMatch.group(1)!);
    } else if (handleMatch != null) {
      ch = await _yt.channels.getByHandle(handleMatch.group(1)!);
    } else if (userMatch != null) {
      ch = await _yt.channels.getByUsername(userMatch.group(1)!);
    } else if (videoId != null) {
      ch = await _yt.channels.getByVideo(videoId);
    } else if (!s.contains('/') && !s.contains(' ')) {
      ch = await _yt.channels.getByHandle(s.startsWith('@') ? s : '@$s');
    } else {
      // Fallback for /c/ links and anything else: read the page.
      if (!s.startsWith('http')) s = 'https://$s';
      final res = await _http.get(Uri.parse(s), headers: _headers);
      final m = RegExp(r'"externalId":"(UC[\w-]{22})"').firstMatch(res.body) ??
          RegExp(r'"channelId":"(UC[\w-]{22})"').firstMatch(res.body);
      if (m == null) throw const FormatException('Could not find a channel at that link');
      ch = await _yt.channels.get(m.group(1)!);
    }
    return ApprovedChannel(id: ch.id.value, title: ch.title, logoUrl: ch.logoUrl);
  }

  /// Latest regular videos and Shorts for a channel.
  Future<List<VideoItem>> fetchChannelVideos(ApprovedChannel ch) async {
    final results = await Future.wait([
      _fetchTab(ch, 'videos').catchError((_) => <VideoItem>[]),
      _fetchTab(ch, 'shorts').catchError((_) => <VideoItem>[]),
    ]);
    final all = [...results[0], ...results[1]];
    if (all.isEmpty) throw Exception('No videos found for ${ch.title}');
    return all;
  }

  Future<List<VideoItem>> _fetchTab(ApprovedChannel ch, String tab) async {
    final uri = Uri.parse('https://www.youtube.com/channel/${ch.id}/$tab');
    final res = await _http.get(uri, headers: _headers);
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final data = extractInitialData(res.body);
    if (data == null) return [];
    return parseChannelTab(data, ch, isShorts: tab == 'shorts');
  }

  /// Search YouTube, keeping only results from approved channels.
  Future<List<VideoItem>> search(String query, Set<String> approvedIds) async {
    final list = await _yt.search.search(query);
    final out = <VideoItem>[];
    for (final v in list) {
      if (!approvedIds.contains(v.channelId.value)) continue;
      final secs = v.duration?.inSeconds ?? 0;
      out.add(VideoItem(
        id: v.id.value,
        title: v.title,
        channelId: v.channelId.value,
        channelTitle: v.author,
        durationSec: secs,
        isShort: secs > 0 && secs <= 60,
      ));
    }
    return out;
  }

  /// Best single-file (audio+video) stream, used for both playing and saving.
  Future<MuxedStreamInfo> bestMuxedStream(String videoId) async {
    // YouTube only sometimes includes the single-file stream, so retry a few
    // times with the default and Android clients before giving up.
    final attempts = <List<YoutubeApiClient>?>[null, [YoutubeApiClient.android], null, [YoutubeApiClient.android]];
    Object? lastError;
    for (final clients in attempts) {
      try {
        final manifest = await _yt.videos.streams.getManifest(videoId, ytClients: clients);
        if (manifest.muxed.isNotEmpty) return manifest.muxed.withHighestBitrate();
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception(lastError is VideoUnplayableException
        ? "This video can't be played"
        : 'Could not load this video. Try again.');
  }

  Stream<List<int>> openStream(StreamInfo info) => _yt.videos.streams.get(info);

  Future<List<int>> fetchBytes(String url) async =>
      (await _http.get(Uri.parse(url))).bodyBytes;

  void dispose() {
    _yt.close();
    _http.close();
  }

  // ---- Parsing helpers (public for tests) ----

  static Map<String, dynamic>? extractInitialData(String html) {
    const marker = 'var ytInitialData = ';
    final start = html.indexOf(marker);
    if (start < 0) return null;
    final end = html.indexOf(';</script>', start);
    if (end < 0) return null;
    try {
      return jsonDecode(html.substring(start + marker.length, end)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static List<VideoItem> parseChannelTab(Map<String, dynamic> data, ApprovedChannel ch,
      {required bool isShorts}) {
    final out = <VideoItem>[];
    final seen = <String>{};
    void add(VideoItem v) {
      if (_isVideoId(v.id) && seen.add(v.id) && v.title.isNotEmpty) out.add(v);
    }

    void walk(dynamic o) {
      if (o is Map) {
        if (o['lockupViewModel'] is Map) {
          final l = o['lockupViewModel'] as Map;
          if (l['contentType'] == 'LOCKUP_CONTENT_TYPE_VIDEO') {
            final md = (l['metadata'] as Map?)?['lockupMetadataViewModel'] as Map?;
            final badge = _findFirst(l['contentImage'], 'thumbnailBadgeViewModel');
            final parts = <String>[];
            _collectMetadataParts(md?['metadata'], parts);
            final secs = parseDuration(badge is Map ? badge['text'] as String? : null);
            add(VideoItem(
              id: l['contentId'] as String? ?? '',
              title: (md?['title'] as Map?)?['content'] as String? ?? '',
              channelId: ch.id,
              channelTitle: ch.title,
              durationSec: secs,
              isShort: isShorts,
              meta: parts.join(' · '),
            ));
          }
        } else if (o['shortsLockupViewModel'] is Map) {
          final s = o['shortsLockupViewModel'] as Map;
          final reel = _findFirst(s['onTap'], 'reelWatchEndpoint');
          final om = s['overlayMetadata'] as Map?;
          add(VideoItem(
            id: reel is Map ? reel['videoId'] as String? ?? '' : '',
            title: (om?['primaryText'] as Map?)?['content'] as String? ?? '',
            channelId: ch.id,
            channelTitle: ch.title,
            isShort: true,
            meta: (om?['secondaryText'] as Map?)?['content'] as String? ?? '',
          ));
        } else if (o['videoRenderer'] is Map) {
          final v = o['videoRenderer'] as Map;
          final runs = (v['title'] as Map?)?['runs'] as List?;
          add(VideoItem(
            id: v['videoId'] as String? ?? '',
            title: runs != null && runs.isNotEmpty ? (runs.first as Map)['text'] as String? ?? '' : '',
            channelId: ch.id,
            channelTitle: ch.title,
            durationSec: parseDuration((v['lengthText'] as Map?)?['simpleText'] as String?),
            isShort: isShorts,
          ));
        }
        for (final v in o.values) {
          walk(v);
        }
      } else if (o is List) {
        for (final v in o) {
          walk(v);
        }
      }
    }

    walk(data);
    return out;
  }

  static bool _isVideoId(String id) => RegExp(r'^[\w-]{11}$').hasMatch(id);

  static dynamic _findFirst(dynamic o, String key) {
    if (o is Map) {
      if (o.containsKey(key)) return o[key];
      for (final v in o.values) {
        final r = _findFirst(v, key);
        if (r != null) return r;
      }
    } else if (o is List) {
      for (final v in o) {
        final r = _findFirst(v, key);
        if (r != null) return r;
      }
    }
    return null;
  }

  static void _collectMetadataParts(dynamic o, List<String> out) {
    if (o is Map) {
      if (o['metadataParts'] is List) {
        for (final p in o['metadataParts'] as List) {
          final t = ((p as Map)['text'] as Map?)?['content'];
          if (t is String && t.isNotEmpty) out.add(t);
        }
        return;
      }
      for (final v in o.values) {
        _collectMetadataParts(v, out);
      }
    } else if (o is List) {
      for (final v in o) {
        _collectMetadataParts(v, out);
      }
    }
  }

  /// "1:20:29" -> 4829, "4:05" -> 245, otherwise 0.
  static int parseDuration(String? text) {
    if (text == null || !RegExp(r'^\d+(:\d+){1,2}$').hasMatch(text.trim())) return 0;
    return text.trim().split(':').map(int.parse).fold(0, (a, b) => a * 60 + b);
  }

  static bool looksLikeChannelId(String s) => _channelIdRe.hasMatch(s);
}
