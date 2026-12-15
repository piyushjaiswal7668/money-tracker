/// The owner's personal starting data, read from `assets/seed/my_data.json`.
/// A fresh install starts empty; this is loaded only from Settings →
/// "Import my starting data". Running it again updates instead of
/// duplicating, and asks before replacing anything changed in the app.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:sqflite/sqflite.dart';

import 'data/repository.dart';
import 'utils/money.dart';

const String seedAsset = 'assets/seed/my_data.json';
const String seedLoadedKey = 'seed_loaded';

/// What the last import wrote for each item, to tell user edits apart.
const String seedSnapshotKey = 'seed_snapshot';

/// Shown on the Log tab: {"until": "YYYY-MM-DD", "items": [{what, amount, by}]}.
const String logNoteKey = 'log_note';

/// Repeating reminders to log income: [{title, body, hour, daily | day}].
const String incomeRemindersKey = 'income_reminders';

Future<bool> personalSeedLoaded(Repository repo) async =>
    (await repo.getSetting(seedLoadedKey)) == '1';

/// The bundled file, or null when this build has none (it's kept out of git).
Future<String?> loadSeedJson() async {
  try {
    return await rootBundle.loadString(seedAsset);
  } catch (_) {
    return null;
  }
}

/// One row the starting data wants in a table.
class SeedItem {
  SeedItem({
    required this.table,
    required this.key,
    required this.label,
    required this.values,
    required this.match,
    this.fillable = const {},
    this.insertOnly = const {},
  });

  final String table;

  /// Stable id across runs, e.g. "bills|LIC premium|2027-01".
  final String key;

  /// What the user sees in the confirmation ("Car loan").
  final String label;

  /// Columns the starting data controls.
  final Map<String, Object?> values;

  /// Finds the existing row: a WHERE clause and its arguments.
  final (String, List<Object?>) match;

  /// Columns the user fills in. A null here means "leave it for the user":
  /// it is written as empty on insert and never overwrites a value later.
  final Set<String> fillable;

  /// Columns written only when the row is first added (e.g. settled, order).
  final Map<String, Object?> insertOnly;

  /// The columns compared and written on update.
  Map<String, Object?> get compared => {
    for (final e in values.entries)
      if (!(fillable.contains(e.key) && e.value == null)) e.key: e.value,
  };
}

enum SeedAction { insert, update, unchanged, edited }

class SeedStep {
  SeedStep(this.item, this.action, this.existingId);
  final SeedItem item;
  final SeedAction action;
  final int? existingId;
}

class SeedPlan {
  SeedPlan({
    required this.steps,
    required this.logNote,
    required this.reminders,
    required this.skipped,
  });

  final List<SeedStep> steps;
  final String? logNote;
  final List<Map<String, Object?>> reminders;

  /// Parts of the file the app has no place for (e.g. monthly budgets).
  final List<String> skipped;

  Iterable<SeedStep> _of(SeedAction a) => steps.where((s) => s.action == a);
  int get inserts => _of(SeedAction.insert).length;
  int get updates => _of(SeedAction.update).length;
  List<String> get editedLabels => [
    for (final s in _of(SeedAction.edited)) s.item.label,
  ];
}

class SeedResult {
  SeedResult({required this.added, required this.updated, required this.kept});
  final int added;
  final int updated;
  final int kept;
}

// ───────────────────────────── parsing ─────────────────────────────

double? _num(Object? v) => v == null ? null : (v as num).toDouble();
int? _int(Object? v) => v == null ? null : (v as num).toInt();
String _str(Object? v) => v == null ? '' : v.toString();
String? _strN(Object? v) => v?.toString();

List<Map<String, Object?>> _list(Map<String, Object?> j, String k) => [
  for (final e in (j[k] as List<Object?>? ?? const []))
    e! as Map<String, Object?>,
];

