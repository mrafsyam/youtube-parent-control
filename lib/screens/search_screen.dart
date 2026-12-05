import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'shorts_screen.dart';
import 'watch_screen.dart';

/// Search that only ever returns videos from approved channels.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctl = TextEditingController();
  List<VideoItem>? _results;
  bool _loading = false;
  int _token = 0;

  Future<void> _run(String q) async {
    if (q.trim().isEmpty) return;
    final my = ++_token;
    final state = context.read<AppState>();
    setState(() {
      _loading = true;
      _results = state.searchLocal(q);
    });
    final r = await state.search(q);
    if (!mounted || my != _token) return;
    setState(() {
      _results = r;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _open(VideoItem v) {
    if (v.isShort) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: ShortsScreen(startWith: [v, ...?_results?.where((x) => x.isShort && x.id != v.id)]),
        ),
      ));
    } else {
      openVideo(context, v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offline = context.select<AppState, bool>((s) => s.offline);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _ctl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: _run,
          decoration: InputDecoration(
            hintText: offline ? 'Search saved videos' : 'Search',
            filled: true,
            fillColor: Colors.grey.shade200,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
            suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), onPressed: () => _run(_ctl.text)),
          ),
        ),
        actions: const [SizedBox(width: 12)],
      ),
      body: Column(children: [
        if (_loading) const LinearProgressIndicator(color: kBrandRed, minHeight: 2),
        Expanded(
          child: _results == null
              ? const EmptyMessage(
                  icon: Icons.search_rounded,
                  title: 'What do you want to watch?',
                  body: 'Only shows videos from your channels.')
              : _results!.isEmpty && !_loading
                  ? const EmptyMessage(icon: Icons.search_off_rounded, title: 'Nothing found')
                  : ListView.builder(
                      itemCount: _results!.length,
                      itemBuilder: (_, i) => VideoRow(video: _results![i], onTap: () => _open(_results![i])),
                    ),
        ),
      ]),
    );
  }
}
