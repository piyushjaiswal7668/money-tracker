/// CSV export and PDF month reports. Only entries go out: secrets live in
/// secure storage and are never part of any export.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';

import '../data/repository.dart';
import '../models/models.dart';
import '../utils/money.dart';
import '../utils/pdf.dart';

const List<String> exportHeader = [
  'Date',
  'Type',
  'Amount',
  'Category',
  'From/To',
  'Paid from',
  'Note',
];

/// CSV that the importer can read back.
String entriesToCsv(List<Entry> entries) {
  final rows = <List<Object?>>[
    exportHeader,
    for (final e in entries)
      [
        e.date,
        e.isIn ? 'in' : 'out',
        e.amount,
        e.category,
        e.party,
        e.account,
        e.note,
      ],
  ];
  return Csv(lineDelimiter: '\n').encode(rows);
}

Future<Uint8List> exportAllCsv(Repository repo) async => Uint8List.fromList(
  utf8.encode('﻿${entriesToCsv(await repo.allEntries())}'),
);

/// A one-page-or-more text PDF summarising [month].
Future<Uint8List> monthReportPdf(Repository repo, String month) async {
  final totals = await repo.monthTotals(month);
  final outCats = await repo.sumByCategory(month, 'out');
  final inCats = await repo.sumByCategory(month, 'in');
  final accounts = await repo.sumByAccount(month);
  final entries = await repo.entriesForMonth(month);
  final lines = <PdfLine>[
    PdfLine('Money Tracker - ${fmtMonth(month)}', size: 20, bold: true, gap: 6),
    PdfLine('Generated ${fmtDate(today())}', size: 10, grey: true, gap: 16),
    PdfLine('Money in', right: inr(totals.inn), bold: true),
    PdfLine('Money out', right: inr(totals.out), bold: true),
    PdfLine(
      'Left this month',
      right: inr(totals.inn - totals.out),
      bold: true,
      gap: 16,
    ),
    if (outCats.isNotEmpty)
      const PdfLine('Where the money went', size: 13, bold: true, gap: 6),
    for (final c in outCats) PdfLine('  ${c.key}', right: inr(c.value)),
    if (outCats.isNotEmpty) const PdfLine('', gap: 8),
    if (inCats.isNotEmpty)
      const PdfLine('Where it came from', size: 13, bold: true, gap: 6),
    for (final c in inCats) PdfLine('  ${c.key}', right: inr(c.value)),
    if (inCats.isNotEmpty) const PdfLine('', gap: 8),
    if (accounts.isNotEmpty)
      const PdfLine('Paid from', size: 13, bold: true, gap: 6),
    for (final a in accounts) PdfLine('  ${a.key}', right: inr(a.value)),
    if (accounts.isNotEmpty) const PdfLine('', gap: 8),
    if (entries.isNotEmpty)
      const PdfLine('All entries', size: 13, bold: true, gap: 6),
    for (final e in entries.reversed)
      PdfLine(
        '  ${fmtDay(e.date)}  ${e.category}${e.party.isNotEmpty ? ' - ${e.party}' : ''}',
        size: 10,
        right: '${e.isIn ? '+' : '-'}${inr(e.amount)}',
        gap: 3,
      ),
  ];
  return buildPdf(lines);
}
