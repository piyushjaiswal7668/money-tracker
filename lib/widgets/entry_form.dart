/// The add/edit entry form, used on the Log tab and in the edit sheet.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../icons.dart';
import '../merchants.dart';
import '../models/catalog.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import 'common.dart';

class EntryFormData {
  EntryFormData({
    required this.accounts,
    required this.suggestionsOut,
    required this.suggestionsIn,
    required this.useCounts,
  });
  final List<String> accounts;
  final List<String> suggestionsOut;
  final List<String> suggestionsIn;
  final Map<String, int> useCounts;
}

class EntryForm extends StatefulWidget {
  const EntryForm({super.key, required this.data, this.editing, this.onSaved});
  final EntryFormData data;

  /// When set, the form edits this entry instead of adding.
  final Entry? editing;
  final VoidCallback? onSaved;

  @override
  State<EntryForm> createState() => EntryFormState();
}

class EntryFormState extends State<EntryForm> {
  String _kind = 'out';
  String _category = outCategories.first;
  String _account = 'Bank';
  String _date = today();
  final _amount = TextEditingController();
  final _party = TextEditingController();
  final _note = TextEditingController();
  final _amountFocus = FocusNode();
  final _partyFocus = FocusNode();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _kind = e.kind;
      _category = e.category;
      _account = e.account;
      _date = e.date;
      _amount.text = plainAmount(e.amount);
      _party.text = e.party;
      _note.text = e.note;
    }
    _partyFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _party.dispose();
    _note.dispose();
    _amountFocus.dispose();
    _partyFocus.dispose();
    super.dispose();
  }

  List<String> get _categories => _kind == 'out' ? outCategories : inCategories;

  void _setKind(String k) {
    setState(() {
      _kind = k;
      if (!_categories.contains(_category)) _category = _categories.first;
    });
  }

  /// Fills the form from a shortcut. Nothing is saved until "Add entry".
  void prefill(Shortcut s) {
    setState(() {
      _kind = s.kind;
      _category = _categories.contains(s.category)
          ? s.category
          : _categories.first;
      _account = s.account.isEmpty ? 'Bank' : s.account;
      _amount.text = plainAmount(s.amount);
      _party.text = s.party;
      _note.clear();
      _date = today();
      _error = null;
    });
    _amountFocus.requestFocus();
    _amount.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _amount.text.length,
    );
  }

  Entry? _read() {
    final a = readAmount(_amount.text);
    if (a == null || !(a > 0)) {
      setState(() => _error = 'Enter an amount greater than ₹0.');
      return null;
    }
    return Entry(
      id: widget.editing?.id,
      kind: _kind,
      amount: a,
      category: _category,
      party: _party.text.trim(),
      account: _account,
      date: _date,
      note: _note.text.trim(),
      createdAt: widget.editing?.createdAt,
      importId: widget.editing?.importId,
    );
  }

  Future<void> _submit() async {
    final e = _read();
    if (e == null || _saving) return;
    final repo = context.appRead.repo;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.editing != null) {
        await repo.updateEntry(e);
        if (mounted) showToast(context, 'Entry updated.');
      } else {
        await repo.addEntry(e);
        if (mounted) {
          showToast(
            context,
            'Added ${e.isIn ? '+' : '−'}${inr2(e.amount)} · ${e.category}',
          );
        }
        _amount.clear();
        _party.clear();
        _note.clear();
        _date = today();
      }
      widget.onSaved?.call();
    } on ValidationException catch (err) {
      setState(() => _error = err.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveShortcut() async {
    final repo = context.appRead.repo;
    try {
      final s = await repo.addShortcut(
        kind: _kind,
        category: _category,
        amount: readAmount(_amount.text),
        party: _party.text,
        account: _account,
      );
      if (mounted) showToast(context, 'Saved “${s.label}” as a shortcut.');
    } on ValidationException catch (err) {
      if (mounted) await showMessage(context, 'Already saved', err.message);
    }
  }

  void _pickMerchant(String m) {
    setState(() {
      _party.text = m;
      if (isGenericCategory(_category) && merchantCategory[m] != null) {
        _category = merchantCategory[m]!;
      }
    });
    if (_amount.text.isEmpty) _amountFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final out = _kind == 'out';
    final suggestions = (out
        ? widget.data.suggestionsOut
        : widget.data.suggestionsIn);
    final typed = _party.text.trim().toLowerCase();
    final matches = _partyFocus.hasFocus
        ? suggestions
              .where(
                (s) =>
                    s.toLowerCase() != typed &&
                    (typed.isEmpty || s.toLowerCase().contains(typed)),
              )
              .take(6)
              .toList()
        : const <String>[];
    final cards = widget.data.accounts
        .where((a) => a.toLowerCase().contains('card'))
        .toList();
    final picks = out
        ? merchantsFor(
            _category,
            useCounts: widget.data.useCounts,
            cards: cards,
          )
        : const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: CupertinoSlidingSegmentedControl<String>(
            groupValue: _kind,
            backgroundColor: t.fill,
            thumbColor: t.isDark ? const Color(0xFF636366) : t.card,
            children: {
              'out': Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Money out',
                  style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                ),
              ),
              'in': Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Money in',
                  style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                ),
              ),
            },
            onValueChanged: (v) => _setKind(v ?? 'out'),
          ),
        ),
        Group(
          children: [
            FieldRow(
              label: 'Amount',
              child: InlineField(
                controller: _amount,
                focusNode: _amountFocus,
                placeholder: '₹0',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'Amount',
              ),
            ),
            FieldRow(
              label: 'Category',
              leading: IconTile(categoryStyle(_category), size: 26),
              child: PickerValue(
                text: _category,
                semanticLabel: 'Category',
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    _categories,
                    _categories.indexOf(_category),
                    title: 'Category',
                  );
                  if (i != null) setState(() => _category = _categories[i]);
                },
              ),
            ),
            FieldRow(
              label: out ? 'Paid to' : 'From',
              child: InlineField(
                controller: _party,
                focusNode: _partyFocus,
                placeholder: out
                    ? 'Shop, person or service'
                    : 'Person or company',
                semanticLabel: out ? 'Paid to' : 'From',
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (matches.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  children: [
                    for (final m in matches)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _Chip(
                          label: m,
                          onTap: () {
                            setState(() => _party.text = m);
                            _partyFocus.unfocus();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            FieldRow(
              label: out ? 'Paid from' : 'Received in',
              child: PickerValue(
                text: _account,
                semanticLabel: out ? 'Paid from' : 'Received in',
                onTap: () async {
                  final list = widget.data.accounts;
                  final i = await pickFromList(
                    context,
                    list,
                    list.indexOf(_account),
                    title: out ? 'Paid from' : 'Received in',
                  );
                  if (i != null) setState(() => _account = list[i]);
                },
              ),
            ),
            FieldRow(
              label: 'Date',
              child: PickerValue(
                text: _date == today() ? 'Today' : fmtDate(_date),
                semanticLabel: 'Date',
                onTap: () async {
                  final d = await pickDate(
                    context,
                    parseYmd(_date) ?? clock(),
                    title: 'Date',
                  );
                  if (d != null) setState(() => _date = ymd(d));
                },
              ),
            ),
            FieldRow(
              label: 'Note',
              child: InlineField(
                controller: _note,
                placeholder: 'Optional',
                maxLength: 80,
                semanticLabel: 'Note',
              ),
            ),
          ],
        ),
        if (out && widget.editing == null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Text(
              isGenericCategory(_category)
                  ? 'Popular apps and stores'
                  : 'Popular for ${_category.toLowerCase()}',
              style: AppText.small(t),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final m in picks)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Chip(
                      label: m,
                      icon: categoryStyle(merchantCategory[m] ?? _category),
                      selected: _party.text.trim() == m,
                      onTap: () => _pickMerchant(m),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              _error!,
              style: TextStyle(color: t.moneyOut, fontSize: 14),
            ),
          ),
        const SizedBox(height: 12),
        PrimaryButton(
          widget.editing != null ? 'Save changes' : 'Add entry',
          onPressed: _saving ? null : _submit,
        ),
        if (widget.editing == null) ...[
          const SizedBox(height: 10),
          PrimaryButton(
            'Save as shortcut',
            tinted: true,
            onPressed: _saveShortcut,
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
  });
  final String label;
  final VoidCallback onTap;
  final TileStyle? icon;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.fromLTRB(icon != null ? 6 : 12, 5, 12, 5),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? t.accent : t.separator,
            width: selected ? 2 : 0.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              IconTile(icon!, size: 24),
              const SizedBox(width: 7),
            ],
            Text(
              label,
              style: TextStyle(
                color: t.text,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
