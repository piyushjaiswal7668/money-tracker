// Every screen at 3 phone sizes × light/dark × text scale 1.0/1.3 × every
// theme, with real data. Any overflow, exception or failed transition fails.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/app.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/models/catalog.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/screens/epf_screen.dart';
import 'package:money_tracker/screens/investment_screen.dart';
import 'package:money_tracker/screens/onboarding_screen.dart';
import 'package:money_tracker/screens/scan_screen.dart';
import 'package:money_tracker/screens/settings_pages.dart';
import 'package:money_tracker/screens/settings_screen.dart';
import 'package:money_tracker/screens/wealth_forms.dart';
import 'package:money_tracker/seed_personal.dart';
import 'package:money_tracker/state/app_state.dart';
import 'package:money_tracker/theme.dart';
import 'package:money_tracker/utils/money.dart';
import 'package:money_tracker/widgets/paywall.dart';

import 'helpers.dart';

const sizes = [Size(360, 640), Size(393, 852), Size(430, 932)];

Future<void> fill(Repository r) async {
  await loadPersonalSeed(r, seedJson());
  await r.addEntry(inn(85000, 'Salary', party: 'Employer Private Limited'));
  await r.addEntry(
    inn(5000, 'Family money', party: 'Papa', date: '2026-12-05'),
  );
  await r.addEntry(
    out(450, 'Food & eating out', party: 'Swiggy', date: '2026-12-14'),
  );
  await r.addEntry(
    out(
      12345678,
      'Shopping',
      party: 'A very long shop name that keeps going',
      date: '2026-12-13',
    ),
  );
  await r.addEntry(
    out(3200, 'Groceries', party: 'Blinkit', date: '2026-11-20'),
  );
  await r.addEntry(
    out(
      2100,
      'Fuel',
      party: 'HP petrol pump',
      date: '2026-12-02',
      account: 'Credit card',
    ),
  );
  final inv = (await r.investments()).first.id!;
  await r.addMoneyToInvestment(inv, 10000);
  await r.updateInvestmentValue(inv, 10850.5);
  await r.payEmi((await r.loans()).first.id!);
  final bills = await r.bills('2026-12');
  await r.tickBill(bills.first, '2026-12');
  await r.settleDue((await r.dues()).first.id!, 5000);
  // A running SIP with a long fund name, growth, an end date and an old
  // real value, so the investment page shows an estimate and a long graph.
  await r.saveInvestment(
    Investment(
      name: 'Flexi cap SIP',
      type: 'SIP / Mutual fund',
      fundName: 'Parag Parikh Flexi Cap Fund – Direct Plan – Growth Option',
      monthly: 5000,
      invested: 60000,
      currentValue: 71234,
      valueUpdated: '2026-09-10',
      startMonth: '2025-10',
      growthPct: 12,
      payUntilMonth: '2035-10',
      maturityMonth: '2045-10',
    ),
  );
  await r.applyEpf(
    intoId: null,
    name: 'EPF',
    balance: 51743,
    invested: 50655,
    monthly: 3917,
    growthPct: 8.25,
    maturityMonth: '2057-01',
    note: 'Pension (EPS) is not counted.',
    history: [
      (date: '2026-03-01', value: 2350),
      (date: '2026-11-07', value: 51743),
    ],
  );
  await r.snapshotNetWorth('2026-11');
  await r.setSetting('tip_log', '1');
}

