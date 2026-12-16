/// Reads entries from CSV or Excel files.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';

import '../models/models.dart';
import '../utils/money.dart';

class ImportPreview {
  ImportPreview({
    required this.rows,
    required this.skipped,
    required this.sheets,
    this.future = 0,
  });
  final List<Entry> rows;
  final int skipped;
  final int sheets;

  /// Rows dated after today, left out: only money that has already come in
  /// or gone out is imported, never plans.
  final int future;

  double get totalIn =>
      rows.where((e) => e.isIn).fold(0, (s, e) => s + e.amount);
  double get totalOut =>
      rows.where((e) => !e.isIn).fold(0, (s, e) => s + e.amount);
  String? get firstDate => rows.isEmpty ? null : rows.first.date;
  String? get lastDate => rows.isEmpty ? null : rows.last.date;
}

class ImportException implements Exception {
  ImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

const List<String> importExtensions = ['csv', 'xlsx', 'xls', 'xlsm'];

/// Parses a file by extension. Throws [ImportException] with a plain message.
ImportPreview parseImportFile(String fileName, Uint8List bytes) {
  final ext = fileName.toLowerCase().split('.').last;
  final tables = <List<List<Object?>>>[];
  if (ext == 'csv' || ext == 'txt') {
    tables.add(_csvRows(bytes));
  } else if (ext == 'xlsx' || ext == 'xlsm' || ext == 'xls') {
    try {
      final book = Excel.decodeBytes(bytes);
      for (final sheet in book.tables.values) {
        tables.add([
          for (final r in sheet.rows) [for (final c in r) _cell(c?.value)],
        ]);
      }
    } catch (_) {
      throw ImportException(
        ext == 'xls'
            ? "Old .xls files can't be read here. Open it in Excel or Google Sheets, save it as .xlsx or .csv, and try again."
            : "I couldn't read that file. Save it as .xlsx or .csv and try again.",
      );
    }
  } else {
    throw ImportException('Pick a .csv, .xlsx, .xls or .xlsm file.');
  }

  final rows = <Entry>[];
  var skipped = 0, sheets = 0;
  for (final t in tables) {
    final r = parseTable(t);
    if (r != null && r.rows.isNotEmpty) {
      rows.addAll(r.rows);
      skipped += r.skipped;
      sheets++;
    }
  }
  if (rows.isEmpty) {
    throw ImportException(
      "I couldn't find a table with Date and Amount columns (or Debit and Credit) in this file. Add those column headings and try again.",
    );
  }
  final now = today();
  final future = rows.where((e) => e.date.compareTo(now) > 0).length;
  rows.removeWhere((e) => e.date.compareTo(now) > 0);
  if (rows.isEmpty) {
    throw ImportException(
      'Every row in this file is dated after today. Only money that has already come in or gone out can be imported.',
    );
  }
  rows.sort((a, b) => a.date.compareTo(b.date));
  return ImportPreview(
    rows: rows,
    skipped: skipped,
    sheets: sheets,
    future: future,
  );
}

List<List<Object?>> _csvRows(Uint8List bytes) {
  var text = utf8.decode(bytes, allowMalformed: true);
  if (text.startsWith('﻿')) text = text.substring(1);
  final firstLine = text.split('\n').first;
  final delimiter =
      ';'.allMatches(firstLine).length > ','.allMatches(firstLine).length
      ? ';'
      : ('\t'.allMatches(firstLine).length > ','.allMatches(firstLine).length
            ? '\t'
            : ',');
  final rows = Csv(fieldDelimiter: delimiter, autoDetect: false).decode(text);
  return [
    for (final r in rows) [for (final c in r) c as Object?],
  ];
}

Object? _cell(CellValue? v) => switch (v) {
  null => null,
  TextCellValue() => v.value.text ?? v.toString(),
  IntCellValue() => v.value,
  DoubleCellValue() => v.value,
  DateCellValue() => DateTime(v.year, v.month, v.day),
  DateTimeCellValue() => DateTime(v.year, v.month, v.day),
  BoolCellValue() => v.value.toString(),
  FormulaCellValue() => null,
  TimeCellValue() => null,
};

const Map<String, int> _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

String? _okYmd(int y, int m, int d) {
  if (y < 100) y += 2000;
  final dt = DateTime(y, m, d);
  return (dt.year == y && dt.month == m && dt.day == d) ? ymd(dt) : null;
}

/// Reads dd/mm/yyyy, yyyy-mm-dd, "15 Dec 2026", "Dec 15, 2026" and Excel
/// serial numbers.
String? parseImportDate(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return ymd(v);
  if (v is num) {
    if (v > 20000 && v < 80000) {
      final d = DateTime(1899, 12, 30).add(Duration(days: v.floor()));
      return ymd(DateTime(d.year, d.month, d.day));
    }
    return null;
  }
  final s = v.toString().trim();
  if (s.isEmpty) return null;
  RegExpMatch? m;
  if ((m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(s)) !=
      null) {
    return _okYmd(int.parse(m![1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  if ((m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})').firstMatch(s)) !=
      null) {
    return _okYmd(int.parse(m![3]!), int.parse(m[2]!), int.parse(m[1]!));
  }
  if ((m = RegExp(
        r'^(\d{1,2})[-\s]([a-z]{3})[a-z]*[-\s,]+(\d{2,4})',
        caseSensitive: false,
      ).firstMatch(s)) !=
      null) {
    final mo = _months[m![2]!.toLowerCase()];
    return mo == null ? null : _okYmd(int.parse(m[3]!), mo, int.parse(m[1]!));
  }
  if ((m = RegExp(
        r'^([a-z]{3})[a-z]*\s+(\d{1,2}),?\s+(\d{4})',
        caseSensitive: false,
      ).firstMatch(s)) !=
      null) {
    final mo = _months[m![1]!.toLowerCase()];
    return mo == null ? null : _okYmd(int.parse(m[3]!), mo, int.parse(m[2]!));
  }
  final n = double.tryParse(s);
  if (n != null) return parseImportDate(n);
  return null;
}

String? _kindOf(Object? v) {
  final s = (v ?? '').toString().trim().toLowerCase();
  if (s.isEmpty) return null;
  if (RegExp(r'^(in|income|credit|cr|received|receipt|deposit|money in)$')
          .hasMatch(s) ||
      s.startsWith('in')) {
    return 'in';
  }
  if (RegExp(
        r'^(out|expense|debit|dr|spent|paid|payment|withdrawal|money out)$',
      ).hasMatch(s) ||
      s.startsWith('ex') ||
      s.startsWith('out')) {
    return 'out';
  }
  return null;
}

/// Finds the header row in the first 15 rows and reads entries below it.
({List<Entry> rows, int skipped})? parseTable(List<List<Object?>> aoa) {
  for (var r = 0; r < aoa.length && r < 15; r++) {
    final h = [
      for (final x in aoa[r]) (x ?? '').toString().trim().toLowerCase(),
    ];
    int f(RegExp re) => h.indexWhere(re.hasMatch);
    final iD = f(RegExp(r'date'));
    final iA = f(RegExp(r'^amount|amount$|^amt'));
    final iDr = f(RegExp(r'debit|withdrawal'));
    final iCr = f(RegExp(r'credit|deposit'));
    if (iD < 0 || (iA < 0 && iDr < 0 && iCr < 0)) continue;
    final iT = f(
      RegExp(
        r'^(type|kind|in/out|in or out|transaction type|txn type|dr/cr|cr/dr)$',
      ),
    );
    final iC = f(RegExp(r'category'));
    final iV = f(
      RegExp(r'paid from|received in|account|mode|method|paid with|^via$'),
    );
    var iP = -1;
    for (var i = 0; i < h.length; i++) {
      if (i != iV &&
          RegExp(
            r'(^from|^to$|from/to|payee|party|paid to|description|narration|particulars|details|^name)',
          ).hasMatch(h[i])) {
        iP = i;
        break;
      }
    }
    final iN = f(RegExp(r'note|remark'));
    final rows = <Entry>[];
    var bad = 0;
    for (final row in aoa.skip(r + 1)) {
      if (row.every((x) => x == null || x.toString().trim().isEmpty)) continue;
      Object? at(int i) => (i >= 0 && i < row.length) ? row[i] : null;
      String cell(int i) {
        final v = at(i);
        if (v == null) return '';
        final s = v.toString().trim();
        return s.length > 80 ? s.substring(0, 80) : s;
      }

      final date = parseImportDate(at(iD));
      String? kind;
      double? amt;
      if (iA >= 0) {
        final a = parseAmount(at(iA));
        if (a != null) {
          kind = iT >= 0 ? _kindOf(at(iT)) : null;
          kind ??= 'out';
          amt = a.abs();
        }
      } else {
        final dr = parseAmount(at(iDr)), cr = parseAmount(at(iCr));
        if (dr != null && dr > 0) {
          kind = 'out';
          amt = dr;
        } else if (cr != null && cr > 0) {
          kind = 'in';
          amt = cr;
        }
      }
      if (date == null || amt == null || !(amt > 0) || kind == null) {
        bad++;
        continue;
      }
      rows.add(
        Entry(
          kind: kind,
          amount: (amt * 100).roundToDouble() / 100,
          category: cell(iC).isEmpty ? 'Other' : cell(iC),
          party: cell(iP),
          account: cell(iV).isEmpty ? 'Bank' : cell(iV),
          date: date,
          note: cell(iN),
        ),
      );
    }
    return (rows: rows, skipped: bad);
  }
  return null;
}
