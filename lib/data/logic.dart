/// Pure business rules, free of SQL and UI so they are easy to test.
library;

import 'dart:math' as math;

import '../models/models.dart';
import '../utils/money.dart';

enum BillStatus { upcoming, overdue, paid }

/// The day a bill is really due this month: a bill due on the 31st is due on
/// the 30th in a 30-day month and the 28th/29th in February.
int effectiveDueDay(int dueDay, String month) {
  final dim = daysInMonth(month);
  return dueDay > dim ? dim : dueDay;
}

BillStatus billStatus(Bill b, DateTime now, {String? month}) {
  if (b.paidThisMonth) return BillStatus.paid;
  if (month != null && month != ym(now)) {
    return month.compareTo(ym(now)) < 0
        ? BillStatus.overdue
        : BillStatus.upcoming;
  }
  final eff = effectiveDueDay(b.dueDay, ym(now));
  return now.day > eff ? BillStatus.overdue : BillStatus.upcoming;
}

/// A bill whose end month is before [month] is hidden.
bool billEnded(Bill b, String month) =>
    b.endsMonth != null && b.endsMonth!.compareTo(month) < 0;

/// A bill whose start month is after [month] is hidden too.
bool billNotStarted(Bill b, String month) =>
    b.startsMonth != null && b.startsMonth!.compareTo(month) > 0;

/// True when [b] shows in [month]: from its start month to its end month.
bool billActive(Bill b, String month) =>
    !billEnded(b, month) && !billNotStarted(b, month);

/// Bills paid by card are counted when the card bill is paid, so ticking one
/// must not add a money-out entry.
bool billAddsEntry(Bill b) => !b.onCard;

bool dueOverdue(Due d, String todayYmd) =>
    d.dueDate != null && d.dueDate!.compareTo(todayYmd) < 0 && d.left > 0;

/// Settling adds to `settled`, capped at the total.
double settleCap(Due d, double amount) =>
    (d.settled + amount) > d.amount ? d.amount : d.settled + amount;

/// Last EMI month: first EMI + total − 1, or this month + EMIs left − 1.
String loanLastEmiMonth(Loan l, String thisMonth) {
  if (l.firstEmiMonth != null && isValidYm(l.firstEmiMonth)) {
    return addMonths(l.firstEmiMonth!, l.totalEmis - 1);
  }
  return addMonths(thisMonth, (l.emisLeft - 1).clamp(0, 100000));
}

/// "Debt-free by" month: the latest last-EMI month of the active loans.
String? debtFreeMonth(List<Loan> loans, String thisMonth) {
  final ends =
      loans
          .where((l) => !l.closed)
          .map((l) => loanLastEmiMonth(l, thisMonth))
          .toList()
        ..sort();
  return ends.isEmpty ? null : ends.last;
}

/// What is still owed after k more months, for k = 0..months.
List<double> debtProjection(List<Loan> loans, int months) => [
  for (var k = 0; k <= months; k++)
    loans.fold<double>(0, (s, l) {
      final left = l.emisLeft - k;
      return s + (left > 0 ? left * l.emi : 0);
    }),
];

/// Months from [from] to [to] (YYYY-MM), never negative.
int monthsUntil(String from, String to) {
  final a = from.split('-').map(int.parse).toList();
  final b = to.split('-').map(int.parse).toList();
  return math.max(0, (b[0] - a[0]) * 12 + (b[1] - a[1]));
}

/// [now] plus [monthly] each month, growing at [growthPct] a year
/// (compounded monthly), after [months] months.
double projectValue({
  required double now,
  required double monthly,
  required double growthPct,
  required int months,
}) {
  final r = growthPct / 100 / 12;
  if (r == 0) return now + monthly * months;
  final f = math.pow(1 + r, months).toDouble();
  return now * f + monthly * (f - 1) / r;
}

/// An investment that keeps running (a SIP or ULIP that isn't paused): its
/// monthly amount goes in every month after the value was last updated
/// until payments stop, and it keeps growing at its yearly rate until
/// maturity. [months] counts the payments added.
typedef InvestmentEstimate = ({double invested, double value, int months});

String _earlier(String a, String? b) => b != null && b.compareTo(a) < 0 ? b : a;

/// What [i] is likely at in [month], counting the months since its value was
/// last updated. Null when there's nothing to add (paused, no monthly amount,
/// amounts not filled in, or updated this month).
InvestmentEstimate? estimateInvestment(Investment i, String month) {
  final monthly = i.monthly ?? 0;
  if (i.paused || monthly <= 0 || i.amountsMissing) return null;
  final updated = i.valueUpdated;
  if (updated == null || updated.length < 7) return null;
  final from = updated.substring(0, 7);
  final growing = monthsUntil(from, _earlier(month, i.maturityMonth));
  if (growing <= 0) return null;
  final paying = math.max(
    0,
    math.min(growing, monthsUntil(from, _earlier(month, i.payEnd))),
  );
  final g = i.growthPct ?? 0;
  final atStop = projectValue(
    now: i.worthAmount,
    monthly: monthly,
    growthPct: g,
    months: paying,
  );
  return (
    invested: i.investedAmount + monthly * paying,
    value: projectValue(
      now: atStop,
      monthly: 0,
      growthPct: g,
      months: growing - paying,
    ),
    months: paying,
  );
}

