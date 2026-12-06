import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'screens/parent_screen.dart';
import 'screens/saved_screen.dart';
import 'screens/search_screen.dart';
import 'widgets/common.dart';

// The phone app shows "YouTube" in its header (Raf's choice for a private
// family app). The public web version keeps its own name so it isn't
// mistaken for the real YouTube site.
const appName = kIsWeb ? 'Raef TV' : 'YouTube';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(prefs);
  runApp(ChangeNotifierProvider.value(value: state, child: const KidApp()));
  await state.init();
}

class KidApp extends StatelessWidget {
  const KidApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: kBrandRed, primary: kBrandRed),
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        useMaterial3: true,
      ),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => context.read<AppState>().onAppResumed());
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offline = context.select<AppState, bool>((s) => s.offline);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
              titleSpacing: 12,
              title: const Row(children: [
                AppLogo(size: 26),
                SizedBox(width: 8),
                Text(appName, style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -1.0, fontSize: 21)),
              ]),
              actions: [
                if (offline)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(Icons.wifi_off_rounded, color: Colors.orange),
                  ),
                IconButton(
                  tooltip: 'Search',
                  icon: const Icon(Icons.search_rounded, size: 28),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
                ),
                IconButton(
                  tooltip: 'Grown-ups',
                  icon: const Icon(Icons.lock_outline_rounded),
                  onPressed: () => openParentArea(context),
                ),
              ],
            ),
      body: SafeArea(
        top: false,
        child: switch (_tab) {
          0 => const HomeScreen(),
          _ => const SavedScreen(),
        },
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black87),
          ),
        ),
        child: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        backgroundColor: Colors.white,
        indicatorColor: kBrandRed.withValues(alpha: 0.15),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          _dest(Icons.home_outlined, Icons.home_rounded, 'Home'),
          _dest(Icons.download_for_offline_outlined, Icons.download_for_offline_rounded, 'Saved'),
        ],
        ),
      ),
    );
  }

  NavigationDestination _dest(IconData icon, IconData selected, String label) =>
      NavigationDestination(
        icon: Icon(icon),
        selectedIcon: Icon(selected, color: kBrandRed),
        label: label,
      );
}
