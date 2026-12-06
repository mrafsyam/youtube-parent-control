import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../widgets/common.dart';
import 'parent_screen.dart';
import 'watch_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _channel; // null = all
  int _seed = DateTime.now().millisecondsSinceEpoch ~/ 3600000; // reshuffles hourly

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    if (state.channels.isEmpty) {
      return EmptyMessage(
        icon: Icons.family_restroom_rounded,
        title: 'Ask a grown-up to add channels',
        body: 'Grown-ups: tap the lock to set a PIN and choose which channels can be watched.',
        action: FilledButton.icon(
          onPressed: () => openParentArea(context),
          icon: const Icon(Icons.lock_rounded),
          label: const Text('Parent settings'),
        ),
      );
    }

    if (_channel != null && !state.channels.any((c) => c.id == _channel)) _channel = null;
    final feed = state.homeFeed(channelId: _channel, seed: _seed);

    return RefreshIndicator(
      color: kBrandRed,
      onRefresh: () async {
        setState(() => _seed++);
        await state.refresh();
      },
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                _chip('All', _channel == null, () => setState(() => _channel = null)),
                for (final c in state.channels)
                  _chip(c.title, _channel == c.id, () => setState(() => _channel = c.id)),
              ],
            ),
          ),
        ),
        if (state.forceOffline)
          const SliverToBoxAdapter(
            child: _Banner(
              icon: Icons.airplanemode_active_rounded,
              text: 'Offline mode is on, so only saved videos show. '
                  'A grown-up can turn it off in Parent settings (lock icon).',
              color: Color(0xFFFFF3CD),
            ),
          )
        else if (state.offline)
          SliverToBoxAdapter(
            child: _Banner(
              icon: Icons.wifi_off_rounded,
              text: "Can't reach YouTube. Showing videos saved on this phone."
                  "${state.netProblem != null ? ' (${state.netProblem})' : ''}",
              color: const Color(0xFFFFF3CD),
              action: TextButton(onPressed: state.recheckConnection, child: const Text('Try again')),
            ),
          ),
        if (state.lastError != null && !state.offline)
          SliverToBoxAdapter(
            child: _Banner(icon: Icons.info_outline, text: state.lastError!, color: const Color(0xFFFDE2E1)),
          ),
        if (state.refreshing && feed.isEmpty)
          const SliverFillRemaining(child: Center(child: CircularProgressIndicator(color: kBrandRed))),
        if (!state.refreshing && feed.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyMessage(
              icon: state.offline ? Icons.download_for_offline_rounded : Icons.smart_display_rounded,
              title: state.offline ? 'No saved videos yet' : 'No videos yet',
              body: state.offline
                  ? 'Videos you watch with internet are saved for later.'
                  : 'Pull down to try again.',
            ),
          ),
        // One column on phones, a grid on wide screens (tablets, browsers).
        SliverLayoutBuilder(builder: (context, constraints) {
          final w = constraints.crossAxisExtent;
          final cols = (w / 420).floor().clamp(1, 4);
          Widget card(int i) => VideoCard(video: feed[i], onTap: () => openVideo(context, feed[i]));
          if (cols == 1) return SliverList.builder(itemCount: feed.length, itemBuilder: (_, i) => card(i));
          final cellW = (w - 16 * (cols + 1)) / cols;
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 16,
                mainAxisExtent: cellW * 9 / 16 + 96,
              ),
              itemCount: feed.length,
              itemBuilder: (_, i) => ClipRRect(borderRadius: BorderRadius.circular(12), child: card(i)),
            ),
          );
        }),
      ]),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          showCheckmark: false,
          selectedColor: Colors.black87,
          labelStyle: TextStyle(color: selected ? Colors.white : Colors.black87, fontWeight: FontWeight.w600),
          backgroundColor: Colors.grey.shade200,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  final Widget? action;
  const _Banner({required this.icon, required this.text, required this.color, this.action});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
          ?action,
        ]),
      );
}
