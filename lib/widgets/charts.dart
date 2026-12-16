/// Charts for the Summary and Loans tabs. They animate in, respond to taps,
/// follow the theme, and show a friendly hint when empty.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fl_chart/fl_chart.dart';

import '../icons.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import 'common.dart';

/// Picks a colour per key: its category colour, or the next unused fallback,
/// so no two slices/bars share a colour.
List<Color> distinctColors(List<String> keys, {Color? accent}) {
  final used = <int>{};
  final out = <Color>[];
  var fb = 0;
  for (final k in keys) {
    var c = categoryStyles[k]?.color;
    if (c == null || used.contains(c.toARGB32())) {
      c = null;
      while (fb < chartFallbackPalette.length) {
        final cand = chartFallbackPalette[fb++];
        if (!used.contains(cand.toARGB32())) {
          c = cand;
          break;
        }
      }
      c ??= HSLColor.fromAHSL(
        1,
        (out.length * 47) % 360.0,
        0.55,
        0.5,
      ).toColor();
    }
    used.add(c.toARGB32());
    out.add(c);
  }
  return out;
}

class ChartEmpty extends StatelessWidget {
  const ChartEmpty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: [
          Icon(CupertinoIcons.chart_bar, color: t.secondaryText, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: t.secondaryText, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal bars, one per key. Tap a bar to highlight it.
class BarList extends StatefulWidget {
  const BarList({
    super.key,
    required this.data,
    this.amountColor,
    this.colorByCategory = true,
    this.empty = 'Nothing logged yet.',
  });
  final List<MapEntry<String, double>> data;
  final Color? amountColor;
  final bool colorByCategory;
  final String empty;
  @override
  State<BarList> createState() => _BarListState();
}

class _BarListState extends State<BarList> {
  int? _selected;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    if (widget.data.isEmpty) return ChartEmpty(widget.empty);
    final max = widget.data.map((e) => e.value).fold<double>(1, math.max);
    final total = widget.data.fold<double>(0, (s, e) => s + e.value);
    final colors = widget.colorByCategory
        ? distinctColors([for (final e in widget.data) e.key])
        : null;
    return Column(
      children: [
        for (var i = 0; i < widget.data.length; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _selected = _selected == i ? null : i),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _selected == null || _selected == i ? 1 : 0.45,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.data[i].key,
                            style: TextStyle(color: t.text, fontSize: 15),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_selected == i)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              '${(widget.data[i].value / total * 100).toStringAsFixed(0)}%',
                              style: AppText.small(t),
                            ),
                          ),
                        Text(
                          inr(widget.data[i].value),
                          style: AppText.amount(
                            t,
                            color: widget.amountColor,
                            size: 15,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ProgressBar(
                      widget.data[i].value / max,
                      color: colors?[i] ?? t.accent,
                      height: 9,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Donut of the 7 biggest + "Others", total in the middle, legend below.
class DonutChart extends StatefulWidget {
  const DonutChart({super.key, required this.data});
  final List<MapEntry<String, double>> data;
  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    if (widget.data.isEmpty) return const ChartEmpty('Nothing logged yet.');
    final top = widget.data.take(7).toList();
    if (widget.data.length > 7) {
      top.add(
        MapEntry('Others', widget.data.skip(7).fold(0, (s, e) => s + e.value)),
      );
    }
    final total = top.fold<double>(0, (s, e) => s + e.value);
    final colors = distinctColors([for (final e in top) e.key]);
    final sel = _touched;
    return Column(
      children: [
        SizedBox(
          height: 190,
          child: Stack(
            alignment: Alignment.center,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, k, _) => PieChart(
                  PieChartData(
                    startDegreeOffset: -90,
                    sectionsSpace: top.length > 1 ? 2 : 0,
                    centerSpaceRadius: 58,
                    pieTouchData: PieTouchData(
                      touchCallback: (e, r) {
                        if (!e.isInterestedForInteractions ||
                            r?.touchedSection == null) {
                          return;
                        }
                        final i = r!.touchedSection!.touchedSectionIndex;
                        if (i >= 0) {
                          setState(() => _touched = _touched == i ? null : i);
                        }
                      },
                    ),
                    sections: [
                      for (var i = 0; i < top.length; i++)
                        PieChartSectionData(
                          value: top[i].value * k + 0.0001,
                          color: colors[i],
                          radius: sel == i ? 34 : 26,
                          showTitle: false,
                        ),
                      if (k < 1)
                        PieChartSectionData(
                          value: total * (1 - k),
                          color: t.fill,
                          radius: 26,
                          showTitle: false,
                        ),
                    ],
                  ),
                  duration: const Duration(milliseconds: 250),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 108),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      sel == null ? 'Total' : top[sel].key,
                      style: AppText.small(t),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        inr(sel == null ? total : top[sel].value),
                        style: AppText.amount(t, size: 17),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < top.length; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _touched = _touched == i ? null : i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: colors[i],
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      top[i].key,
                      style: TextStyle(
                        color: t.text,
                        fontSize: 14,
                        fontWeight: sel == i
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(top[i].value / total * 100).toStringAsFixed(0)}%',
                    style: AppText.small(t),
                  ),
                  const SizedBox(width: 10),
                  // Big amounts shrink to fit instead of overflowing.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        inr(top[i].value),
                        style: AppText.amount(t, size: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Bars or donut, animating between them.
class CategoryChart extends StatelessWidget {
  const CategoryChart({
    super.key,
    required this.data,
    required this.donut,
    this.amountColor,
  });
  final List<MapEntry<String, double>> data;
  final bool donut;
  final Color? amountColor;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 300),
    transitionBuilder: (c, a) => FadeTransition(
      opacity: a,
      child: SizeTransition(sizeFactor: a, child: c),
    ),
    child: donut && data.isNotEmpty
        ? DonutChart(key: const ValueKey('donut'), data: data)
        : BarList(
            key: const ValueKey('bars'),
            data: data,
            amountColor: amountColor,
          ),
  );
}

class LineSeries {
  const LineSeries({
    required this.values,
    required this.color,
    this.dots = false,
    this.dashed = false,
    this.fill = false,
    this.label = '',
    this.start = 0,
  });
  final List<double> values;

  /// X index of the first value (a line that begins part-way along).
  final int start;
  final Color color;
  final bool dots;
  final bool dashed;
  final bool fill;
  final String label;
}

/// A themed line chart with month/day labels and tap-to-see values.
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.series,
    required this.labels,
    this.height = 190,
    this.xCount,
  });
  final List<LineSeries> series;

  /// Label for each x index ('' = none).
  final List<String> labels;
  final double height;
  final int? xCount;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final n = xCount ?? labels.length;
    final maxY =
        [for (final s in series) ...s.values].fold<double>(1, math.max) * 1.12;
    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: math.max(1, n - 1).toDouble(),
          minY: 0,
          maxY: maxY,
          clipData: const FlClipData.all(),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 2,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: t.separator, strokeWidth: 0.5, dashArray: [2, 4]),
          ),
          borderData: FlBorderData(
            show: true,
            border: Border(bottom: BorderSide(color: t.separator)),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 46,
                interval: maxY / 2,
                getTitlesWidget: (v, meta) => v == 0 || v > maxY * 0.98
                    ? const SizedBox.shrink()
                    : SideTitleWidget(
                        meta: meta,
                        child: Text(_compact(v), style: AppText.small(t)),
                      ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: 1,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i < 0 ||
                      i >= labels.length ||
                      labels[i].isEmpty ||
                      v != i.toDouble()) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    fitInside: SideTitleFitInsideData.fromTitleMeta(
                      meta,
                      distanceFromEdge: 0,
                    ),
                    child: Text(labels[i], style: AppText.small(t)),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) =>
                  t.isDark ? const Color(0xFF3A3A3C) : const Color(0xFF1C1C1E),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${series[s.barIndex].label.isNotEmpty ? '${series[s.barIndex].label} ' : ''}${inr(s.y)}',
                    TextStyle(
                      color: series[s.barIndex].color.computeLuminance() < 0.08
                          ? const Color(0xFFFFFFFF)
                          : series[s.barIndex].color,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            for (final s in series)
              LineChartBarData(
                spots: [
                  for (var i = 0; i < s.values.length; i++)
                    FlSpot((s.start + i).toDouble(), s.values[i]),
                ],
                color: s.color,
                barWidth: 2.5,
                isCurved: false,
                isStrokeCapRound: true,
                dashArray: s.dashed ? [5, 5] : null,
                dotData: FlDotData(
                  show: s.dots || s.values.length == 1,
                  getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                    radius: 3,
                    color: s.color,
                    strokeWidth: 0,
                  ),
                ),
                belowBarData: BarAreaData(
                  show: s.fill,
                  color: s.color.withValues(alpha: 0.14),
                ),
              ),
          ],
        ),
        duration: const Duration(milliseconds: 500),
      ),
    );
  }
}

