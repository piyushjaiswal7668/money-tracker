import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../data/logic.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';
import 'wealth_forms.dart';
import 'wealth_screen.dart' show KvGrid;

/// One investment in full: what's in it, what it's worth, the return so far,
/// what it's expected to reach, and a graph of its growth.
class InvestmentScreen extends StatelessWidget {
  const InvestmentScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context) {
    return DataBuilder<
      ({Investment? inv, List<({String date, double value})> history})
    >(
      load: (r) async {
        final inv = (await r.investments()).where((i) => i.id == id);
        return (
          inv: inv.firstOrNull,
          history: inv.isEmpty
              ? <({String date, double value})>[]
              : await r.valueHistory(id),
        );
      },
      builder: (context, d) {
        final i = d.inv;
        if (i == null) {
          return const SubPage(title: 'Investment', children: []);
        }
        return SubPage(
          title: i.name,
          children: [
            const SizedBox(height: 8),
            _Body(inv: i, history: d.history),
          ],
        );
      },
    );
  }
}

/// The month this growth graph and the expected return run to: maturity,
/// else the last payment, else 10 years from now.
String investmentHorizon(Investment i, String now) {
  final m = i.maturityMonth ?? i.payUntilMonth;
  return m != null && m.compareTo(now) > 0 ? m : addMonths(now, 120);
}

class _Body extends StatelessWidget {
  const _Body({required this.inv, required this.history});
  final Investment inv;
  final List<({String date, double value})> history;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final i = inv;
    final now = currentMonth();
    final e = estimateInvestment(i, now);
    final monthly = i.monthly ?? 0;
    final until = investmentHorizon(i, now);
    final g = i.growthPct;
    final expected = projectInvestment(i, now, monthsUntil(now, until));
    final putIn = investedBy(i, now, until);
    final pct = i.gainPct;
    final stale = _daysSince(i.valueUpdated);

