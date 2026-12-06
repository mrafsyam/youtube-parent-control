import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'services/download_service.dart';
import 'services/github_list.dart';
import 'services/youtube_service.dart';

/// All app state. Everything the kid sees is filtered to [channels], the
/// parent-approved list.
class AppState extends ChangeNotifier {
  AppState(this._prefs, {YoutubeService? yt}) : yt = yt ?? YoutubeService() {
    _downloads = DownloadService(this.yt);
  }

  final SharedPreferences _prefs;
  final YoutubeService yt;
  late final DownloadService _downloads;

  static const _kChannels = 'channels';
  static const _kCatalog = 'catalog';
  static const _kDownloads = 'downloads';
  static const _kHistory = 'history';
  static const _kPin = 'pinHash';
  static const _kDownloadsOn = 'downloadsEnabled';
  static const _kForceOffline = 'forceOffline';
  static const _kListUrl = 'channelListUrl';
  static const _kListDone = 'channelListDone';
  static const _kListStatus = 'channelListStatus';

  /// Raf's channel list file. Channels added to it are approved automatically.
  static const defaultChannelListUrl =
      'https://github.com/mrafsyam/youtube-parent-control/blob/main/channel_list.md';

  List<ApprovedChannel> channels = [];
  Map<String, List<VideoItem>> _catalog = {}; // channelId -> videos
  Map<String, DownloadedVideo> _saved = {}; // videoId -> download
  final Map<String, double> downloading = {}; // videoId -> progress
  List<String> _history = []; // most recent first: "videoId|channelId"

  bool online = true;
  bool refreshing = false;
  String? lastError;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  // ---- Settings ----
  bool get hasPin => _prefs.getString(_kPin) != null;
  bool get downloadsEnabled => _prefs.getBool(_kDownloadsOn) ?? true;
  bool get forceOffline => _prefs.getBool(_kForceOffline) ?? false;
  bool get offline => forceOffline || !online;
  bool get canDownload => !kIsWeb && downloadsEnabled;

  Set<String> get approvedIds => channels.map((c) => c.id).toSet();

  @visibleForTesting
  Future<void> loadForTest() async => _loadStored();

  void _loadStored() {
    channels = _readList(_kChannels).map(ApprovedChannel.fromJson).toList();
    _saved = {
      for (final d in _readList(_kDownloads).map(DownloadedVideo.fromJson)) d.video.id: d,
    };
    _history = _prefs.getStringList(_kHistory) ?? [];
    final rawCatalog = _prefs.getString(_kCatalog);
    if (rawCatalog != null) {
      final m = jsonDecode(rawCatalog) as Map<String, dynamic>;
      _catalog = m.map((k, v) => MapEntry(
          k, (v as List).map((e) => VideoItem.fromJson(e as Map<String, dynamic>)).toList()));
    }
  }

