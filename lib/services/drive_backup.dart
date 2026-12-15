/// NETWORK CODE (2 of 2). Pro: automatic encrypted backups to the hidden
/// app-data folder of the user's own Google Drive (scope `drive.appdata`).
///
/// Nothing here runs unless the user turned Drive backup on (or taps
/// "Restore from Google Drive" / "Back up now" themselves). The app can't see
/// any other Drive files, and there is no server of ours.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import '../data/database.dart';
import '../data/repository.dart';
import '../state/app_state.dart' show appVersion;
import 'backup.dart';
import 'notifications.dart';
import 'pro.dart';
import 'secrets.dart';

const String driveScope = 'https://www.googleapis.com/auth/drive.appdata';
const int keepDriveBackups = 10;
const String driveTaskName = 'moneyTrackerDriveBackup';

class DriveFile {
  DriveFile({
    required this.id,
    required this.name,
    required this.created,
    this.size,
    this.entries,
  });
  final String id;
  final String name;
  final DateTime created;
  final int? size;
  final int? entries;
}

/// The few Drive operations we need. Mocked in tests.
abstract class DriveStore {
  Future<DriveFile> upload(
    String name,
    Uint8List bytes, {
    Map<String, String> props = const {},
  });
  Future<List<DriveFile>> list(); // newest first
  Future<Uint8List> download(String id);
  Future<void> delete(String id);
}

enum DriveFrequency { daily, weekly }

/// Settings for Drive backup, stored in the settings table.
class DriveSettings {
  const DriveSettings({
    required this.enabled,
    required this.frequency,
    required this.anyNetwork,
  });
  final bool enabled;
  final DriveFrequency frequency;
  final bool anyNetwork; // false = Wi-Fi only (default)

  static Future<DriveSettings> load(Repository repo) async => DriveSettings(
    enabled: await repo.getSetting('drive_enabled') == '1',
    frequency: await repo.getSetting('drive_frequency') == 'weekly'
        ? DriveFrequency.weekly
        : DriveFrequency.daily,
    anyNetwork: await repo.getSetting('drive_any_network') == '1',
  );

  Duration get interval => frequency == DriveFrequency.weekly
      ? const Duration(days: 7)
      : const Duration(days: 1);
}

class DriveBackupException implements Exception {
  DriveBackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DriveBackupService {
  DriveBackupService({
    required this.repo,
    required this.backups,
    required this.secrets,
    required this.isPro,
    this.onRepeatedFailure,
  });

  final Repository repo;
  final BackupService backups;
  final SecretStore secrets;
  final Future<bool> Function() isPro;

  /// Called once failures reach 3 in a row (shows a quiet notification).
  final Future<void> Function(String reason)? onRepeatedFailure;

  /// Automatic backup run (scheduled, or after a big change). Does nothing
  /// unless Drive backup is on and Pro is active. Never throws.
  Future<bool> runAutomatic(
    FutureOr<DriveStore> Function() storeFactory,
  ) async {
    final s = await DriveSettings.load(repo);
    if (!s.enabled || !await isPro()) return false;
    try {
      await backupNow(await storeFactory());
      return true;
    } catch (e) {
      final n =
          (int.tryParse(await repo.getSetting('drive_failures') ?? '') ?? 0) +
          1;
      await repo.setSetting('drive_failures', '$n', notify: false);
      if (n == 3) {
        await onRepeatedFailure?.call(
          e is DriveBackupException ? e.message : 'Drive backup failed',
        );
      }
      return false;
    }
  }

  /// Encrypts, uploads and prunes to the newest 10. Throws on failure.
  Future<DriveFile> backupNow(DriveStore store) async {
    final password = await secrets.read(SecretKeys.backupPassword);
    if (password == null || password.isEmpty) {
      throw DriveBackupException('Set a backup password first.');
    }
    final bytes = await backups.create(password: password);
    final now = DateTime.now();
    final file = await store.upload(
      backupFileName(now)
          .replaceFirst('.mtbak', '-${now.millisecondsSinceEpoch}.mtbak'),
      bytes,
      props: {'entries': '${await repo.entryCount()}'},
    );
    await prune(store);
    await repo.setSetting(
      'drive_last_backup',
      now.toIso8601String(),
      notify: false,
    );
    await repo.setSetting('drive_failures', '0');
    return file;
  }

  /// Keeps the newest [keepDriveBackups] files.
  Future<void> prune(DriveStore store) async {
    final files = await store.list();
    for (final f in files.skip(keepDriveBackups)) {
      await store.delete(f.id);
    }
  }

  /// Downloads and opens a backup with the backup password.
  Future<BackupData> fetch(DriveStore store, String id, String password) async {
    final bytes = await store.download(id);
    return backups.open(bytes, password: password);
  }
}

// ───────────────────────── Google implementation ─────────────────────────

class _BearerClient extends http.BaseClient {
  _BearerClient(this._token);
  final String _token;
  final http.Client _inner = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer $_token';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

class GoogleDriveStore implements DriveStore {
  GoogleDriveStore._(this._api, this._client);
  final drive.DriveApi _api;
  final http.Client _client;

