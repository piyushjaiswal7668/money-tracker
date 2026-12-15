/// Reads an EPFO member passbook from on-device text recognition (a
/// screenshot, or a PDF page drawn as an image). Pure Dart, no network.
///
/// It works on positioned text: every recognised line with its box. Table
/// rows are found by their wage month ("Feb-2026") and the amounts are put in
/// the Employee / Employer / Pension columns by where they sit under the
/// column headings. Only amounts and dates are kept; names, UAN and member
/// IDs on the passbook are ignored.
library;

import 'dart:math' as math;

import '../utils/money.dart';

/// One piece of recognised text with its box, in image pixels.
class OcrLine {
  OcrLine(
    this.text, {
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.page = 0,
  });

  final String text;
  final double left, top, right, bottom;
  final int page;

  double get cy => (top + bottom) / 2;
  double get height => bottom - top;

  factory OcrLine.fromJson(Map<String, Object?> j) => OcrLine(
    j['text']! as String,
    left: (j['left']! as num).toDouble(),
    top: (j['top']! as num).toDouble(),
    right: (j['right']! as num).toDouble(),
    bottom: (j['bottom']! as num).toDouble(),
    page: (j['page'] as num?)?.toInt() ?? 0,
  );

  /// Splits a line into words, estimating each word's box from its position
  /// in the text (used when the recogniser gives whole lines only).
  List<OcrLine> words() {
    final parts = RegExp(r'\S+').allMatches(text).toList();
    if (parts.length <= 1) return [this];
    final w = right - left;
    final n = text.length;
    return [
      for (final m in parts)
        OcrLine(
          m.group(0)!,
          left: left + w * m.start / n,
          right: left + w * m.end / n,
          top: top,
          bottom: bottom,
          page: page,
        ),
    ];
  }
}

enum EpfCreditKind { contribution, transferIn, interest, withdrawal }

class EpfCredit {
  EpfCredit({
    required this.wageMonth,
    required this.date,
    required this.kind,
    required this.employee,
    required this.employer,
    required this.pension,
  });

  /// YYYY-MM, as printed in the Wage Month column.
  final String? wageMonth;

  /// YYYY-MM-DD the money reached the account.
  final String date;
  final EpfCreditKind kind;
  final double employee, employer, pension;

  /// What goes into the EPF balance you can withdraw (not the pension).
  double get epf => employee + employer;

  String get _key => '$date|${kind.name}|$employee|$employer|$pension';
}

/// The three balance columns.
typedef EpfBalances = ({double employee, double employer, double pension});

/// What one passbook (one financial year) says.
class EpfPassbook {
  EpfPassbook({
    required this.fyStart,
    required this.opening,
    required this.closing,
    required this.credits,
    required this.birthDate,
  });

  /// 2026 for "Financial Year - 2026-2027".
  final int? fyStart;
  final EpfBalances? opening;
  final EpfBalances? closing;
  final List<EpfCredit> credits;

  /// YYYY-MM-DD, only used to suggest when EPF matures (age 58). Not stored.
  final String? birthDate;

  bool get isEmpty => credits.isEmpty && closing == null && opening == null;
}

/// Everything read from one or more passbooks, ready to save.
class EpfSummary {
  EpfSummary({
    required this.balance,
    required this.invested,
    required this.pension,
    required this.monthly,
    required this.credits,
    required this.maturityMonth,
    required this.lastCredit,
    required this.years,
    this.opening = 0,
  });

  /// EPF (employee + employer) at the start of the earliest year read.
  final double opening;

  /// EPF you can withdraw: employee + employer balance (with interest).
  final double balance;

  /// Opening balance plus contributions and transfers, without interest.
  final double invested;

  /// The pension (EPS) balance. Paid as a pension, so not counted as savings.
  final double pension;

  /// Employee + employer share of the latest monthly contribution.
  final double? monthly;

  /// Every credit, oldest first, duplicates across files removed.
  final List<EpfCredit> credits;

