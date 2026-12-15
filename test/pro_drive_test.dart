import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/services/backup.dart';
import 'package:money_tracker/services/drive_backup.dart';
import 'package:money_tracker/services/pro.dart';
import 'package:money_tracker/services/secrets.dart';
import 'package:workmanager/workmanager.dart';

import 'helpers.dart';

class FakeDrive implements DriveStore {
  final List<(DriveFile, Uint8List)> files = [];
  bool fail = false;
  int _n = 0;
  @override
  Future<DriveFile> upload(
    String name,
    Uint8List bytes, {
    Map<String, String> props = const {},
  }) async {
    if (fail) throw const SocketException('offline');
    final f = DriveFile(
      id: '${_n++}',
      name: name,
      created: DateTime(2026, 1, 1).add(Duration(minutes: _n)),
      size: bytes.length,
    );
    files.insert(0, (f, bytes));
    return f;
  }

  @override
  Future<List<DriveFile>> list() async => [for (final f in files) f.$1];
  @override
  Future<Uint8List> download(String id) async =>
      files.firstWhere((f) => f.$1.id == id).$2;
  @override
  Future<void> delete(String id) async =>
      files.removeWhere((f) => f.$1.id == id);
}

void main() {
  setUp(useTestClock);

  group('Pro', () {
    late Repository repo;
    setUp(() async => repo = await openTestRepo());

    test('free limits, then the paywall moment', () async {
      final pro = ProService(repo: repo, billing: null, debugUnlock: false);
      await pro.init();
      expect(await pro.canUse(Limit.loans), isTrue);
      await repo.saveLoan(Loan(name: 'A', type: 'car', emi: 1, totalEmis: 2));
      await repo.saveLoan(Loan(name: 'B', type: 'car', emi: 1, totalEmis: 2));
      expect(
        await pro.canUse(Limit.loans),
        isFalse,
        reason: '3rd loan needs Pro',
      );
      for (var i = 0; i < 3; i++) {
        expect(await pro.canUse(Limit.investments), isTrue);
        await repo.saveInvestment(
          Investment(name: 'I$i', type: 'Other', invested: 1, currentValue: 1),
        );
      }
      expect(await pro.canUse(Limit.investments), isFalse);
      for (var i = 0; i < 3; i++) {
        expect(await pro.canUse(Limit.offlineScans), isTrue);
        await pro.recordUse(Limit.offlineScans);
      }
      expect(
        await pro.canUse(Limit.offlineScans),
        isFalse,
        reason: '4th screenshot',
      );
      await pro.recordUse(Limit.imports);
      expect(await pro.canUse(Limit.imports), isFalse);
      await pro.recordUse(Limit.pdfReports);
      expect(await pro.canUse(Limit.pdfReports), isTrue);
      await pro.recordUse(Limit.pdfReports);
      expect(await pro.canUse(Limit.pdfReports), isFalse);
    });

    test('reminders and the lock are free for 7 days', () async {
      final pro = ProService(repo: repo, billing: null, debugUnlock: false);
      await pro.init();
      expect(await pro.canUseTimed(TimedFeature.reminders), isTrue);
      await pro.markTimedStart(TimedFeature.reminders);
      useTestClock(testNow.add(const Duration(days: 6)));
      expect(await pro.canUseTimed(TimedFeature.reminders), isTrue);
      useTestClock(testNow.add(const Duration(days: 8)));
      expect(await pro.canUseTimed(TimedFeature.reminders), isFalse);
      expect(await pro.canUseTimed(TimedFeature.appLock), isTrue);
    });

    test('a mocked purchase unlocks Pro and is completed', () async {
      final billing = FakeBilling();
      final pro = ProService(repo: repo, billing: billing, debugUnlock: false);
      await pro.init();
      await Future<void>.delayed(Duration.zero);
      expect(pro.isPro, isFalse);
      expect(await pro.buy(), PurchaseOutcome.started);
      await Future<void>.delayed(Duration.zero);
      expect(pro.isPro, isTrue);
      expect(billing.completed, 1);
      expect(await repo.getSetting('pro_owned'), '1');
    });

    test('restore after reinstall, and a refund falls back to free', () async {
      final billing = FakeBilling()..owned = true;
      final pro = ProService(repo: repo, billing: billing, debugUnlock: false);
      await pro.init();
      await Future<void>.delayed(Duration.zero);
      expect(pro.isPro, isTrue, reason: 'restored automatically at launch');

      billing.owned = false; // refunded
      final again = ProService(
        repo: repo,
        billing: billing,
        debugUnlock: false,
      );
      await again.init();
      expect(again.isPro, isTrue, reason: 'cached until Play answers');
      await Future<void>.delayed(Duration.zero);
      expect(again.isPro, isFalse);
    });

    test('the 7-day trial ends', () async {
      final pro = ProService(repo: repo, billing: null, debugUnlock: false);
      await pro.init();
      expect(await pro.startTrial(), isTrue);
      expect(pro.isPro, isTrue);
      expect(pro.trialDaysLeft, 7);
      expect(await pro.startTrial(), isFalse, reason: 'only once');
      useTestClock(testNow.add(const Duration(days: 7, minutes: 1)));
      expect(pro.isPro, isFalse);
    });

    test('a release build has no debug unlock and no secret unlocks', () async {
      final pro = ProService(repo: repo, billing: null, debugUnlock: false);
      await pro.init();
      expect(pro.isPro, isFalse);
      // The only unlocks besides Play are kDebugMode (const false in release)
      // and the PERSONAL_PRO compile flag, which is off unless passed in.
      final src = File('lib/services/pro.dart').readAsStringSync();
      expect(src, contains('debugUnlock ?? (kDebugMode || personalProBuild)'));
      expect(src, contains("bool.fromEnvironment('PERSONAL_PRO')"));
      expect(personalProBuild, isFalse, reason: 'off in a normal build');
      for (final f
          in Directory('lib')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart'))) {
        final s = f.readAsStringSync();
        expect(
          RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+')
              .hasMatch(s.replaceAll(RegExp(r'//.*'), '')),
          isFalse,
          reason: 'no hard-coded emails in ${f.path}',
        );
        expect(
          s.contains('androidId') || s.contains('deviceId'),
          isFalse,
          reason: 'no device IDs in ${f.path}',
        );
      }
    });
  });

  group('Drive backup (mocked Drive)', () {
    late Repository repo;
    late MemorySecretStore secrets;
    late DriveBackupService drive;
    var pro = true;
    var notified = 0;

    setUp(() async {
      repo = await openTestRepo();
      await repo.addEntry(out(100, 'Food'));
      secrets = MemorySecretStore();
      pro = true;
      notified = 0;
      drive = DriveBackupService(
        repo: repo,
        backups: BackupService(
          repo,
          appVersion: '1',
          dbFactory: testDbFactory,
          iterations: 2000,
        ),
        secrets: secrets,
        isPro: () async => pro,
        onRepeatedFailure: (_) async => notified++,
      );
    });

    test('does nothing unless turned on and Pro', () async {
      final store = FakeDrive();
      await secrets.write(SecretKeys.backupPassword, 'pw123456');
      expect(await drive.runAutomatic(() => store), isFalse);
      await repo.setSetting('drive_enabled', '1');
      pro = false;
      expect(await drive.runAutomatic(() => store), isFalse);
      expect(store.files, isEmpty);
      pro = true;
      expect(await drive.runAutomatic(() => store), isTrue);
      expect(store.files, hasLength(1));
    });

    test('needs a backup password; files are encrypted', () async {
      final store = FakeDrive();
      await expectLater(
        drive.backupNow(store),
        throwsA(isA<DriveBackupException>()),
      );
      await secrets.write(SecretKeys.backupPassword, 'pw123456');
      await drive.backupNow(store);
      expect(BackupService.isEncrypted(store.files.single.$2), isTrue);
      expect(await repo.getSetting('drive_last_backup'), isNotNull);
    });

    test('keeps only the newest 10', () async {
      final store = FakeDrive();
      await secrets.write(SecretKeys.backupPassword, 'pw123456');
      for (var i = 0; i < 13; i++) {
        await drive.backupNow(store);
      }
      final list = await store.list();
      expect(list, hasLength(keepDriveBackups));
      expect(list.first.id, '12');
    });

    test('download and restore, encrypted round trip', () async {
      final store = FakeDrive();
      await secrets.write(SecretKeys.backupPassword, 'pw123456');
      await drive.backupNow(store);
      final fresh = await openTestRepo();
      final svc = BackupService(
        fresh,
        appVersion: '1',
        dbFactory: testDbFactory,
      );
      final other = DriveBackupService(
        repo: fresh,
        backups: svc,
        secrets: MemorySecretStore(),
        isPro: () async => false,
      );
      final data = await other.fetch(
        store,
        (await store.list()).first.id,
        'pw123456',
      );
      await svc.restore(data);
      expect(await fresh.entryCount(), 1);
      await expectLater(
        other.fetch(store, '0', 'wrong'),
        throwsA(isA<BackupError>()),
      );
    });

    test('a quiet notice after 3 failures in a row, never a crash', () async {
      final store = FakeDrive()..fail = true;
      await secrets.write(SecretKeys.backupPassword, 'pw123456');
      await repo.setSetting('drive_enabled', '1');
      for (var i = 0; i < 3; i++) {
        expect(await drive.runAutomatic(() => store), isFalse);
      }
      expect(notified, 1);
      store.fail = false;
      expect(await drive.runAutomatic(() => store), isTrue);
      expect(await repo.getSetting('drive_failures'), '0');
    });

    test(
      'schedule: daily by default, weekly, Wi-Fi only unless allowed',
      () async {
        var s = await DriveSettings.load(repo);
        expect(s.interval, const Duration(days: 1));
        expect(driveNetworkType(s), NetworkType.unmetered);
        await repo.setSetting('drive_frequency', 'weekly');
        await repo.setSetting('drive_any_network', '1');
        s = await DriveSettings.load(repo);
        expect(s.interval, const Duration(days: 7));
        expect(driveNetworkType(s), NetworkType.connected);
      },
    );
  });
}
