import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/logic.dart';
import 'package:money_tracker/models/catalog.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/utils/money.dart';

import 'helpers.dart';

Bill bill(
  int day, {
  String paidWith = 'Bank',
  String? ends,
  bool paid = false,
}) => Bill(
  name: 'Rent',
  amount: 1000,
  dueDay: day,
  category: 'Rent',
  paidWith: paidWith,
  endsMonth: ends,
  paidThisMonth: paid,
);

Loan loan({
  int total = 24,
  int paid = 11,
  String? first,
  double emi = 1000,
  double? principal,
}) => Loan(
  name: 'L',
  type: 'personal',
  emi: emi,
  totalEmis: total,
  emisPaid: paid,
  firstEmiMonth: first,
  principal: principal,
);

void main() {
  setUp(useTestClock);

  group('money formatting', () {
    test('Indian grouping, rounding and negatives', () {
      expect(inr(0), '₹0');
      expect(inr(1234567), '₹12,34,567');
      expect(inr(99.6), '₹100');
      expect(inr(-2500), '−₹2,500');
      expect(inr2(1234.5), '₹1,234.50');
      expect(inr2(1234), '₹1,234');
      expect(signedInr(500), '+₹500');
      expect(signedInr(-500), '−₹500');
    });

    test('parseAmount reads rupee text', () {
      expect(parseAmount('₹1,23,456.50'), 123456.5);
      expect(parseAmount('Rs. 2,000'), 2000);
      expect(parseAmount('(450)'), -450);
      expect(parseAmount('1,200 Dr'), -1200);
      expect(parseAmount('1,200 Cr'), 1200);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount(''), isNull);
    });

    test('dates use the phone clock, never UTC', () {
      useTestClock(DateTime(2026, 12, 31, 23, 50));
      expect(today(), '2026-12-31');
      expect(currentMonth(), '2026-12');
    });

    test('month helpers', () {
      expect(addMonths('2026-11', 2), '2027-01');
      expect(addMonths('2026-01', -1), '2025-12');
      expect(daysInMonth('2028-02'), 29);
      expect(daysInMonth('2027-02'), 28);
      expect(fmtMonth('2026-12'), 'Dec 2026');
      expect(monthsBetween('2026-12', '2027-03'), 3);
      expect(isValidYmd('2026-02-30'), isFalse);
      expect(isValidYmd('2026-02-28'), isTrue);
    });
  });

  group('bills', () {
    test('overdue only after the due day, unpaid', () {
      expect(billStatus(bill(14), testNow), BillStatus.overdue);
      expect(billStatus(bill(15), testNow), BillStatus.upcoming);
      expect(billStatus(bill(20), testNow), BillStatus.upcoming);
      expect(billStatus(bill(1, paid: true), testNow), BillStatus.paid);
    });

    test('bills on the 29th–31st fall on the last day of short months', () {
      expect(effectiveDueDay(31, '2027-02'), 28);
      expect(effectiveDueDay(30, '2028-02'), 29);
      expect(effectiveDueDay(31, '2027-04'), 30);
      expect(effectiveDueDay(31, '2027-01'), 31);
      // 28 Feb 2027: a bill due on the 31st is due today, not overdue.
      expect(billStatus(bill(31), DateTime(2027, 2, 28)), BillStatus.upcoming);
      // 30 Apr: due on the 31st means due on the 30th.
      expect(billStatus(bill(31), DateTime(2027, 4, 30)), BillStatus.upcoming);
      expect(billStatus(bill(29), DateTime(2027, 3, 1)), BillStatus.upcoming);
    });

    test('ended bills are hidden after their end month', () {
      expect(billEnded(bill(1, ends: '2026-11'), '2026-12'), isTrue);
      expect(billEnded(bill(1, ends: '2026-12'), '2026-12'), isFalse);
      expect(billEnded(bill(1), '2030-01'), isFalse);
    });

    test('card bills never add a log entry', () {
      expect(billAddsEntry(bill(1, paidWith: 'Credit card')), isFalse);
      for (final w in ['Bank', 'Cash', 'UPI']) {
        expect(billAddsEntry(bill(1, paidWith: w)), isTrue);
      }
    });
  });

  group('owed money', () {
    test('settling is capped at the total', () {
      final d = Due(
        person: 'A',
        direction: 'they_owe',
        amount: 1000,
        settled: 700,
      );
      expect(settleCap(d, 500), 1000);
      expect(settleCap(d, 100), 800);
    });

    test('overdue when past the date and not settled', () {
      final d = Due(
        person: 'A',
        direction: 'i_owe',
        amount: 1000,
        dueDate: '2026-12-01',
      );
      expect(dueOverdue(d, today()), isTrue);
      final done = Due(
        person: 'A',
        direction: 'i_owe',
        amount: 1000,
        settled: 1000,
        dueDate: '2026-12-01',
      );
      expect(dueOverdue(done, today()), isFalse);
    });

    test('settled so far must be between ₹0 and the amount', () {
      Due due(double settled) => Due(
        person: 'A',
        direction: 'they_owe',
        amount: 1000,
        settled: settled,
      );
      expect(() => validateDue(due(0)), returnsNormally);
      expect(() => validateDue(due(1000)), returnsNormally);
      expect(() => validateDue(due(1001)), throwsA(isA<ValidationException>()));
      expect(() => validateDue(due(-1)), throwsA(isA<ValidationException>()));
    });
  });

  group('loans', () {
    test('last EMI from the first EMI month, or from this month', () {
      expect(loanLastEmiMonth(loan(first: '2026-02'), '2026-12'), '2028-01');
      expect(loanLastEmiMonth(loan(total: 24, paid: 11), '2026-12'), '2027-12');
    });

    test('totals, interest and debt-free month', () {
      final l = loan(total: 24, paid: 11, emi: 24011, principal: 500000);
      expect(l.emisLeft, 13);
      expect(l.leftToPay, 13 * 24011);
      expect(l.paidSoFar, 11 * 24011);
      expect(l.interest, 24 * 24011 - 500000);
      final a = loan(first: '2026-02');
      final b = loan(first: '2026-09', total: 60, paid: 4);
      expect(debtFreeMonth([a, b], '2026-12'), '2031-08');
      expect(debtFreeMonth([loan(paid: 24)], '2026-12'), isNull);
    });

    test('debt falls and savings rise in the projection', () {
      final d = debtProjection([loan(total: 3, paid: 1, emi: 100)], 3);
      expect(d, [200, 100, 0, 0]);
      expect(savingsProjection(1000, 500, 2), [1000, 1500, 2000]);
    });

    test('loan type guessed from the name', () {
      expect(guessLoanType('SBI home loan'), 'home');
      expect(guessLoanType('Activa EMI'), 'bike');
      expect(guessLoanType('iPhone EMI'), 'gadget');
      expect(guessLoanType('Car loan'), 'car');
    });
  });

  group('validation', () {
    test('entries', () {
      expect(
        () => validateEntry(out(0, 'Food')),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => validateEntry(
          Entry(kind: 'out', amount: 10, category: 'Food', date: '2026-13-01'),
        ),
        throwsA(isA<ValidationException>()),
      );
      validateEntry(out(10, 'Food'));
    });

    test('bills need a day 1–31', () {
      expect(() => validateBill(bill(0)), throwsA(isA<ValidationException>()));
      expect(() => validateBill(bill(32)), throwsA(isA<ValidationException>()));
      validateBill(bill(31));
    });

    test('EMIs paid can’t be more than total EMIs', () {
      expect(
        () => validateLoan(loan(total: 5, paid: 6)),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.message,
            'message',
            "EMIs paid can't be more than total EMIs.",
          ),
        ),
      );
    });
  });

  group('expected returns', () {
    test('no growth just adds the monthly amounts', () {
      expect(
        projectValue(now: 1000, monthly: 100, growthPct: 0, months: 12),
        2200,
      );
    });

    test('8.25 % a year compounds monthly', () {
      final v = projectValue(
        now: 100000,
        monthly: 0,
        growthPct: 8.25,
        months: 12,
      );
      expect(v, closeTo(108569.21, 0.01));
    });

    test('contributions stop and the value is paid out at maturity', () {
      final i = Investment(
        name: 'EPF',
        type: 'PPF / EPF / NPS',
        invested: 1000,
        currentValue: 1000,
        monthly: 100,
        growthPct: 0,
        maturityMonth: '2027-06',
      );
      expect(monthsUntil('2026-12', '2027-06'), 6);
      expect(projectInvestment(i, '2026-12', 3), 1300);
      expect(projectInvestment(i, '2026-12', 6), 1600);
      expect(projectInvestment(i, '2026-12', 24), 1600);
      expect(monthsUntil('2027-06', '2026-12'), 0);
    });

    test('an investment with no amounts yet projects nothing', () {
      final i = Investment(name: 'ULIP', type: 'ULIP', growthPct: 10);
      expect(projectInvestment(i, '2026-12', 12), 0);
    });
  });

  group('a running SIP keeps growing until paused', () {
    Investment sip({bool paused = false, String? until, String? updated}) =>
        Investment(
          name: 'SIP',
          type: 'SIP / Mutual fund',
          monthly: 1000,
          invested: 10000,
          currentValue: 12000,
          valueUpdated: updated ?? '2026-09-20',
          growthPct: 0,
          maturityMonth: until,
          paused: paused,
        );

    test('adds the monthly amount for each month since the real value', () {
      final e = estimateInvestment(sip(), '2026-12')!;
      expect(e.months, 3);
      expect(e.invested, 13000);
      expect(e.value, 15000);
      expect(worthToday(sip(), '2026-12'), 15000);
    });

    test('nothing to add when paused, updated this month, or no amount', () {
      expect(estimateInvestment(sip(paused: true), '2026-12'), isNull);
      expect(estimateInvestment(sip(updated: '2026-12-02'), '2026-12'), isNull);
      final empty = Investment(name: 'x', type: 'ULIP', monthly: 500);
      expect(estimateInvestment(empty, '2026-12'), isNull);
    });

    test('stops at the end date', () {
      final e = estimateInvestment(sip(until: '2026-10'), '2026-12')!;
      expect(e.months, 1);
      expect(e.invested, 11000);
    });

    test('a paused SIP projects with nothing added', () {
      final p = sip(paused: true, updated: '2026-12-01');
      expect(projectInvestment(p, '2026-12', 12), 12000);
      final running = sip(updated: '2026-12-01');
      expect(projectInvestment(running, '2026-12', 12), 24000);
    });
  });

  group('pay in for a while, then keep growing until it matures', () {
    // Pay ₹1,000 a month at 12% for 10 years, then leave it for 10 more.
    Investment plan({String? payUntil = '2036-12', String? matures}) =>
        Investment(
          name: 'ULIP',
          type: 'ULIP',
          monthly: 1000,
          invested: 0,
          currentValue: 0,
          valueUpdated: '2026-12-01',
          growthPct: 12,
          payUntilMonth: payUntil,
          maturityMonth: matures ?? '2046-12',
        );

    test('payments stop at the pay-in end, growth goes on to maturity', () {
      final paid = projectValue(
        now: 0,
        monthly: 1000,
        growthPct: 12,
        months: 120,
      );
      final grown = projectValue(
        now: paid,
        monthly: 0,
        growthPct: 12,
        months: 120,
      );
      final i = plan();
      expect(projectInvestment(i, '2026-12', 120), closeTo(paid, 0.01));
      expect(projectInvestment(i, '2026-12', 240), closeTo(grown, 0.01));
      // Matured: no more growth after that.
      expect(projectInvestment(i, '2026-12', 300), closeTo(grown, 0.01));
      expect(grown, greaterThan(paid * 3));
      // What's put in stops at the pay-in end.
      expect(investedBy(i, '2026-12', '2046-12'), 120000);
      expect(investedBy(i, '2026-12', '2031-12'), 60000);
    });

    test('without a pay-in end it pays until maturity, as before', () {
      final i = plan(payUntil: null);
      expect(i.payEnd, '2046-12');
      expect(
        projectInvestment(i, '2026-12', 240),
        closeTo(
          projectValue(now: 0, monthly: 1000, growthPct: 12, months: 240),
          0.01,
        ),
      );
      expect(investedBy(i, '2026-12', '2046-12'), 240000);
    });

    test('the estimate for today stops adding at the pay-in end', () {
      final i = Investment(
        name: 'ULIP',
        type: 'ULIP',
        monthly: 1000,
        invested: 10000,
        currentValue: 10000,
        valueUpdated: '2026-06-10',
        growthPct: 0,
        payUntilMonth: '2026-09',
        maturityMonth: '2036-06',
      );
      final e = estimateInvestment(i, '2026-12')!;
      expect(e.months, 3);
      expect(e.invested, 13000);
      expect(e.value, 13000);
    });

    test("paying in can't end after it matures", () {
      expect(
        () => validateInvestment(plan(payUntil: '2047-01')),
        throwsA(isA<ValidationException>()),
      );
      validateInvestment(plan());
    });
  });

  group('accounts as pots (family money)', () {
    const fam = 'Family account';
    final entries = [
      inn(1000, 'Family', party: 'Parents', account: fam),
      inn(1000, 'Family', party: 'Parents', account: fam, date: '2026-12-02'),
      inn(30000, 'Family', party: 'Parents', account: fam, date: '2026-12-03'),
      out(2500, 'Groceries', party: 'Blinkit', account: fam),
      out(15000, 'EMI', party: 'Car loan', account: fam, date: '2026-12-05'),
      inn(85000, 'Salary', party: 'Employer', account: 'Salary account'),
      out(4000, 'Rent', account: 'Salary account'),
      out(1200, 'Shopping', account: 'HDFC card'),
    ];

    test('each account adds up what came in, went out and is left', () {
      final s = {for (final a in summarizeAccounts(entries)) a.name: a};
      expect((s[fam]!.inn, s[fam]!.out, s[fam]!.left), (32000, 17500, 14500));
      expect(s['Salary account']!.left, 81000);
      expect(s['HDFC card']!.inn, 0);
    });

    test('only accounts money comes into get a balance', () {
      expect(balanceAccounts(entries).map((a) => a.name), [
        'Salary account',
        fam,
      ]);
    });

    test('spending is split by category, biggest first', () {
      final fe = entries.where((e) => e.account == fam);
      expect(spentByCategory(fe).map((e) => (e.key, e.value)), [
        ('EMI', 15000),
        ('Groceries', 2500),
      ]);
    });

    test('the statement is plain text a family member can read', () {
      final text = accountStatement(
        account: fam,
        period: 'Dec 2026',
        entries: entries.where((e) => e.account == fam).toList().reversed,
      );
      expect(text, startsWith('Family account · Dec 2026\n'));
      expect(text, contains('Came in: ₹32,000\nSpent: ₹17,500\nLeft: ₹14,500'));
      expect(text, contains('Spent on\nEMI: ₹15,000\nGroceries: ₹2,500'));
      // Oldest first, whatever order the entries came in.
      final lines = text.split('\n');
      final first = lines.indexOf('1 Dec 2026  +₹1,000  Family · Parents');
      final emi = lines.indexOf('5 Dec 2026  −₹15,000  EMI · Car loan');
      expect(first, greaterThan(0));
      expect(emi, greaterThan(first));
    });

    test('spending more than came in shows a minus balance', () {
      final text = accountStatement(
        account: fam,
        period: 'All time',
        entries: [
          inn(100, 'Family', account: fam),
          out(300, 'Groceries', account: fam),
        ],
      );
      expect(text, contains('Left: −₹200'));
    });
  });
}
