import 'package:cupertino_ui/cupertino_ui.dart';

import '../data/logic.dart';
import '../icons.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';

class OwedScreen extends StatelessWidget {
  const OwedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return TabPage(
      title: 'Owed money',
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () => _openForm(context),
        child: Semantics(
          label: 'Add someone',
          child: Icon(CupertinoIcons.add, color: t.accentText, size: 28),
        ),
      ),
      children: [
        const TipCard(
          tab: 'owed',
          text: 'Tap + to note money someone owes you, or that you owe. Tap “Got money” or “Paid” as it’s settled. Tap a name to edit it.',
        ),
        DataBuilder<List<Due>>(
          load: (r) => r.dues(),
          builder: (context, dues) {
            final they = dues.where((d) => d.theyOwe).toList();
            final me = dues.where((d) => !d.theyOwe).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Owed to me'),
                if (they.isEmpty)
                  EmptyState(
                    text: 'Nobody owes you right now.',
                    action: 'Add someone',
                    onAction: () => _openForm(context, theyOwe: true),
                  )
                else
                  _DueList(dues: they),
                const SectionHeader('I owe'),
                if (me.isEmpty)
                  EmptyState(
                    text: "You don't owe anyone right now.",
                    action: 'Add someone',
                    onAction: () => _openForm(context, theyOwe: false),
                  )
                else
                  _DueList(dues: me),
                if (dues.isNotEmpty) const SizedBox(height: 16),
                if (dues.isNotEmpty)
                  PrimaryButton(
                    'Add someone',
                    tinted: true,
                    icon: CupertinoIcons.person_add,
                    onPressed: () => _openForm(context),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  static void _openForm(BuildContext context, {bool theyOwe = true}) =>
      pushPage<void>(context, _DueForm(theyOwe: theyOwe), fullscreen: true);
}

class _DueList extends StatelessWidget {
  const _DueList({required this.dues});
  final List<Due> dues;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final repo = context.appRead.repo;
    final now = today();
    return Group(
      indent: 62,
      children: [
        for (final d in dues)
          SwipeToDelete(
            itemKey: ValueKey('due${d.id}'),
            confirmTitle: 'Remove ${d.person}?',
            confirmMessage: 'Entries already logged stay in your log.',
            onDelete: () => repo.deleteDue(d.id!),
            child: Semantics(
              button: true,
              hint: 'Edit',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => pushPage<void>(
                  context,
                  _DueForm(theyOwe: d.theyOwe, editing: d),
                  fullscreen: true,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconTile(personStyle(d.person), semantic: d.person),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d.person, style: AppText.body(t)),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (d.left > 0)
                                  '${inr(d.settled)} of ${inr(d.amount)} settled'
                                else
                                  'Fully settled · ${inr(d.amount)}',
                                if (d.dueDate != null)
                                  'due ${fmtDate(d.dueDate)}',
                                if (d.note.isNotEmpty) d.note,
                              ].join(' · '),
                              style: AppText.sub(t),
                            ),
                            const SizedBox(height: 6),
                            ProgressBar(
                              d.amount > 0 ? d.settled / d.amount : 0,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (d.left > 0) ...[
                                  Pill(
                                    dueOverdue(d, now)
                                        ? 'Overdue · ${inr(d.left)} left'
                                        : '${inr(d.left)} left',
                                    kind: dueOverdue(d, now)
                                        ? PillKind.bad
                                        : PillKind.info,
                                  ),
                                  SmallButton(
                                    d.theyOwe ? 'Got money' : 'Paid',
                                    filled: true,
                                    onPressed: () => _settle(context, d),
                                  ),
                                ] else
                                  const Pill('Done', kind: PillKind.good),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _settle(BuildContext context, Due d) async {
    final repo = context.appRead.repo;
    final a = await askAmount(
      context,
      title: d.theyOwe ? 'Got money from ${d.person}' : 'Paid ${d.person}',
      message:
          '${inr(d.left)} is left. This also adds a “${d.theyOwe ? 'Friend paid back' : 'Loan repaid'}” entry to your log.',
      initial: d.left,
    );
    if (a == null) return;
    try {
      await repo.settleDue(d.id!, a);
      if (context.mounted) {
        showToast(
          context,
          a >= d.left
              ? '${d.person} is fully settled.'
              : 'Saved ${inr(a)}. ${inr(d.left - a)} left.',
        );
      }
    } on ValidationException catch (e) {
      if (context.mounted) {
        await showMessage(context, "Couldn't save", e.message);
      }
    }
  }
}

class _DueForm extends StatefulWidget {
  const _DueForm({required this.theyOwe, this.editing});
  final bool theyOwe;

  /// The record being edited, or null when adding someone new.
  final Due? editing;
  @override
  State<_DueForm> createState() => _DueFormState();
}

class _DueFormState extends State<_DueForm> {
  late final Due? _e = widget.editing;
  late final _who = TextEditingController(text: _e?.person ?? '');
  late final _amount = TextEditingController(
    text: _e == null ? '' : _plain(_e.amount),
  );
  late final _settled = TextEditingController(
    text: _e == null ? '' : _plain(_e.settled),
  );
  late final _note = TextEditingController(text: _e?.note ?? '');
  late bool _theyOwe = _e?.theyOwe ?? widget.theyOwe;
  late String? _due = _e?.dueDate;
  String? _error;

  @override
  void dispose() {
    _who.dispose();
    _amount.dispose();
    _settled.dispose();
    _note.dispose();
    super.dispose();
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  Future<void> _save() async {
    final repo = context.appRead.repo;
    final d = Due(
      id: _e?.id,
      person: _who.text.trim(),
      direction: _theyOwe ? 'they_owe' : 'i_owe',
      amount: readAmount(_amount.text) ?? 0,
      settled: _e == null
          ? 0
          : (_settled.text.trim().isEmpty
                ? 0
                : readAmount(_settled.text) ?? -1),
      dueDate: _due,
      note: _note.text.trim(),
    );
    try {
      if (_e == null) {
        await repo.addDue(d);
      } else {
        await repo.updateDue(d);
      }
      if (mounted) {
        showToast(context, _e == null ? 'Added.' : 'Saved.');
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
      title: _e == null ? 'Add someone' : 'Edit',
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
              label: 'Who',
              leading: IconTile(personStyle(_who.text), size: 26),
              child: InlineField(
                controller: _who,
                placeholder: 'Name',
                semanticLabel: 'Who',
                autofocus: _e == null,
                onChanged: (_) => setState(() {}),
              ),
            ),
            FieldRow(
              label: 'Direction',
              child: PickerValue(
                text: _theyOwe ? 'They owe me' : 'I owe them',
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    ['They owe me', 'I owe them'],
                    _theyOwe ? 0 : 1,
                    title: 'Direction',
                  );
                  if (i != null) setState(() => _theyOwe = i == 0);
                },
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
            if (_e != null)
              FieldRow(
                label: _theyOwe ? 'Got back so far' : 'Paid so far',
                child: InlineField(
                  controller: _settled,
                  placeholder: '₹0',
                  keyboardType: amountKeyboard,
                  inputFormatters: amountFormatters,
                  maxLength: 14,
                  semanticLabel: 'Settled so far',
                ),
              ),
            FieldRow(
              label: 'Due by',
              child: PickerValue(
                text: _due == null ? 'No date' : fmtDate(_due),
                onTap: () async {
                  final d = await pickDate(
                    context,
                    parseYmd(_due) ?? clock(),
                    title: 'Due by',
                  );
                  if (d != null) setState(() => _due = ymd(d));
                },
              ),
            ),
            FieldRow(
              label: 'Note',
              child: InlineField(
                controller: _note,
                placeholder: 'Optional',
                maxLength: 80,
              ),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(_error!, style: TextStyle(color: t.moneyOut)),
          ),
        if (_e != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              'Changing what’s been ${_theyOwe ? 'got back' : 'paid'} so far doesn’t change entries already in your log. Edit those in the Log tab.',
              style: AppText.sub(t),
            ),
          ),
        const SizedBox(height: 14),
        PrimaryButton(_e == null ? 'Add' : 'Save changes', onPressed: _save),
      ],
    );
  }
}
