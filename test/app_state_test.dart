import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kidtube/app_state.dart';
import 'package:kidtube/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

VideoItem v(String id, String ch, {bool short = false}) =>
    VideoItem(id: id.padRight(11, '_'), title: 'Video $id', channelId: ch, channelTitle: ch, isShort: short);

Future<AppState> makeState({bool offline = false}) async {
  final channels = [
    const ApprovedChannel(id: 'A', title: 'Alpha'),
    const ApprovedChannel(id: 'B', title: 'Beta'),
  ];
  final catalog = {
    'A': [v('a1', 'A'), v('a2', 'A'), v('as1', 'A', short: true)],
    'B': [v('b1', 'B'), v('bs1', 'B', short: true)],
    'X': [v('x1', 'X')], // not approved (stale cache)
  };
  final saved = [
    DownloadedVideo(video: v('a1', 'A'), filePath: '/tmp/a1.mp4', bytes: 10, savedAt: DateTime(2026)),
    DownloadedVideo(video: v('as1', 'A', short: true), filePath: '/tmp/as1.mp4', bytes: 5, savedAt: DateTime(2026)),
    DownloadedVideo(video: v('x1', 'X'), filePath: '/tmp/x1.mp4', bytes: 7, savedAt: DateTime(2026)),
  ];
  SharedPreferences.setMockInitialValues({
    'channels': jsonEncode(channels.map((c) => c.toJson()).toList()),
    'catalog': jsonEncode(catalog.map((k, l) => MapEntry(k, l.map((e) => e.toJson()).toList()))),
    'downloads': jsonEncode(saved.map((d) => d.toJson()).toList()),
    'forceOffline': offline,
  });
  final prefs = await SharedPreferences.getInstance();
  final s = AppState(prefs);
  // Load stored data without touching platform plugins.
  await s.loadForTest();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('feeds only include approved channels and never Shorts', () async {
    final s = await makeState();
    final home = s.homeFeed();
    expect(home.map((e) => e.channelId).toSet(), {'A', 'B'});
    expect(home.any((e) => e.isShort), false);
    expect(home.length, 3);
    expect(s.upNext(home.first).any((e) => e.isShort), false);
  });

  test('offline feed comes only from saved regular videos of approved channels', () async {
    final s = await makeState(offline: true);
    expect(s.offline, true);
    expect(s.homeFeed().map((e) => e.id.substring(0, 2)), ['a1']);
    expect(s.savedVideos.any((d) => d.video.isShort), false);
    expect(s.savedFor('as1'.padRight(11, '_')), isNull);
    expect(s.savedFor('x1'.padRight(11, '_')), isNull);
  });

  test('local search respects approved list', () async {
    final s = await makeState();
    expect(s.searchLocal('video').map((e) => e.channelId).toSet(), {'A', 'B'});
    expect(s.searchLocal('x1'), isEmpty);
    expect(s.searchLocal('as1'), isEmpty); // Shorts never appear in search
  });

  test('removing a channel hides its videos', () async {
    final s = await makeState();
    await s.removeChannel('A');
    expect(s.homeFeed().every((e) => e.channelId == 'B'), true);
    expect(s.savedVideos, isEmpty);
  });

  test('PIN is stored hashed and checked', () async {
    final s = await makeState();
    expect(s.hasPin, false);
    await s.setPin('1234');
    expect(s.checkPin('1234'), true);
    expect(s.checkPin('0000'), false);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pinHash'), isNot(contains('1234')));
  });

  test('batch channel input is split and cleaned', () {
    expect(
      AppState.splitChannelInput('@one\n  youtube.com/@two , sssd@ffff\n\n@ONE\nhttps://www.youtube.com/channel/UCPlwvN0w4qFSP1FllALB92w'),
      ['@one', 'youtube.com/@two', '@ffff', 'https://www.youtube.com/channel/UCPlwvN0w4qFSP1FllALB92w'],
    );
  });

  test('channel list file: GitHub links become raw links', () {
    expect(
      AppState.toRawUrl('https://github.com/mrafsyam/youtube-clone-raef/blob/claude/youtube-like-personal-videos-n53956/channel_list.md'),
      'https://raw.githubusercontent.com/mrafsyam/youtube-clone-raef/claude/youtube-like-personal-videos-n53956/channel_list.md',
    );
  });

  test('channel list file: markdown is parsed into entries', () {
    const md = '# channel_list\n\n- @Numberblocks\n* [Peppa](https://www.youtube.com/@PeppaPigOfficial)\n'
        '1. `@Blippi` favourite\n> note\nhttps://www.youtube.com/channel/UCPlwvN0w4qFSP1FllALB92w\n';
    expect(AppState.parseChannelList(md), [
      '@Numberblocks',
      'https://www.youtube.com/@PeppaPigOfficial',
      '@Blippi',
      'https://www.youtube.com/channel/UCPlwvN0w4qFSP1FllALB92w',
    ]);
    expect(AppState.parseChannelList('# channel_list\n'), isEmpty);
  });
}