/// "1.2L", "45k" for axis labels.
String _compact(double v) {
  if (v >= 10000000) return '₹${(v / 10000000).toStringAsFixed(1)}Cr';
  if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
  if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(0)}k';
  return '₹${v.toStringAsFixed(0)}';
}

/// Legend row: coloured dash, label, bold amount.
class LegendRow extends StatelessWidget {
  const LegendRow({super.key, required this.items, this.dashed = const {}});
  final List<(Color, String, String)> items;

  /// Indexes of [items] whose line is dashed on the chart.
  final Set<int> dashed;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    Widget dash(Color c, double w) => Container(
      width: w,
      height: 3,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        for (final (k, (c, label, value)) in items.indexed)
          Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SizedBox(
                      width: 14,
                      child: dashed.contains(k)
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [dash(c, 5), dash(c, 5)],
                            )
                          : dash(c, 14),
                    ),
                  ),
                ),
                TextSpan(
                  text: '$label ',
                  style: TextStyle(color: t.secondaryText, fontSize: 13),
                ),
                TextSpan(
                  text: value,
                  style: TextStyle(
                    color: t.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 24-month projection: what's owed (red) and savings (green).
class NetWorthProjection extends StatelessWidget {
  const NetWorthProjection({
    super.key,
    required this.debt,
    required this.savings,
    required this.startMonth,
  });
  final List<double> debt;
  final List<double> savings;
  final String startMonth;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final n = debt.length;
    final labels = [
      for (var k = 0; k < n; k++)
        (k == 0 || k == 12 || k == n - 1)
            ? fmtMonth(addMonths(startMonth, k))
            : '',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Owe ${inr(debt.first)}',
                style: TextStyle(
                  color: t.moneyOut,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
            Expanded(
              child: Text(
                'Saved ${inr(savings.last)}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: t.moneyIn,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TrendChart(
          height: 180,
          labels: labels,
          series: [
            LineSeries(values: debt, color: t.moneyOut, label: 'Owe'),
            LineSeries(values: savings, color: t.moneyIn, label: 'Saved'),
          ],
        ),
      ],
    );
  }
}
