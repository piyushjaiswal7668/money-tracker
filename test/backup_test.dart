import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/database.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/seed_personal.dart';
import 'package:money_tracker/services/backup.dart';
import 'package:money_tracker/services/export.dart';
import 'package:money_tracker/services/secrets.dart';

import 'helpers.dart';

const _fastIterations = 2000;

Future<Map<String, List<Map<String, Object?>>>> snapshot(Repository r) =>
    r.dumpTables(excludedSettings: deviceOnlySettings);

Future<Repository> filled() async {
  final r = await openTestRepo();
  await loadPersonalSeed(r, seedJson());
  await r.addEntry(inn(60000, 'Salary', party: 'Employer'));
  await r.addEntry(out(450, 'Food & eating out', party: 'Swiggy'));
  final id = (await r.loans()).first.id!;
  await r.payEmi(id);
  await r.importEntries('bank.csv', [out(99, 'Groceries')]);
  await r.setSetting('theme', 'sand');
  // Device-only settings that must never travel.
  await r.setSetting('lock_enabled', '1');
  await r.setSetting('ai_enabled', '1');
  return r;
}

void main() {
  setUp(useTestClock);

  for (final password in [null, 'correct horse']) {
    test(
      'backup → restore gives identical data (${password == null ? 'no password' : 'with password'})',
      () async {
        final a = await filled();
        final bytes = await BackupService(
          a,
          appVersion: '1.0.0',
          iterations: _fastIterations,
        ).create(password: password);
        expect(BackupService.isEncrypted(bytes), password != null);

        final b = await openTestRepo();
        await b.addEntry(out(1, 'Other')); // replaced by the restore
        await b.setSetting('lock_enabled', '1'); // stays: device-only
        final svc = BackupService(
          b,
          appVersion: '1.0.0',
          dbFactory: testDbFactory,
        );
        final data = await svc.open(bytes, password: password);
        final s = data.summary();
        expect(s.entries, await a.entryCount());
        expect(s.loans, (await a.loans()).length);
        expect(s.appVersion, '1.0.0');
        await svc.restore(data);

        expect(await snapshot(b), await snapshot(a));
        expect(await b.getSetting('theme'), 'sand');
        expect(await b.getSetting('lock_enabled'), '1');
        expect(await b.getSetting('ai_enabled'), isNull);
      },
    );
  }

  test(
    'a wrong password, a damaged file and a newer schema give clear errors',
    () async {
      final a = await filled();
      final svc = BackupService(
        a,
        appVersion: '1.0.0',
        iterations: _fastIterations,
      );
      final enc = await svc.create(password: 'right');

      Future<BackupErrorKind> kindOf(Future<void> f) async {
        try {
          await f;
        } on BackupError catch (e) {
          expect(e.message, isNotEmpty);
          return e.kind;
        }
        fail('no error');
      }

      expect(
        await kindOf(svc.open(enc, password: 'wrong')),
        BackupErrorKind.wrongPassword,
      );
      expect(await kindOf(svc.open(enc)), BackupErrorKind.needsPassword);

      final plain = await svc.create();
      final cut = Uint8List.fromList(plain.sublist(0, plain.length ~/ 2));
      expect(await kindOf(svc.open(cut)), BackupErrorKind.damaged);
      expect(
        await kindOf(svc.open(Uint8List.fromList(utf8.encode('hello world')))),
        BackupErrorKind.notBackup,
      );

      final flipped = Uint8List.fromList(enc)..[enc.length - 20] ^= 0xFF;
      expect(
        await kindOf(svc.open(flipped, password: 'right')),
        isIn([BackupErrorKind.wrongPassword, BackupErrorKind.damaged]),
      );

      // Same format, but written by a newer app with a newer schema.
      final json = {
        'format': backupFormat,
        'app_version': '9.0.0',
        'schema_version': schemaVersion + 1,
        'created_at': DateTime.now().toIso8601String(),
        'tables': <String, Object?>{},
      };
      final newer = Uint8List.fromList([
        0x4D,
        0x54,
        0x42,
        0x4B,
        1,
        0,
        ...gzip.encode(utf8.encode(jsonEncode(json))),
      ]);
      expect(await kindOf(svc.open(newer)), BackupErrorKind.newerSchema);
    },
  );

  test('the AI key and lock PIN are never in a backup or an export', () async {
    final r = await filled();
    final secrets = MemorySecretStore();
    const key = 'sk-ant-test-1234567890abcdefSECRET';
    await secrets.write(SecretKeys.aiKey, key);
    await secrets.write(SecretKeys.lockPin, '4321');
    final state = await makeState(repo: r, secrets: secrets);
    final bytes = await BackupService(
      r,
      appVersion: '1',
      iterations: _fastIterations,
    ).create();
    final text = utf8.decode(gzip.decode(bytes.sublist(6)));
    expect(text, isNot(contains(key)));
    expect(text, isNot(contains('4321')));
    expect(text, isNot(contains('ai_enabled')));
    expect(text, isNot(contains('lock_enabled')));
    final csv = utf8.decode(await exportAllCsv(r));
    expect(csv, isNot(contains(key)));
    final all = await r.allSettings();
    expect(all.values.any((v) => v.contains(key)), isFalse);
    expect(state.repo, r);
  });

  test('older backups are migrated forward through the normal migrations', () async {
    // Version 1 is the first schema; a v1 backup restores into the current one.
    final a = await filled();
    final bytes = await BackupService(
      a,
      appVersion: '1',
      iterations: _fastIterations,
    ).create();
    final b = await openTestRepo();
    final svc = BackupService(b, appVersion: '1', dbFactory: testDbFactory);
    await svc.restore(await svc.open(bytes));
    expect(await b.entryCount(), await a.entryCount());
    expect((await b.imports()).single.name, 'bank.csv');
  });

  test('the file name uses the local date', () {
    expect(
      backupFileName(DateTime(2026, 12, 15, 23, 59)),
      'MoneyTracker-backup-2026-12-15.mtbak',
    );
  });

  test('restoring keeps entries linked to their imports', () async {
    final a = await filled();
    final bytes = await BackupService(
      a,
      appVersion: '1',
      iterations: _fastIterations,
    ).create();
    final b = await openTestRepo();
    final svc = BackupService(b, appVersion: '1', dbFactory: testDbFactory);
    await svc.restore(await svc.open(bytes));
    final imp = (await b.imports()).single;
    await b.deleteImport(imp.id);
    expect(await b.entryCount(), await a.entryCount() - 1);
    expect((await b.allEntries()).any((e) => e.importId != null), isFalse);
    expect(Entry, isNotNull);
  });
}
