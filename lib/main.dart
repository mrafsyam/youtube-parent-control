import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'screens/parent_screen.dart';
import 'screens/saved_screen.dart';
import 'screens/search_screen.dart';
import 'screens/shorts_screen.dart';
import 'widgets/common.dart';

const appName = 'Raef TV';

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

  @override
  Widget build(BuildContext context) {
    final offline = context.select<AppState, bool>((s) => s.offline);
    final isShorts = _tab == 1;

    return Scaffold(
      backgroundColor: isShorts ? Colors.black : Colors.white,
      appBar: isShorts
          ? null
          : AppBar(
              titleSpacing: 12,
              title: const Row(children: [
                AppLogo(size: 26),
                SizedBox(width: 8),
                Text(appName, style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.5)),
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
        top: isShorts,
        child: switch (_tab) {
          0 => const HomeScreen(),
          1 => const ShortsScreen(),
          _ => const SavedScreen(),
        },
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isShorts ? Colors.white70 : Colors.black87),
          ),
        ),
        child: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        backgroundColor: isShorts ? Colors.black : Colors.white,
        indicatorColor: kBrandRed.withValues(alpha: 0.15),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          _dest(Icons.home_outlined, Icons.home_rounded, 'Home', isShorts),
          _dest(Icons.bolt_outlined, Icons.bolt_rounded, 'Shorts', isShorts),
          _dest(Icons.download_for_offline_outlined, Icons.download_for_offline_rounded, 'Saved', isShorts),
        ],
        ),
      ),
    );
  }

  NavigationDestination _dest(IconData icon, IconData selected, String label, bool dark) =>
      NavigationDestination(
        icon: Icon(icon, color: dark ? Colors.white70 : null),
        selectedIcon: Icon(selected, color: kBrandRed),
        label: label,
      );
}
