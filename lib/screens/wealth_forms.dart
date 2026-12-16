import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

import '../icons.dart';
import '../models/catalog.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';

/// Shows "Dec 2026" for a YYYY-MM value, and picks a month.
class MonthField extends StatelessWidget {
  const MonthField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    this.empty = 'Not set',
  });
  final String? value;
  final ValueChanged<String> onChanged;
  final String title;
  final String empty;
  @override
  Widget build(BuildContext context) {
    return PickerValue(
      text: value == null ? empty : fmtMonth(value),
      onTap: () async {
        final p = (value ?? currentMonth()).split('-');
        final d = await pickDate(
          context,
          DateTime(int.parse(p[0]), int.parse(p[1])),
          monthOnly: true,
          title: title,
        );
        if (d != null) onChanged(ym(d));
      },
    );
  }
}

class LoanForm extends StatefulWidget {
  const LoanForm({super.key, this.editing});
  final Loan? editing;
  @override
  State<LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends State<LoanForm> {
  late final _name = TextEditingController(text: widget.editing?.name ?? '');
  late final _principal = TextEditingController(
    text: plainAmount(widget.editing?.principal),
  );
  late final _emi = TextEditingController(
    text: plainAmount(widget.editing?.emi),
  );
  late final _total = TextEditingController(
    text: widget.editing != null ? '${widget.editing!.totalEmis}' : '',
  );
  late final _paid = TextEditingController(
    text: widget.editing != null ? '${widget.editing!.emisPaid}' : '',
  );
  late final _day = TextEditingController(
    text: widget.editing?.emiDay?.toString() ?? '',
  );
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late String _type = widget.editing?.type ?? 'personal';
  late String? _first = widget.editing?.firstEmiMonth;
  bool _typeTouched = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _typeTouched = widget.editing != null;
  }

  @override
  void dispose() {
    for (final c in [_name, _principal, _emi, _total, _paid, _day, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final l = Loan(
      id: widget.editing?.id,
      name: _name.text.trim(),
      type: _type,
      principal: readAmount(_principal.text),
      emi: readAmount(_emi.text) ?? 0,
      totalEmis: int.tryParse(_total.text) ?? 0,
      emisPaid: int.tryParse(_paid.text) ?? 0,
      firstEmiMonth: _first,
      emiDay: int.tryParse(_day.text),
      note: _note.text.trim(),
    );
    try {
      await context.appRead.repo.saveLoan(l);
      if (mounted) {
        showToast(
          context,
          widget.editing == null ? 'Loan added.' : 'Loan saved.',
        );
        Navigator.of(context).pop();
      }
    } on ValidationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final names = [for (final k in loanTypeKeys) loanTypeNames[k]!];
    return SubPage(
      title: widget.editing == null ? 'Add a loan' : 'Edit loan',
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
              label: 'Name',
              child: InlineField(
                controller: _name,
                placeholder: 'e.g. SBI home loan',
                semanticLabel: 'Loan name',
                autofocus: widget.editing == null,
                onChanged: (s) {
                  if (_typeTouched) return;
                  final g = guessLoanType(s);
                  if (g != null && g != _type) setState(() => _type = g);
                },
              ),
            ),
            FieldRow(
              label: 'Type',
              leading: IconTile(loanTypeStyle(_type), size: 26),
              child: PickerValue(
                text: loanTypeNames[_type] ?? 'Other loan',
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    names,
                    loanTypeKeys.indexOf(_type),
                    title: 'Loan type',
                  );
                  if (i == null) return;
                  setState(() {
                    _type = loanTypeKeys[i];
                    _typeTouched = true;
                  });
                },
              ),
            ),
            FieldRow(
              label: 'Loan amount',
              child: InlineField(
                controller: _principal,
                placeholder: 'Optional',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'Loan amount',
              ),
            ),
            FieldRow(
              label: 'EMI',
              child: InlineField(
                controller: _emi,
                placeholder: '₹0',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'EMI amount',
              ),
            ),
            FieldRow(
              label: 'Total EMIs',
              child: InlineField(
                controller: _total,
                placeholder: 'e.g. 60',
                keyboardType: TextInputType.number,
                inputFormatters: digitsOnly,
                maxLength: 4,
                semanticLabel: 'Total EMIs',
              ),
            ),
            FieldRow(
              label: 'EMIs paid',
              child: InlineField(
                controller: _paid,
                placeholder: '0',
                keyboardType: TextInputType.number,
                inputFormatters: digitsOnly,
                maxLength: 4,
                semanticLabel: 'EMIs paid',
              ),
            ),
            FieldRow(
              label: 'First EMI',
              child: MonthField(
                value: _first,
                title: 'First EMI month',
                onChanged: (v) => setState(() => _first = v),
              ),
            ),
            FieldRow(
              label: 'EMI day',
              child: InlineField(
                controller: _day,
                placeholder: 'Optional, 1–31',
                keyboardType: TextInputType.number,
                inputFormatters: digitsOnly,
                maxLength: 2,
                semanticLabel: 'EMI day of month',
              ),
            ),
            FieldRow(
              label: 'Note',
              child: InlineField(
                controller: _note,
                placeholder: 'Optional',
                maxLength: 120,
                semanticLabel: 'Note',
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            'The loan amount is used to work out the interest. Without a first EMI month, the last EMI is counted from this month.',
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
          widget.editing == null ? 'Add loan' : 'Save changes',
          onPressed: _save,
        ),
      ],
    );
  }
}