void main() {
  late AppState state;

  Future<void> boot(
    WidgetTester tester, {
    required ThemeId theme,
    required Brightness b,
    required double scale,
    required Size size,
    bool onboarding = true,
  }) async {
    useTestClock();
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.platformBrightnessTestValue = b;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final r = await openTestRepo();
    await fill(r);
    await r.setSetting('backup_nudge_hidden', null);
    state = await makeState(repo: r, pro: true);
    if (onboarding) await state.finishOnboarding();
    await state.chooseTheme(theme: theme, accent: AccentId.theme);
    await tester.pumpWidget(MoneyTrackerApp(state: state));
    await tester.pumpAndSettle();
  }

  /// Scrolls every scrollable on screen to its end so lazily built rows are laid out.
  Future<void> scrollAll(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      final s = find.byType(Scrollable).hitTestable();
      if (s.evaluate().isEmpty) return;
      await tester.drag(s.first, const Offset(0, -700), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Pushes [page] the way the app does and steps through the transition.
  Future<void> visit(WidgetTester tester, Widget page) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).last);
    final route = CupertinoPageRoute<void>(builder: (_) => page);
    // ignore: unawaited_futures
    nav.push(route);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    await scrollAll(tester);
    nav.pop();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
  }

  Future<void> everyScreen(WidgetTester tester) async {
    // Tabs.
    await scrollAll(tester);
    for (final tab in ['Summary', 'Owed', 'Loans & SIPs', 'Bills', 'Log']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      await scrollAll(tester);
      final e = tester.takeException();
      expect(
        e,
        isNull,
        reason: '$tab: ${e is FlutterError ? e.toStringDeep() : e}',
      );
    }
    // Donut mode.
    await tester.tap(find.text('Summary').last);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(Scrollable).hitTestable().first,
      const Offset(0, 6000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Donut'));
    await tester.pumpAndSettle();
    await scrollAll(tester);
    await tester.tap(find.text('Log').last);
    await tester.pumpAndSettle();
    // Settings from the gear, with its real transition.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.gear));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    for (final p in <Widget>[
      const AppearancePage(),
      const BackupScreen(),
      const AiSettingsPage(),
      const ImportPage(),
      const AccountsPage(),
      const HelpPage(),
      const AboutPage(),
      const PrivacyPolicyPage(),
      const EpfScreen(),
      for (final i in await state.repo.investments())
        InvestmentScreen(id: i.id!),
      const LoanForm(),
      InvestmentForm(editing: (await state.repo.investments()).first),
      const ScanScreen(),
    ]) {
      await visit(tester, p);
    }
    await scrollAll(tester);
    final back = tester.state<NavigatorState>(find.byType(Navigator).last);
    back.pop();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    // The Pro sheet.
    // ignore: unawaited_futures
    showPaywall(
      tester.element(find.text('Log').last),
      reason: 'Free covers 2 loans.',
    );
    await tester.pumpAndSettle();
    expect(find.text('Not now'), findsOneWidget);
    await tester.ensureVisible(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
  }

  for (final theme in ThemeId.values) {
    for (final b in Brightness.values) {
      for (final scale in [1.0, 1.3]) {
        for (final size in sizes) {
          testWidgets(
            '${theme.name} ${b.name} ×$scale ${size.width.toInt()}×${size.height.toInt()}',
            (tester) async {
              await boot(tester, theme: theme, b: b, scale: scale, size: size);
              await everyScreen(tester);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }

  for (final size in sizes) {
    testWidgets('welcome screens and lock screen ${size.width.toInt()}', (
      tester,
    ) async {
      await boot(
        tester,
        theme: ThemeId.classic,
        b: Brightness.light,
        scale: 1.3,
        size: size,
        onboarding: false,
      );
      expect(find.text('Track every rupee'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('Start fresh'), findsOneWidget);
      expect(find.text('Restore a backup'), findsOneWidget);
      expect(find.text('Restore from Google Drive'), findsOneWidget);
      await tester.tap(find.text('Start fresh'));
      await tester.pumpAndSettle();
      expect(find.text('Daily log'), findsWidgets);
      expect(state.onboardingDone, isTrue);

      await tester.pumpWidget(const SizedBox());
      final auth = FakeAuth(succeed: false);
      final r = await openTestRepo();
      await r.setSetting('lock_enabled', '1');
      await r.setSetting('onboarding_done', '1');
      // Locked start-up calls a platform channel; let it finish in real time.
      state = (await tester.runAsync(() => makeState(repo: r, auth: auth)))!;
      await tester.pumpWidget(MoneyTrackerApp(state: state));
      await tester.pumpAndSettle();
      expect(find.byType(LockScreen), findsOneWidget);
      auth.succeed = true;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.byType(LockScreen), findsNothing);
    });
  }

  testWidgets('leaving a tab and coming back shows its main page again', (
    tester,
  ) async {
    useTestClock();
    final s = await makeState();
    await s.finishOnboarding();
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.gear));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    await tester.tap(find.text('Summary').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log').last);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.text('Daily log'), findsWidgets);
    // Tapping the tab you are already on also goes back to its main page.
    await tester.tap(find.byIcon(CupertinoIcons.gear));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log').last);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('an investment without amounts shows no made-up graph', (
    tester,
  ) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    final id = await s.repo.saveInvestment(
      Investment(
        name: 'New SIP',
        type: 'SIP / Mutual fund',
        monthly: 2000,
        growthPct: 12,
      ),
    );
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).last);
    // ignore: unawaited_futures
    nav.push(
      CupertinoPageRoute<void>(builder: (_) => InvestmentScreen(id: id)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Value now'), findsNothing);
    expect(find.textContaining('to see the graph'), findsOneWidget);
    expect(find.textContaining('to see what this may reach'), findsOneWidget);
    expect(find.text('Add the month you started in Edit.'), findsOneWidget);
  });

  testWidgets('a far-off end date shows 5 years first, then until the end', (
    tester,
  ) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    Investment sip(String until) => Investment(
      name: 'SIP $until',
      type: 'SIP / Mutual fund',
      monthly: 5000,
      invested: 60000,
      currentValue: 70000,
      valueUpdated: today(),
      growthPct: 12,
      maturityMonth: until,
    );
    final far = await s.repo.saveInvestment(sip('2045-10'));
    final near = await s.repo.saveInvestment(sip('2028-06'));
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).last);

    // ignore: unawaited_futures
    nav.push(
      CupertinoPageRoute<void>(builder: (_) => InvestmentScreen(id: far)),
    );
    await tester.pumpAndSettle();
    final in5 = 'Expected ${fmtMonth(addMonths(currentMonth(), 60))}';
    expect(find.text('Next\n5 years'), findsOneWidget);
    expect(find.textContaining(in5), findsOneWidget);
    await tester.tap(find.text('Matures\nOct 2045'));
    await tester.pumpAndSettle();
    expect(find.textContaining(in5), findsNothing);
    expect(find.textContaining('Expected Oct 2045'), findsOneWidget);
    nav.pop();
    await tester.pumpAndSettle();

    // Ending within 5 years: no switch, the graph runs to the end.
    // ignore: unawaited_futures
    nav.push(
      CupertinoPageRoute<void>(builder: (_) => InvestmentScreen(id: near)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Next\n5 years'), findsNothing);
    expect(find.textContaining('Expected Jun 2028'), findsOneWidget);
    nav.pop();
    await tester.pumpAndSettle();

    // Pay in for 10 years, withdraw after 20: three ranges.
    final plan = await s.repo.saveInvestment(
      Investment(
        name: 'ULIP 20y',
        type: 'ULIP',
        monthly: 5000,
        invested: 60000,
        currentValue: 70000,
        valueUpdated: today(),
        growthPct: 10,
        payUntilMonth: '2036-12',
        maturityMonth: '2046-12',
      ),
    );
    // ignore: unawaited_futures
    nav.push(
      CupertinoPageRoute<void>(builder: (_) => InvestmentScreen(id: plan)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Next\n5 years'), findsOneWidget);
    expect(find.text('Matures\nDec 2046'), findsOneWidget);
    await tester.tap(find.text('Paying until\nDec 2036'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Expected Dec 2036'), findsOneWidget);
    expect(
      find.textContaining('then growing until it matures'),
      findsOneWidget,
    );
  });

  testWidgets('a family account shows its balance and statement', (
    tester,
  ) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    const fam = 'Family account';
    await s.repo.addAccount(fam);
    await s.repo.addEntry(inn(30000, 'Family', party: 'Parents', account: fam));
    await s.repo.addEntry(
      out(15000, 'EMI', party: 'Car loan', account: fam, date: '2026-12-05'),
    );
    await s.repo.addEntry(out(2000, 'Groceries', account: fam));
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Summary').last);
    await tester.pumpAndSettle();
    final fam0 = find.text(fam).hitTestable();
    for (var i = 0; i < 12 && fam0.evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('ACCOUNT BALANCES (ALL TIME)'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('In ₹30,000 · Spent ₹17,000'), findsOneWidget);
    await tester.tap(fam0);
    await tester.pumpAndSettle();
    expect(find.text('Came in'), findsOneWidget);
    expect(find.text('₹13,000'), findsOneWidget);
    expect(find.text('All time'), findsOneWidget);
    expect(find.text('Share statement'), findsOneWidget);
    expect(find.text('Car loan'), findsOneWidget);
  });

  testWidgets('a bill can be paid from your own account', (tester) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    await s.repo.addAccount('Family account');
    await s.repo.addBill(
      Bill(
        name: 'Car EMI',
        amount: 15000,
        dueDay: 5,
        category: 'EMI',
        paidWith: 'Bank',
      ),
    );
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bills').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Car EMI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bank').last);
    await tester.pumpAndSettle();
    expect(find.text('Family account'), findsWidgets);
  });

  testWidgets('a backup can be saved to the phone or shared', (tester) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).last);
    // ignore: unawaited_futures
    nav.push(CupertinoPageRoute<void>(builder: (_) => const BackupScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Save to phone'), findsOneWidget);
    expect(find.text('Share backup file'), findsOneWidget);
    expect(find.text('Restore from file'), findsOneWidget);
    // A short password stops both before anything is made.
    await tester.tap(find.byType(CupertinoSwitch).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField).at(0), 'abc');
    await tester.enterText(find.byType(CupertinoTextField).at(1), 'abc');
    await tester.tap(find.text('Save to phone'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 6 characters.'), findsOneWidget);
  });

  testWidgets('tapping a bill opens it for editing', (tester) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    await s.repo.addBill(
      Bill(
        name: 'Gym',
        amount: 1500,
        dueDay: 5,
        category: outCategories.first,
        paidWith: 'Bank',
      ),
    );
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bills').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.pumpAndSettle();
    expect(find.text('Edit bill'), findsOneWidget);
    final amount = find.byWidgetPredicate(
      (w) =>
          w is EditableText && w.controller.text.replaceAll(',', '') == '1500',
    );
    expect(amount, findsOneWidget);
    await tester.enterText(amount, '1200');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final b = (await s.repo.bills(currentMonth())).single;
    expect((b.name, b.amount, b.dueDay), ('Gym', 1200, 5));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('tapping someone in Owed opens them for editing', (tester) async {
    useTestClock();
    final s = await makeState(pro: true);
    await s.finishOnboarding();
    final id = await s.repo.addDue(
      Due(person: 'Ravi', direction: 'they_owe', amount: 10000),
    );
    await s.repo.settleDue(id, 2000);
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Owed').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ravi'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsWidgets);
    expect(find.text('Got back so far'), findsOneWidget);
    EditableText field(String v) => tester.widget<EditableText>(
      find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text.replaceAll(',', '') == v,
      ),
    );
    expect(field('10000'), isNotNull);
    expect(field('2000'), isNotNull);
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is EditableText &&
            w.controller.text.replaceAll(',', '') == '10000',
      ),
      '8000',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is EditableText &&
            w.controller.text.replaceAll(',', '') == '2000',
      ),
      '3000',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final d = (await s.repo.dues()).single;
    expect((d.person, d.amount, d.settled), ('Ravi', 8000, 3000));
    expect(find.text('Save changes'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  for (final choice in ['Cancel', 'Delete']) {
    testWidgets('swiping an entry and tapping $choice does only that', (
      tester,
    ) async {
      useTestClock();
      final s = await makeState(pro: true);
      await s.finishOnboarding();
      for (final (amount, party) in [
        (300.0, 'Shop A'),
        (400.0, 'Shop B'),
        (500.0, 'Shop C'),
        (600.0, 'Shop D'),
      ]) {
        await s.repo.addEntry(out(amount, 'Groceries', party: party));
      }
      await tester.pumpWidget(MoneyTrackerApp(state: s));
      await tester.pumpAndSettle();
      final row = find.textContaining('Shop B');
      await tester.dragUntilVisible(
        row,
        find.byType(Scrollable).first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.drag(row, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('Delete this entry?'), findsOneWidget);
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
      expect(find.text('Delete this entry?'), findsNothing);
      expect(find.text('Edit entry'), findsNothing);
      final parties = (await s.repo.allEntries()).map((e) => e.party).toSet();
      expect(parties.contains('Shop B'), choice == 'Cancel');
      expect(parties.length, choice == 'Cancel' ? 4 : 3);
      await tester.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('free users see the preview banner and fall back to Classic', (
    tester,
  ) async {
    useTestClock();
    final s = await makeState();
    await s.finishOnboarding();
    await tester.pumpWidget(MoneyTrackerApp(state: s));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).last);
    // ignore: unawaited_futures
    nav.push(CupertinoPageRoute<void>(builder: (_) => const AppearancePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Midnight theme, Pro'));
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Unlock with Pro'), findsOneWidget);
    expect(s.shownTheme, ThemeId.midnight);
    s.endPreview();
    await tester.pumpAndSettle();
    expect(s.shownTheme, ThemeId.classic);
    expect(Entry, isNotNull);
  });
}
