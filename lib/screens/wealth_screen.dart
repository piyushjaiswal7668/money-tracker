import 'package:cupertino_ui/cupertino_ui.dart';

import '../data/logic.dart';
import '../data/repository.dart';
import '../icons.dart';
import '../models/catalog.dart';
import '../models/models.dart';
import '../services/pro.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';
import '../widgets/paywall.dart';
import 'epf_screen.dart';
import 'scan_screen.dart';
import 'wealth_forms.dart';

class WealthData {
  WealthData(this.loans, this.investments, this.history);
  final List<Loan> loans;
  final List<Investment> investments;
  final List<NetWorthPoint> history;
}

class WealthScreen extends StatelessWidget {
  const WealthScreen({super.key});

  static Future<WealthData> load(Repository r) async => WealthData(
    await r.loans(),
    await r.investments(),
    await r.netWorthHistory(),
  );

  @override
  Widget build(BuildContext context) {
    return TabPage(
      title: 'Loans & SIPs',
      children: [
        const TipCard(
          tab: 'wealth',
          text: 'Add your loans and investments to see what you owe, what you own, and when you’ll be debt-free.',
        ),
        DataBuilder<WealthData>(
          load: load,
          builder: (context, d) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Net worth'),
              _NetWorth(d: d),
              const SectionHeader('Loans'),
              _LoanSection(loans: d.loans),
              const SectionHeader('Investments'),
              _InvestmentSection(investments: d.investments),
            ],
          ),
        ),
      ],
    );
  }
}

