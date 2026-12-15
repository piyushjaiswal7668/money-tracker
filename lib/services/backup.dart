/// Manual backup files (.mtbak): gzipped JSON of every table, plus the app
/// and schema versions. Optionally encrypted with AES-256-GCM using a key
/// derived from a password with PBKDF2-HMAC-SHA256.
///
/// File layout:
///   "MTBK" | version byte (1) | flags byte (0 = plain, 1 = encrypted)
///   plain:     gzip(json)
///   encrypted: iterations (uint32 BE) | salt (16) | nonce (12) | ciphertext | mac (16)
library;

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';

import '../data/database.dart';
import '../data/repository.dart';
import '../utils/money.dart';

const String backupFormat = 'money-tracker-backup';
const List<int> _magic = [0x4D, 0x54, 0x42, 0x4B]; // MTBK
const int _fileVersion = 1;
const int defaultPbkdf2Iterations = 120000;

/// Settings that belong to this phone, not to the data: never restored.
const Set<String> deviceOnlySettings = {
  'lock_enabled',
  'ai_enabled',
  'ai_provider',
  'ai_model',
  'drive_enabled',
  'drive_frequency',
  'drive_any_network',
  'drive_last_backup',
  'drive_failures',
  'drive_account',
  'last_backup',
  'pro_trial_start',
  'onboarding_done',
  'theme_preview',
};

enum BackupErrorKind {
  notBackup,
  damaged,
  wrongPassword,
  needsPassword,
  newerSchema,
}

class BackupError implements Exception {
  BackupError(this.kind);
  final BackupErrorKind kind;
  String get message => switch (kind) {
    BackupErrorKind.notBackup => "This isn't a Money Tracker backup file.",
    BackupErrorKind.damaged =>
      'This backup file is damaged and can\'t be opened.',
    BackupErrorKind.wrongPassword =>
      "That password doesn't open this backup. Check it and try again.",
    BackupErrorKind.needsPassword =>
      'This backup is protected. Enter its password.',
    BackupErrorKind.newerSchema => 'This backup was made by a newer version of Money Tracker. Update the app, then restore.',
  };
  @override
  String toString() => 'BackupError($kind)';
}

class BackupSummary {
  BackupSummary({
    required this.entries,
    required this.loans,
    required this.investments,
    required this.bills,
    required this.dues,
    this.firstDate,
    this.lastDate,
    required this.createdAt,
    required this.appVersion,
    required this.schemaVersion,
  });
  final int entries, loans, investments, bills, dues;
  final String? firstDate, lastDate;
  final DateTime createdAt;
  final String appVersion;
  final int schemaVersion;
}

/// A decoded backup, ready to restore.
class BackupData {
  BackupData(this.json);
  final Map<String, Object?> json;

  int get schemaVersion => (json['schema_version'] as num?)?.toInt() ?? 0;

  Map<String, List<Map<String, Object?>>> get tables {
    final t = json['tables'];
    if (t is! Map) return {};
    return {
      for (final e in t.entries)
        e.key as String: [
          for (final r in (e.value as List? ?? const <Object?>[]))
            if (r is Map) Map<String, Object?>.from(r),
        ],
    };
  }

  BackupSummary summary() {
    final t = tables;
    final dates = [
      for (final e in t['entries'] ?? const <Map<String, Object?>>[])
        e['date'] as String? ?? '',
    ]..removeWhere((d) => d.isEmpty);
    dates.sort();
    return BackupSummary(
      entries: (t['entries'] ?? const []).length,
      loans: (t['loans'] ?? const []).length,
      investments: (t['investments'] ?? const []).length,
      bills: (t['bills'] ?? const []).length,
      dues: (t['dues'] ?? const []).length,
      firstDate: dates.isEmpty ? null : dates.first,
      lastDate: dates.isEmpty ? null : dates.last,
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime(1970),
      appVersion: json['app_version'] as String? ?? '?',
      schemaVersion: schemaVersion,
    );
  }
}

String backupFileName(DateTime d) => 'MoneyTracker-backup-${ymd(d)}.mtbak';

class BackupService {
  BackupService(
    this.repo, {
    required this.appVersion,
    DatabaseFactory? dbFactory,
    this.iterations = defaultPbkdf2Iterations,
  }) : _factory = dbFactory;
  final Repository repo;
  final String appVersion;
  final DatabaseFactory? _factory;
  final int iterations;