/// Value today: the estimate when it keeps running, otherwise the last value.
double worthToday(Investment i, String month) =>
    estimateInvestment(i, month)?.value ?? i.worthAmount;

/// What [i] is expected to be worth [months] from [fromMonth]: payments go
/// in until they stop (pay-in end or maturity, never while paused), it keeps
/// growing at its rate until maturity, and stays there once paid out.
double projectInvestment(Investment i, String fromMonth, int months) {
  int upTo(String? end) => end == null
      ? months
      : math.max(0, math.min(months, monthsUntil(fromMonth, end)));
  final growing = upTo(i.maturityMonth);
  final paying = math.min(growing, upTo(i.payEnd));
  final growth = i.growthPct ?? 0;
  final atStop = projectValue(
    now: worthToday(i, fromMonth),
    monthly: i.paused ? 0 : (i.monthly ?? 0),
    growthPct: growth,
    months: paying,
  );
  return projectValue(
    now: atStop,
    monthly: 0,
    growthPct: growth,
    months: growing - paying,
  );
}

/// Money put in from now until [until] (payments stop at the pay-in end or
/// maturity, and while paused).
double investedBy(Investment i, String now, String until) {
  final e = estimateInvestment(i, now);
  final base = e?.invested ?? i.investedAmount;
  if (i.paused) return base;
  final end = i.payEnd;
  final stop = end != null && end.compareTo(until) < 0 ? end : until;
  return base + (i.monthly ?? 0) * math.max(0, monthsUntil(now, stop));
}

/// All investments over the next [months] months (index 0 = now).
List<double> portfolioProjection(
  List<Investment> invs,
  String fromMonth,
  int months,
) => [
  for (var k = 0; k <= months; k++)
    invs.fold<double>(0, (s, i) => s + projectInvestment(i, fromMonth, k)),
];

/// Savings growing by the monthly amount, with no market growth assumed.
List<double> savingsProjection(double now, double monthly, int months) => [
  for (var k = 0; k <= months; k++) now + monthly * k,
];

double totalOwed(List<Loan> loans) =>
    loans.fold<double>(0, (s, l) => s + l.leftToPay);

double totalWorth(List<Investment> invs) =>
    invs.fold<double>(0, (s, i) => s + i.worthAmount);

double totalMonthlyInvest(List<Investment> invs) =>
    invs.fold<double>(0, (s, i) => s + (i.monthly ?? 0));

/// Validation shared by the forms and the repository.
void validateEntry(Entry e) {
  if (e.kind != 'in' && e.kind != 'out') {
    throw ValidationException('Pick money in or money out.');
  }
  if (!(e.amount > 0) || e.amount.isInfinite) {
    throw ValidationException('Enter an amount greater than ₹0.');
  }
  if (!isValidYmd(e.date)) throw ValidationException('Pick a valid date.');
  if (e.category.trim().isEmpty) throw ValidationException('Pick a category.');
}

void validateBill(Bill b) {
  if (b.name.trim().isEmpty) throw ValidationException('Give the bill a name.');
  if (!(b.amount > 0)) {
    throw ValidationException('Enter an amount greater than ₹0.');
  }
  if (b.dueDay < 1 || b.dueDay > 31) {
    throw ValidationException('Due day must be between 1 and 31.');
  }
  if (b.endsMonth != null && !isValidYm(b.endsMonth)) {
    throw ValidationException('End month must look like 2027-06.');
  }
  if (b.startsMonth != null && !isValidYm(b.startsMonth)) {
    throw ValidationException('Start month must look like 2027-01.');
  }
  if (b.startsMonth != null &&
      b.endsMonth != null &&
      b.endsMonth!.compareTo(b.startsMonth!) < 0) {
    throw ValidationException('The bill can’t end before it starts.');
  }
}

void validateDue(Due d) {
  if (d.person.trim().isEmpty) throw ValidationException('Enter a name.');
  if (!(d.amount > 0)) {
    throw ValidationException('Enter an amount greater than ₹0.');
  }
  if (d.direction != 'they_owe' && d.direction != 'i_owe') {
    throw ValidationException('Pick who owes whom.');
  }
  if (d.settled < 0) {
    throw ValidationException("Settled so far can't be negative.");
  }
  if (d.settled > d.amount) {
    throw ValidationException(
      "Settled so far can't be more than the amount (${inr(d.amount)}).",
    );
  }
  if (d.dueDate != null && !isValidYmd(d.dueDate)) {
    throw ValidationException('Pick a valid due date.');
  }
}

