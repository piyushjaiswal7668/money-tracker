import 'package:cupertino_ui/cupertino_ui.dart';

import '../data/logic.dart';
import '../data/repository.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';
import 'account_screen.dart';

class SummaryData {
  SummaryData({
    required this.outCats,
    required this.inCats,
    required this.toParties,
    required this.fromParties,
    required this.accounts,
    required this.trend,
    required this.daily,
    required this.prevDaily,
    required this.family,
    required this.balances,
  });
  final Sums outCats, inCats, toParties, fromParties, accounts;
  final List<({String month, double inn, double out})> trend;
  final List<double> daily, prevDaily;
  final ({double total, int days}) family;

  /// All-time balance of each account money comes into.
  final List<AccountSummary> balances;
}

class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key});
  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  String _month = currentMonth();

  Future<SummaryData> _load(Repository r) async => SummaryData(
    outCats: await r.sumByCategory(_month, 'out'),
    inCats: await r.sumByCategory(_month, 'in'),
    toParties: await r.topParties(_month, 'out'),
    fromParties: await r.topParties(_month, 'in'),
    accounts: await r.sumByAccount(_month),
    trend: await r.last12(_month),
    daily: await r.dailyOut(_month),
    prevDaily: await r.dailyOut(addMonths(_month, -1)),
    family: await r.familyMoney(_month),
    balances: await r.accountBalances(),
  );

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final t = context.colors;
    final donut = app.chartMode == 'donut';
    return TabPage(
      title: 'Summary',
      children: [
        const TipCard(
          tab: 'summary',
          text: 'Pick a month to see where your money went. Tap a bar or slice to see its share.',
        ),
        const SectionHeader('Month'),
        Group(
          children: [
            FieldRow(
              label: 'Showing',
              child: PickerValue(
                text: fmtMonth(_month),
                semanticLabel: 'Month',
                onTap: () async {
                  final p = _month.split('-');
                  final d = await pickDate(
                    context,
                    DateTime(int.parse(p[0]), int.parse(p[1])),
                    monthOnly: true,
                    title: 'Month',
                  );
                  if (d != null) setState(() => _month = ym(d));
                },
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoSlidingSegmentedControl<String>(
            groupValue: donut ? 'donut' : 'bars',
            backgroundColor: t.fill,
            thumbColor: t.isDark ? const Color(0xFF636366) : t.card,
            children: {
              'bars': Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Bars',
                  style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                ),
              ),
              'donut': Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Donut',
                  style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                ),
              ),
            },
            onValueChanged: (v) => app.setChartMode(v ?? 'bars'),
          ),
        ),
        DataBuilder<SummaryData>(
          deps: [_month],
          load: _load,
          builder: (context, d) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Where the money went'),
              AppCard(
                child: CategoryChart(
                  data: d.outCats,
                  donut: donut,
                  amountColor: t.moneyOut,
                ),
              ),
              const SectionHeader('Who you paid'),
              AppCard(
                child: BarList(
                  data: d.toParties,
                  amountColor: t.moneyOut,
                  colorByCategory: false,
                  empty: 'Add “Paid to” on entries to see who gets your money.',
                ),
              ),
              const SectionHeader('Where it came from'),
              AppCard(
                child: CategoryChart(
                  data: d.inCats,
                  donut: donut,
                  amountColor: t.moneyIn,
                ),
              ),
              const SectionHeader('Who paid you'),
              AppCard(
                child: BarList(
                  data: d.fromParties,
                  amountColor: t.moneyIn,
                  colorByCategory: false,
                  empty: 'Add “From” on money in to see who paid you.',
                ),
              ),
              const SectionHeader('Last 12 months'),
              AppCard(child: _Trend(d: d)),
              const SectionHeader('Spending through the month'),
              AppCard(
                child: _ThroughMonth(d: d, month: _month),
              ),
              if (d.balances.isNotEmpty) ...[
                const SectionHeader('Account balances (all time)'),
                Group(
                  children: [
                    for (final a in d.balances)
                      RowTile(
                        title: a.name,
                        subtitle: 'In ${inr(a.inn)} · Spent ${inr(a.out)}',
                        trailing: Text(
                          inr(a.left),
                          style: AppText.amount(
                            t,
                            color: a.left < 0 ? t.moneyOut : t.text,
                          ),
                        ),
                        chevron: true,
                        onTap: () => pushPage<void>(
                          context,
                          AccountScreen(account: a.name),
                        ),
                      ),
                  ],
                ),
              ],
              const SectionHeader('Paid from (bank, cash, cards)'),
              AppCard(
                child: BarList(
                  data: d.accounts,
                  amountColor: t.moneyOut,
                  colorByCategory: false,
                ),
              ),
              const SectionHeader('Family money'),
              AppCard(
                child: _Family(d: d, month: _month),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Trend extends StatelessWidget {
  const _Trend({required this.d});
  final SummaryData d;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final ins = [for (final m in d.trend) m.inn];
    final outs = [for (final m in d.trend) m.out];
    final ti = ins.fold<double>(0, (a, b) => a + b),
        to = outs.fold<double>(0, (a, b) => a + b);
    if (ti == 0 && to == 0) {
      return const ChartEmpty(
        'Your money in and out for each month will show here once you add entries.',
      );
    }
    final narrow = MediaQuery.of(context).size.width < 420;
    final labels = [
      for (var i = 0; i < d.trend.length; i++)
        (!narrow || i.isOdd || i == 11) ? shortMonth(d.trend[i].month) : '',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LegendRow(
          items: [
            (t.moneyIn, 'Money in', inr(ti)),
            (t.moneyOut, 'Money out', inr(to)),
          ],
        ),
        const SizedBox(height: 10),
        TrendChart(
          labels: labels,
          series: [
            LineSeries(values: ins, color: t.moneyIn, dots: true, label: 'In'),
            LineSeries(
              values: outs,
              color: t.moneyOut,
              dots: true,
              label: 'Out',
            ),
          ],
        ),
      ],
    );
  }
}

class _ThroughMonth extends StatelessWidget {
  const _ThroughMonth({required this.d, required this.month});
  final SummaryData d;
  final String month;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final dim = d.daily.length;
    final isNow = month == currentMonth();
    final upto = isNow ? clock().day : dim;
    List<double> running(List<double> xs, int len) {
      var s = 0.0;
      return [for (var i = 0; i < len && i < xs.length; i++) s += xs[i]];
    }

    final now = running(d.daily, upto);
    final before = running(
      d.prevDaily,
      dim < d.prevDaily.length ? dim : d.prevDaily.length,
    );
    final prev = addMonths(month, -1);
    if ((now.isEmpty || now.last == 0) &&
        (before.isEmpty || before.last == 0)) {
      return const ChartEmpty(
        'Your running total of spending will show here, day by day.',
      );
    }
    final labels = [
      for (var i = 0; i < dim; i++)
        ([0, 7, 14, 21].contains(i) || i == dim - 1) ? '${i + 1}' : '',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LegendRow(
          items: [
            (
              t.accent,
              fmtMonth(month),
              '${inr(now.isEmpty ? 0 : now.last)}${isNow ? ' so far' : ''}',
            ),
            (
              t.secondaryText,
              fmtMonth(prev),
              inr(before.isEmpty ? 0 : before.last),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TrendChart(
          xCount: dim,
          labels: labels,
          series: [
            LineSeries(
              values: before,
              color: t.secondaryText,
              dashed: true,
              label: fmtMonth(prev),
            ),
            LineSeries(
              values: now,
              color: t.accent,
              fill: true,
              label: fmtMonth(month),
            ),
          ],
        ),
      ],
    );
  }
}

class _Family extends StatelessWidget {
  const _Family({required this.d, required this.month});
  final SummaryData d;
  final String month;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final dim = daysInMonth(month);
    final target = dim * 1000.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: inr(d.family.total),
                style: AppText.amount(t, color: t.moneyIn),
              ),
              TextSpan(
                text: ' received on ${d.family.days} of $dim days',
                style: AppText.body(t),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text('₹1,000 a day would be ${inr(target)}', style: AppText.sub(t)),
        const SizedBox(height: 8),
        ProgressBar(d.family.total / target),
      ],
    );
  }
}
