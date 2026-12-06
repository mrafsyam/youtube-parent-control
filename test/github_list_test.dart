import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kidtube/services/github_list.dart';

const url =
    'https://github.com/mrafsyam/youtube-clone-raef/blob/claude/youtube-like-personal-videos-n53956/channel_list.md';

void main() {
  test('finds a branch name containing "/", reads, then commits to it', () async {
    final calls = <String>[];
    Map<String, dynamic>? putBody;
    final client = MockClient((req) async {
      calls.add('${req.method} ${req.url}');
      expect(req.headers['Authorization'], 'Bearer KEY');
      final path = req.url.path;
      if (req.method == 'GET') {
        final ok = path.endsWith('/contents/channel_list.md') &&
            req.url.queryParameters['ref'] == 'claude/youtube-like-personal-videos-n53956';
        if (!ok) return http.Response('{"message":"Not Found"}', 404);
        return http.Response(
            jsonEncode({'sha': 'abc', 'content': base64.encode(utf8.encode('# channel_list\n- @one\n'))}), 200);
      }
      putBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response('{}', 200);
    });

    final gh = GithubListFile(client);
    final (status, text, sha) = await gh.read(url, 'KEY');
    expect(status, 200);
    expect(text, contains('@one'));
    expect(sha, 'abc');
    // First guess (branch "claude") fails, second (full branch) works.
    expect(calls.length, 2);

    final put = await gh.write(url, 'KEY', '$text- @two\n', sha!, 'Add two');
    expect(put, 200);
    expect(putBody!['branch'], 'claude/youtube-like-personal-videos-n53956');
    expect(putBody!['sha'], 'abc');
    expect(utf8.decode(base64.decode(putBody!['content'] as String)), endsWith('- @two\n'));
    expect(calls.last, startsWith('PUT https://api.github.com/repos/mrafsyam/youtube-clone-raef/contents/channel_list.md'));
  });

  test('a refused key stops early', () async {
    var n = 0;
    final gh = GithubListFile(MockClient((_) async {
      n++;
      return http.Response('{}', 401);
    }));
    final (status, _, _) = await gh.read(url, 'BAD');
    expect(status, 401);
    expect(n, 1);
  });

  test('only github.com blob links use the API', () {
    expect(GithubListFile.isGithubLink(url), true);
    expect(GithubListFile.isGithubLink('https://example.com/list.md'), false);
  });
}
