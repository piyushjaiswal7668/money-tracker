import 'package:cupertino_ui/cupertino_ui.dart';

import '../data/logic.dart';
import '../icons.dart';
import '../models/catalog.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  @override
  State<BillsScreen> createState() => _BillsScreenState();

  static void _openForm(BuildContext context) =>
      pushPage<void>(context, const _BillForm(), fullscreen: true);
}

class _BillsScreenState extends State<BillsScreen> {
  /// Null means "this month", so the tab follows the calendar.
  String? _picked;

  void _step(int n) =>
      setState(() => _picked = addMonths(_picked ?? currentMonth(), n));

  static void _openForm(BuildContext context) => BillsScreen._openForm(context);

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final month = _picked ?? currentMonth();
    final isNow = month == currentMonth();
    return TabPage(
      title: 'Bills',
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () => _openForm(context),
        child: Semantics(
          label: 'Add a bill',
          child: Icon(CupertinoIcons.add, color: t.accentText, size: 28),
        ),
      ),
      children: [
        const TipCard(
          tab: 'bills',
          text: 'Tap the circle when a bill is paid. Card bills are counted when you pay the card bill.',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () => _step(-1),
              child: Semantics(
                label: 'Previous month',
                child: Icon(CupertinoIcons.chevron_left, color: t.accentText),
              ),
            ),
            Expanded(
              child: GestureDetector(
                onTap: isNow ? null : () => setState(() => _picked = null),
                child: Text(
                  isNow ? fmtMonth(month) : '${fmtMonth(month)} · back to now',
                  textAlign: TextAlign.center,
                  style: AppText.title(t),
                ),
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () => _step(1),
              child: Semantics(
                label: 'Next month',
                child: Icon(CupertinoIcons.chevron_right, color: t.accentText),
              ),
            ),
          ],
        ),
        DataBuilder<List<Bill>>(
          key: ValueKey(month),
          load: (r) => r.bills(month),
          builder: (context, bills) {
            final total = bills.fold<double>(0, (s, b) => s + b.amount);
            final paid = bills
                .where((b) => b.paidThisMonth)
                .fold<double>(0, (s, b) => s + b.amount);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (bills.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${fmtMonth(month)} · ${inr(paid)} of ${inr(total)} paid',
                          style: AppText.body(t),
                        ),
                        const SizedBox(height: 8),
                        ProgressBar(total > 0 ? paid / total : 0),
                      ],
                    ),
                  ),
                ],
                const SectionHeader('Tap the circle when a bill is paid'),
                if (bills.isEmpty)
                  EmptyState(
                    text: 'No bills yet. Add rent, EMIs, SIPs or anything you pay monthly.',
                    action: 'Add a bill',
                    onAction: () => _openForm(context),
                  )
                else
                  Group(
                    indent: 62,
                    children: [
                      for (final b in bills) _BillRow(bill: b, month: month),
                    ],
                  ),
                if (bills.isNotEmpty) const SizedBox(height: 16),
                if (bills.isNotEmpty)
                  PrimaryButton(
                    'Add a bill',
                    tinted: true,
                    icon: CupertinoIcons.add,
                    onPressed: () => _openForm(context),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow({required this.bill, required this.month});
  final Bill bill;
  final String month;

  Future<void> _toggle(BuildContext context) async {
    final repo = context.appRead.repo;
    final b = bill;
    if (!b.paidThisMonth) {
      final added = await repo.tickBill(b, month);
      if (!context.mounted) return;
      showToast(
        context,
        added
            ? '${b.name} paid · −${inr(b.amount)} logged from ${b.paidWith}'
            : "${b.name} marked paid. It's on the card, so it'll count when you pay the card bill.",
      );
    } else {
      final entryId = await repo.billPaymentEntry(b.id!, month);
      if (!context.mounted) return;
      var delete = false;
      if (entryId != null) {
        delete = await confirm(
          context,
          title: 'Untick ${b.name}?',
          message:
              'Also delete the ${inr(b.amount)} entry that was added to your log?',
          action: 'Delete entry too',
        );
      }
      await repo.untickBill(b.id!, month, deleteEntry: delete);
      if (context.mounted) {
        showToast(
          context,
          delete ? 'Unticked and removed its log entry.' : 'Unticked.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final repo = context.appRead.repo;
    final status = billStatus(bill, clock(), month: month);
    return SwipeToDelete(
      itemKey: ValueKey('bill${bill.id}'),
      confirmTitle: 'Delete ${bill.name}?',
      confirmMessage: 'Past entries stay in your log.',
      onDelete: () => repo.deleteBill(bill.id!),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
        child: Row(
          children: [
            Semantics(
              button: true,
              checked: bill.paidThisMonth,
              label: 'Paid ${bill.name}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _toggle(context),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: bill.paidThisMonth
                          ? t.moneyIn
                          : const Color(0x00000000),
                      border: Border.all(
                        color: bill.paidThisMonth ? t.moneyIn : t.separator,
                        width: 2,
                      ),
                    ),
                    child: bill.paidThisMonth
                        ? const Icon(
                            CupertinoIcons.checkmark,
                            size: 15,
                            color: Color(0xFFFFFFFF),
                          )
                        : null,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Semantics(
                button: true,
                hint: 'Edit bill',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => pushPage<void>(
                    context,
                    _BillForm(editing: bill),
                    fullscreen: true,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 6),
                      IconTile(
                        categoryStyle(bill.category),
                        semantic: bill.category,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(bill.name, style: AppText.body(t)),
                            Text(
                              [
                                if (bill.oneTime)
                                  'Due ${fmtDate('$month-${effectiveDueDay(bill.dueDay, month).toString().padLeft(2, '0')}')} · one-time'
                                else
                                  'Due ${ordinal(bill.dueDay)}',
                                bill.paidWith,
                                if (bill.endsMonth != null && !bill.oneTime)
                                  'ends ${fmtMonth(bill.endsMonth)}',
                              ].join(' · '),
                              style: AppText.sub(t),
                            ),
                            if (bill.note.isNotEmpty)
                              Text(bill.note, style: AppText.sub(t)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(inr(bill.amount), style: AppText.amount(t)),
                          const SizedBox(height: 3),
                          switch (status) {
                            BillStatus.paid => const Pill(
                              'Paid',
                              kind: PillKind.good,
                            ),
                            BillStatus.overdue => const Pill(
                              'Overdue',
                              kind: PillKind.bad,
                            ),
                            BillStatus.upcoming => const Pill('Upcoming'),
                          },
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BillForm extends StatefulWidget {
  const _BillForm({this.editing});

  /// The bill being changed, or null to add a new one.
  final Bill? editing;
  @override
  State<_BillForm> createState() => _BillFormState();
}

class _BillFormState extends State<_BillForm> {
  late final Bill? _e = widget.editing;
  late final _name = TextEditingController(text: _e?.name ?? '');
  late final _amount = TextEditingController(
    text: _e == null ? '' : _plain(_e.amount),
  );
  late final _day = TextEditingController(text: _e?.dueDay.toString() ?? '');
  late String _category = _e?.category ?? outCategories.first;
  late String _paidWith = _e?.paidWith ?? 'Bank';
  late String? _starts = _e?.startsMonth;
  late String? _ends = _e?.endsMonth;
  String? _error;

  /// Bank, Cash, UPI, Credit card, then the user's own accounts (e.g. a
  /// "Family account" pot), and whatever an older bill already uses.
  late List<String> _paidWithOptions = [
    ...billPaidWith,
    if (!billPaidWith.contains(_paidWith)) _paidWith,
  ];

  @override
  void initState() {
    super.initState();
    context.appRead.repo.customAccounts().then((c) {
      if (!mounted) return;
      setState(
        () => _paidWithOptions = [
          ..._paidWithOptions,
          for (final a in c)
            if (!_paidWithOptions.contains(a)) a,
        ],
      );
    });
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      final repo = context.appRead.repo;
      final b = Bill(
        id: _e?.id,
        name: _name.text.trim(),
        amount: readAmount(_amount.text) ?? 0,
        dueDay: int.tryParse(_day.text) ?? 0,
        category: _category,
        paidWith: _paidWith,
        startsMonth: _starts,
        endsMonth: _ends,
        note: _e?.note ?? '',
      );
      if (_e == null) {
        await repo.addBill(b);
      } else {
        await repo.updateBill(b);
      }
      if (mounted) {
        showToast(context, _e == null ? 'Bill added.' : 'Bill saved.');
        Navigator.of(context).pop();
      }
    } on ValidationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return SubPage(
      title: _e == null ? 'Add a bill' : 'Edit bill',
      leading: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.of(context).pop(),
        child: Text('Cancel', style: TextStyle(color: t.accentText)),
      ),
      children: [
        const SizedBox(height: 12),
        Group(
          children: [
            FieldRow(
              label: 'Bill',
              child: InlineField(
                controller: _name,
                placeholder: 'Name',
                semanticLabel: 'Bill name',
                autofocus: _e == null,
              ),
            ),
            FieldRow(
              label: 'Amount',
              child: InlineField(
                controller: _amount,
                placeholder: '₹0',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'Amount',
              ),
            ),
            FieldRow(
              label: 'Due day',
              child: InlineField(
                controller: _day,
                placeholder: '1–31',
                keyboardType: TextInputType.number,
                inputFormatters: digitsOnly,
                maxLength: 2,
                semanticLabel: 'Due day',
              ),
            ),
            FieldRow(
              label: 'Category',
              leading: IconTile(categoryStyle(_category), size: 26),
              child: PickerValue(
                text: _category,
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    outCategories,
                    outCategories.indexOf(_category),
                    title: 'Category',
                  );
                  if (i != null) setState(() => _category = outCategories[i]);
                },
              ),
            ),
            FieldRow(
              label: 'Paid with',
              child: PickerValue(
                text: _paidWith,
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    _paidWithOptions,
                    _paidWithOptions.indexOf(_paidWith),
                    title: 'Paid with',
                  );
                  if (i != null) {
                    setState(() => _paidWith = _paidWithOptions[i]);
                  }
                },
              ),
            ),
            FieldRow(
              label: 'Starts',
              child: PickerValue(
                text: _starts == null ? 'Now' : fmtMonth(_starts),
                onTap: () async {
                  final p = (_starts ?? currentMonth()).split('-');
                  final d = await pickDate(
                    context,
                    DateTime(int.parse(p[0]), int.parse(p[1])),
                    monthOnly: true,
                    title: 'First month of this bill',
                  );
                  if (d != null) setState(() => _starts = ym(d));
                },
              ),
            ),
            FieldRow(
              label: 'Ends',
              child: PickerValue(
                text: _ends == null ? 'Never' : fmtMonth(_ends),
                onTap: () async {
                  final p = (_ends ?? currentMonth()).split('-');
                  final d = await pickDate(
                    context,
                    DateTime(int.parse(p[0]), int.parse(p[1])),
                    monthOnly: true,
                    title: 'Last month of this bill',
                  );
                  if (d != null) setState(() => _ends = ym(d));
                },
              ),
            ),
          ],
        ),
        if (_starts != null)
          CupertinoButton(
            onPressed: () => setState(() => _starts = null),
            child: Text(
              'Clear start month',
              style: TextStyle(color: t.accentText),
            ),
          ),
        if (_ends != null)
          CupertinoButton(
            onPressed: () => setState(() => _ends = null),
            child: Text(
              'Clear end month',
              style: TextStyle(color: t.accentText),
            ),
          ),
        if (_paidWith == 'Credit card')
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              "Card bills don't add a log entry when ticked; they're counted when you pay the card bill.",
              style: AppText.sub(t),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(_error!, style: TextStyle(color: t.moneyOut)),
          ),
        const SizedBox(height: 14),
        PrimaryButton(
          _e == null ? 'Add bill' : 'Save changes',
          onPressed: _save,
        ),
      ],
    );
  }
}
