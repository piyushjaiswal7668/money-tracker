import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/catalog.dart';
import '../models/models.dart';
import '../utils/money.dart';
import 'database.dart';
import 'logic.dart';

/// One sum per key, biggest first.
typedef Sums = List<MapEntry<String, double>>;

/// All data access. Screens call these methods and never touch SQL.
/// Every write notifies listeners so open screens refresh.
class Repository extends ChangeNotifier {
  Repository(this._appDb);
  final AppDatabase _appDb;
  Database get _db => _appDb.db;

  void changed() => notifyListeners();

  // ───────────────────────── settings & counters ─────────────────────────

  Future<String?> getSetting(String key) async {
    final r = await _db.query('settings', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<Map<String, String>> allSettings() async {
    final r = await _db.query('settings');
    return {
      for (final m in r) m['key']! as String: (m['value'] as String?) ?? '',
    };
  }

  Future<void> setSetting(
    String key,
    String? value, {
    bool notify = true,
  }) async {
    if (value == null) {
      await _db.delete('settings', where: 'key = ?', whereArgs: [key]);
    } else {
      await _db.insert('settings', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    if (notify) changed();
  }

  Future<int> getCount(String name) async =>
      int.tryParse(await getSetting('count_$name') ?? '') ?? 0;

  Future<int> incrementCount(String name) async {
    final n = await getCount(name) + 1;
    await setSetting('count_$name', '$n', notify: false);
    return n;
  }

  Future<List<String>> accounts() async {
    final custom = (await getSetting('custom_accounts') ?? '')
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    return [
      ...defaultAccounts,
      ...custom.where((c) => !defaultAccounts.contains(c)),
    ];
  }

  Future<List<String>> customAccounts() async =>
      (await getSetting('custom_accounts') ?? '')
          .split('\n')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

  Future<void> addAccount(String name) async {
    final n = name.trim();
    if (n.isEmpty) throw ValidationException('Enter an account name.');
    if (n.length > 30) throw ValidationException('Keep it under 30 letters.');
    final all = await accounts();
    if (all.any((a) => a.toLowerCase() == n.toLowerCase())) {
      throw ValidationException('“$n” is already in the list.');
    }
    final c = await customAccounts();
    await setSetting('custom_accounts', [...c, n].join('\n'));
  }

  Future<void> removeAccount(String name) async {
    final c = await customAccounts()
      ..remove(name);
    await setSetting('custom_accounts', c.join('\n'));
  }

  // ───────────────────────────── entries ─────────────────────────────

  Future<int> addEntry(
    Entry e, {
    DatabaseExecutor? tx,
    bool notify = true,
  }) async {
    validateEntry(e);
    final id = await (tx ?? _db).insert('entries', e.toMap()..remove('id'));
    if (notify) changed();
    return id;
  }

  Future<void> updateEntry(Entry e) async {
    validateEntry(e);
    if (e.id == null) throw ArgumentError('Entry has no id');
    await _db.update(
      'entries',
      e.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [e.id],
    );
    changed();
  }

  Future<void> deleteEntry(int id) async {
    await _db.transaction((tx) async {
      await tx.update(
        'bill_payments',
        {'entry_id': null},
        where: 'entry_id = ?',
        whereArgs: [id],
      );
      await tx.delete('entries', where: 'id = ?', whereArgs: [id]);
    });
    changed();
  }

  Future<List<Entry>> entriesForMonth(String month) async {
    final r = await _db.query(
      'entries',
      where: 'date LIKE ?',
      whereArgs: ['$month-%'],
      orderBy: 'date DESC, created_at DESC, id DESC',
    );
    return r.map(Entry.fromMap).toList();
  }

  Future<List<Entry>> allEntries() async {
    final r = await _db.query('entries', orderBy: 'date ASC, id ASC');
    return r.map(Entry.fromMap).toList();
  }

  Future<({double inn, double out})> monthTotals(String month) async {
    final r = await _db.rawQuery(
      'SELECT kind, SUM(amount) AS s FROM entries WHERE date LIKE ? GROUP BY kind',
      ['$month-%'],
    );
    double inn = 0, out = 0;
    for (final m in r) {
      final s = (m['s'] as num?)?.toDouble() ?? 0;
      if (m['kind'] == 'in') {
        inn = s;
      } else {
        out = s;
      }
    }
    return (inn: inn, out: out);
  }

  Future<Sums> _sumBy(
    String column,
    String month,
    String kind, {
    int? limit,
    bool skipEmpty = false,
  }) async {
    final r = await _db.rawQuery(
      'SELECT $column AS k, SUM(amount) AS s FROM entries '
      "WHERE date LIKE ? AND kind = ? ${skipEmpty ? "AND $column <> ''" : ''} "
      'GROUP BY $column ORDER BY s DESC ${limit != null ? 'LIMIT $limit' : ''}',
      ['$month-%', kind],
    );
    return [
      for (final m in r)
        MapEntry(
          ((m['k'] as String?) ?? '').isEmpty ? 'Other' : m['k']! as String,
          (m['s'] as num?)?.toDouble() ?? 0,
        ),
    ];
  }

  Future<Sums> sumByCategory(String month, String kind) =>
      _sumBy('category', month, kind);

  Future<Sums> topParties(String month, String kind) =>
      _sumBy('party', month, kind, limit: 8, skipEmpty: true);

  Future<Sums> sumByAccount(String month) => _sumBy('account', month, 'out');

  /// Entries into or out of [account], newest first; one month or all time.
  Future<List<Entry>> accountEntries(String account, {String? month}) async {
    final r = await _db.query(
      'entries',
      where: month == null ? 'account = ?' : 'account = ? AND date LIKE ?',
      whereArgs: [account, if (month != null) '$month-%'],
      orderBy: 'date DESC, created_at DESC, id DESC',
    );
    return r.map(Entry.fromMap).toList();
  }

  /// Months that have entries for [account], newest first.
  Future<List<String>> accountMonths(String account) async {
    final r = await _db.rawQuery(
      'SELECT DISTINCT substr(date,1,7) AS m FROM entries WHERE account = ? '
      'ORDER BY m DESC',
      [account],
    );
    return [for (final m in r) m['m']! as String];
  }

  /// All-time balance of every account money has come into.
  Future<List<AccountSummary>> accountBalances() async {
    final r = await _db.rawQuery(
      "SELECT account, kind, SUM(amount) AS s FROM entries WHERE account <> '' "
      'GROUP BY account, kind',
    );
    final inn = <String, double>{}, out = <String, double>{};
    for (final m in r) {
      final s = (m['s'] as num?)?.toDouble() ?? 0;
      (m['kind'] == 'in' ? inn : out)[m['account']! as String] = s;
    }
    final list = [
      for (final a in inn.keys)
        if (inn[a]! > 0) AccountSummary(a, inn[a]!, out[a] ?? 0),
    ];
    list.sort((a, b) {
      final c = b.inn.compareTo(a.inn);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return list;
  }

  /// Money in and out for the 12 months ending at [endMonth].
  Future<List<({String month, double inn, double out})>> last12(
    String endMonth,
  ) async {
    final start = addMonths(endMonth, -11);
    final r = await _db.rawQuery(
      'SELECT substr(date,1,7) AS m, kind, SUM(amount) AS s FROM entries '
      'WHERE date >= ? AND date < ? GROUP BY m, kind',
      ['$start-01', '${addMonths(endMonth, 1)}-01'],
    );
    final map = <String, List<double>>{};
    for (final m in r) {
      final v = map.putIfAbsent(m['m']! as String, () => [0, 0]);
      v[m['kind'] == 'in' ? 0 : 1] = (m['s'] as num?)?.toDouble() ?? 0;
    }
    return [
      for (var i = 0; i < 12; i++)
        () {
          final mo = addMonths(start, i);
          final v = map[mo] ?? [0, 0];
          return (month: mo, inn: v[0], out: v[1]);
        }(),
    ];
  }

  /// Money out per day of [month] (index 0 = day 1).
  Future<List<double>> dailyOut(String month) async {
    final dim = daysInMonth(month);
    final out = List<double>.filled(dim, 0);
    final r = await _db.rawQuery(
      'SELECT date, SUM(amount) AS s FROM entries WHERE kind = ? AND date LIKE ? GROUP BY date',
      ['out', '$month-%'],
    );
    for (final m in r) {
      final d = int.tryParse((m['date']! as String).substring(8)) ?? 0;
      if (d >= 1 && d <= dim) out[d - 1] = (m['s'] as num?)?.toDouble() ?? 0;
    }
    return out;
  }

  /// Family money received in [month]: total and number of distinct days.
  Future<({double total, int days})> familyMoney(String month) async {
    final r = await _db.rawQuery(
      'SELECT SUM(amount) AS s, COUNT(DISTINCT date) AS d FROM entries '
      "WHERE kind = 'in' AND category = 'Family' AND date LIKE ?",
      ['$month-%'],
    );
    return (
      total: (r.first['s'] as num?)?.toDouble() ?? 0,
      days: (r.first['d'] as num?)?.toInt() ?? 0,
    );
  }

  /// Names used before in Paid to / From, most used first.
  Future<List<String>> partySuggestions(String kind) async {
    final r = await _db.rawQuery(
      "SELECT party, COUNT(*) AS c FROM entries WHERE party <> '' AND kind = ? "
      'GROUP BY party ORDER BY c DESC, MAX(id) DESC LIMIT 60',
      [kind],
    );
    return [for (final m in r) m['party']! as String];
  }

  /// How often each place was used for money out, for ordering merchant picks.
  Future<Map<String, int>> partyUseCounts() async {
    final r = await _db.rawQuery(
      "SELECT party, COUNT(*) AS c FROM entries WHERE kind = 'out' AND party <> '' GROUP BY party",
    );
    return {for (final m in r) m['party']! as String: (m['c'] as num).toInt()};
  }

  Future<int> entryCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery('SELECT COUNT(*) FROM entries'),
      ) ??
      0;

  // ──────────────────────────── shortcuts ────────────────────────────

  Future<List<Shortcut>> shortcuts() async {
    final r = await _db.query('shortcuts', orderBy: 'sort_order, id');
    return r.map(Shortcut.fromMap).toList();
  }

  Future<Shortcut> addShortcut({
    required String kind,
    required String category,
    double? amount,
    String party = '',
    String account = 'Bank',
  }) async {
    final label = party.trim().isNotEmpty ? party.trim() : category;
    final dup = await _db.query(
      'shortcuts',
      where: 'label = ? AND kind = ?',
      whereArgs: [label, kind],
    );
    if (dup.isNotEmpty) {
      throw ValidationException(
        'You already have a “$label” shortcut. Remove it first with Edit to replace it.',
      );
    }
    final maxOrder =
        Sqflite.firstIntValue(
          await _db.rawQuery('SELECT MAX(sort_order) FROM shortcuts'),
        ) ??
        0;
    final s = Shortcut(
      label: label,
      kind: kind,
      category: category,
      amount: (amount != null && amount > 0) ? amount : null,
      party: party.trim(),
      account: account,
      sortOrder: maxOrder + 1,
    );
    final id = await _db.insert('shortcuts', s.toMap()..remove('id'));
    changed();
    return Shortcut.fromMap({...s.toMap(), 'id': id});
  }

  Future<void> deleteShortcut(int id) async {
    await _db.delete('shortcuts', where: 'id = ?', whereArgs: [id]);
    changed();
  }

  Future<void> reorderShortcuts(List<int> idsInOrder) async {
    await _db.transaction((tx) async {
      for (var i = 0; i < idsInOrder.length; i++) {
        await tx.update(
          'shortcuts',
          {'sort_order': i},
          where: 'id = ?',
          whereArgs: [idsInOrder[i]],
        );
      }
    });
    changed();
  }

  // ─────────────────────────────── dues ───────────────────────────────

  Future<List<Due>> dues() async {
    final r = await _db.query(
      'dues',
      orderBy: 'settled >= amount, due_date IS NULL, due_date, id',
    );
    return r.map(Due.fromMap).toList();
  }

  Future<int> addDue(Due d) async {
    validateDue(d);
    final id = await _db.insert('dues', d.toMap()..remove('id'));
    changed();
    return id;
  }

  /// Saves edits to a person's record: name, direction, amount, settled so
  /// far, due date and note. Entries already in the log are left as they are.
  Future<void> updateDue(Due d) async {
    validateDue(d);
    await _db.update(
      'dues',
      d.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [d.id],
    );
    changed();
  }

  Future<void> deleteDue(int id) async {
    await _db.delete('dues', where: 'id = ?', whereArgs: [id]);
    changed();
  }

  /// Adds [amount] to settled (capped at the total) and logs the matching
  /// entry, both in one transaction.
  Future<void> settleDue(
    int id,
    double amount, {
    String account = 'Bank',
  }) async {
    if (!(amount > 0)) {
      throw ValidationException('Enter an amount greater than ₹0.');
    }
    await _db.transaction((tx) async {
      final r = await tx.query('dues', where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) throw ValidationException('That person was removed.');
      final d = Due.fromMap(r.first);
      final logged = amount > d.left ? d.left : amount;
      if (logged <= 0) {
        throw ValidationException('This is already fully settled.');
      }
      await tx.update(
        'dues',
        {'settled': settleCap(d, amount)},
        where: 'id = ?',
        whereArgs: [id],
      );
      await addEntry(
        Entry(
          kind: d.theyOwe ? 'in' : 'out',
          amount: logged,
          category: d.theyOwe ? 'Friend paid back' : 'Loan repaid',
          party: d.person,
          account: account,
          date: today(),
        ),
        tx: tx,
        notify: false,
      );
    });
    changed();
  }

  // ─────────────────────────────── bills ───────────────────────────────

  /// Bills still running in [month], sorted by due day, with paid flags.
  Future<List<Bill>> bills(String month, {bool includeEnded = false}) async {
    final r = await _db.rawQuery(
      'SELECT b.*, (SELECT COUNT(*) FROM bill_payments p WHERE p.bill_id = b.id AND p.month = ?) AS paid '
      'FROM bills b ORDER BY due_day, name',
      [month],
    );
    final all = r.map(Bill.fromMap).toList();
    return includeEnded ? all : all.where((b) => billActive(b, month)).toList();
  }

  Future<int> addBill(Bill b) async {
    validateBill(b);
    final id = await _db.insert('bills', b.toMap()..remove('id'));
    changed();
    return id;
  }

  /// Saves changes to a bill. Months already ticked stay ticked.
  Future<void> updateBill(Bill b) async {
    validateBill(b);
    await _db.update(
      'bills',
      b.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [b.id],
    );
    changed();
  }

  Future<void> deleteBill(int id) async {
    await _db.delete('bills', where: 'id = ?', whereArgs: [id]);
    changed();
  }

  /// Marks a bill paid for [month]. Adds a money-out entry unless it's on a
  /// credit card. Returns true if an entry was added.
  Future<bool> tickBill(Bill b, String month) async {
    var added = false;
    await _db.transaction((tx) async {
      int? entryId;
      if (billAddsEntry(b)) {
        entryId = await addEntry(
          Entry(
            kind: 'out',
            amount: b.amount,
            category: b.category,
            party: b.name,
            account: b.paidWith,
            date: today(),
          ),
          tx: tx,
          notify: false,
        );
        added = true;
      }
      await tx.insert('bill_payments', {
        'bill_id': b.id,
        'month': month,
        'entry_id': entryId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
    changed();
    return added;
  }

  /// The log entry added when the bill was ticked this month, if it still exists.
  Future<int?> billPaymentEntry(int billId, String month) async {
    final r = await _db.rawQuery(
      'SELECT p.entry_id FROM bill_payments p JOIN entries e ON e.id = p.entry_id '
      'WHERE p.bill_id = ? AND p.month = ?',
      [billId, month],
    );
    return r.isEmpty ? null : (r.first['entry_id'] as num?)?.toInt();
  }

  Future<void> untickBill(
    int billId,
    String month, {
    bool deleteEntry = false,
  }) async {
    await _db.transaction((tx) async {
      if (deleteEntry) {
        final r = await tx.query(
          'bill_payments',
          where: 'bill_id = ? AND month = ?',
          whereArgs: [billId, month],
        );
        final eid = r.isEmpty ? null : (r.first['entry_id'] as num?)?.toInt();
        if (eid != null) {
          await tx.delete('entries', where: 'id = ?', whereArgs: [eid]);
        }
      }
      await tx.delete(
        'bill_payments',
        where: 'bill_id = ? AND month = ?',
        whereArgs: [billId, month],
      );
    });
    changed();
  }

  // ─────────────────────────────── loans ───────────────────────────────

  Future<List<Loan>> loans() async {
    final r = await _db.query('loans', orderBy: 'id');
    return r.map(Loan.fromMap).toList();
  }

  Future<int> loanCount() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM loans')) ??
      0;

  Future<int> saveLoan(Loan l) async {
    validateLoan(l);
    int id;
    if (l.id == null) {
      id = await _db.insert('loans', l.toMap()..remove('id'));
    } else {
      id = l.id!;
      await _db.update(
        'loans',
        l.toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    changed();
    return id;
  }

  Future<void> deleteLoan(int id) async {
    await _db.delete('loans', where: 'id = ?', whereArgs: [id]);
    changed();
  }

  /// Adds one paid EMI and logs it ("EMI 12 of 24"), in one transaction.
  Future<void> payEmi(int loanId, {String account = 'Bank'}) async {
    await _db.transaction((tx) async {
      final r = await tx.query('loans', where: 'id = ?', whereArgs: [loanId]);
      if (r.isEmpty) throw ValidationException('That loan was removed.');
      final l = Loan.fromMap(r.first);
      if (l.closed) throw ValidationException('This loan is already paid off.');
      final n = l.emisPaid + 1;
      await tx.update(
        'loans',
        {'emis_paid': n},
        where: 'id = ?',
        whereArgs: [loanId],
      );
      await addEntry(
        Entry(
          kind: 'out',
          amount: l.emi,
          category: 'EMI',
          party: l.name,
          account: account,
          date: today(),
          note: 'EMI $n of ${l.totalEmis}',
        ),
        tx: tx,
        notify: false,
      );
    });
    changed();
  }

  // ──────────────────────────── investments ────────────────────────────

  Future<List<Investment>> investments() async {
    final r = await _db.query('investments', orderBy: 'id');
    return r.map(Investment.fromMap).toList();
  }

  Future<int> investmentCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery('SELECT COUNT(*) FROM investments'),
      ) ??
      0;

  Future<int> saveInvestment(Investment i) async {
    validateInvestment(i);
    int id;
    if (i.id == null) {
      id = await _db.insert('investments', i.toMap()..remove('id'));
    } else {
      id = i.id!;
      await _db.update(
        'investments',
        i.toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    changed();
    return id;
  }

  Future<void> deleteInvestment(int id) async {
    await _db.delete('investments', where: 'id = ?', whereArgs: [id]);
    changed();
  }

  /// Adds money to both invested and worth now, and logs an Investments entry
  /// unless the money comes from salary (EPF). Returns true if it logged one.
  Future<bool> addMoneyToInvestment(
    int id,
    double amount, {
    String account = 'Bank',
  }) async {
    if (!(amount > 0)) {
      throw ValidationException('Enter an amount greater than ₹0.');
    }
    var logged = false;
    await _db.transaction((tx) async {
      final r = await tx.query('investments', where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) throw ValidationException('That investment was removed.');
      final i = Investment.fromMap(r.first);
      await tx.update(
        'investments',
        {
          'invested': i.investedAmount + amount,
          'current_value': i.worthAmount + amount,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (i.fromSalary) return; // never reached the bank: not spending
      logged = true;
      await addEntry(
        Entry(
          kind: 'out',
          amount: amount,
          category: 'Investments',
          party: i.name,
          account: account,
          date: today(),
        ),
        tx: tx,
        notify: false,
      );
    });
    changed();
    return logged;
  }

  /// Saves an EPF passbook reading into [intoId] (or a new investment named
  /// [name]): balance, what was paid in, the monthly credit, and the balance
  /// after each credit as value history. Adds no log entries. Returns the id.
  Future<int> applyEpf({
    required int? intoId,
    required String name,
    required double balance,
    required double invested,
    required double? monthly,
    required double? growthPct,
    required String? maturityMonth,
    required String note,
    required List<({String date, double value})> history,
  }) async {
    late int id;
    await _db.transaction((tx) async {
      final data = <String, Object?>{
        'invested': invested,
        'current_value': balance,
        'monthly': ?monthly,
        'growth_pct': ?growthPct,
        'maturity_month': ?maturityMonth,
        'from_salary': 1,
        'note': note,
        'value_updated': today(),
      };
      if (intoId != null) {
        id = intoId;
        await tx.update('investments', data, where: 'id = ?', whereArgs: [id]);
      } else {
        id = await tx.insert('investments', {
          'name': name,
          'type': 'PPF / EPF / NPS',
          ...data,
        });
      }
      final have = {
        for (final r in await tx.query(
          'investment_values',
          columns: ['date'],
          where: 'investment_id = ?',
          whereArgs: [id],
        ))
          r['date']! as String,
      };
      for (final h in history) {
        if (have.contains(h.date)) continue;
        await tx.insert('investment_values', {
          'investment_id': id,
          'date': h.date,
          'value': h.value,
        });
      }
    });
    changed();
    return id;
  }

  /// Saves the current value with today's date and adds it to the history.
  /// Saves the real value with today's date. Pass [invested] to also set the
  /// total put in (for a running SIP, the months added since the last update).
  Future<void> updateInvestmentValue(
    int id,
    double value, {
    double? invested,
  }) async {
    if (value < 0 || value.isNaN) {
      throw ValidationException("Value can't be negative.");
    }
    if (invested != null && (invested < 0 || invested.isNaN)) {
      throw ValidationException("Invested can't be negative.");
    }
    await _db.transaction((tx) async {
      await tx.update(
        'investments',
        {
          'current_value': value,
          'value_updated': today(),
          'invested': ?invested,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await tx.insert('investment_values', {
        'investment_id': id,
        'date': today(),
        'value': value,
      });
    });
    changed();
  }

  /// Pauses or resumes a SIP. What it built up so far (the estimate) is
  /// saved first, so the months before the pause still count.
  Future<void> setInvestmentPaused(int id, bool paused) async {
    await _db.transaction((tx) async {
      final r = await tx.query('investments', where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) throw ValidationException('That investment was removed.');
      final i = Investment.fromMap(r.first);
      final e = estimateInvestment(i, currentMonth());
      await tx.update(
        'investments',
        {
          'paused': paused ? 1 : 0,
          if (e != null) ...{
            'invested': e.invested,
            'current_value': e.value,
            'value_updated': today(),
          },
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    changed();
  }

  Future<List<({String date, double value})>> valueHistory(int id) async {
    final r = await _db.query(
      'investment_values',
      where: 'investment_id = ?',
      whereArgs: [id],
      orderBy: 'date, id',
    );
    return [
      for (final m in r)
        (date: m['date']! as String, value: (m['value'] as num).toDouble()),
    ];
  }

  /// Saves reviewed screenshot holdings: updates matched investments or adds
  /// new ones, storing units/prices and the value in history.
  Future<int> applyHoldings(List<HoldingUpdate> rows) async {
    var n = 0;
    await _db.transaction((tx) async {
      for (final h in rows) {
        final data = <String, Object?>{
          'units': h.units,
          'avg_price': h.avgPrice,
          'current_price': h.currentPrice,
          'value_updated': today(),
          if (h.invested != null) 'invested': h.invested,
          if (h.currentValue != null) 'current_value': h.currentValue,
        };
        int id;
        if (h.matchId != null) {
          id = h.matchId!;
          await tx.update(
            'investments',
            data,
            where: 'id = ?',
            whereArgs: [id],
          );
        } else {
          id = await tx.insert('investments', {
            'name': h.name,
            'type': h.type,
            'invested': h.invested ?? h.currentValue ?? 0,
            'current_value': h.currentValue ?? h.invested ?? 0,
            ...data,
          });
        }
        if (h.currentValue != null) {
          await tx.insert('investment_values', {
            'investment_id': id,
            'date': today(),
            'value': h.currentValue,
          });
        }
        n++;
      }
    });
    changed();
    return n;
  }

  // ──────────────────────────── net worth ────────────────────────────

  /// Saves this month's snapshot the first time the app opens in a month.
  Future<void> snapshotNetWorth(String month) async {
    final exists = await _db.query(
      'net_worth_history',
      where: 'month = ?',
      whereArgs: [month],
    );
    if (exists.isNotEmpty) return;
    final saved = totalWorth(await investments());
    final owed = totalOwed(await loans());
    if (saved == 0 && owed == 0) return;
    await _db.insert('net_worth_history', {
      'month': month,
      'saved': saved,
      'owed': owed,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<NetWorthPoint>> netWorthHistory() async {
    final r = await _db.query('net_worth_history', orderBy: 'month');
    return [
      for (final m in r)
        NetWorthPoint(
          m['month']! as String,
          (m['saved'] as num).toDouble(),
          (m['owed'] as num).toDouble(),
        ),
    ];
  }

  // ───────────────────────────── imports ─────────────────────────────

  /// Imports [rows] as one import. Rows dated after today are dropped:
  /// imports bring in money that has already moved, never plans.
  Future<int> importEntries(String fileName, List<Entry> rows) async {
    final now = today();
    rows = [
      for (final e in rows)
        if (e.date.compareTo(now) <= 0) e,
    ];
    for (final e in rows) {
      validateEntry(e);
    }
    late int importId;
    await _db.transaction((tx) async {
      importId = await tx.insert('imports', {
        'name': fileName,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
      final batch = tx.batch();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final e in rows) {
        batch.insert('entries', {
          ...e.toMap()..remove('id'),
          'created_at': now,
          'import_id': importId,
        });
      }
      await batch.commit(noResult: true);
    });
    changed();
    return importId;
  }

  Future<List<ImportRecord>> imports() async {
    final r = await _db.rawQuery(
      'SELECT i.id, i.name, i.created_at, COUNT(e.id) AS c, MIN(e.date) AS f, MAX(e.date) AS l '
      'FROM imports i LEFT JOIN entries e ON e.import_id = i.id GROUP BY i.id ORDER BY i.created_at DESC',
    );
    return [
      for (final m in r)
        ImportRecord(
          id: (m['id']! as num).toInt(),
          name: m['name']! as String,
          createdAt: (m['created_at']! as num).toInt(),
          count: (m['c'] as num?)?.toInt() ?? 0,
          firstDate: m['f'] as String?,
          lastDate: m['l'] as String?,
        ),
    ];
  }

  /// Removes an imported file and all of its entries in one go.
  /// Deletes imported entries dated after today: ones from an import, or
  /// marked "From spreadsheet" by the converted starting data. Entries the
  /// user typed in themselves are kept, whatever their date. Returns how many
  /// were removed.
  Future<int> removeFutureImported() async {
    const where =
        "date > ? AND (import_id IS NOT NULL OR note = 'From spreadsheet')";
    final args = [today()];
    var n = 0;
    await _db.transaction((tx) async {
      await tx.rawUpdate(
        'UPDATE bill_payments SET entry_id = NULL WHERE entry_id IN '
        '(SELECT id FROM entries WHERE $where)',
        args,
      );
      n = await tx.delete('entries', where: where, whereArgs: args);
    });
    if (n > 0) changed();
    return n;
  }

  Future<void> deleteImport(int id) async {
    await _db.transaction((tx) async {
      await tx.delete('entries', where: 'import_id = ?', whereArgs: [id]);
      await tx.delete('imports', where: 'id = ?', whereArgs: [id]);
    });
    changed();
  }

  // ─────────────────────── backup (raw table access) ───────────────────────

  /// Every row of every backed-up table. Secrets never live in SQLite, so
  /// nothing needs filtering here; [excludedSettings] drops device-only keys.
  Future<Map<String, List<Map<String, Object?>>>> dumpTables({
    Set<String> excludedSettings = const {},
  }) async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final t in backupTables) {
      var rows = await _db.query(t);
      if (t == 'settings') {
        rows = rows.where((r) => !excludedSettings.contains(r['key'])).toList();
      }
      out[t] = rows.map((r) => Map<String, Object?>.from(r)).toList();
    }
    return out;
  }

  /// Replaces everything with [tables] in one transaction. Settings named in
  /// [keepSettings] (device-only, like the lock) are kept from this phone.
  Future<void> replaceAll(
    Map<String, List<Map<String, Object?>>> tables, {
    Set<String> keepSettings = const {},
  }) async {
    await _db.transaction((tx) async {
      final kept = await tx.query('settings');
      final keep = kept.where((r) => keepSettings.contains(r['key'])).toList();
      for (final t in backupTables.reversed) {
        await tx.delete(t);
      }
      for (final t in backupTables) {
        final batch = tx.batch();
        for (final row in tables[t] ?? const <Map<String, Object?>>[]) {
          if (t == 'settings' && keepSettings.contains(row['key'])) continue;
          batch.insert(t, row);
        }
        await batch.commit(noResult: true);
      }
      for (final r in keep) {
        await tx.insert(
          'settings',
          r,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
    changed();
  }

  /// Runs a block in one transaction (used by the seed loader).
  Future<T> transaction<T>(
    Future<T> Function(DatabaseExecutor tx) block,
  ) async {
    final r = await _db.transaction(block);
    changed();
    return r;
  }
}

/// One reviewed holding from a screenshot.
class HoldingUpdate {
  HoldingUpdate({
    required this.name,
    this.type = 'Other',
    this.units,
    this.avgPrice,
    this.currentPrice,
    this.invested,
    this.currentValue,
    this.matchId,
  });
  String name;
  String type;
  double? units;
  double? avgPrice;
  double? currentPrice;
  double? invested;
  double? currentValue;
  int? matchId;
}