/// A 2- or 3-column grid of label/value pairs that never overflows.
class KvGrid extends StatelessWidget {
  const KvGrid({super.key, required this.items});
  final List<(String, String, Color?)> items;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return LayoutBuilder(
      builder: (context, c) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final cols = c.maxWidth / scale < 300 ? 2 : 3;
        final w = (c.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final (label, value, color) in items)
              SizedBox(
                width: w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppText.small(t),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: AppText.amount(t, color: color, size: 16),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NetWorth extends StatelessWidget {
  const _NetWorth({required this.d});
  final WealthData d;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    final saved = totalWorth(d.investments);
    final owed = totalOwed(d.loans);
    final nw = saved - owed;
    final monthly = totalMonthlyInvest(d.investments);
    final free = debtFreeMonth(d.loans, currentMonth());
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KvGrid(
            items: [
              ('Saved & invested', inr(saved), t.moneyIn),
              ('Still owe', inr(owed), t.moneyOut),
              ('Net worth', inr(nw), nw < 0 ? t.moneyOut : t.moneyIn),
            ],
          ),
          const SizedBox(height: 14),
          if (app.pro.isPro) ...[
            if (saved == 0 && owed == 0)
              const ChartEmpty(
                'Add a loan or an investment to see your next 24 months.',
              )
            else
              NetWorthProjection(
                debt: debtProjection(d.loans, 24),
                savings: portfolioProjection(d.investments, currentMonth(), 24),
                startMonth: currentMonth(),
              ),
          ] else
            _LockedChart(
              onTap: () => showPaywall(
                context,
                reason: 'See what you owe falling and your savings growing over the next 24 months.',
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Assumes you keep paying every EMI and investing ${inr(monthly)} a month, '
            '${d.investments.any((i) => (i.growthPct ?? 0) != 0) ? 'growing at the rates you set (no growth where none is set).' : 'with no market growth counted.'}'
            '${free != null ? ' Debt-free by ${fmtMonth(free)}.' : ''}',
            style: AppText.sub(t),
          ),
          if (app.pro.isPro && d.history.length >= 2) ...[
            const SizedBox(height: 16),
            Text('Your real net worth', style: AppText.title(t)),
            const SizedBox(height: 6),
            LegendRow(
              items: [
                (t.moneyIn, 'Saved', inr(d.history.last.saved)),
                (t.moneyOut, 'Owed', inr(d.history.last.owed)),
                (t.accent, 'Net', inr(d.history.last.net)),
              ],
            ),
            const SizedBox(height: 8),
            TrendChart(
              height: 170,
              labels: [for (final p in d.history) shortMonth(p.month)],
              series: [
                LineSeries(
                  values: [for (final p in d.history) p.saved],
                  color: t.moneyIn,
                  dots: true,
                  label: 'Saved',
                ),
                LineSeries(
                  values: [for (final p in d.history) p.owed],
                  color: t.moneyOut,
                  dots: true,
                  label: 'Owed',
                ),
                LineSeries(
                  values: [for (final p in d.history) p.net < 0 ? 0 : p.net],
                  color: t.accent,
                  dots: true,
                  label: 'Net',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LockedChart extends StatelessWidget {
  const _LockedChart({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: t.fill,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.lock, color: t.secondaryText),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'The 24-month net worth chart and its history come with Pro.',
                style: AppText.sub(t),
              ),
            ),
            Icon(
              CupertinoIcons.chevron_forward,
              color: t.secondaryText,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────── loans ───────────────────────────────

class _LoanSection extends StatelessWidget {
  const _LoanSection({required this.loans});
  final List<Loan> loans;

  static Future<void> addLoan(BuildContext context) async {
    if (!await checkLimit(
      context,
      Limit.loans,
      'Free covers 2 loans. Pro tracks as many as you have.',
    )) {
      return;
    }
    if (context.mounted) {
      await pushPage<void>(context, const LoanForm(), fullscreen: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final active = loans.where((l) => !l.closed).toList();
    final emis = active.fold<double>(0, (s, l) => s + l.emi);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: KvGrid(
            items: [
              ('EMIs each month', inr(emis), t.moneyOut),
              ('Still to pay', inr(totalOwed(loans)), null),
              ('Active loans', '${active.length}', null),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (loans.isEmpty)
          EmptyState(
            text: 'No loans yet. Add one to track its EMIs.',
            action: 'Add a loan',
            onAction: () => addLoan(context),
          )
        else
          for (final l in loans)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: LoanCard(loan: l),
            ),
        if (loans.isNotEmpty)
          PrimaryButton(
            'Add a loan',
            tinted: true,
            icon: CupertinoIcons.add,
            onPressed: () => addLoan(context),
          ),
      ],
    );
  }
}

class LoanCard extends StatelessWidget {
  const LoanCard({super.key, required this.loan});
  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final repo = context.appRead.repo;
    final l = loan;
    final last = loanLastEmiMonth(l, currentMonth());
    final head = [
      loanTypeNames[l.type] ?? 'Loan',
      if (l.principal != null && l.principal! > 0) inr(l.principal!),
      '${inr(l.emi)} a month${l.emiDay != null ? ' on the ${ordinal(l.emiDay!)}' : ''}',
    ].join(' · ');
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(loanTypeStyle(l.type), semantic: loanTypeNames[l.type]),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.name, style: AppText.title(t)),
                    Text(head, style: AppText.sub(t)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pill(
                l.closed ? 'Closed' : '${l.emisPaid} of ${l.totalEmis} paid',
                kind: l.closed ? PillKind.good : PillKind.info,
              ),
            ],
          ),
          const SizedBox(height: 10),
          ProgressBar(l.totalEmis > 0 ? l.emisPaid / l.totalEmis : 0),
          const SizedBox(height: 12),
          KvGrid(
            items: [
              if (l.principal == null)
                ('Loan amount', 'Add amount', t.accentText),
              ('EMIs left', '${l.emisLeft}', null),
              ('Left to pay', inr(l.leftToPay), null),
              (l.closed ? 'Ended' : 'Last EMI', fmtMonth(last), null),
              ('Paid so far', inr(l.paidSoFar), null),
              ('Total payable', inr(l.totalPayable), null),
              ('Interest', l.interest != null ? inr(l.interest!) : '–', null),
            ],
          ),
          if (l.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(l.note, style: AppText.sub(t)),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!l.closed)
                SmallButton(
                  "Paid this month's EMI",
                  filled: true,
                  onPressed: () async {
                    try {
                      await repo.payEmi(l.id!);
                      if (context.mounted) {
                        showToast(
                          context,
                          'EMI ${l.emisPaid + 1} of ${l.totalEmis} logged.',
                        );
                      }
                    } on ValidationException catch (e) {
                      if (context.mounted) {
                        await showMessage(context, "Couldn't save", e.message);
                      }
                    }
                  },
                ),
              SmallButton(
                'Edit',
                onPressed: () => pushPage<void>(
                  context,
                  LoanForm(editing: l),
                  fullscreen: true,
                ),
              ),
              SmallButton(
                'Delete',
                destructive: true,
                onPressed: () async {
                  if (await confirm(
                    context,
                    title: 'Delete ${l.name}?',
                    message: 'EMIs already logged stay in your log.',
                  )) {
                    await repo.deleteLoan(l.id!);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────── investments ────────────────────────────

class _InvestmentSection extends StatelessWidget {
  const _InvestmentSection({required this.investments});
  final List<Investment> investments;

  static Future<void> addInvestment(BuildContext context) async {
    if (!await checkLimit(
      context,
      Limit.investments,
      'Free covers 3 investments. Pro tracks as many as you have.',
    )) {
      return;
    }
    if (context.mounted) {
      await pushPage<void>(context, const InvestmentForm(), fullscreen: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final ti = investments.fold<double>(0, (s, i) => s + i.investedAmount);
    final tv = totalWorth(investments);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: KvGrid(
            items: [
              ('Invested', inr(ti), null),
              ('Worth now', inr(tv), null),
              (
                'Gain',
                signedInr(tv - ti),
                tv - ti < 0 ? t.moneyOut : t.moneyIn,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Update from a screenshot', style: AppText.title(t)),
              const SizedBox(height: 4),
              Text(
                'Pick a screenshot of your ULIP statement, broker holdings or mutual fund app. It’s read on this phone, and you check every number before anything is saved.',
                style: AppText.sub(t),
              ),
              const SizedBox(height: 10),
              PrimaryButton(
                'Choose a screenshot',
                tinted: true,
                icon: CupertinoIcons.photo,
                onPressed: () => pushPage<void>(context, const ScanScreen()),
              ),
              const SizedBox(height: 10),
              PrimaryButton(
                'Update EPF from passbook',
                tinted: true,
                icon: CupertinoIcons.doc_text,
                onPressed: () => pushPage<void>(context, const EpfScreen()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (investments.isEmpty)
          EmptyState(
            text: 'No investments yet. Add a SIP, ULIP, FD or stocks.',
            action: 'Add an investment',
            onAction: () => addInvestment(context),
          )
        else
          for (final i in investments)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InvestmentCard(inv: i),
            ),
        if (investments.isNotEmpty)
          PrimaryButton(
            'Add an investment',
            tinted: true,
            icon: CupertinoIcons.add,
            onPressed: () => addInvestment(context),
          ),
      ],
    );
  }
}

/// "About ₹68,39,000 by Jun 2057 at 8.25% a year", or null if no growth set.
String? _expected(Investment i) {
  final g = i.growthPct;
  if (g == null || i.amountsMissing && (i.monthly ?? 0) == 0) return null;
  final now = currentMonth();
  final rate = '${g == g.roundToDouble() ? g.toStringAsFixed(0) : g}%';
  final adding = (i.monthly ?? 0) > 0
      ? ', adding ${inr(i.monthly!)} a month'
      : '';
  final m = i.maturityMonth;
  if (m != null && m.compareTo(now) > 0) {
    final v = projectInvestment(i, now, monthsUntil(now, m));
    return 'Expected about ${inr(v)} by ${fmtMonth(m)} at $rate a year$adding.';
  }
  final v = projectInvestment(i, now, 120);
  return 'In 10 years: about ${inr(v)} at $rate a year$adding.';
}

class InvestmentCard extends StatelessWidget {
  const InvestmentCard({super.key, required this.inv});
  final Investment inv;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final repo = context.appRead.repo;
    final i = inv;
    final pct = i.gainPct;
    final head = [
      i.type,
      if (i.startMonth != null) 'since ${fmtMonth(i.startMonth)}',
      if ((i.monthly ?? 0) > 0) '${inr(i.monthly!)} a month',
    ].join(' · ');
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconTile(investmentStyle, semantic: 'Investment'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.name, style: AppText.title(t)),
                    Text(head, style: AppText.sub(t)),
                  ],
                ),
              ),
            ],
          ),
          if ((i.units ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                [
                  '${_units(i.units!)} units',
                  if ((i.avgPrice ?? 0) > 0) 'avg ${inr2(i.avgPrice!)}',
                  if ((i.currentPrice ?? 0) > 0) 'now ${inr2(i.currentPrice!)}',
                ].join(' · '),
                style: AppText.sub(t),
              ),
            ),
          const SizedBox(height: 12),
          KvGrid(
            items: [
              (
                'Invested',
                i.invested == null ? 'Add amount' : inr(i.invested!),
                i.invested == null ? t.accentText : null,
              ),
              (
                'Worth now',
                i.currentValue == null ? 'Add amount' : inr(i.currentValue!),
                i.currentValue == null ? t.accentText : null,
              ),
              if (i.amountsMissing)
                ('Gain', '–', null)
              else
                (
                  'Gain',
                  '${signedInr(i.gain)}${pct != null ? ' (${pct.toStringAsFixed(1)}%)' : ''}',
                  i.gain < 0 ? t.moneyOut : t.moneyIn,
                ),
            ],
          ),
          if (_expected(i) case final x?) ...[
            const SizedBox(height: 10),
            Text(x, style: AppText.body(t)),
          ],
          if (i.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(i.note, style: AppText.sub(t)),
          ],
          const SizedBox(height: 8),
          Text(
            i.amountsMissing
                ? 'Tap Edit to add what you’ve invested and what it’s worth now.'
                : i.valueUpdated != null
                ? 'Value updated ${fmtDate(i.valueUpdated)}'
                : 'Value not updated yet',
            style: AppText.sub(t),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SmallButton(
                'Add money',
                filled: true,
                onPressed: () async {
                  final a = await askAmount(
                    context,
                    title: 'Add money to ${i.name}',
                    message: i.fromSalary
                        ? 'Adds to invested and worth now. It comes from your salary, so nothing is logged as spending.'
                        : 'Adds to invested and worth now, and logs an Investments entry.',
                    initial: i.monthly,
                  );
                  if (a == null) return;
                  final logged = await repo.addMoneyToInvestment(i.id!, a);
                  if (context.mounted) {
                    showToast(
                      context,
                      logged
                          ? 'Added ${inr(a)} to ${i.name}.'
                          : 'Added ${inr(a)} to ${i.name}. It came from salary, so nothing was logged as spending.',
                    );
                  }
                },
              ),
              SmallButton(
                'Update value',
                onPressed: () async {
                  final a = await askAmount(
                    context,
                    title: 'What is ${i.name} worth now?',
                    initial: i.currentValue,
                    allowZero: true,
                  );
                  if (a == null) return;
                  await repo.updateInvestmentValue(i.id!, a);
                  if (context.mounted) {
                    showToast(context, '${i.name} is now worth ${inr(a)}.');
                  }
                },
              ),
              SmallButton(
                'Edit',
                onPressed: () => pushPage<void>(
                  context,
                  InvestmentForm(editing: i),
                  fullscreen: true,
                ),
              ),
              SmallButton(
                'Delete',
                destructive: true,
                onPressed: () async {
                  if (await confirm(
                    context,
                    title: 'Delete ${i.name}?',
                    message:
                        'Its value history is removed too. Log entries stay.',
                  )) {
                    await repo.deleteInvestment(i.id!);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _units(double u) {
  final s = u.toStringAsFixed(4);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}
