import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Current schema version. Bump it and add a step to [_migrations] for every
/// change; never edit an existing step, so phones upgrading from any older
/// version replay exactly the same history and keep their data.
const int schemaVersion = 4;

/// Tables in dependency order (parents first). Backup/restore uses this list.
const List<String> backupTables = [
  'settings',
  'imports',
  'entries',
  'dues',
  'bills',
  'bill_payments',
  'loans',
  'investments',
  'investment_values',
  'net_worth_history',
  'shortcuts',
];

/// Each entry upgrades the schema from version (index) to (index + 1).
final List<List<String>> _migrations = [
  // 0 → 1: first release.
  [
    '''CREATE TABLE settings(
      key TEXT PRIMARY KEY,
      value TEXT
    )''',
    '''CREATE TABLE imports(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )''',
    '''CREATE TABLE entries(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL CHECK(kind IN ('in','out')),
      amount REAL NOT NULL CHECK(amount > 0),
      category TEXT NOT NULL,
      party TEXT NOT NULL DEFAULT '',
      account TEXT NOT NULL DEFAULT '',
      date TEXT NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      import_id INTEGER REFERENCES imports(id) ON DELETE CASCADE
    )''',
    'CREATE INDEX entries_date ON entries(date)',
    'CREATE INDEX entries_import ON entries(import_id)',
    '''CREATE TABLE dues(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      person TEXT NOT NULL,
      direction TEXT NOT NULL CHECK(direction IN ('they_owe','i_owe')),
      amount REAL NOT NULL CHECK(amount > 0),
      settled REAL NOT NULL DEFAULT 0,
      due_date TEXT,
      note TEXT NOT NULL DEFAULT ''
    )''',
    '''CREATE TABLE bills(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      amount REAL NOT NULL CHECK(amount > 0),
      due_day INTEGER NOT NULL CHECK(due_day BETWEEN 1 AND 31),
      category TEXT NOT NULL,
      paid_with TEXT NOT NULL,
      ends_month TEXT
    )''',
    '''CREATE TABLE bill_payments(
      bill_id INTEGER NOT NULL REFERENCES bills(id) ON DELETE CASCADE,
      month TEXT NOT NULL,
      entry_id INTEGER,
      UNIQUE(bill_id, month)
    )''',
    '''CREATE TABLE loans(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      type TEXT NOT NULL,
      principal REAL,
      emi REAL NOT NULL CHECK(emi > 0),
      total_emis INTEGER NOT NULL CHECK(total_emis >= 1),
      emis_paid INTEGER NOT NULL DEFAULT 0 CHECK(emis_paid >= 0),
      first_emi_month TEXT,
      emi_day INTEGER,
      note TEXT NOT NULL DEFAULT '',
      CHECK(emis_paid <= total_emis)
    )''',
    '''CREATE TABLE investments(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      type TEXT NOT NULL,
      monthly REAL,
      invested REAL NOT NULL DEFAULT 0,
      current_value REAL NOT NULL DEFAULT 0,
      units REAL,
      avg_price REAL,
      current_price REAL,
      value_updated TEXT,
      start_month TEXT
    )''',
    '''CREATE TABLE investment_values(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      investment_id INTEGER NOT NULL REFERENCES investments(id) ON DELETE CASCADE,
      date TEXT NOT NULL,
      value REAL NOT NULL
    )''',
    '''CREATE TABLE net_worth_history(
      month TEXT NOT NULL UNIQUE,
      saved REAL NOT NULL,
      owed REAL NOT NULL
    )''',
    '''CREATE TABLE shortcuts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      label TEXT NOT NULL,
      kind TEXT NOT NULL CHECK(kind IN ('in','out')),
      category TEXT NOT NULL,
      amount REAL,
      party TEXT NOT NULL DEFAULT '',
      account TEXT NOT NULL DEFAULT '',
      sort_order INTEGER NOT NULL DEFAULT 0
    )''',
  ],
  // 1 → 2: bills get a start month and a note (one-time bills, paused SIPs);
  // investment amounts may be empty (null) until the user fills them in;
  // investments get an expected yearly growth, a maturity month, a note, and
  // a "comes from salary" flag (EPF: credits don't count as spending).
  [
    'ALTER TABLE bills ADD COLUMN starts_month TEXT',
    "ALTER TABLE bills ADD COLUMN note TEXT NOT NULL DEFAULT ''",
    // SQLite can't relax NOT NULL in place. Rebuild investments, and its
    // child table first so the cascade can't delete any value history.
    'CREATE TABLE _inv_values_copy AS SELECT * FROM investment_values',
    'CREATE TABLE _inv_copy AS SELECT * FROM investments',
    'DROP TABLE investment_values',
    'DROP TABLE investments',
    '''CREATE TABLE investments(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      type TEXT NOT NULL,
      monthly REAL,
      invested REAL,
      current_value REAL,
      units REAL,
      avg_price REAL,
      current_price REAL,
      value_updated TEXT,
      start_month TEXT,
      growth_pct REAL,
      maturity_month TEXT,
      from_salary INTEGER NOT NULL DEFAULT 0,
      note TEXT NOT NULL DEFAULT ''
    )''',
    '''CREATE TABLE investment_values(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      investment_id INTEGER NOT NULL REFERENCES investments(id) ON DELETE CASCADE,
      date TEXT NOT NULL,
      value REAL NOT NULL
    )''',
    '''INSERT INTO investments(id, name, type, monthly, invested, current_value,
      units, avg_price, current_price, value_updated, start_month)
      SELECT id, name, type, monthly, invested, current_value,
      units, avg_price, current_price, value_updated, start_month FROM _inv_copy''',
    '''INSERT INTO investment_values(id, investment_id, date, value)
      SELECT id, investment_id, date, value FROM _inv_values_copy''',
    'DROP TABLE _inv_copy',
    'DROP TABLE _inv_values_copy',
    // Placeholders that were never filled in (0 and 0, never valued) become
    // empty, so the app asks for the amounts instead of showing ₹0.
    '''UPDATE investments SET invested = NULL, current_value = NULL
      WHERE invested = 0 AND current_value = 0 AND value_updated IS NULL''',
  ],
  // 2 → 3: see [_repairAndExtend].
  [],
  // 3 → 4: the last month of payments, when it's before maturity. Added
  // only if missing, so running it again is safe.
  [],
];

