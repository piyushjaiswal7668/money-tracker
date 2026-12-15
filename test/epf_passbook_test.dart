import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/services/epf_passbook.dart';

/// Text recognised from two real passbook pages (personal details replaced).
List<OcrLine> fixture(String fy) => [
  for (final j in jsonDecode(
    File('test/fixtures/epf_passbook_fy$fy.json').readAsStringSync(),
  ) as List<Object?>)
    OcrLine.fromJson(j! as Map<String, Object?>),
];

void main() {
  test('reads a one-credit year', () {
    final b = readEpfPassbook(fixture('2025'));
    expect(b.fyStart, 2025);
    expect(b.credits, hasLength(1));
    final c = b.credits.single;
    expect(c.date, '2026-03-01');
    expect(c.wageMonth, '2026-02');
    expect(c.kind, EpfCreditKind.contribution);
    expect((c.employee, c.employer, c.pension), (1800.0, 550.0, 1250.0));
    expect(b.closing, (employee: 1800.0, employer: 550.0, pension: 1250.0));
    expect(b.birthDate, '1995-06-15');
  });

  test('reads contributions, a transfer and transferred interest', () {
    final b = readEpfPassbook(fixture('2026'));
    expect(b.fyStart, 2026);
    expect(b.opening, (employee: 1800.0, employer: 550.0, pension: 1250.0));
    expect(b.closing, (employee: 39632.0, employer: 12111.0, pension: 23726.0));
    final kinds = b.credits.map((c) => c.kind).toList();
    expect(kinds.where((k) => k == EpfCreditKind.contribution), hasLength(8));
    final transfer = b.credits.singleWhere(
      (c) => c.kind == EpfCreditKind.transferIn,
    );
    expect(
      (transfer.employee, transfer.employer, transfer.pension),
      (20199.0, 6172.0, 10810.0),
    );
    final interest = b.credits.singleWhere(
      (c) => c.kind == EpfCreditKind.interest,
    );
    expect((interest.employee, interest.employer), (833.0, 255.0));
    // The contributions add up to the printed yearly total.
    final total = b.credits
        .where((c) => c.kind == EpfCreditKind.contribution)
        .fold<double>(0, (s, c) => s + c.employee);
    expect(total, 16800);
    final sep = b.credits.singleWhere(
      (c) => c.wageMonth == '2026-09' && c.kind == EpfCreditKind.contribution,
    );
    expect(
      (sep.date, sep.employee, sep.employer),
      ('2026-10-15', 3000.0, 917.0),
    );
  });

  test('two years combine into one balance without double counting', () {
    final s = summariseEpf([
      readEpfPassbook(fixture('2026')),
      readEpfPassbook(fixture('2025')),
      readEpfPassbook(fixture('2026')), // picked twice by mistake
    ]);
    expect(s.years, [2025, 2026, 2026]);
    expect(s.credits, hasLength(11));
    expect(s.balance, 39632 + 12111);
    // 2,350 (FY25) + 21,934 contributions + 26,371 transferred principal.
    expect(s.invested, 2350 + 21934 + 26371);
    expect(s.interest, 833 + 255);
    expect(s.pension, 23726);
    expect(s.monthly, 3917);
    expect(s.lastCredit, '2026-11-07');
    expect(s.maturityMonth, '2053-06', reason: 'age 58');
    expect(s.history(), s.history(s.opening));
    final h = s.history(0);
    expect(h.last.value, s.balance);
    expect(h.first, (date: '2026-03-01', value: 2350.0));
  });

  test('amounts survive common recognition slips', () {
    expect(epfAmount('20,199'), 20199);
    expect(epfAmount('1.800'), 1800);
    expect(epfAmount('1,8OO'), 1800);
    expect(epfAmount('0'), 0);
    expect(epfAmount('202603'), 202603);
    expect(epfAmount('Feb-2026'), isNull);
    expect(epfAmount('CR'), isNull);
  });

  test('a page that is not a passbook gives a plain message', () {
    expect(
      () => readEpfPassbook([
        OcrLine('Zerodha holdings', left: 0, top: 0, right: 100, bottom: 20),
      ]),
      throwsA(isA<EpfReadError>()),
    );
  });

  test('a cropped screenshot without column headings still reads', () {
    final lines = fixture('2026')
        .where((l) => !RegExp('Employee|Employer|Pension').hasMatch(l.text))
        .toList();
    final b = readEpfPassbook(lines);
    expect(b.closing, (employee: 39632.0, employer: 12111.0, pension: 23726.0));
    expect(
      b.credits.where((c) => c.kind == EpfCreditKind.contribution),
      hasLength(8),
    );
  });

  test('reads the way phone text recognition splits rows', () {
    // On the phone the wage month runs into the date ("Mar-202601-04-2026"),
    // column rules come out as "|" or "\\", and they stick to numbers.
    final lines = <OcrLine>[];
    final src = fixture('2026');
    for (final l in src) {
      final t = l.text;
      final isDate = RegExp(r'^\d{2}-\d{2}-\d{4}$').hasMatch(t);
      final month = RegExp(r'^[A-Z][a-z]{2}-\d{4}$').hasMatch(t);
      if (isDate && src.any((o) => _beside(o, l))) {
        continue; // merged into its wage month below
      }
      if (month) {
        final date = src.firstWhere((o) => _beside(l, o));
        final glue = lines.length.isEven ? '' : '|';
        lines.add(
          OcrLine(
            '${l.text}$glue${date.text} CR',
            left: l.left,
            top: l.top,
            right: date.right,
            bottom: l.bottom,
          ),
        );
        continue;
      }
      final num = RegExp(r'^[\d,]+$').hasMatch(t);
      lines.add(
        OcrLine(
          t.startsWith('OB')
              ? '|$t'
              : num && lines.length % 3 == 0
              ? '$t|'
              : t.replaceAll(' 1', '\\1'),
          left: l.left,
          top: l.top,
          right: l.right,
          bottom: l.bottom,
          page: l.page,
        ),
      );
    }
    final phone = readEpfPassbook(lines);
    final mac = readEpfPassbook(src);
    String rows(EpfPassbook b) => [
      for (final c in b.credits)
        '${c.wageMonth} ${c.date} ${c.kind.name} ${c.employee} ${c.employer} ${c.pension}',
    ].join('\n');
    expect(rows(phone), rows(mac));
    expect(phone.opening, mac.opening);
    expect(phone.closing, mac.closing);
  });
}

/// [b] is a date printed just right of wage month [a], on the same row.
bool _beside(OcrLine a, OcrLine b) =>
    RegExp(r'^[A-Z][a-z]{2}-\d{4}$').hasMatch(a.text) &&
    RegExp(r'^\d{2}-\d{2}-\d{4}$').hasMatch(b.text) &&
    (a.cy - b.cy).abs() < 10 &&
    b.left > a.left &&
    b.left - a.right < 20;
