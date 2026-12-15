import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/repository.dart';
import 'services/app_lock.dart';
import 'services/drive_backup.dart';
import 'services/notifications.dart';
import 'services/pro.dart';
import 'services/secrets.dart';
import 'state/app_state.dart';
import 'utils/money.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await bootstrap();
  runApp(MoneyTrackerApp(state: state));
}

/// Opens the database and loads settings and theme before the first frame.
Future<AppState> bootstrap() async {
  final db = await AppDatabase.open();
  final repo = Repository(db);
  final pro = ProService(repo: repo, billing: PlayBillingGateway());
  final state = AppState(
    repo: repo,
    pro: pro,
    secrets: SecureSecretStore(),
    lock: AppLockController(DeviceAuthenticator()),
  );
  await state.load();
  // Ownership check with Play runs in the background; the cached value is used meanwhile.
  await pro.init().timeout(const Duration(seconds: 3), onTimeout: () {});

  // Timed free features end after 7 days without Pro.
  if (state.lock.enabled && !await pro.canUseTimed(TimedFeature.appLock)) {
    await state.lock.setEnabled(false);
    await state.setSetting('lock_enabled', null);
  }
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    try {
      await Workmanager().initialize(driveCallbackDispatcher);
      await state.rescheduleDrive();
    } catch (_) {
      // Background work isn't available; manual backup still works.
    }
    unawaited(_refreshReminders(state));
  }
  return state;
}

Future<void> _refreshReminders(AppState state) async {
  try {
    if (state.setting('reminders_on') != '1') return;
    if (await state.pro.canUseTimed(TimedFeature.reminders)) {
      await Notifier.instance.scheduleBills(
        await state.repo.bills(currentMonth()),
      );
    } else {
      await Notifier.instance.cancelBills();
      await state.setSetting('reminders_on', null);
    }
  } catch (_) {
    // Never block start-up on notifications.
  }
}