/// Runs migrations [from] → [to] inside the caller's transaction.
Future<void> migrate(DatabaseExecutor db, int from, int to) async {
  for (var v = from; v < to; v++) {
    if (v == 2) {
      await _repairAndExtend(db);
      continue;
    }
    if (v == 3) {
      if (!(await _columns(db, 'investments')).containsKey('pay_until_month')) {
        await db.execute(
          'ALTER TABLE investments ADD COLUMN pay_until_month TEXT',
        );
      }
      continue;
    }
    for (final sql in _migrations[v]) {
      await db.execute(sql);
    }
  }
}

Future<Map<String, bool>> _columns(DatabaseExecutor db, String table) async => {
  for (final r in await db.rawQuery('PRAGMA table_info($table)'))
    r['name']! as String: (r['notnull']! as int) == 1,
};

/// 2 → 3. An early test build marked some databases as version 2 with only
/// the bills half of that step, so this checks what is really there and
/// adds whatever is missing. It also adds a fund name and a "paused" flag to
/// investments (a paused SIP stops growing by its monthly amount).
Future<void> _repairAndExtend(DatabaseExecutor db) async {
  final bills = await _columns(db, 'bills');
  if (!bills.containsKey('starts_month')) {
    await db.execute('ALTER TABLE bills ADD COLUMN starts_month TEXT');
  }
  if (!bills.containsKey('note')) {
    await db.execute(
      "ALTER TABLE bills ADD COLUMN note TEXT NOT NULL DEFAULT ''",
    );
  }
  var inv = await _columns(db, 'investments');
  if (inv['invested'] == true || inv['current_value'] == true) {
    // Still the first-release table: amounts can't be empty. Rebuild it
    // with the same steps as 1 → 2.
    final step = _migrations[1];
    final from = step.indexWhere(
      (s) => s.startsWith('CREATE TABLE _inv_values'),
    );
    for (final sql in step.sublist(from)) {
      await db.execute(sql);
    }
    inv = await _columns(db, 'investments');
  }
  const add = {
    'growth_pct': 'REAL',
    'maturity_month': 'TEXT',
    'from_salary': 'INTEGER NOT NULL DEFAULT 0',
    'note': "TEXT NOT NULL DEFAULT ''",
    'fund_name': "TEXT NOT NULL DEFAULT ''",
    'paused': 'INTEGER NOT NULL DEFAULT 0',
  };
  for (final e in add.entries) {
    if (!inv.containsKey(e.key)) {
      await db.execute(
        'ALTER TABLE investments ADD COLUMN ${e.key} ${e.value}',
      );
    }
  }
}

class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const String fileName = 'money_tracker.db';

  /// Opens (and creates or upgrades) the database. Tests pass the ffi
  /// [factory] and [inMemoryDatabasePath].
  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
    bool singleInstance = true,
  }) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), fileName);
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: singleInstance,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => migrate(db, 0, version),
        onUpgrade: (db, oldV, newV) => migrate(db, oldV, newV),
      ),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => db.close();
}
