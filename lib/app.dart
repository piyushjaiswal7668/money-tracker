import 'package:cupertino_ui/cupertino_ui.dart';

import 'icons.dart';
import 'screens/bills_screen.dart';
import 'screens/log_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/owed_screen.dart';
import 'screens/summary_screen.dart';
import 'screens/wealth_screen.dart';
import 'services/notifications.dart';
import 'services/pro.dart';
import 'state/app_state.dart';
import 'utils/money.dart';

class MoneyTrackerApp extends StatelessWidget {
  const MoneyTrackerApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: Builder(
        builder: (context) {
          final app = context.app;
          final platform =
              MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
          final theme = app.themeFor(platform);
          return CupertinoApp(
            title: 'Money Tracker',
            debugShowCheckedModeBanner: false,
            theme: theme.cupertino(),
            builder: (context, child) {
              // Re-read the platform brightness inside the app's MediaQuery.
              final t = app.themeFor(MediaQuery.platformBrightnessOf(context));
              return t.wrap(CupertinoTheme(data: t.cupertino(), child: child!));
            },
            home: const _Root(),
          );
        },
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();
  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late final AppLifecycleListener _life;
  String _month = currentMonth();

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () => context.appRead.lock.onBackground(),
      onResume: _onResume,
    );
  }

  Future<void> _onResume() async {
    final app = context.appRead;
    if (app.lock.locked) await app.lock.unlock();
    // A new month since the app was opened: snapshot net worth, refresh reminders.
    if (currentMonth() != _month) {
      _month = currentMonth();
      await app.repo.snapshotNetWorth(_month);
      if (app.setting('reminders_on') == '1' &&
          app.notifications &&
          await app.pro.canUseTimed(TimedFeature.reminders)) {
        await Notifier.instance.scheduleBills(await app.repo.bills(_month));
      }
      setState(() {});
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Stack(
      children: [
        if (!app.onboardingDone) const OnboardingScreen() else const MainTabs(),
        if (app.lock.locked) const Positioned.fill(child: LockScreen()),
      ],
    );
  }
}

class MainTabs extends StatefulWidget {
  const MainTabs({super.key});

  @override
  State<MainTabs> createState() => _MainTabsState();
}

class _MainTabsState extends State<MainTabs> {
  static const _tabs = [
    (TabIcons.log, 'Log'),
    (TabIcons.summary, 'Summary'),
    (TabIcons.owed, 'Owed'),
    (TabIcons.wealth, 'Loans & SIPs'),
    (TabIcons.bills, 'Bills'),
  ];

  final _controller = CupertinoTabController();
  final _navigators = [
    for (var i = 0; i < _tabs.length; i++) GlobalKey<NavigatorState>(),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Leaving a tab (or tapping the tab you are on) takes it back to its main
  /// page, so coming back to Log shows the log, not Settings.
  void _onTap(int index) {
    // The scaffold has already switched tabs here, so remember the last one.
    _navigators[_current].currentState?.popUntil((r) => r.isFirst);
    _current = index;
  }

  int _current = 0;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return CupertinoTabScaffold(
      controller: _controller,
      backgroundColor: t.background,
      tabBar: CupertinoTabBar(
        backgroundColor: t.card.withValues(alpha: 0.94),
        activeColor: t.accent,
        inactiveColor: t.secondaryText,
        border: Border(top: BorderSide(color: t.separator, width: 0.5)),
        onTap: _onTap,
        items: [
          for (final (icon, label) in _tabs)
            BottomNavigationBarItem(icon: Icon(icon), label: label),
        ],
      ),
      tabBuilder: (context, i) => CupertinoTabView(
        navigatorKey: _navigators[i],
        builder: (context) => switch (i) {
          0 => const LogScreen(),
          1 => const SummaryScreen(),
          2 => const OwedScreen(),
          3 => const WealthScreen(),
          _ => const BillsScreen(),
        },
      ),
    );
  }
}