  /// Builds the backup bytes. With [password], the file is encrypted.
  Future<Uint8List> create({String? password}) async {
    final tables = await repo.dumpTables(excludedSettings: deviceOnlySettings);
    final json = jsonEncode({
      'format': backupFormat,
      'app_version': appVersion,
      'schema_version': schemaVersion,
      'created_at': DateTime.now().toIso8601String(),
      'tables': tables,
    });
    final zipped = Uint8List.fromList(gzip.encode(utf8.encode(json)));
    final out = BytesBuilder()
      ..add(_magic)
      ..addByte(_fileVersion);
    if (password == null || password.isEmpty) {
      out.addByte(0);
      out.add(zipped);
    } else {
      final rnd = Random.secure();
      final salt = Uint8List.fromList(
        List.generate(16, (_) => rnd.nextInt(256)),
      );
      final key = await _deriveKey(password, salt, iterations);
      final aes = AesGcm.with256bits();
      final nonce = aes.newNonce();
      final box = await aes.encrypt(zipped, secretKey: key, nonce: nonce);
      out.addByte(1);
      out.add((ByteData(4)..setUint32(0, iterations)).buffer.asUint8List());
      out.add(salt);
      out.add(box.nonce);
      out.add(box.cipherText);
      out.add(box.mac.bytes);
    }
    return out.toBytes();
  }

  static bool isEncrypted(Uint8List bytes) =>
      bytes.length > 6 && _hasMagic(bytes) && bytes[5] == 1;

  static bool _hasMagic(Uint8List b) =>
      b.length >= 6 &&
      b[0] == _magic[0] &&
      b[1] == _magic[1] &&
      b[2] == _magic[2] &&
      b[3] == _magic[3];

  /// Checks and decodes a backup. Throws [BackupError].
  Future<BackupData> open(Uint8List bytes, {String? password}) async {
    if (!_hasMagic(bytes)) throw BackupError(BackupErrorKind.notBackup);
    if (bytes[4] > _fileVersion) throw BackupError(BackupErrorKind.newerSchema);
    Uint8List zipped;
    if (bytes[5] == 0) {
      zipped = bytes.sublist(6);
    } else if (bytes[5] == 1) {
      if (password == null || password.isEmpty) {
        throw BackupError(BackupErrorKind.needsPassword);
      }
      if (bytes.length < 6 + 4 + 16 + 12 + 16) {
        throw BackupError(BackupErrorKind.damaged);
      }
      final iters = ByteData.sublistView(bytes, 6, 10).getUint32(0);
      if (iters < 1000 || iters > 5000000) {
        throw BackupError(BackupErrorKind.damaged);
      }
      final salt = bytes.sublist(10, 26);
      final nonce = bytes.sublist(26, 38);
      final cipher = bytes.sublist(38, bytes.length - 16);
      final mac = Mac(bytes.sublist(bytes.length - 16));
      final key = await _deriveKey(password, salt, iters);
      try {
        zipped = Uint8List.fromList(
          await AesGcm.with256bits().decrypt(
            SecretBox(cipher, nonce: nonce, mac: mac),
            secretKey: key,
          ),
        );
      } on SecretBoxAuthenticationError {
        throw BackupError(BackupErrorKind.wrongPassword);
      }
    } else {
      throw BackupError(BackupErrorKind.damaged);
    }
    Map<String, Object?> json;
    try {
      final decoded = jsonDecode(utf8.decode(gzip.decode(zipped)));
      if (decoded is! Map) throw const FormatException();
      json = Map<String, Object?>.from(decoded);
    } catch (_) {
      throw BackupError(BackupErrorKind.damaged);
    }
    if (json['format'] != backupFormat || json['tables'] is! Map) {
      throw BackupError(BackupErrorKind.damaged);
    }
    final data = BackupData(json);
    if (data.schemaVersion > schemaVersion) {
      throw BackupError(BackupErrorKind.newerSchema);
    }
    if (data.schemaVersion < 1) throw BackupError(BackupErrorKind.damaged);
    return data;
  }

  /// Replaces everything on this phone with [data] in one transaction.
  /// Older schemas are migrated forward first.
  Future<void> restore(BackupData data) async {
    var tables = data.tables;
    if (data.schemaVersion < schemaVersion) {
      tables = await _migrateForward(tables, data.schemaVersion);
    }
    try {
      await repo.replaceAll(tables, keepSettings: deviceOnlySettings);
    } on DatabaseException {
      throw BackupError(BackupErrorKind.damaged);
    }
  }

  /// Loads old-schema rows into a scratch database at that schema, runs the
  /// normal migrations, and reads the rows back.
  Future<Map<String, List<Map<String, Object?>>>> _migrateForward(
    Map<String, List<Map<String, Object?>>> tables,
    int from,
  ) async {
    final f = _factory ?? databaseFactory;
    final db = await f.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await db.transaction((tx) async {
        await migrate(tx, 0, from);
        for (final t in backupTables) {
          for (final r in tables[t] ?? const <Map<String, Object?>>[]) {
            await tx.insert(t, r);
          }
        }
        await migrate(tx, from, schemaVersion);
      });
      return {for (final t in backupTables) t: await db.query(t)};
    } finally {
      await db.close();
    }
  }
}

Future<SecretKey> _deriveKey(String password, List<int> salt, int iterations) =>
    Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);
