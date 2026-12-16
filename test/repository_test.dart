import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:money_tracker/data/database.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/seed_personal.dart';

import 'helpers.dart';

void main() {
  late Repository repo;
  setUp(() async {
    useTestClock();
    repo = await openTestRepo();
  });

  test('a fresh install starts empty', () async {
    expect(await repo.entryCount(), 0);
    expect(await repo.bills('2026-12'), isEmpty);
    expect(await repo.loans(), isEmpty);
    expect(await repo.investments(), isEmpty);
    expect(await repo.shortcuts(), isEmpty);
    expect(await repo.dues(), isEmpty);
  });

  test('month totals and category sums', () async {
    await repo.addEntry(inn(60000, 'Salary', party: 'Employer'));
    await repo.addEntry(out(450, 'Food & eating out', party: 'Swiggy'));
    await repo.addEntry(out(550, 'Food & eating out', party: 'Zomato'));
    await repo.addEntry(out(3000, 'Groceries', party: 'Blinkit'));
    await repo.addEntry(out(999, 'Groceries', date: '2026-11-30'));
    final t = await repo.monthTotals('2026-12');
    expect(t.inn, 60000);
    expect(t.out, 4000);
    final cats = await repo.sumByCategory('2026-12', 'out');
    expect(cats.first.key, 'Groceries');
    expect(cats.first.value, 3000);
    expect(cats.firstWhere((e) => e.key == 'Food & eating out').value, 1000);
    final parties = await repo.topParties('2026-12', 'out');
    expect(parties.map((e) => e.key), contains('Swiggy'));
  });

  test('ticking a bank bill logs it; a card bill does not', () async {
    final bank = await repo.addBill(
      Bill(
        name: 'Rent',
        amount: 15000,
        dueDay: 5,
        category: 'Rent',
        paidWith: 'Bank',
      ),
    );
    final card = await repo.addBill(
      Bill(
        name: 'Netflix',
        amount: 649,
        dueDay: 7,
        category: 'Subscriptions',
        paidWith: 'Credit card',
      ),
    );
    final bills = await repo.bills('2026-12');
    expect(
      await repo.tickBill(bills.firstWhere((b) => b.id == bank), '2026-12'),
      isTrue,
    );
    expect(
      await repo.tickBill(bills.firstWhere((b) => b.id == card), '2026-12'),
      isFalse,
    );
    expect(await repo.entryCount(), 1);
    final after = await repo.bills('2026-12');
    expect(after.every((b) => b.paidThisMonth), isTrue);
    // Unticking can remove the matching entry.
    expect(await repo.billPaymentEntry(bank, '2026-12'), isNotNull);
    await repo.untickBill(bank, '2026-12', deleteEntry: true);
    expect(await repo.entryCount(), 0);
    expect(
      (await repo.bills('2026-12'))
          .firstWhere((b) => b.id == bank)
          .paidThisMonth,
      isFalse,
    );
  });

  test('ended bills are hidden', () async {
    await repo.addBill(
      Bill(
        name: 'Old',
        amount: 100,
        dueDay: 1,
        category: 'Rent',
        paidWith: 'Bank',
        endsMonth: '2026-11',
      ),
    );
    await repo.addBill(
      Bill(
        name: 'Now',
        amount: 100,
        dueDay: 1,
        category: 'Rent',
        paidWith: 'Bank',
        endsMonth: '2026-12',
      ),
    );
    expect((await repo.bills('2026-12')).map((b) => b.name), ['Now']);
  });

  test('editing a bill keeps its months, note and ticks', () async {
    final id = await repo.addBill(
      Bill(
        name: 'Card EMI',
        amount: 20000,
        dueDay: 30,
        category: 'Credit card bill',
        paidWith: 'Bank',
        startsMonth: '2027-01',
        endsMonth: '2027-06',
        note: 'six months',
      ),
    );
    final jan = (await repo.bills('2027-01')).single;
    await repo.tickBill(jan, '2027-01');
    await repo.updateBill(
      Bill(
        id: id,
        name: 'Card EMI',
        amount: 17800,
        dueDay: 30,
        category: 'Credit card bill',
        paidWith: 'Bank',
        startsMonth: jan.startsMonth,
        endsMonth: jan.endsMonth,
        note: jan.note,
      ),
    );
    expect(await repo.bills('2026-12'), isEmpty);
    final b = (await repo.bills('2027-01')).single;
    expect(b.amount, 17800);
    expect(
      (b.startsMonth, b.endsMonth, b.note),
      ('2027-01', '2027-06', 'six months'),
    );
    expect(b.paidThisMonth, isTrue);
    expect(
      () => repo.updateBill(
        Bill(
          id: id,
          name: 'Card EMI',
          amount: 1,
          dueDay: 30,
          category: 'Rent',
          paidWith: 'Bank',
          startsMonth: '2027-06',
          endsMonth: '2027-01',
        ),
      ),
      throwsA(isA<ValidationException>()),
    );
  });

  test('settling is capped and logs the matching entry', () async {
    final id = await repo.addDue(
      Due(person: 'Ravi', direction: 'they_owe', amount: 10000),
    );
    await repo.settleDue(id, 4000);
    await repo.settleDue(id, 9000); // only 6000 is left
    final d = (await repo.dues()).single;
    expect(d.settled, 10000);
    final entries = await repo.allEntries();
    expect(entries.map((e) => e.amount), unorderedEquals([4000, 6000]));
    expect(
      entries.every((e) => e.isIn && e.category == 'Friend paid back'),
      isTrue,
    );
    expect(() => repo.settleDue(id, 1), throwsA(isA<ValidationException>()));
  });

  test('a record can be edited without touching logged entries', () async {
    final id = await repo.addDue(
      Due(person: 'Ravi', direction: 'they_owe', amount: 10000),
    );
    await repo.settleDue(id, 4000);
    final before = (await repo.dues()).single;
    await repo.updateDue(
      Due(
        id: before.id,
        person: 'Ravi K',
        direction: 'they_owe',
        amount: 12000,
        settled: 5000,
        dueDate: '2027-01-31',
        note: 'Phone',
      ),
    );
    final d = (await repo.dues()).single;
    expect(
      (d.person, d.amount, d.settled, d.left, d.dueDate, d.note),
      ('Ravi K', 12000, 5000, 7000, '2027-01-31', 'Phone'),
    );
    // The 4,000 already logged stays as it was.
    expect((await repo.allEntries()).map((e) => e.amount), [4000]);
    // The amount can't drop below what's settled.
    expect(
      () => repo.updateDue(
        Due(
          id: d.id,
          person: 'Ravi K',
          direction: 'they_owe',
          amount: 4000,
          settled: 5000,
        ),
      ),
      throwsA(isA<ValidationException>()),
    );
  });

  test('paying an EMI counts it and logs "EMI n of N"', () async {
    final id = await repo.saveLoan(
      Loan(
        name: 'Cred loan',
        type: 'personal',
        emi: 24011,
        totalEmis: 24,
        emisPaid: 11,
      ),
    );
    await repo.payEmi(id);
    final l = (await repo.loans()).single;
    expect(l.emisPaid, 12);
    final e = (await repo.allEntries()).single;
    expect(e.amount, 24011);
    expect(e.note, 'EMI 12 of 24');
    final done = await repo.saveLoan(
      Loan(name: 'Done', type: 'car', emi: 100, totalEmis: 2, emisPaid: 2),
    );
    expect(() => repo.payEmi(done), throwsA(isA<ValidationException>()));
  });

  test('investments: add money, update value, history', () async {
    final id = await repo.saveInvestment(
      Investment(
        name: 'SIP',
        type: 'SIP / Mutual fund',
        invested: 10000,
        currentValue: 11000,
      ),
    );
    await repo.addMoneyToInvestment(id, 2000);
    var i = (await repo.investments()).single;
    expect(i.invested, 12000);
    expect(i.currentValue, 13000);
    expect((await repo.allEntries()).single.category, 'Investments');
    await repo.updateInvestmentValue(id, 15000);
    i = (await repo.investments()).single;
    expect(i.currentValue, 15000);
    expect(i.valueUpdated, '2026-12-15');
    expect((await repo.valueHistory(id)).last.value, 15000);
  });

  test('money from salary grows the investment without a Log entry', () async {
    final id = await repo.saveInvestment(
      Investment(
        name: 'EPF',
        type: 'PPF / EPF / NPS',
        invested: 50000,
        currentValue: 52000,
        fromSalary: true,
      ),
    );
    expect(await repo.addMoneyToInvestment(id, 3917), isFalse);
    final i = (await repo.investments()).single;
    expect(i.invested, 53917);
    expect(i.currentValue, 55917);
    expect(await repo.allEntries(), isEmpty);
  });

  test(
    'EPF passbook saves once and keeps its history without repeats',
    () async {
      Future<int> save(int? into) => repo.applyEpf(
        intoId: into,
        name: 'EPF',
        balance: 51743,
        invested: 50655,
        monthly: 3917,
        growthPct: 8.25,
        maturityMonth: '2057-01',
        note: 'Pension (EPS) is not counted.',
        history: [
          (date: '2026-10-15', value: 47826),
          (date: '2026-11-07', value: 51743),
        ],
      );
      final id = await save(null);
      expect(await save(id), id);
      final i = (await repo.investments()).single;
      expect(i.type, 'PPF / EPF / NPS');
      expect(i.currentValue, 51743);
      expect(i.invested, 50655);
      expect(i.growthPct, 8.25);
      expect(i.maturityMonth, '2057-01');
      expect(i.fromSalary, isTrue);
      expect(await repo.valueHistory(id), hasLength(2));
      expect(await repo.allEntries(), isEmpty);
    },
  );

  test('pausing saves the months built up, and real values reset it', () async {
    final id = await repo.saveInvestment(
      Investment(
        name: 'SIP',
        type: 'SIP / Mutual fund',
        fundName: 'Nifty 50 Index Fund',
        monthly: 1000,
        invested: 10000,
        currentValue: 12000,
        valueUpdated: '2026-09-20',
      ),
    );
    var i = (await repo.investments()).single;
    expect(i.fundName, 'Nifty 50 Index Fund');
    expect(i.paused, isFalse);

    await repo.setInvestmentPaused(id, true);
    i = (await repo.investments()).single;
    expect(i.paused, isTrue);
    expect((i.invested, i.currentValue), (13000.0, 15000.0));
    expect(i.valueUpdated, '2026-12-15');
    expect(
      await repo.allEntries(),
      isEmpty,
      reason: 'an estimate, not spending',
    );

    await repo.setInvestmentPaused(id, false);
    i = (await repo.investments()).single;
    expect(i.paused, isFalse);
    expect(i.invested, 13000, reason: 'nothing more to add this month');

    await repo.updateInvestmentValue(id, 15500, invested: 14000);
    i = (await repo.investments()).single;
    expect((i.invested, i.currentValue), (14000.0, 15500.0));
    expect((await repo.valueHistory(id)).last.value, 15500);
  });

  test('screenshot holdings update matches and add new ones', () async {
    final id = await repo.saveInvestment(
      Investment(
        name: 'Nifty 50 Index',
        type: 'SIP / Mutual fund',
        invested: 1000,
        currentValue: 1000,
      ),
    );
    final n = await repo.applyHoldings([
      HoldingUpdate(
        name: 'Nifty 50 Index',
        units: 10,
        invested: 1500,
        currentValue: 1800,
        matchId: id,
      ),
      HoldingUpdate(
        name: 'INFY',
        type: 'Stocks',
        units: 5,
        avgPrice: 1500,
        currentPrice: 1600,
        invested: 7500,
        currentValue: 8000,
      ),
    ]);
    expect(n, 2);
    final all = await repo.investments();
    expect(all, hasLength(2));
    expect(all.firstWhere((x) => x.id == id).currentValue, 1800);
    expect(all.firstWhere((x) => x.name == 'INFY').units, 5);
  });

  test('shortcuts: duplicates refused, reorder kept', () async {
    final a = await repo.addShortcut(
      kind: 'out',
      category: 'Groceries',
      party: 'Blinkit',
    );
    final b = await repo.addShortcut(kind: 'in', category: 'Salary');
    expect(
      () => repo.addShortcut(kind: 'out', category: 'Food', party: 'Blinkit'),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.message,
          'm',
          contains('You already have a “Blinkit” shortcut'),
        ),
      ),
    );
    await repo.reorderShortcuts([b.id!, a.id!]);
    expect((await repo.shortcuts()).map((s) => s.label), ['Salary', 'Blinkit']);
  });

  test('an import can be removed in one go', () async {
    await repo.addEntry(out(10, 'Food'));
    final id = await repo.importEntries('bank.csv', [
      out(100, 'Groceries'),
      out(200, 'Fuel', date: '2026-12-02'),
    ]);
    expect(await repo.entryCount(), 3);
    final rec = (await repo.imports()).single;
    expect(rec.count, 2);
    await repo.deleteImport(id);
    expect(await repo.entryCount(), 1);
    expect(await repo.imports(), isEmpty);
  });

  test('imports never bring in future-dated rows', () async {
    useTestClock(DateTime(2026, 12, 17, 10));
    await repo.importEntries('plan.csv', [
      inn(50000, 'Salary', date: '2026-12-01'),
      inn(50000, 'Salary', date: '2027-01-01'),
    ]);
    expect((await repo.allEntries()).map((e) => e.date), ['2026-12-01']);
  });

  test('future imported entries are removed, typed ones are kept', () async {
    useTestClock(DateTime(2026, 12, 17, 10));
    Entry rent(String date, String note) => Entry(
      kind: 'out',
      amount: 1500,
      category: 'Rent',
      party: 'Rent',
      account: 'Bank',
      date: date,
      note: note,
    );
    // Starting data converted from the spreadsheet: no import id, only the note.
    await repo.addEntry(rent('2026-12-01', 'From spreadsheet'));
    await repo.addEntry(rent('2027-01-01', 'From spreadsheet'));
    await repo.addEntry(rent('2027-06-01', 'From spreadsheet'));
    // Typed in by hand with a future date: kept.
    await repo.addEntry(rent('2027-01-01', 'Advance'));
    // An older import that still holds a future row (e.g. from a backup).
    final importId = await repo.importEntries('old.csv', [
      out(200, 'Fuel', date: '2026-12-02'),
    ]);
    await repo.addEntry(
      Entry(
        kind: 'out',
        amount: 300,
        category: 'Fuel',
        date: '2027-02-01',
        importId: importId,
      ),
    );

    expect(await repo.removeFutureImported(), 3);
    final left = await repo.allEntries();
    expect(left.map((e) => (e.date, e.note, e.amount)).toSet(), {
      ('2026-12-01', 'From spreadsheet', 1500.0),
      ('2027-01-01', 'Advance', 1500.0),
      ('2026-12-02', '', 200.0),
    });
    // Running it again changes nothing.
    expect(await repo.removeFutureImported(), 0);
  });

  test('a failing write inside a transaction changes nothing', () async {
    await expectLater(
      repo.importEntries('bad.csv', [out(100, 'Food'), out(-5, 'Food')]),
      throwsA(isA<ValidationException>()),
    );
    expect(await repo.entryCount(), 0);
    expect(await repo.imports(), isEmpty);
  });

  test(
    'a database marked version 2 with only the bills part is repaired',
    () async {
      final db = await testDbFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          singleInstance: false,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      await db.transaction((tx) => migrate(tx, 0, 1));
      // What an early test build did as "1 → 2".
      await db.execute('ALTER TABLE bills ADD COLUMN starts_month TEXT');
      await db.execute(
        "ALTER TABLE bills ADD COLUMN note TEXT NOT NULL DEFAULT ''",
      );
      final id = await db.insert('investments', {
        'name': 'ULIP 1',
        'type': 'ULIP',
        'invested': 50000,
        'current_value': 54000,
        'value_updated': '2026-12-01',
      });
      await db.insert('investment_values', {
        'investment_id': id,
        'date': '2026-12-01',
        'value': 54000,
      });
      await db.transaction((tx) => migrate(tx, 2, schemaVersion));

      final cols = {
        for (final r in await db.rawQuery('PRAGMA table_info(investments)'))
          r['name']: r['notnull'],
      };
      for (final c in [
        'growth_pct',
        'maturity_month',
        'from_salary',
        'note',
        'fund_name',
        'paused',
      ]) {
        expect(cols, contains(c));
      }
      expect(cols['invested'], 0, reason: 'amounts may be empty now');
      final row = (await db.query('investments')).single;
      expect(row['invested'], 50000);
      expect(row['current_value'], 54000);
      expect(await db.query('investment_values'), hasLength(1));
      // Running it on a healthy database changes nothing.
      await db.transaction((tx) => migrate(tx, 2, schemaVersion));
      expect((await db.query('investments')).single['invested'], 50000);
      await db.close();
    },
  );

  test(
    'upgrading from version 1 keeps investments and their history',
    () async {
      final db = await testDbFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          singleInstance: false,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      await db.transaction((tx) => migrate(tx, 0, 1));
      await db.insert('bills', {
        'name': 'Rent',
        'amount': 1500,
        'due_day': 1,
        'category': 'Rent',
        'paid_with': 'Bank',
      });
      final filled = await db.insert('investments', {
        'name': 'ULIP 1',
        'type': 'ULIP',
        'invested': 50000,
        'current_value': 54000,
        'value_updated': '2026-12-01',
      });
      final placeholder = await db.insert('investments', {
        'name': 'LIC policy',
        'type': 'Insurance (LIC)',
      });
      await db.insert('investment_values', {
        'investment_id': filled,
        'date': '2026-12-01',
        'value': 54000,
      });
      await db.transaction((tx) => migrate(tx, 1, schemaVersion));

      final inv = {for (final r in await db.query('investments')) r['id']: r};
      expect(inv[filled]!['invested'], 50000);
      expect(inv[filled]!['current_value'], 54000);
      expect(
        inv[placeholder]!['invested'],
        isNull,
        reason: 'placeholder 0 → empty',
      );
      expect(inv[placeholder]!['current_value'], isNull);
      final values = await db.query('investment_values');
      expect(
        values,
        hasLength(1),
        reason: 'value history survives the rebuild',
      );
      expect(values.single['investment_id'], filled);
      final bill = (await db.query('bills')).single;
      expect(bill['starts_month'], isNull);
      expect(bill['note'], '');
      // The rebuilt child table still cascades.
      await db.delete('investments', where: 'id = ?', whereArgs: [filled]);
      expect(await db.query('investment_values'), isEmpty);
      await db.close();
    },
  );

  test(
    'upgrading from version 3 adds the pay-in end and keeps the rest',
    () async {
      final db = await testDbFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await db.transaction((tx) => migrate(tx, 0, 3));
      final id = await db.insert('investments', {
        'name': 'ULIP 1',
        'type': 'ULIP',
        'monthly': 10000,
        'maturity_month': '2035-03',
      });
      await db.transaction((tx) => migrate(tx, 3, schemaVersion));
      final i = Investment.fromMap(
        (await db.query(
          'investments',
          where: 'id = ?',
          whereArgs: [id],
        )).single,
      );
      expect(
        (i.maturityMonth, i.payUntilMonth, i.payEnd),
        ('2035-03', null, '2035-03'),
      );
      await db.close();

      // And the new date saves and reads back.
      final saved = await repo.saveInvestment(
        Investment(
          name: 'ULIP 2',
          type: 'ULIP',
          monthly: 5000,
          payUntilMonth: '2035-03',
          maturityMonth: '2045-03',
        ),
      );
      final back = (await repo.investments()).singleWhere((x) => x.id == saved);
      expect((back.payUntilMonth, back.maturityMonth), ('2035-03', '2045-03'));
    },
  );

  group('personal starting data', () {
    test(
      'loads every part of the file, with empty values left empty',
      () async {
        expect(await personalSeedLoaded(repo), isFalse);
        final r = await loadPersonalSeed(repo, seedJson());
        expect(r.added, greaterThan(0));
        expect(await personalSeedLoaded(repo), isTrue);

        // Monthly bills that have started, plus December's one-time card bill.
        final dec = await repo.bills('2026-12');
        final axis = dec.singleWhere((b) => b.name == 'Card A bill');
        expect(axis.amount, 5000);
        expect(axis.dueDay, 30);
        expect(axis.oneTime, isTrue);
        expect(dec.map((b) => b.name), isNot(contains('Card A EMI')));
        // The SIPs restart in March 2027.
        expect(dec.map((b) => b.name), isNot(contains('SIP 1')));
        expect(dec.map((b) => b.name), contains('Car loan EMI'));

        // January: one-time bills show, the paused SIPs don't.
        final jan = (await repo.bills('2027-01')).map((b) => b.name).toList();
        for (final n in [
          'Card B bill',
          'Card C bill',
          'Card D bill (1)',
          'Card D bill (2)',
          'LIC premium',
          'Card A EMI',
          'Personal loan EMI (big)',
          'Term insurance',
          'ULIP 2',
        ]) {
          expect(jan, contains(n));
        }
        expect(jan, isNot(contains('SIP 1')));
        expect(jan, isNot(contains('Card A bill')));
        expect(
          (await repo.bills('2027-03')).map((b) => b.name),
          containsAll(['SIP 1', 'SIP 2']),
        );
        // The second LIC premium is its own one-month bill in July.
        expect(
          (await repo.bills('2027-07')).where((b) => b.name == 'LIC premium'),
          hasLength(1),
        );
        expect(
          (await repo.bills('2027-02')).where((b) => b.name == 'LIC premium'),
          isEmpty,
        );

        final loans = await repo.loans();
        expect(loans, hasLength(4));
        final car = loans.singleWhere((l) => l.name == 'Car loan');
        expect(car.principal, isNull, reason: 'null stays empty, not 0');
        expect(car.type, 'car');
        final cred = loans.singleWhere((l) => l.name.startsWith('Cred'));
        expect((cred.emisPaid, cred.totalEmis), (11, 24));

        final invs = await repo.investments();
        expect(invs, hasLength(4));
        for (final i in invs) {
          expect(i.invested, isNull);
          expect(i.currentValue, isNull);
          expect(i.amountsMissing, isTrue);
        }

        final dues = await repo.dues();
        expect(dues, hasLength(2));
        final iOwe = dues.singleWhere((d) => d.direction == 'i_owe');
        expect((iOwe.amount, iOwe.dueDate), (7000.0, '2027-01-20'));

        final shortcuts = await repo.shortcuts();
        expect(
          shortcuts.map((s) => s.label),
          containsAll(['Family money', 'Salary', 'Groceries', 'Personal']),
        );
        expect(
          shortcuts.singleWhere((s) => s.label == 'Groceries').amount,
          isNull,
        );

        // Opening balances, and no entries for future income.
        final entries = await repo.entriesForMonth('2026-12');
        final opening = entries.where((e) => e.party == 'Opening balance');
        expect(
          {for (final e in opening) e.account: e.amount},
          {'Bank': 10000.0, 'Cash': 5000.0},
        );
        expect(opening.every((e) => e.date == '2026-12-15' && e.isIn), isTrue);
        expect(entries.where((e) => e.category == 'Salary'), isEmpty);

        final note = await repo.getSetting(logNoteKey);
        expect(note, contains('"until":"2026-12-20"'));
        final reminders = await repo.getSetting(incomeRemindersKey);
        expect(reminders, contains('"hour":21'));
        expect(reminders, contains('"day":1'));
      },
    );

    test('running it again adds nothing and changes nothing', () async {
      await loadPersonalSeed(repo, seedJson());
      final before = await repo.dumpTables(excludedSettings: const {});
      final plan = await planSeed(repo, seedJson());
      expect(plan.inserts, 0);
      expect(plan.updates, 0);
      expect(plan.editedLabels, isEmpty);
      final r = await loadPersonalSeed(repo, seedJson());
      expect((r.added, r.updated, r.kept), (0, 0, 0));
      final after = await repo.dumpTables(excludedSettings: const {});
      for (final t in ['bills', 'loans', 'investments', 'dues', 'shortcuts']) {
        expect(after[t], before[t], reason: t);
      }
      expect(
        after['entries']!.length,
        before['entries']!.length,
        reason: 'opening balances are not added twice',
      );
    });

    test(
      'asks before replacing what you changed, and keeps what you filled in',
      () async {
        await loadPersonalSeed(repo, seedJson());
        final loans = await repo.loans();
        final car = loans.singleWhere((l) => l.name == 'Car loan');
        final cred = loans.singleWhere((l) => l.name.startsWith('Cred'));
        await repo.transaction((tx) async {
          // Filling in an empty value is not an edit to undo.
          await tx.update(
            'loans',
            {'principal': 900000},
            where: 'id = ?',
            whereArgs: [car.id],
          );
          // Paying an EMI in the app is.
          await tx.update(
            'loans',
            {'emis_paid': 12},
            where: 'id = ?',
            whereArgs: [cred.id],
          );
        });
        final plan = await planSeed(repo, seedJson());
        expect(plan.editedLabels, ['Cred loan (big)']);
        expect(plan.inserts, 0);

        final kept = await applySeed(repo, plan, replaceEdited: false);
        expect(kept.kept, 1);
        var now = await repo.loans();
        expect(now.singleWhere((l) => l.id == cred.id).emisPaid, 12);
        expect(now.singleWhere((l) => l.id == car.id).principal, 900000);
        // Still flagged next time, because it still differs.
        expect((await planSeed(repo, seedJson())).editedLabels, hasLength(1));

        await applySeed(
          repo,
          await planSeed(repo, seedJson()),
          replaceEdited: true,
        );
        now = await repo.loans();
        expect(now.singleWhere((l) => l.id == cred.id).emisPaid, 11);
        expect(
          now.singleWhere((l) => l.id == car.id).principal,
          900000,
          reason: 'a null in the file never wipes a filled-in value',
        );
      },
    );

    test(
      'an earlier load from the old built-in data updates in place',
      () async {
        // As loaded by the previous version: same names, no snapshot.
        await repo.transaction((tx) async {
          await tx.insert('bills', {
            'name': 'SIP 1',
            'amount': 1000,
            'due_day': 5,
            'category': 'Investments',
            'paid_with': 'Bank',
          });
          await tx.insert('settings', {'key': seedLoadedKey, 'value': '1'});
        });
        final plan = await planSeed(repo, seedJson());
        // It differs (now starts in March), so it is offered, not silently changed.
        expect(plan.editedLabels, ['SIP 1']);
        await applySeed(repo, plan, replaceEdited: true);
        final sip = (await repo.bills('2027-03'))
            .where((b) => b.name == 'SIP 1');
        expect(sip, hasLength(1));
        expect(sip.single.startsMonth, '2027-03');
      },
    );
  });

  test('custom accounts', () async {
    await repo.addAccount('Kotak bank');
    expect(await repo.accounts(), contains('Kotak bank'));
    expect(
      () => repo.addAccount('kotak BANK'),
      throwsA(isA<ValidationException>()),
    );
    await repo.removeAccount('Kotak bank');
    expect(await repo.accounts(), isNot(contains('Kotak bank')));
  });

  test('net worth snapshot once a month, skipped when empty', () async {
    await repo.snapshotNetWorth('2026-12');
    expect(await repo.netWorthHistory(), isEmpty);
    await repo.saveInvestment(
      Investment(
        name: 'FD',
        type: 'FD / RD',
        invested: 5000,
        currentValue: 5000,
      ),
    );
    await repo.snapshotNetWorth('2026-12');
    await repo.snapshotNetWorth('2026-12');
    expect((await repo.netWorthHistory()).single.saved, 5000);
  });

  test(
    'account balances and statements come from Received in / Paid from',
    () async {
      const fam = 'Family account';
      await repo.addAccount(fam);
      await repo.addEntry(
        inn(1000, 'Family', account: fam, date: '2026-11-30'),
      );
      await repo.addEntry(inn(1000, 'Family', account: fam));
      await repo.addEntry(out(15000, 'EMI', account: fam, date: '2026-12-05'));
      await repo.addEntry(out(500, 'Groceries', account: 'UPI'));
      final b = await repo.accountBalances();
      expect(b.map((a) => (a.name, a.inn, a.out)), [(fam, 2000, 15000)]);
      expect(b.single.left, -13000);
      expect((await repo.accountEntries(fam)).map((e) => e.date), [
        '2026-12-05',
        '2026-12-01',
        '2026-11-30',
      ]);
      expect(await repo.accountEntries(fam, month: '2026-11'), hasLength(1));
      expect(await repo.accountMonths(fam), ['2026-12', '2026-11']);
    },
  );
}