    final facts = [
      if (i.fundName.isNotEmpty) i.fundName,
      i.type,
      if (monthly > 0) '${inr(monthly)} a month${i.paused ? ' (paused)' : ''}',
      if (i.startMonth != null) 'started ${fmtMonth(i.startMonth)}',
      if (i.payUntilMonth != null && monthly > 0)
        'paying until ${fmtMonth(i.payUntilMonth)}',
      if (i.maturityMonth != null) 'matures ${fmtMonth(i.maturityMonth)}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(facts.join(' · '), style: AppText.sub(t)),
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
                    i.currentValue == null
                        ? 'Add amount'
                        : inr(i.currentValue!),
                    i.currentValue == null ? t.accentText : null,
                  ),
                  if (i.amountsMissing)
                    ('Return so far', '–', null)
                  else
                    (
                      'Return so far',
                      '${signedInr(i.gain)}${pct != null ? ' (${pct.toStringAsFixed(1)}%)' : ''}',
                      i.gain < 0 ? t.moneyOut : t.moneyIn,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                i.amountsMissing
                    ? 'Tap Edit to add what you’ve invested and what it’s worth now.'
                    : i.valueUpdated == null
                    ? 'Real value not updated yet.'
                    : 'Real value from ${fmtDate(i.valueUpdated)}.',
                style: AppText.sub(t),
              ),
              if (i.startMonth == null)
                Text(
                  'Add the month you started in Edit.',
                  style: AppText.sub(t).copyWith(color: t.accentText),
                ),
            ],
          ),
        ),
        if (e != null) ...[
          const SectionHeader('Estimated today'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KvGrid(
                  items: [
                    ('Invested', '≈ ${inr(e.invested)}', null),
                    ('Worth', '≈ ${inr(e.value)}', null),
                    (
                      'Return',
                      signedInr(e.value - e.invested),
                      e.value < e.invested ? t.moneyOut : t.moneyIn,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${e.months == 0 ? 'Payments ended ${fmtMonth(i.payEnd)}; grown' : '${e.months} ${e.months == 1 ? 'month' : 'months'} of ${inr(monthly)} added'} since the real value'
                  '${g != null ? ', growing at ${_rate(g)} a year' : ''}. Update the real value to correct it.',
                  style: AppText.sub(t),
                ),
              ],
            ),
          ),
        ],
        if (stale != null && stale > 7 && !i.amountsMissing && !i.fromSalary)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              'Real value is $stale days old. Updating it once a week keeps this accurate.',
              style: AppText.sub(t).copyWith(color: t.accentText),
            ),
          ),
        const SectionHeader('Expected'),
        AppCard(
          child: i.amountsMissing || g == null
              ? Text(
                  i.amountsMissing
                      ? 'Add what you’ve invested and what it’s worth now'
                            '${g == null ? ', and the growth you expect a year,' : ''}'
                            ' (Edit) to see what this may reach.'
                      : 'Set the growth you expect a year (Edit) to see what this may reach.',
                  style: AppText.body(t),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KvGrid(
                      items: [
                        ('By ${fmtMonth(until)}', inr(expected), null),
                        ('You put in', inr(putIn), null),
                        (
                          'Expected return',
                          signedInr(expected - putIn),
                          expected < putIn ? t.moneyOut : t.moneyIn,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${['At ${_rate(g)} a year', if (monthly > 0 && !i.paused) 'adding ${inr(monthly)} a month${i.payEnd != null ? ' until ${fmtMonth(i.payEnd)}' : ''}', if (monthly > 0 && !i.paused && i.payUntilMonth != null && i.maturityMonth != null && i.payEnd != i.maturityMonth) 'then growing until it matures in ${fmtMonth(i.maturityMonth)}', if (i.paused) 'with nothing added while paused'].join(', ')}. Markets go up and down; this is a guide, not a promise.',
                      style: AppText.sub(t),
                    ),
                  ],
                ),
        ),
        const SectionHeader('Growth'),
        AppCard(
          child: _GrowthChart(inv: i, history: history, until: until),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: investmentActions(context, i, detail: true),
        ),
        if (i.note.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(i.note, style: AppText.sub(t)),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

String _rate(double g) =>
    '${g == g.roundToDouble() ? g.toStringAsFixed(0) : g}%';

int? _daysSince(String? ymdDate) {
  final d = parseYmd(ymdDate);
  if (d == null) return null;
  final n = clock();
  return DateTime(n.year, n.month, n.day).difference(d).inDays;
}

/// Real values so far (solid) and the expected path ahead (dashed), with
/// what's been put in for comparison. A switch picks how far it runs: the
/// next [_nearMonths] months (so recent values stay readable), until
/// payments stop, or until it matures. The shortest is shown first.
class _GrowthChart extends StatefulWidget {
  const _GrowthChart({
    required this.inv,
    required this.history,
    required this.until,
  });
  final Investment inv;
  final List<({String date, double value})> history;
  final String until;

  @override
  State<_GrowthChart> createState() => _GrowthChartState();
}

const _nearMonths = 60;

class _GrowthChartState extends State<_GrowthChart> {
  /// Months ahead the user picked, or null for the shortest range.
  int? _pick;

  /// The ranges worth offering, shortest first, as (top line, bottom line,
  /// months ahead).
  List<(String, String, int)> _ranges(Investment i, String now) {
    final toEnd = monthsUntil(now, widget.until);
    final out = <(String, String, int)>[
      if (toEnd > _nearMonths) ('Next', '5 years', _nearMonths),
    ];
    final p = i.payUntilMonth;
    if (p != null) {
      final m = monthsUntil(now, p);
      if (m > 0 && m < toEnd && m != _nearMonths) {
        out.add(('Paying until', fmtMonth(p), m));
      }
    }
    out.add((
      i.maturityMonth != null ? 'Matures' : 'Until',
      fmtMonth(widget.until),
      toEnd,
    ));
    out.sort((a, b) => a.$3.compareTo(b.$3));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final i = widget.inv;
    final history = widget.history;
    final now = currentMonth();
    // Start at the first real value, the start month, or a year back.
    var first = history.isNotEmpty
        ? history.first.date.substring(0, 7)
        : (i.startMonth ?? now);
    if (first.compareTo(now) > 0) first = now;
    final past = monthsUntil(first, now);
    final ranges = _ranges(i, now);
    final ahead = ranges.any((r) => r.$3 == _pick) ? _pick! : ranges.first.$3;
    final until = addMonths(now, ahead);
    final n = past + ahead + 1;

    // Actual: the latest real value in each month, carried forward.
    final actual = <double>[];
    var last = history.isEmpty ? i.worthAmount : history.first.value;
    var h = 0;
    for (var k = 0; k <= past; k++) {
      final month = addMonths(first, k);
      while (h < history.length &&
          history[h].date.substring(0, 7).compareTo(month) <= 0) {
        last = history[h].value;
        h++;
      }
      actual.add(last);
    }
    if (actual.isNotEmpty && history.isEmpty) actual.last = i.worthAmount;

    final expected = [
      for (var k = 0; k <= ahead; k++) projectInvestment(i, now, k),
    ];
    final putIn = [
      for (var k = 0; k <= ahead; k++) investedBy(i, now, addMonths(now, k)),
    ];

    // Without the real amounts the graph would start from ₹0 and mislead.
    if (i.amountsMissing) {
      return Text(
        'Add what you’ve invested and what it’s worth now (Edit or Update value) to see the graph.',
        style: AppText.body(t),
      );
    }

    final step = math.max(1, (n / 4).ceil());
    final labels = [
      for (var k = 0; k < n; k++)
        k == past ||
                k == n - 1 ||
                (k % step == 0 && (k - past).abs() >= step && n - 1 - k >= step)
            ? shortMonthYear(addMonths(first, k))
            : '',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ranges.length > 1) ...[
          CupertinoSlidingSegmentedControl<int>(
            groupValue: ahead,
            backgroundColor: t.fill,
            thumbColor: t.isDark ? const Color(0xFF636366) : t.card,
            children: {
              for (final (top, bottom, months) in ranges)
                months: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$top\n',
                          style: TextStyle(
                            color: t.secondaryText,
                            fontSize: 12,
                          ),
                        ),
                        TextSpan(
                          text: bottom,
                          style: TextStyle(
                            color: t.text,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
            },
            onValueChanged: (v) => setState(() => _pick = v),
          ),
          const SizedBox(height: 12),
        ],
        TrendChart(
          height: 200,
          labels: labels,
          xCount: n,
          series: [
            LineSeries(
              values: actual,
              color: t.moneyIn,
              fill: true,
              label: 'Value',
            ),
            if (ahead > 0)
              LineSeries(
                values: expected,
                color: t.moneyIn,
                dashed: true,
                start: past,
                label: 'Expected',
              ),
            if (ahead > 0)
              LineSeries(
                values: putIn,
                color: t.secondaryText,
                dashed: true,
                start: past,
                label: 'Put in',
              ),
          ],
        ),
        const SizedBox(height: 8),
        LegendRow(
          dashed: const {1, 2},
          items: [
            (t.moneyIn, 'Value now', inr(worthToday(i, now))),
            if (ahead > 0)
              (t.moneyIn, 'Expected ${fmtMonth(until)}', inr(expected.last)),
            if (ahead > 0) (t.secondaryText, 'Put in', inr(putIn.last)),
          ],
        ),
      ],
    );
  }
}

/// "Mar 27" for graph labels.
String shortMonthYear(String month) =>
    '${shortMonth(month)} ${month.substring(2, 4)}';

/// The buttons shown on an investment card and its page.
List<Widget> investmentActions(
  BuildContext context,
  Investment i, {
  bool detail = false,
}) {
  final repo = context.appRead.repo;
  final monthly = i.monthly ?? 0;
  return [
    if (!detail)
      SmallButton(
        'Details',
        filled: true,
        onPressed: () => pushPage<void>(context, InvestmentScreen(id: i.id!)),
      ),
    SmallButton(
      'Update value',
      filled: detail,
      onPressed: () => updateInvestmentValueFlow(context, i),
    ),
    SmallButton(
      'Add money',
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
    if (monthly > 0 && !i.fromSalary)
      SmallButton(
        i.paused ? 'Resume' : 'Pause',
        onPressed: () async {
          final pause = !i.paused;
          if (pause &&
              !await confirm(
                context,
                title: 'Pause ${i.name}?',
                message:
                    'It stops adding ${inr(monthly)} a month until you resume. What it built up so far is kept.',
                action: 'Pause',
                destructive: false,
              )) {
            return;
          }
          await repo.setInvestmentPaused(i.id!, pause);
          if (context.mounted) {
            showToast(
              context,
              pause ? '${i.name} paused.' : '${i.name} is running again.',
            );
          }
        },
      ),
    SmallButton(
      'Edit',
      onPressed: () =>
          pushPage<void>(context, InvestmentForm(editing: i), fullscreen: true),
    ),
    SmallButton(
      'Delete',
      destructive: true,
      onPressed: () async {
        if (await confirm(
          context,
          title: 'Delete ${i.name}?',
          message: 'Its value history is removed too. Log entries stay.',
        )) {
          await repo.deleteInvestment(i.id!);
          if (detail && context.mounted) Navigator.of(context).pop();
        }
      },
    ),
  ];
}

/// Asks for the real value. For a running SIP or ULIP, the months added since
/// the last update are saved as invested too.
Future<void> updateInvestmentValueFlow(
  BuildContext context,
  Investment i,
) async {
  final Repository repo = context.appRead.repo;
  final e = estimateInvestment(i, currentMonth());
  final a = await askAmount(
    context,
    title: 'What is ${i.name} worth now?',
    message: e == null
        ? 'Check your app or statement for today’s value.'
        : 'Invested becomes ${inr(e.invested)}, counting ${e.months} ${e.months == 1 ? 'month' : 'months'} of ${inr(i.monthly!)} since the last update.',
    initial: e?.value ?? i.currentValue,
    allowZero: true,
  );
  if (a == null) return;
  await repo.updateInvestmentValue(i.id!, a, invested: e?.invested);
  if (context.mounted) {
    showToast(context, '${i.name} is now worth ${inr(a)}.');
  }
}