/// Turns the JSON file into the rows it describes. Pure, so tests can use it.
({
  List<SeedItem> items,
  String? logNote,
  List<Map<String, Object?>> reminders,
  List<String> skipped,
})
parseSeed(String source) {
  final j = jsonDecode(source) as Map<String, Object?>;
  final items = <SeedItem>[];

  for (final b in _list(j, 'bills_monthly')) {
    final name = _str(b['name']);
    items.add(
      SeedItem(
        table: 'bills',
        key: 'bills|$name',
        label: name,
        values: {
          'name': name,
          'amount': _num(b['amount']),
          'due_day': _int(b['due_day']),
          'category': _str(b['category']),
          'paid_with': _str(b['paid_with']),
          'starts_month': _strN(b['starts_month']),
          'ends_month': _strN(b['ends_month']),
          'note': _str(b['note']),
        },
        // A monthly bill: same name, and not a one-month bill.
        match: (
          'name = ? AND (starts_month IS NULL OR ends_month IS NULL OR starts_month <> ends_month)',
          [name],
        ),
      ),
    );
  }

  for (final b in _list(j, 'bills_one_time')) {
    final name = _str(b['name']);
    final due = parseYmd(_str(b['due_date']));
    if (due == null) throw FormatException('Bad due_date for $name');
    final month = ym(due);
    items.add(
      SeedItem(
        table: 'bills',
        key: 'bills|$name|$month',
        label: '$name (${fmtMonth(month)})',
        values: {
          'name': name,
          'amount': _num(b['amount']),
          'due_day': due.day,
          'category': _str(b['category']),
          'paid_with': _str(b['paid_with']),
          'starts_month': month,
          'ends_month': month,
          'note': _str(b['note']),
        },
        match: (
          'name = ? AND starts_month = ? AND ends_month = ?',
          [name, month, month],
        ),
      ),
    );
  }

  for (final l in _list(j, 'loans')) {
    final name = _str(l['name']);
    items.add(
      SeedItem(
        table: 'loans',
        key: 'loans|$name',
        label: name,
        values: {
          'name': name,
          'type': _str(l['type']),
          'principal': _num(l['principal']),
          'emi': _num(l['emi']),
          'total_emis': _int(l['total_emis']),
          'emis_paid': _int(l['emis_paid']) ?? 0,
          'first_emi_month': _strN(l['first_emi_month']),
          'emi_day': _int(l['emi_day']),
          'note': _str(l['note']),
        },
        fillable: const {'principal'},
        match: ('name = ?', [name]),
      ),
    );
  }

  for (final i in _list(j, 'investments')) {
    final name = _str(i['name']);
    items.add(
      SeedItem(
        table: 'investments',
        key: 'investments|$name',
        label: name,
        values: {
          'name': name,
          'type': _str(i['type']),
          'monthly': _num(i['monthly']),
          'invested': _num(i['invested']),
          'current_value': _num(i['current_value']),
        },
        fillable: const {'monthly', 'invested', 'current_value'},
        match: ('name = ?', [name]),
      ),
    );
  }

  for (final d in _list(j, 'dues')) {
    final person = _str(d['person']);
    final amount = _num(d['amount']);
    items.add(
      SeedItem(
        table: 'dues',
        key: 'dues|$person|$amount',
        label: person,
        values: {
          'person': person,
          'direction': _str(d['direction']),
          'amount': amount,
          'due_date': _strN(d['due_date']),
          'note': _str(d['note']),
        },
        insertOnly: {'settled': _num(d['settled']) ?? 0},
        match: ('person = ? AND amount = ?', [person, amount]),
      ),
    );
  }

  final shortcuts = _list(j, 'shortcuts');
  // Income must have a shortcut to log it in one tap.
  for (final inc in _list(j, 'income')) {
    final name = _str(inc['name']);
    if (shortcuts.any((s) => s['label'] == name)) continue;
    shortcuts.add({
      'label': name,
      'kind': 'in',
      'category': inc['category'],
      'amount': inc['amount'],
      'party': inc['from'],
      'account': inc['account'],
    });
  }
  for (final (n, s) in shortcuts.indexed) {
    final label = _str(s['label']);
    items.add(
      SeedItem(
        table: 'shortcuts',
        key: 'shortcuts|$label',
        label: '$label shortcut',
        values: {
          'label': label,
          'kind': _str(s['kind']),
          'category': _str(s['category']),
          'amount': _num(s['amount']),
          'party': _str(s['party']),
          'account': _str(s['account']),
        },
        fillable: const {'amount'},
        insertOnly: {'sort_order': n},
        match: ('label = ?', [label]),
      ),
    );
  }

  String? logNote;
  final bal = j['balances_on_2026_12_15'] as Map<String, Object?>?;
  if (bal != null) {
    const date = '2026-12-15';
    for (final (account, amount) in [
      ('Bank', _num(bal['bank'])),
      ('Cash', _num(bal['cash'])),
    ]) {
      if (amount == null || amount <= 0) continue;
      items.add(
        SeedItem(
          table: 'entries',
          key: 'entries|Opening balance|$account|$date',
          label: 'Opening balance ($account)',
          values: {
            'kind': 'in',
            'amount': amount,
            'category': 'Other',
            'party': 'Opening balance',
            'account': account,
            'date': date,
          },
          insertOnly: {
            'note': '',
            'created_at': DateTime.now().millisecondsSinceEpoch,
          },
          match: (
            'party = ? AND account = ? AND date = ? AND import_id IS NULL',
            ['Opening balance', account, date],
          ),
        ),
      );
    }
    final soon = [
      for (final e in (bal['expected_soon'] as List<Object?>? ?? const []))
        e! as Map<String, Object?>,
    ];
    if (soon.isNotEmpty) {
      // Shown until the day after the last expected date.
      final last = soon
          .map((e) => _str(e['by']))
          .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
      final until = parseYmd(last)!.add(const Duration(days: 1));
      logNote = jsonEncode({
        'until': ymd(until),
        'items': [
          for (final e in soon)
            {'what': e['what'], 'amount': e['amount'], 'by': e['by']},
        ],
      });
    }
  }

  final reminders = <Map<String, Object?>>[];
  for (final inc in _list(j, 'income')) {
    final name = _str(inc['name']);
    final amount = _num(inc['amount']);
    final body = [
      if (amount != null) inr(amount),
      if (inc['from'] != null) 'from ${inc['from']}',
    ].join(' ');
    if (inc['frequency'] == 'daily') {
      reminders.add({
        'title': 'Log $name',
        'body': 'Did $body come in today? Tap the shortcut on the Log tab.',
        'daily': true,
        'hour': 21,
      });
    } else if (inc['day'] != null) {
      reminders.add({
        'title': 'Log your ${name.toLowerCase()}',
        'body': '$body is due today. Tap the shortcut on the Log tab.',
        'day': _int(inc['day']),
        'hour': 9,
      });
    }
  }

  final skipped = <String>[
    if (_list(j, 'monthly_budget').isNotEmpty) 'monthly budgets',
  ];

  return (
    items: items,
    logNote: logNote,
    reminders: reminders,
    skipped: skipped,
  );
}