  static bool _initialised = false;

  static Future<void> _init() async {
    if (_initialised) return;
    await GoogleSignIn.instance.initialize();
    _initialised = true;
  }

  /// Interactive sign-in (from a button tap). Asks only for drive.appdata.
  static Future<GoogleDriveStore> signIn() async {
    await _init();
    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: const [driveScope],
    );
    final auth = await account.authorizationClient.authorizeScopes(const [
      driveScope,
    ]);
    final client = _BearerClient(auth.accessToken);
    return GoogleDriveStore._(drive.DriveApi(client), client);
  }

  /// Silent sign-in for background runs. Throws if the user signed out.
  static Future<GoogleDriveStore> silent() async {
    await _init();
    final auth = await GoogleSignIn.instance.authorizationClient
        .authorizationForScopes(const [driveScope]);
    if (auth == null) {
      throw DriveBackupException(
        'Signed out of Google, or Drive access was removed',
      );
    }
    final client = _BearerClient(auth.accessToken);
    return GoogleDriveStore._(drive.DriveApi(client), client);
  }

  static Future<void> signOut() async {
    await _init();
    await GoogleSignIn.instance.signOut();
  }

  void close() => _client.close();

  @override
  Future<DriveFile> upload(
    String name,
    Uint8List bytes, {
    Map<String, String> props = const {},
  }) async {
    final f = await _api.files.create(
      drive.File()
        ..name = name
        ..parents = ['appDataFolder']
        ..appProperties = props,
      uploadMedia: drive.Media(
        Stream.value(bytes),
        bytes.length,
        contentType: 'application/octet-stream',
      ),
      $fields: 'id,name,size,createdTime,appProperties',
    );
    return _toFile(f);
  }

  @override
  Future<List<DriveFile>> list() async {
    final r = await _api.files.list(
      spaces: 'appDataFolder',
      orderBy: 'createdTime desc',
      pageSize: 100,
      $fields: 'files(id,name,size,createdTime,appProperties)',
    );
    return [for (final f in r.files ?? <drive.File>[]) _toFile(f)];
  }

  @override
  Future<Uint8List> download(String id) async {
    final media = await _api.files.get(
      id,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;
    final b = BytesBuilder();
    await for (final chunk in media.stream) {
      b.add(chunk);
    }
    return b.toBytes();
  }

  @override
  Future<void> delete(String id) => _api.files.delete(id);

  DriveFile _toFile(drive.File f) => DriveFile(
    id: f.id ?? '',
    name: f.name ?? '',
    created: f.createdTime?.toLocal() ?? DateTime.now(),
    size: int.tryParse(f.size ?? ''),
    entries: int.tryParse(f.appProperties?['entries'] ?? ''),
  );
}

// ─────────────────────────── scheduling ───────────────────────────

/// Background entry point for workmanager. Opens its own database and does
/// nothing unless Drive backup is on and Pro is active.
@pragma('vm:entry-point')
void driveCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    final db = await AppDatabase.open();
    final repo = Repository(db);
    final pro = ProService(repo: repo, billing: null, debugUnlock: kDebugMode);
    await pro.init();
    final service = DriveBackupService(
      repo: repo,
      backups: BackupService(repo, appVersion: appVersion),
      secrets: SecureSecretStore(),
      isPro: () async => pro.isPro,
      onRepeatedFailure: Notifier.instance.backupFailed,
    );
    await service.runAutomatic(GoogleDriveStore.silent);
    // Failures are counted inside; tell workmanager the run finished.
    return true;
  });
}

/// Wi-Fi only (unmetered) unless the user allowed any network.
NetworkType driveNetworkType(DriveSettings s) =>
    s.anyNetwork ? NetworkType.connected : NetworkType.unmetered;

/// Registers or cancels the periodic Drive backup to match the settings.
Future<void> scheduleDriveBackup(DriveSettings s, {required bool isPro}) async {
  try {
    if (!s.enabled || !isPro) {
      await Workmanager().cancelByUniqueName(driveTaskName);
      return;
    }
    await Workmanager().registerPeriodicTask(
      driveTaskName,
      driveTaskName,
      frequency: s.interval,
      constraints: Constraints(networkType: driveNetworkType(s)),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  } catch (_) {
    // Not available on this platform (tests, desktop): nothing to schedule.
  }
}