  /// YYYY-MM when you turn 58, if the passbook showed a birth date.
  final String? maturityMonth;
  final String? lastCredit;

  /// Financial years read, e.g. [2025, 2026].
  final List<int> years;

  double get interest => balance - invested;

  /// EPF balance after each credit, for the value history.
  List<({String date, double value})> history([double? startBalance]) {
    var v = startBalance ?? opening;
    final out = <({String date, double value})>[];
    for (final c in credits) {
      v += c.kind == EpfCreditKind.withdrawal ? -c.epf : c.epf;
      if (out.isNotEmpty && out.last.date == c.date) out.removeLast();
      out.add((date: c.date, value: v));
    }
    return out;
  }
}

class EpfReadError implements Exception {
  EpfReadError(this.message);
  final String message;
  @override
  String toString() => message;
}

// ───────────────────────────── reading ─────────────────────────────

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

final _wageMonth = RegExp(r'^([A-Za-z]{3})-(\d{4})$');
final _date = RegExp(r'^(\d{2})[-/](\d{2})[-/](\d{4})$');
final _amount = RegExp(r'^[\dOo]{1,3}([,.][\dOo]{2,3})*$|^[\dOo]+$');

/// Reads an amount the way the passbook prints it ("20,199", "0"), allowing
/// for common recognition slips ("1.800", "1,8OO").
double? epfAmount(String s) {
  var t = s.trim().replaceAll(RegExp(r'[|]'), '');
  if (!_amount.hasMatch(t)) return null;
  t = t.replaceAll(RegExp('[Oo]'), '0').replaceAll(RegExp('[,.]'), '');
  return double.tryParse(t);
}

String? _ymdOf(String s) {
  final m = _date.firstMatch(s.trim());
  if (m == null) return null;
  final d = '${m[3]}-${m[2]}-${m[1]}';
  return isValidYmd(d) ? d : null;
}

String? _wageMonthOf(String s) {
  final m = _wageMonth.firstMatch(s.trim());
  final mo = m == null ? null : _months[m[1]!.toLowerCase()];
  return mo == null ? null : '${m![2]}-${mo.toString().padLeft(2, '0')}';
}

/// Undoes what phone text recognition does to table rows: column rules read
/// as "|" or "\\", and a wage month run into the date ("Mar-202601-04-2026").
String _clean(String s) => s
    .replaceAll(RegExp(r'[|\\]'), ' ')
    .replaceAllMapped(
      RegExp(r'([A-Za-z]{3}-\d{4})(?=\d{2}[-/]\d{2}[-/]\d{4})'),
      (m) => '${m[1]} ',
    );

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  return s[s.length ~/ 2];
}

