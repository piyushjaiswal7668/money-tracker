/// One account as a pot: what came in, what was spent from it, what's left,
/// and a statement to send to whoever asks (e.g. family money).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/logic.dart';
import '../icons.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.account});
  final String account;
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountData {
  _AccountData(this.entries, this.months);
  final List<Entry> entries;
  final List<String> months;
}

class _AccountScreenState extends State<AccountScreen> {
  /// null means all time.
  String? _month;

  String get _period => _month == null ? 'All time' : fmtMonth(_month);

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return SubPage(
      title: widget.account,
      children: [
        DataBuilder<_AccountData>(
          deps: [_month],
          load: (r) async => _AccountData(
            await r.accountEntries(widget.account, month: _month),
            await r.accountMonths(widget.account),
          ),
          builder: (context, d) {
            final s = summarizeAccounts(d.entries)
                .where((a) => a.name == widget.account)
                .firstOrNull;
            final inn = s?.inn ?? 0, out = s?.out ?? 0;
            final periods = [null, ...d.months];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                Group(
                  children: [
                    FieldRow(
                      label: 'Showing',
                      child: PickerValue(
                        text: _period,
                        onTap: () async {
                          final i = await pickFromList(
                            context,
                            [
                              for (final m in periods)
                                m == null ? 'All time' : fmtMonth(m),
                            ],
                            periods.indexOf(_month),
                            title: 'Showing',
                          );
                          if (i != null) setState(() => _month = periods[i]);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Row(
                    children: [
                      _Figure('Came in', inn, t.moneyIn),
                      _Figure('Spent', out, t.moneyOut),
                      _Figure(
                        'Left',
                        inn - out,
                        inn - out < 0 ? t.moneyOut : t.text,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Money in counts here when “Received in” is ${widget.account}; money out when “Paid from” is ${widget.account}.',
                  style: AppText.small(t),
                ),
                const SectionHeader('Spent on'),
                AppCard(
                  child: BarList(
                    data: spentByCategory(d.entries),
                    amountColor: t.moneyOut,
                    empty: 'Nothing paid from ${widget.account} yet.',
                  ),
                ),
                const SectionHeader('Entries'),
                if (d.entries.isEmpty)
                  Text('No entries for $_period.', style: AppText.sub(t))
                else
                  Group(
                    children: [
                      for (final e in d.entries)
                        RowTile(
                          leading: IconTile(
                            categoryStyle(e.category),
                            semantic: e.category,
                          ),
                          title: e.party.isNotEmpty ? e.party : e.category,
                          subtitle: [
                            fmtDate(e.date),
                            if (e.party.isNotEmpty) e.category,
                            if (e.note.isNotEmpty) e.note,
                          ].join(' · '),
                          trailing: Text(
                            '${e.isIn ? '+' : '−'}${inr2(e.amount)}',
                            style: AppText.amount(
                              t,
                              color: e.isIn ? t.moneyIn : t.moneyOut,
                            ),
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 16),
                PrimaryButton(
                  'Share statement',
                  icon: CupertinoIcons.square_arrow_up,
                  onPressed: d.entries.isEmpty
                      ? null
                      : () {
                          final box = context.findRenderObject() as RenderBox?;
                          SharePlus.instance.share(
                            ShareParams(
                              text: accountStatement(
                                account: widget.account,
                                period: _period,
                                entries: d.entries,
                              ),
                              subject: '${widget.account} · $_period',
                              sharePositionOrigin: box == null
                                  ? null
                                  : box.localToGlobal(Offset.zero) & box.size,
                            ),
                          );
                        },
                ),
                const SizedBox(height: 24),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.sub(t)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(inr(value), style: AppText.amount(t, color: color)),
          ),
        ],
      ),
    );
  }
}
