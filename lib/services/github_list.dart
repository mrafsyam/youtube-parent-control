import 'dart:convert';

import 'package:http/http.dart' as http;

/// Reads and updates a channel list file stored in a GitHub repo, using a
/// personal access token. This works for private repos too.
class GithubListFile {
  GithubListFile(this._http);
  final http.Client _http;

  // url -> (ref, path) once we've worked out where the branch name ends.
  final Map<String, (String, String)> _resolved = {};

  /// owner, repo and the "branch/path/to/file" part of a github.com blob link.
  static (String, String, List<String>)? parse(String url) {
    final m = RegExp(r'^https?://github\.com/([^/]+)/([^/]+)/blob/(.+?)(?:[?#].*)?$').firstMatch(url.trim());
    if (m == null) return null;
    return (m[1]!, m[2]!, m[3]!.split('/'));
  }

  static bool isGithubLink(String url) => parse(url) != null;

  Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Uri _contentsUri(String owner, String repo, String path, [String? ref]) => Uri.https(
      'api.github.com', '/repos/$owner/$repo/contents/$path', ref == null ? null : {'ref': ref});

  /// Returns (status, text, sha). Status 200 means it worked.
  Future<(int, String, String?)> read(String url, String token) async {
    final p = parse(url);
    if (p == null) return (400, '', null);
    final (owner, repo, rest) = p;

    // Branch names can contain "/", so try each split until one exists.
    final known = _resolved[url];
    final candidates = known != null
        ? [known]
        : [for (var i = 1; i < rest.length; i++) (rest.take(i).join('/'), rest.skip(i).join('/'))];

    var lastStatus = 404;
    for (final (ref, path) in candidates) {
      final res = await _http
          .get(_contentsUri(owner, repo, path, ref), headers: _headers(token))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        _resolved[url] = (ref, path);
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        final b64 = (j['content'] as String? ?? '').replaceAll(RegExp(r'\s'), '');
        return (200, utf8.decode(base64.decode(b64), allowMalformed: true), j['sha'] as String?);
      }
      lastStatus = res.statusCode;
      if (res.statusCode == 401 || res.statusCode == 403) break; // bad key, no point trying more
    }
    return (lastStatus, '', null);
  }

  /// Commits new file contents. Returns the HTTP status (200/201 = done).
  Future<int> write(String url, String token, String content, String sha, String message) async {
    final p = parse(url);
    final where = _resolved[url];
    if (p == null || where == null) return 400;
    final (owner, repo, _) = p;
    final (ref, path) = where;
    final res = await _http
        .put(
          _contentsUri(owner, repo, path),
          headers: {..._headers(token), 'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': message,
            'content': base64.encode(utf8.encode(content)),
            'sha': sha,
            'branch': ref,
          }),
        )
        .timeout(const Duration(seconds: 20));
    return res.statusCode;
  }
}