/// Reads one passbook page set. Throws [EpfReadError] if it doesn't look
/// like an EPFO passbook.
EpfPassbook readEpfPassbook(List<OcrLine> lines) {
  final all = [
    for (final l in lines)
      if (_clean(l.text).trim().isNotEmpty)
        OcrLine(
          _clean(l.text),
          left: l.left,
          top: l.top,
          right: l.right,
          bottom: l.bottom,
          page: l.page,
        ),
  ];
  final text = all.map((l) => l.text).join('\n');
  if (!RegExp(r'passbook|provident|EPF', caseSensitive: false).hasMatch(text)) {
    throw EpfReadError(
      "This doesn't look like an EPFO passbook. Download it from the EPFO "
      'member passbook site and try again.',
    );
  }

  final fy = RegExp(
    r'Financial\s*Year\s*-?\s*(\d{4})\s*-\s*(\d{4})',
    caseSensitive: false,
  ).firstMatch(text);

  final words = [for (final l in all) ...l.words()];
  final lineH = _median([for (final l in all) l.height]);
  final tol = math.max(lineH * 0.75, 4.0);

  bool sameRow(OcrLine a, OcrLine b) =>
      a.page == b.page && (a.cy - b.cy).abs() <= tol;

  // Column positions from the headings (amounts are right-aligned under them).
  double? colRight(String name) {
    final hs = all.where(
      (l) => RegExp('^\\W*$name\\W*\$', caseSensitive: false).hasMatch(l.text),
    );
    return hs.isEmpty ? null : _median([for (final h in hs) h.right]);
  }

  final cols = [
    colRight('Employee'),
    colRight('Employer'),
    colRight('Pension'),
  ];
  final haveCols = cols.every((c) => c != null);

  /// The three balance-column amounts on the same row as [anchor].
  EpfBalances? amountsBeside(OcrLine anchor) {
    final nums = <(OcrLine, double)>[
      for (final w in words)
        if (sameRow(w, anchor) && w.left > anchor.right)
          if (epfAmount(w.text) case final v?) (w, v),
    ]..sort((a, b) => a.$1.left.compareTo(b.$1.left));
    if (nums.isEmpty) return null;
    final got = <double?>[null, null, null];
    if (haveCols) {
      final width = (cols[2]! - cols[0]!).abs() / 2;
      for (final (w, v) in nums) {
        // Nearest column by right edge; anything well left is wages.
        var best = -1;
        var dist = double.infinity;
        for (var i = 0; i < 3; i++) {
          final d = (w.right - cols[i]!).abs();
          if (d < dist) (best, dist) = (i, d);
        }
        if (dist <= width * 0.6) got[best] = v;
      }
    } else {
      // No headings in view: the last three amounts are the three columns.
      final tail = nums.length >= 3 ? nums.sublist(nums.length - 3) : nums;
      for (var i = 0; i < tail.length; i++) {
        got[3 - tail.length + i] = tail[i].$2;
      }
    }
    if (got.every((v) => v == null)) return null;
    return (employee: got[0] ?? 0, employer: got[1] ?? 0, pension: got[2] ?? 0);
  }

  EpfBalances? labelled(RegExp label) {
    final l = all.where((l) => label.hasMatch(l.text)).firstOrNull;
    return l == null ? null : amountsBeside(l);
  }

  final opening = labelled(RegExp(r'^\s*OB\b', caseSensitive: false));
  final closing = labelled(RegExp(r'Closing\s*Balance', caseSensitive: false));

  // Credit rows, anchored on their wage month.
  final anchors =
      <(OcrLine, String)>[
        for (final w in words)
          if (_wageMonthOf(w.text) case final m?) (w, m),
      ]..sort((a, b) {
        final p = a.$1.page.compareTo(b.$1.page);
        return p != 0 ? p : a.$1.cy.compareTo(b.$1.cy);
      });
  final totalsY = {
    for (final l in all)
      if (RegExp(r'^\s*Total\b', caseSensitive: false).hasMatch(l.text))
        l.page: l.cy,
  };

  final credits = <EpfCredit>[];
  for (var i = 0; i < anchors.length; i++) {
    final (a, wageMonth) = anchors[i];
    final rowWords = words.where((w) => sameRow(w, a)).toList();
    final date = rowWords
        .map((w) => _ymdOf(w.text))
        .whereType<String>()
        .firstOrNull;
    if (date == null) continue;
    final type = rowWords
        .map((w) => w.text.toUpperCase())
        .firstWhere(
          (t) => t.startsWith('CR') || t.startsWith('DR'),
          orElse: () => 'CR',
        );
    final amounts = amountsBeside(a);
    if (amounts == null) continue;

    // Particulars: the text nearer this row than its neighbours.
    final prevY = i > 0 && anchors[i - 1].$1.page == a.page
        ? anchors[i - 1].$1.cy
        : double.negativeInfinity;
    final nextY = i + 1 < anchors.length && anchors[i + 1].$1.page == a.page
        ? anchors[i + 1].$1.cy
        : (totalsY[a.page] ?? double.infinity);
    final lo = prevY.isFinite ? (prevY + a.cy) / 2 : a.cy - tol * 3;
    final hi = nextY.isFinite ? (nextY + a.cy) / 2 : a.cy + tol * 3;
    final particulars = all
        .where((l) => l.page == a.page && l.cy > lo && l.cy <= hi)
        .map((l) => l.text.toUpperCase())
        .join(' ');

    final kind =
        type.startsWith('DR') ||
            particulars.contains('WITHDRAW') ||
            particulars.contains('ADVANCE')
        ? EpfCreditKind.withdrawal
        : particulars.contains('INTEREST')
        ? EpfCreditKind.interest
        : particulars.contains('TRANSFER')
        ? EpfCreditKind.transferIn
        : EpfCreditKind.contribution;

    credits.add(
      EpfCredit(
        wageMonth: wageMonth,
        date: date,
        kind: kind,
        employee: amounts.employee,
        employer: amounts.employer,
        pension: amounts.pension,
      ),
    );
  }

  final dobLabel = all
      .where(
        (l) =>
            RegExp(r'Date\s*of\s*Birth', caseSensitive: false).hasMatch(l.text),
      )
      .firstOrNull;
  String? birth;
  if (dobLabel != null) {
    birth = words
        .where((w) => sameRow(w, dobLabel) && w.left >= dobLabel.left)
        .map((w) => _ymdOf(w.text))
        .whereType<String>()
        .firstOrNull;
  }

  final book = EpfPassbook(
    fyStart: fy == null ? null : int.parse(fy[1]!),
    opening: opening,
    closing: closing,
    credits: credits,
    birthDate: birth,
  );
  if (book.isEmpty) {
    throw EpfReadError(
      "I couldn't find the balances or credits on this page. Try the PDF, or "
      'a sharper screenshot that shows the whole table.',
    );
  }
  return book;
}