void validateLoan(Loan l) {
  if (l.name.trim().isEmpty) throw ValidationException('Give the loan a name.');
  if (!(l.emi > 0)) throw ValidationException('Enter an EMI greater than ₹0.');
  if (l.totalEmis < 1) {
    throw ValidationException('Total EMIs must be at least 1.');
  }
  if (l.emisPaid < 0) throw ValidationException("EMIs paid can't be negative.");
  if (l.emisPaid > l.totalEmis) {
    throw ValidationException("EMIs paid can't be more than total EMIs.");
  }
  if (l.principal != null && l.principal! < 0) {
    throw ValidationException("Loan amount can't be negative.");
  }
  if (l.emiDay != null && (l.emiDay! < 1 || l.emiDay! > 31)) {
    throw ValidationException('EMI day must be between 1 and 31.');
  }
  if (l.firstEmiMonth != null && !isValidYm(l.firstEmiMonth)) {
    throw ValidationException('First EMI must look like 2026-02.');
  }
}

void validateInvestment(Investment i) {
  if (i.name.trim().isEmpty) {
    throw ValidationException('Give the investment a name.');
  }
  if ((i.invested ?? 0) < 0 || (i.currentValue ?? 0) < 0) {
    throw ValidationException("Amounts can't be negative.");
  }
  if (i.monthly != null && i.monthly! < 0) {
    throw ValidationException("Monthly amount can't be negative.");
  }
  if (i.startMonth != null && !isValidYm(i.startMonth)) {
    throw ValidationException('Start month must look like 2024-04.');
  }
  for (final m in [i.maturityMonth, i.payUntilMonth]) {
    if (m != null && !isValidYm(m)) {
      throw ValidationException('Months must look like 2035-03.');
    }
  }
  final p = i.payUntilMonth, m = i.maturityMonth;
  if (p != null && m != null && p.compareTo(m) > 0) {
    throw ValidationException('Paying in has to end by the maturity month.');
  }
}

// ───────────────────────────── account balances ─────────────────────────────

/// What came into one account, what went out of it and what's left.
/// Accounts work as pots: money in says which account it went into
/// ("Received in"), money out says which paid ("Paid from").
class AccountSummary {
  const AccountSummary(this.name, this.inn, this.out);
  final String name;
  final double inn, out;
  double get left => inn - out;
}

/// Totals per account, most money in first. Entries without an account are
/// left out.
List<AccountSummary> summarizeAccounts(Iterable<Entry> entries) {
  final inn = <String, double>{}, out = <String, double>{};
  for (final e in entries) {
    if (e.account.isEmpty) continue;
    final m = e.isIn ? inn : out;
    m[e.account] = (m[e.account] ?? 0) + e.amount;
  }
  final names = {...inn.keys, ...out.keys};
  final list = [
    for (final n in names) AccountSummary(n, inn[n] ?? 0, out[n] ?? 0),
  ];
  list.sort((a, b) {
    final c = b.inn.compareTo(a.inn);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return list;
}

/// Accounts that money comes into (Family, Salary, a bank), the ones worth a
/// balance. Cards and wallets that only ever pay out are left out.
List<AccountSummary> balanceAccounts(Iterable<Entry> entries) => [
  for (final a in summarizeAccounts(entries))
    if (a.inn > 0) a,
];

/// Money out of one account, per category, biggest first.
List<MapEntry<String, double>> spentByCategory(Iterable<Entry> entries) {
  final m = <String, double>{};
  for (final e in entries) {
    if (!e.isIn) m[e.category] = (m[e.category] ?? 0) + e.amount;
  }
  return m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// Plain text to send to whoever asks where the money went (WhatsApp, SMS).
String accountStatement({
  required String account,
  required String period,
  required Iterable<Entry> entries,
}) {
  final list = entries.toList()
    ..sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : (a.id ?? 0).compareTo(b.id ?? 0);
    });
  final s = summarizeAccounts(list).where((a) => a.name == account);
  final inn = s.isEmpty ? 0.0 : s.first.inn,
      out = s.isEmpty ? 0.0 : s.first.out;
  final b = StringBuffer()
    ..writeln('$account · $period')
    ..writeln('Came in: ${inr(inn)}')
    ..writeln('Spent: ${inr(out)}')
    ..writeln('Left: ${inr(inn - out)}');
  final cats = spentByCategory(list);
  if (cats.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Spent on');
    for (final c in cats) {
      b.writeln('${c.key}: ${inr(c.value)}');
    }
  }
  if (list.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Entries');
    for (final e in list) {
      final who = e.party.isNotEmpty ? ' · ${e.party}' : '';
      final note = e.note.isNotEmpty ? ' (${e.note})' : '';
      b.writeln(
        '${fmtDate(e.date)}  ${e.isIn ? '+' : '−'}${inr2(e.amount)}  ${e.category}$who$note',
      );
    }
  }
  return b.toString().trimRight();
}
