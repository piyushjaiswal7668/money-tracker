// Runs on the phone (debug build): flutter test integration_test -d <device>
// Uses its own database file, so the app's real data is never touched.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:money_tracker/app.dart';
import 'package:money_tracker/data/database.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/services/app_lock.dart';
import 'package:money_tracker/services/backup.dart';
import 'package:money_tracker/services/pro.dart';
import 'package:money_tracker/services/secrets.dart';
import 'package:money_tracker/state/app_state.dart';
import 'package:money_tracker/utils/money.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const _dbName = 'integration_test.db';

Future<AppState> start() async {
  final path = p.join(await getDatabasesPath(), _dbName);
  final repo = Repository(await AppDatabase.open(path: path));
  final pro = ProService(repo: repo, billing: null, debugUnlock: true);
  await pro.init();
  final s = AppState(
    repo: repo,
    pro: pro,
    secrets: MemorySecretStore(),
    lock: AppLockController(DeviceAuthenticator()),
    notifications: false,
  );
  await s.load();
  return s;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(
    () async => deleteDatabase(p.join(await getDatabasesPath(), _dbName)),
  );

  testWidgets(
    'first launch → add entry → bill → restart keeps everything → backup round trip',
    (tester) async {
      var state = await start();
      await tester.pumpWidget(MoneyTrackerApp(state: state));
      await tester.pumpAndSettle();

      // Welcome screens, then start fresh.
      expect(find.text('Track every rupee'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start fresh'));
      await tester.pumpAndSettle();
      expect(find.text('Daily log'), findsWidgets);

      // Add a money-out entry with a popular place.
      await tester.enterText(find.bySemanticsLabel('Amount').first, '450');
      await tester.pumpAndSettle();
      // Bring the button (below the place chips) into view, then a bit more,
      // so nothing sits under the tab bar.
      await tester.ensureVisible(find.text('Add entry'));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Swiggy').first);
      await tester.pumpAndSettle();
      expect(find.text('Food & eating out'), findsWidgets);
      await tester.tap(find.text('Add entry'));
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(await state.repo.entryCount(), 1);
      final e = (await state.repo.allEntries()).single;
      expect(e.amount, 450);
      expect(e.party, 'Swiggy');
      expect(e.category, 'Food & eating out');

      // Summary shows it.
      await tester.tap(find.text('Summary').last);
      await tester.pumpAndSettle();
      expect(find.text('Food & eating out'), findsWidgets);

      // A bank bill ticked adds a log entry.
      await state.repo.addBill(
        Bill(
          name: 'Wi-Fi',
          amount: 799,
          dueDay: 28,
          category: 'Phone & internet',
          paidWith: 'UPI',
        ),
      );
      await tester.tap(find.text('Bills').last);
      await tester.pumpAndSettle();
      expect(find.text('Wi-Fi'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Paid Wi-Fi',
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(await state.repo.entryCount(), 2);

      // Restart: everything is still there.
      await tester.pumpWidget(const SizedBox());
      state = await start();
      await tester.pumpWidget(MoneyTrackerApp(state: state));
      await tester.pumpAndSettle();
      expect(state.onboardingDone, isTrue);
      expect(find.text('Daily log'), findsWidgets);
      expect(await state.repo.entryCount(), 2);
      expect(
        (await state.repo.bills(currentMonth())).single.paidThisMonth,
        isTrue,
      );

      // Backup with a password, then restore into a fresh database.
      final bytes = await state.backups.create(password: 'phone-test');
      final other = Repository(
        await AppDatabase.open(
          path: inMemoryDatabasePath,
          singleInstance: false,
        ),
      );
      final svc = BackupService(other, appVersion: appVersion);
      await svc.restore(await svc.open(bytes, password: 'phone-test'));
      expect(await other.entryCount(), 2);
      expect(find.byType(CupertinoTabBar), findsOneWidget);
    },
  );
}