class InvestmentForm extends StatefulWidget {
  const InvestmentForm({super.key, this.editing});
  final Investment? editing;
  @override
  State<InvestmentForm> createState() => _InvestmentFormState();
}

class _InvestmentFormState extends State<InvestmentForm> {
  late final _name = TextEditingController(text: widget.editing?.name ?? '');
  late final _monthly = TextEditingController(
    text: plainAmount(widget.editing?.monthly),
  );
  late final _invested = TextEditingController(
    text: plainAmount(widget.editing?.invested),
  );
  late final _value = TextEditingController(
    text: plainAmount(widget.editing?.currentValue),
  );
  late String _type = widget.editing?.type ?? investmentTypes.first;
  late final _fund = TextEditingController(
    text: widget.editing?.fundName ?? '',
  );
  late String? _start = widget.editing?.startMonth;
  late final _growth = TextEditingController(
    text: widget.editing?.growthPct == null
        ? ''
        : _pct(widget.editing!.growthPct!),
  );
  late String? _maturity = widget.editing?.maturityMonth;
  late String? _payUntil = widget.editing?.payUntilMonth;
  late bool _fromSalary = widget.editing?.fromSalary ?? false;

  static String _pct(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _fund, _monthly, _invested, _value, _growth]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.editing;
    // Empty fields stay empty (the card asks for them) instead of ₹0.
    final invested = _invested.text.trim().isEmpty
        ? null
        : (readAmount(_invested.text) ?? 0);
    final value = _value.text.trim().isEmpty
        ? invested
        : (readAmount(_value.text) ?? 0);
    final i = Investment(
      id: e?.id,
      name: _name.text.trim(),
      type: _type,
      monthly: readAmount(_monthly.text),
      invested: invested,
      currentValue: value,
      units: e?.units,
      avgPrice: e?.avgPrice,
      currentPrice: e?.currentPrice,
      valueUpdated: e == null || e.currentValue != value
          ? today()
          : e.valueUpdated,
      startMonth: _start,
      growthPct: double.tryParse(_growth.text.trim()),
      maturityMonth: _maturity,
      payUntilMonth: _payUntil,
      fromSalary: _fromSalary,
      note: e?.note ?? '',
      fundName: _fund.text.trim(),
      paused: e?.paused ?? false,
    );
    if (i.growthPct != null && (i.growthPct! < -50 || i.growthPct! > 50)) {
      setState(() => _error = 'Growth a year should be between -50% and 50%.');
      return;
    }
    try {
      await context.appRead.repo.saveInvestment(i);
      if (mounted) {
        showToast(
          context,
          e == null ? 'Investment added.' : 'Investment saved.',
        );
        Navigator.of(context).pop();
      }
    } on ValidationException catch (ex) {
      setState(() => _error = ex.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return SubPage(
      title: widget.editing == null ? 'Add an investment' : 'Edit investment',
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
              label: 'Name',
              child: InlineField(
                controller: _name,
                placeholder: 'e.g. Nifty 50 SIP',
                semanticLabel: 'Investment name',
                autofocus: widget.editing == null,
              ),
            ),
            FieldRow(
              label: 'Fund / plan',
              child: InlineField(
                controller: _fund,
                placeholder: 'e.g. Parag Parikh Flexi Cap',
                semanticLabel: 'Fund or plan name',
                maxLength: 80,
              ),
            ),
            FieldRow(
              label: 'Type',
              child: PickerValue(
                text: _type,
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    investmentTypes,
                    investmentTypes
                        .indexOf(_type)
                        .clamp(0, investmentTypes.length - 1),
                    title: 'Type',
                  );
                  if (i != null) setState(() => _type = investmentTypes[i]);
                },
              ),
            ),
            FieldRow(
              label: 'Each month',
              child: InlineField(
                controller: _monthly,
                placeholder: 'Optional',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'Monthly amount',
              ),
            ),
            FieldRow(
              label: 'Invested',
              child: InlineField(
                controller: _invested,
                placeholder: '₹0',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'Amount invested',
              ),
            ),
            FieldRow(
              label: 'Worth now',
              child: InlineField(
                controller: _value,
                placeholder: 'Same as invested',
                keyboardType: amountKeyboard,
                inputFormatters: amountFormatters,
                maxLength: 14,
                semanticLabel: 'Current value',
              ),
            ),
            FieldRow(
              label: 'Started',
              child: MonthField(
                value: _start,
                title: 'Start month',
                onChanged: (v) => setState(() => _start = v),
              ),
            ),
          ],
        ),
        const SectionHeader('Expected returns'),
        Group(
          children: [
            FieldRow(
              label: 'Growth a year',
              child: InlineField(
                controller: _growth,
                placeholder: _type == 'PPF / EPF / NPS'
                    ? 'e.g. 8.25 %'
                    : 'e.g. 12 %',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(r'^-?\d{0,2}(\.\d{0,2})?'),
                  ),
                ],
                maxLength: 6,
                semanticLabel: 'Expected growth a year, percent',
              ),
            ),
            FieldRow(
              label: 'Pay in until',
              child: MonthField(
                value: _payUntil,
                title: 'Last monthly payment',
                empty: 'Until maturity',
                onChanged: (v) => setState(() => _payUntil = v),
              ),
            ),
            FieldRow(
              label: 'Matures',
              child: MonthField(
                value: _maturity,
                title: 'Matures / you withdraw',
                empty: 'No date',
                onChanged: (v) => setState(() => _maturity = v),
              ),
            ),
            FieldRow(
              label: 'From salary',
              child: Align(
                alignment: Alignment.centerRight,
                child: CupertinoSwitch(
                  value: _fromSalary,
                  activeTrackColor: t.accent,
                  onChanged: (v) => setState(() => _fromSalary = v),
                ),
              ),
            ),
          ],
        ),
        if (_payUntil != null)
          CupertinoButton(
            onPressed: () => setState(() => _payUntil = null),
            child: Text(
              'Pay in until maturity',
              style: TextStyle(color: t.accentText),
            ),
          ),
        if (_maturity != null)
          CupertinoButton(
            onPressed: () => setState(() => _maturity = null),
            child: Text(
              'Clear maturity date',
              style: TextStyle(color: t.accentText),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'The card shows what this could grow to at the rate you set. '
            'Payments stop after "Pay in until"; it keeps growing until it matures '
            '(e.g. pay in for 10 years, withdraw after 20). '
            'Turn on "From salary" for EPF: money added to it is not counted as spending.',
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
          widget.editing == null ? 'Add investment' : 'Save changes',
          onPressed: _save,
        ),
      ],
    );
  }
}