// ───────────────────────────── planning ─────────────────────────────

bool _same(Object? a, Object? b) {
  if (a is num && b is num) return (a - b).abs() < 0.005;
  if ((a == null || a == '') && (b == null || b == '')) return true;
  return a == b;
}

bool _sameRow(Map<String, Object?> want, Map<String, Object?> have) =>
    want.entries.every((e) => _same(e.value, have[e.key]));

Future<Map<String, Map<String, Object?>>> _snapshot(Repository repo) async {
  final s = await repo.getSetting(seedSnapshotKey);
  if (s == null || s.isEmpty) return {};
  return {
    for (final e in (jsonDecode(s) as Map<String, Object?>).entries)
      e.key: (e.value! as Map<String, Object?>),
  };
}

/// Works out what an import would do, without changing anything.
Future<SeedPlan> planSeed(Repository repo, String source) async {
  final p = parseSeed(source);
  final snap = await _snapshot(repo);
  final steps = <SeedStep>[];
  await repo.transaction((tx) async {
    for (final item in p.items) {
      final (where, args) = item.match;
      final rows = await tx.query(
        item.table,
        where: where,
        whereArgs: args,
        orderBy: 'id',
        limit: 1,
      );
      if (rows.isEmpty) {
        steps.add(SeedStep(item, SeedAction.insert, null));
        continue;
      }
      final have = rows.first;
      final id = have['id'] as int;
      final want = item.compared;
      if (_sameRow(want, have)) {
        steps.add(SeedStep(item, SeedAction.unchanged, id));
        continue;
      }
      final last = snap[item.key];
      // Untouched since the last import: safe to update. With no record of
      // the last import, any difference may be the user's own change.
      final untouched =
          last != null &&
          want.keys.every(
            (k) => _same(last[k], have[k]) || !last.containsKey(k),
          );
      steps.add(
        SeedStep(item, untouched ? SeedAction.update : SeedAction.edited, id),
      );
    }
  });
  return SeedPlan(
    steps: steps,
    logNote: p.logNote,
    reminders: p.reminders,
    skipped: p.skipped,
  );
}

/// Applies [plan] in one transaction. Rows the user changed are replaced
/// only when [replaceEdited] is true.
Future<SeedResult> applySeed(
  Repository repo,
  SeedPlan plan, {
  required bool replaceEdited,
}) async {
  final snap = await _snapshot(repo);
  var added = 0, updated = 0, kept = 0;
  await repo.transaction((tx) async {
    for (final s in plan.steps) {
      final item = s.item;
      switch (s.action) {
        case SeedAction.insert:
          await tx.insert(item.table, {...item.values, ...item.insertOnly});
          added++;
        case SeedAction.update:
          await _update(tx, item, s.existingId!);
          updated++;
        case SeedAction.edited:
          if (!replaceEdited) {
            kept++;
            continue; // keep the old snapshot so it still counts as edited
          }
          await _update(tx, item, s.existingId!);
          updated++;
        case SeedAction.unchanged:
          break;
      }
      snap[item.key] = item.compared;
    }
    await _put(tx, seedSnapshotKey, jsonEncode(snap));
    await _put(tx, seedLoadedKey, '1');
    if (plan.logNote != null) await _put(tx, logNoteKey, plan.logNote!);
    if (plan.reminders.isNotEmpty) {
      await _put(tx, incomeRemindersKey, jsonEncode(plan.reminders));
    }
  });
  repo.changed();
  return SeedResult(added: added, updated: updated, kept: kept);
}

Future<void> _update(DatabaseExecutor tx, SeedItem item, int id) =>
    tx.update(item.table, item.compared, where: 'id = ?', whereArgs: [id]);

Future<void> _put(DatabaseExecutor tx, String key, String value) => tx.insert(
  'settings',
  {'key': key, 'value': value},
  conflictAlgorithm: ConflictAlgorithm.replace,
);

/// Plans and applies in one go, without asking (used by tests).
Future<SeedResult> loadPersonalSeed(
  Repository repo,
  String source, {
  bool replaceEdited = false,
}) async =>
    applySeed(repo, await planSeed(repo, source), replaceEdited: replaceEdited);