  Future<void> init() async {
    _loadStored();
    try {
      _ghKey = await _secure.read(key: _kGhKey);
    } catch (_) {}

    if (!kIsWeb) {
      // Drop records whose files were removed, and leftovers from crashes.
      final missing = <String>[];
      for (final d in _saved.values) {
        if (!await _downloads.exists(d)) missing.add(d.video.id);
      }
      missing.forEach(_saved.remove);
      if (missing.isNotEmpty) await _persistDownloads();
      unawaited(_downloads.cleanPartials().catchError((_) {}));
    }

    // The phone's network status is only a hint: on some phones (hotspot on,
    // roaming, dual SIM) it says "none" while mobile data works. So when it
    // says offline, ask YouTube directly before believing it.
    try {
      final conn = Connectivity();
      await _setOnline(await conn.checkConnectivity());
      _connSub = conn.onConnectivityChanged.listen(_setOnline);
    } catch (_) {
      online = await _reachable();
    }
    unawaited(syncChannelList());
    _listTimer = Timer.periodic(const Duration(minutes: 30), (_) => syncChannelList());
    _recheck = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (!online) await _setOnline(const [ConnectivityResult.none]);
    });

    notifyListeners();
    if (!offline) unawaited(refresh());
  }

  Timer? _recheck;
  Timer? _listTimer;

  /// Why the last connection check failed (shown to help fix problems).
  String? netProblem;

  Future<bool> _reachable() async {
    if (kIsWeb) return true;
    netProblem = await yt.youtubeProblem();
    return netProblem == null;
  }

  /// "Try again" button on the offline banner.
  Future<void> recheckConnection() async {
    final ok = await _reachable();
    if (ok != online) {
      online = ok;
      if (ok) unawaited(refresh());
    }
    notifyListeners();
  }

  Future<void> _setOnline(List<ConnectivityResult> r) async {
    final hinted = r.any((e) => e != ConnectivityResult.none);
    final now = hinted || await _reachable();
    if (hinted) netProblem = null;
    if (now != online) {
      online = now;
      notifyListeners();
      if (online && !forceOffline) unawaited(refresh());
    }
  }

  // ---- Catalog ----

  Future<void> refresh() async {
    // Pull-to-refresh while marked offline: check again for real.
    if (!online && !forceOffline) await _setOnline(const [ConnectivityResult.none]);
    if (offline || refreshing || channels.isEmpty) return;
    refreshing = true;
    lastError = null;
    notifyListeners();
    final errors = <String>[];
    await Future.wait(channels.map((c) async {
      try {
        _catalog[c.id] = await yt.fetchChannelVideos(c);
      } catch (e) {
        errors.add(c.title);
      }
    }));
    if (errors.isNotEmpty) {
      lastError = "Couldn't load: ${errors.join(', ')}";
    }
    refreshing = false;
    await _persistCatalog();
    notifyListeners();
  }

  // Shorts are never shown, including any left in an older cache.
  List<VideoItem> get _allOnline => [
        for (final c in channels) ...?_catalog[c.id]?.where((v) => !v.isShort),
      ];

  /// Saved videos from channels that are still approved.
  List<DownloadedVideo> get savedVideos {
    final ids = approvedIds;
    final list = _saved.values.where((d) => ids.contains(d.video.channelId) && !d.video.isShort).toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return list;
  }

  DownloadedVideo? savedFor(String videoId) {
    final d = _saved[videoId];
    if (d == null || d.video.isShort || !approvedIds.contains(d.video.channelId)) return null;
    return d;
  }

  /// Home feed. Online: newest uploads from approved channels, nudged toward
  /// channels the kid watches most, skipping things just watched.
  /// Offline: everything saved on the phone.
  List<VideoItem> homeFeed({String? channelId, int seed = 0}) {
    if (offline) {
      return savedVideos
          .map((d) => d.video)
          .where((v) => channelId == null || v.channelId == channelId)
          .toList();
    }
    final pool = _allOnline.where((v) => channelId == null || v.channelId == channelId);
    return _rank(pool.toList(), seed);
  }

  /// "Up next" for the watch page: same channel first, then the rest.
  List<VideoItem> upNext(VideoItem current) {
    final feed = homeFeed().where((v) => v.id != current.id).toList();
    feed.sort((a, b) {
      final sa = a.channelId == current.channelId ? 0 : 1;
      final sb = b.channelId == current.channelId ? 0 : 1;
      return sa - sb;
    });
    return feed.take(20).toList();
  }

  List<VideoItem> _rank(List<VideoItem> pool, int seed) {
    final rnd = Random(seed);
    final counts = <String, int>{};
    for (final h in _history) {
      final ch = h.split('|').last;
      counts[ch] = (counts[ch] ?? 0) + 1;
    }
    final recent = _history.take(15).map((h) => h.split('|').first).toSet();
    final scored = <(double, VideoItem)>[];
    final seenPerChannel = <String, int>{};
    for (final v in pool) {
      final perChannelIndex = seenPerChannel[v.channelId] ?? 0;
      seenPerChannel[v.channelId] = perChannelIndex + 1;
      var score = 1.0 / (1 + perChannelIndex * 0.15); // newer first within a channel
      score *= 1 + log(1 + (counts[v.channelId] ?? 0)) * 0.3; // favourite channels
      if (recent.contains(v.id)) score *= 0.2; // just watched
      score *= 0.75 + rnd.nextDouble() * 0.5; // a little variety
      scored.add((score, v));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.map((e) => e.$2).toList();
  }

  // ---- Search (only approved channels) ----

  List<VideoItem> searchLocal(String q) {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return [];
    final source = offline ? savedVideos.map((d) => d.video) : _allOnline;
    final seen = <String>{};
    return source.where((v) {
      final hay = '${v.title} ${v.channelTitle}'.toLowerCase();
      return words.every(hay.contains) && seen.add(v.id);
    }).toList();
  }

  Future<List<VideoItem>> search(String q) async {
    final local = searchLocal(q);
    if (offline) return local;
    try {
      final remote = await yt.search(q, approvedIds);
      final seen = local.map((v) => v.id).toSet();
      return [...local, ...remote.where((v) => !v.isShort && seen.add(v.id))];
    } catch (_) {
      return local;
    }
  }

  // ---- Watching & downloading ----

  /// Called when a video starts playing. Records it and saves it for offline.
  void onWatched(VideoItem v) {
    _history.remove('${v.id}|${v.channelId}');
    _history.insert(0, '${v.id}|${v.channelId}');
    if (_history.length > 300) _history = _history.sublist(0, 300);
    _prefs.setStringList(_kHistory, _history);
    unawaited(startDownload(v));
  }

  Future<void> startDownload(VideoItem v) async {
    if (!canDownload || offline) return;
    if (v.isShort || !approvedIds.contains(v.channelId)) return;
    if (_saved.containsKey(v.id) || downloading.containsKey(v.id)) return;
    downloading[v.id] = 0;
    notifyListeners();
    var lastNotify = DateTime.now();
    try {
      final d = await _downloads.download(v, (p) {
        downloading[v.id] = p;
        if (DateTime.now().difference(lastNotify).inMilliseconds > 500) {
          lastNotify = DateTime.now();
          notifyListeners();
        }
      });
      _saved[v.id] = d;
      await _persistDownloads();
    } catch (e) {
      debugPrint('Download failed for ${v.id}: $e');
    } finally {
      downloading.remove(v.id);
      notifyListeners();
    }
  }

  Future<void> deleteDownload(String videoId) async {
    final d = _saved.remove(videoId);
    if (d != null) await _downloads.delete(d);
    await _persistDownloads();
    notifyListeners();
  }

  Future<void> deleteAllDownloads() async {
    for (final d in _saved.values.toList()) {
      await _downloads.delete(d);
    }
    _saved.clear();
    await _persistDownloads();
    notifyListeners();
  }

  int get savedBytes => _saved.values.fold(0, (a, d) => a + d.bytes);

  // ---- Parent controls ----

  static String _hash(String pin) => sha256.convert(utf8.encode('kidtube:$pin')).toString();

  bool checkPin(String pin) => _prefs.getString(_kPin) == _hash(pin);

  Future<void> setPin(String pin) async {
    await _prefs.setString(_kPin, _hash(pin));
    notifyListeners();
  }

  Future<void> setDownloadsEnabled(bool on) async {
    await _prefs.setBool(_kDownloadsOn, on);
    notifyListeners();
  }

  Future<void> setForceOffline(bool on) async {
    await _prefs.setBool(_kForceOffline, on);
    notifyListeners();
    if (!offline && _catalog.isEmpty) unawaited(refresh());
  }

  /// Looks up and approves a channel. Returns it so the UI can confirm.
  Future<ApprovedChannel> addChannel(String input) async {
    final ch = await yt.resolveChannel(input);
    if (!online) {
      online = true; // the lookup just worked, so we're online
      notifyListeners();
    }
    if (!channels.any((c) => c.id == ch.id)) {
      channels = [...channels, ch];
      await _prefs.setString(_kChannels, jsonEncode(channels.map((c) => c.toJson()).toList()));
      notifyListeners();
      try {
        _catalog[ch.id] = await yt.fetchChannelVideos(ch);
        await _persistCatalog();
      } catch (_) {}
      notifyListeners();
    }
    return ch;
  }

  // ---- Channel list file (checked at start and every 30 minutes) ----

  static const _kGhKey = 'githubKey';
  final _secure = const FlutterSecureStorage();
  final _gh = GithubListFile(http.Client());
  String? _ghKey;

  /// A GitHub key lets the app read a private list file and add channels to it.
  bool get hasGithubKey => (_ghKey ?? '').isNotEmpty;

  Future<void> setGithubKey(String? key) async {
    _ghKey = (key ?? '').trim().isEmpty ? null : key!.trim();
    try {
      _ghKey == null ? await _secure.delete(key: _kGhKey) : await _secure.write(key: _kGhKey, value: _ghKey);
    } catch (_) {}
    notifyListeners();
    await syncChannelList();
  }

  bool get _useGithubApi => hasGithubKey && GithubListFile.isGithubLink(channelListUrl);

  Future<(int, String, String?)> _readListFile() async {
    if (_useGithubApi) return _gh.read(channelListUrl, _ghKey!);
    final r = await yt.fetchText(toRawUrl(channelListUrl));
    return (r.$1, r.$2, null);
  }

  static String _readError(int status) => switch (status) {
        401 || 403 => 'the GitHub key was refused (check it can read and write this repo)',
        404 => 'not found (a private repo needs a GitHub key)',
        _ => 'error $status',
      };

  /// Adds channels picked in the app to the list file as a commit.
  Future<void> _saveToListFile(List<ApprovedChannel> added) async {
    if (added.isEmpty || channelListUrl.isEmpty) return;
    final when = _hhmm(DateTime.now());
    if (!_useGithubApi) {
      await _prefs.setString(_kListStatus,
          "Saved $when in the app only: add a GitHub key to also save new channels to the file");
      notifyListeners();
      return;
    }
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final (status, text, sha) = await _gh.read(channelListUrl, _ghKey!);
        if (status != 200 || sha == null) {
          await _prefs.setString(_kListStatus, "Couldn't save to the file at $when: ${_readError(status)}");
          break;
        }
        final missing = added.where((c) => !text.contains(c.id)).toList();
        if (missing.isEmpty) break;
        final lines = missing.map((c) => '- https://www.youtube.com/channel/${c.id} ${c.title}');
        final body = '${text.trimRight()}\n${lines.join('\n')}\n';
        final names = missing.map((c) => c.title).join(', ');
        final put = await _gh.write(channelListUrl, _ghKey!, body, sha, 'Add $names (from the kids app)');
        if (put == 200 || put == 201) {
          final done = (_prefs.getStringList(_kListDone) ?? []).toSet()
            ..addAll(missing.map((c) => 'https://www.youtube.com/channel/${c.id}'.toLowerCase()));
          await _prefs.setStringList(_kListDone, done.toList());
          await _prefs.setString(_kListStatus, 'Saved $when: added $names to the file');
          break;
        }
        if (put != 409 && put != 422) {
          await _prefs.setString(_kListStatus, "Couldn't save to the file at $when: ${_readError(put)}");
          break;
        }
        // 409/422: the file changed meanwhile; read it again and retry once.
      }
    } catch (_) {
      await _prefs.setString(_kListStatus, "Couldn't save to the file at $when: no connection");
    }
    notifyListeners();
  }

  String get channelListUrl {
    final saved = _prefs.getString(_kListUrl);
    // The list moved from the old youtube-clone-raef repo; follow it.
    if (saved == null || saved.contains('github.com/mrafsyam/youtube-clone-raef/')) return defaultChannelListUrl;
    return saved;
  }
  String? get channelListStatus => _prefs.getString(_kListStatus);
  bool _syncingList = false;
  bool get syncingList => _syncingList;
  DateTime? _lastListSync;

  /// When the app comes back to the screen, check the list if it's been a while.
  void onAppResumed() {
    final last = _lastListSync;
    if (last == null || DateTime.now().difference(last) > const Duration(minutes: 30)) {
      unawaited(syncChannelList());
    }
  }

  Future<void> setChannelListUrl(String url) async {
    await _prefs.setString(_kListUrl, url.trim());
    await _prefs.remove(_kListDone);
    notifyListeners();
    await syncChannelList();
  }

  /// A github.com "blob" link becomes the raw file link the app can read.
  static String toRawUrl(String url) {
    final m = RegExp(r'^https?://github\.com/([^/]+)/([^/]+)/blob/(.+)$').firstMatch(url.trim());
    return m == null ? url.trim() : 'https://raw.githubusercontent.com/${m[1]}/${m[2]}/${m[3]}';
  }

  /// Reads channel entries from a Markdown/text list: skips headings, takes
  /// bullets, plain lines, and links ([name](url) or bare URLs).
  static List<String> parseChannelList(String text) {
    final buf = StringBuffer();
    for (var line in text.split('\n')) {
      line = line.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('<!--') || line.startsWith('>')) continue;
      line = line.replaceFirst(RegExp(r'^([-*+]|\d+[.)])\s+'), '');
      line = line.replaceAllMapped(RegExp(r'\[[^\]]*\]\(([^)]+)\)'), (m) => m[1]!);
      line = line.replaceAll('`', '');
      // Keep only the first word-like token (drops trailing notes).
      final first = line.split(RegExp(r'\s+')).first;
      if (first.isNotEmpty) buf.writeln(first);
    }
    return splitChannelInput(buf.toString());
  }

  /// Adds channels that are new in the list file. Entries already handled
  /// are remembered, so a channel the parent removes here isn't re-added
  /// unless its line changes.
  Future<void> syncChannelList() async {
    final url = channelListUrl;
    if (url.isEmpty || _syncingList || forceOffline) return;
    _syncingList = true;
    _lastListSync = DateTime.now();
    try {
      final res = await _readListFile();
      final when = _hhmm(DateTime.now());
      if (res.$1 != 200) {
        await _prefs.setString(_kListStatus, "Checked $when: can't read the file, ${_readError(res.$1)}");
        return;
      }
      final done = (_prefs.getStringList(_kListDone) ?? []).toSet();
      final entries = parseChannelList(res.$2);
      final fresh = entries.where((e) => !done.contains(e.toLowerCase())).toList();
      var msg = 'Checked $when: ${entries.length} in the file';
      if (fresh.isNotEmpty) {
        final r = await addChannels(fresh, saveToFile: false);
        done.addAll(r.foundInputs.map((e) => e.toLowerCase()));
        await _prefs.setStringList(_kListDone, done.toList());
        if (r.added.isNotEmpty) msg += ', added ${r.added.join(', ')}';
        if (r.failed.isNotEmpty) msg += ", couldn't find ${r.failed.join(', ')}";
      } else {
        msg += ', nothing new';
      }
      await _prefs.setString(_kListStatus, msg);
      // Keep the file complete: channels approved in the app (including ones
      // added before a GitHub key was set) are written back to it.
      if (_useGithubApi) {
        final notInFile = channels.where((c) => !res.$2.contains(c.id)).toList();
        if (notInFile.isNotEmpty) await _saveToListFile(notInFile);
      }
    } catch (e) {
      await _prefs.setString(_kListStatus, "Checked ${_hhmm(DateTime.now())}: no connection");
    } finally {
      _syncingList = false;
      notifyListeners();
    }
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Splits pasted text into channel entries: one per line, comma or space.
  /// "name@handle" style entries are read as "@handle".
  static List<String> splitChannelInput(String text) {
    final seen = <String>{};
    final out = <String>[];
    for (var t in text.split(RegExp(r'[\s,;]+'))) {
      t = t.trim();
      if (t.isEmpty) continue;
      final at = t.indexOf('@');
      if (at > 0 && !t.contains('/')) t = t.substring(at);
      if (seen.add(t.toLowerCase())) out.add(t);
    }
    return out;
  }

  /// Adds many channels at once (a few lookups at a time). Returns what
  /// happened to each entry so the parent can see what failed.
  Future<BatchAddResult> addChannels(List<String> inputs,
      {void Function(int done, int total)? onProgress, bool saveToFile = true}) async {
    final result = BatchAddResult();
    var done = 0;
    var next = 0;
    final resolved = <ApprovedChannel>[];

    Future<void> worker() async {
      while (next < inputs.length) {
        final input = inputs[next++];
        try {
          final ch = await yt.resolveChannel(input);
          final already = channels.any((c) => c.id == ch.id) || resolved.any((c) => c.id == ch.id);
          if (already) {
            result.alreadyThere.add(ch.title);
            result.foundInputs.add(input);
          } else {
            resolved.add(ch);
            result.added.add(ch.title);
            result.foundInputs.add(input);
          }
        } catch (_) {
          result.failed.add(input);
        }
        onProgress?.call(++done, inputs.length);
      }
    }

    await Future.wait(List.generate(min(4, inputs.length), (_) => worker()));

    if (resolved.isNotEmpty) {
      if (!online) online = true; // lookups worked, so we're online
      channels = [...channels, ...resolved];
      await _prefs.setString(_kChannels, jsonEncode(channels.map((c) => c.toJson()).toList()));
      notifyListeners();
      await Future.wait(resolved.map((ch) async {
        try {
          _catalog[ch.id] = await yt.fetchChannelVideos(ch);
        } catch (_) {}
      }));
      await _persistCatalog();
      notifyListeners();
      if (saveToFile) unawaited(_saveToListFile(resolved));
    }
    return result;
  }

  Future<void> removeChannel(String id) async {
    channels = channels.where((c) => c.id != id).toList();
    _catalog.remove(id);
    await _prefs.setString(_kChannels, jsonEncode(channels.map((c) => c.toJson()).toList()));
    await _persistCatalog();
    notifyListeners();
  }

  // ---- Persistence ----

  List<Map<String, dynamic>> _readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  Future<void> _persistCatalog() => _prefs.setString(
      _kCatalog, jsonEncode(_catalog.map((k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()))));

  Future<void> _persistDownloads() =>
      _prefs.setString(_kDownloads, jsonEncode(_saved.values.map((d) => d.toJson()).toList()));

  @override
  void dispose() {
    _connSub?.cancel();
    _recheck?.cancel();
    _listTimer?.cancel();
    yt.dispose();
    super.dispose();
  }
}

class BatchAddResult {
  final List<String> added = [];
  final List<String> alreadyThere = [];
  final List<String> failed = [];
  final List<String> foundInputs = []; // entries that matched a channel
}