/// Combines passbooks for one or more financial years into one summary.
EpfSummary summariseEpf(List<EpfPassbook> books) {
  if (books.isEmpty) throw EpfReadError('Nothing to read.');
  final sorted = [...books]
    ..sort((a, b) => (a.fyStart ?? 0).compareTo(b.fyStart ?? 0));
  final seen = <String>{};
  final credits = <EpfCredit>[
    for (final b in sorted)
      for (final c in b.credits)
        if (seen.add(c._key)) c,
  ]..sort((a, b) => a.date.compareTo(b.date));

  final first = sorted.first;
  final ob = first.opening;
  final start = ob == null ? 0.0 : ob.employee + ob.employer;
  final latest = sorted.lastWhere(
    (b) => b.closing != null,
    orElse: () => sorted.last,
  );

  double sumOf(Iterable<EpfCreditKind> kinds) => credits
      .where((c) => kinds.contains(c.kind))
      .fold(0.0, (s, c) => s + c.epf);
  final paidIn = sumOf([EpfCreditKind.contribution, EpfCreditKind.transferIn]);
  final interest = sumOf([EpfCreditKind.interest]);
  final out = sumOf([EpfCreditKind.withdrawal]);

  final close = latest.closing;
  final balance = close != null
      ? close.employee + close.employer
      : start + paidIn + interest - out;
  final contributions = credits
      .where((c) => c.kind == EpfCreditKind.contribution)
      .toList();
  final pension =
      close?.pension ??
      (first.opening?.pension ?? 0) +
          credits.fold<double>(0, (s, c) => s + c.pension);

  String? maturity;
  final birth = sorted.map((b) => b.birthDate).whereType<String>().firstOrNull;
  final d = parseYmd(birth);
  if (d != null) maturity = ym(DateTime(d.year + 58, d.month));

  return EpfSummary(
    balance: balance,
    invested: start + paidIn - out,
    pension: pension,
    monthly: contributions.isEmpty ? null : contributions.last.epf,
    credits: credits,
    maturityMonth: maturity,
    lastCredit: credits.isEmpty ? null : credits.last.date,
    years: [
      for (final b in sorted)
        if (b.fyStart != null) b.fyStart!,
    ],
    opening: start,
  );
}
