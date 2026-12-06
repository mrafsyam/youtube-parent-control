import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Address of the small CORS proxy (see `proxy/`) the web version uses to
/// reach YouTube. Override with --dart-define=YT_PROXY=https://.../api/yt
const ytProxyUrl = String.fromEnvironment(
  'YT_PROXY',
  defaultValue: 'https://raef-tv-proxy.vercel.app/api/yt',
);

/// On the web, sends YouTube requests through the proxy, because browsers
/// block websites from calling youtube.com directly. On phones it is a plain
/// HTTP client.
class ProxyAwareClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  static bool _needsProxy(Uri u) =>
      kIsWeb && (u.host == 'www.youtube.com' || u.host == 'youtube.com' || u.host == 'm.youtube.com' ||
          u.host == 'youtubei.googleapis.com');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!_needsProxy(request.url)) return _inner.send(request);

    final body = await request.finalize().toBytes();
    final proxied = http.Request(request.method, Uri.parse('$ytProxyUrl?url=${Uri.encodeQueryComponent(request.url.toString())}'));
    final ct = request.headers.entries
        .firstWhere((e) => e.key.toLowerCase() == 'content-type', orElse: () => const MapEntry('', ''))
        .value;
    if (ct.isNotEmpty) proxied.headers['content-type'] = ct;
    final forwarded = Map<String, String>.fromEntries(
        request.headers.entries.where((e) => e.key.toLowerCase() != 'content-type'));
    if (forwarded.isNotEmpty) proxied.headers['x-yt-headers'] = jsonEncode(forwarded);
    if (body.isNotEmpty) proxied.bodyBytes = body;
    return _inner.send(proxied);
  }

  @override
  void close() => _inner.close();
}
