/// Plain data classes mirroring the database tables.
library;

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
double? _dn(Object? v) => (v as num?)?.toDouble();
int? _in(Object? v) => (v as num?)?.toInt();
String _s(Object? v) => (v as String?) ?? '';
String? _sn(Object? v) {
  final s = v as String?;
  return (s == null || s.isEmpty) ? null : s;
}

class Entry {
  Entry({
    this.id,
    required this.kind,
    required this.amount,
    required this.category,
    this.party = '',
    this.account = 'Bank',
    required this.date,
    this.note = '',
    this.createdAt,
    this.importId,
  });

  final int? id;
  final String kind; // 'in' | 'out'
  final double amount;
  final String category;
  final String party;
  final String account;
  final String date; // YYYY-MM-DD
  final String note;
  final int? createdAt;
  final int? importId;

  bool get isIn => kind == 'in';

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'kind': kind,
    'amount': amount,
    'category': category,
    'party': party,
    'account': account,
    'date': date,
    'note': note,
    'created_at': createdAt ?? DateTime.now().millisecondsSinceEpoch,
    'import_id': importId,
  };

  factory Entry.fromMap(Map<String, Object?> m) => Entry(
    id: _in(m['id']),
    kind: _s(m['kind']),
    amount: _d(m['amount']),
    category: _s(m['category']),
    party: _s(m['party']),
    account: _s(m['account']),
    date: _s(m['date']),
    note: _s(m['note']),
    createdAt: _in(m['created_at']),
    importId: _in(m['import_id']),
  );

  Entry copyWith({
    String? kind,
    double? amount,
    String? category,
    String? party,
    String? account,
    String? date,
    String? note,
  }) => Entry(
    id: id,
    kind: kind ?? this.kind,
    amount: amount ?? this.amount,
    category: category ?? this.category,
    party: party ?? this.party,
    account: account ?? this.account,
    date: date ?? this.date,
    note: note ?? this.note,
    createdAt: createdAt,
    importId: importId,
  );
}

class Due {
  Due({
    this.id,
    required this.person,
    required this.direction,
    required this.amount,
    this.settled = 0,
    this.dueDate,
    this.note = '',
  });

  final int? id;
  final String person;
  final String direction; // 'they_owe' | 'i_owe'
  final double amount;
  final double settled;
  final String? dueDate;
  final String note;

  bool get theyOwe => direction == 'they_owe';
  double get left => (amount - settled).clamp(0, amount).toDouble();

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'person': person,
    'direction': direction,
    'amount': amount,
    'settled': settled,
    'due_date': dueDate,
    'note': note,
  };

  factory Due.fromMap(Map<String, Object?> m) => Due(
    id: _in(m['id']),
    person: _s(m['person']),
    direction: _s(m['direction']),
    amount: _d(m['amount']),
    settled: _d(m['settled']),
    dueDate: _sn(m['due_date']),
    note: _s(m['note']),
  );
}

class Bill {
  Bill({
    this.id,
    required this.name,
    required this.amount,
    required this.dueDay,
    required this.category,
    required this.paidWith,
    this.startsMonth,
    this.endsMonth,
    this.note = '',
    this.paidThisMonth = false,
  });

  final int? id;
  final String name;
  final double amount;
  final int dueDay;
  final String category;
  final String paidWith;
  final String? startsMonth; // YYYY-MM, first month it shows
  final String? endsMonth; // YYYY-MM
  final String note;
  final bool paidThisMonth; // filled in by the repository, not stored

  bool get onCard => paidWith == 'Credit card';

  /// A bill for one month only (e.g. a card statement or a premium).
  bool get oneTime => startsMonth != null && startsMonth == endsMonth;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'amount': amount,
    'due_day': dueDay,
    'category': category,
    'paid_with': paidWith,
    'starts_month': startsMonth,
    'ends_month': endsMonth,
    'note': note,
  };

  factory Bill.fromMap(Map<String, Object?> m) => Bill(
    id: _in(m['id']),
    name: _s(m['name']),
    amount: _d(m['amount']),
    dueDay: _in(m['due_day']) ?? 1,
    category: _s(m['category']),
    paidWith: _s(m['paid_with']),
    startsMonth: _sn(m['starts_month']),
    endsMonth: _sn(m['ends_month']),
    note: _s(m['note']),
    paidThisMonth: (_in(m['paid']) ?? 0) > 0,
  );
}

class Loan {
  Loan({
    this.id,
    required this.name,
    required this.type,
    this.principal,
    required this.emi,
    required this.totalEmis,
    this.emisPaid = 0,
    this.firstEmiMonth,
    this.emiDay,
    this.note = '',
  });

  final int? id;
  final String name;
  final String type;
  final double? principal;
  final double emi;
  final int totalEmis;
  final int emisPaid;
  final String? firstEmiMonth;
  final int? emiDay;
  final String note;

  int get emisLeft => (totalEmis - emisPaid).clamp(0, totalEmis);
  bool get closed => emisLeft == 0;
  double get leftToPay => emisLeft * emi;
  double get paidSoFar => emisPaid.clamp(0, totalEmis) * emi;
  double get totalPayable => totalEmis * emi;
  double? get interest =>
      (principal != null && principal! > 0) ? totalPayable - principal! : null;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'type': type,
    'principal': principal,
    'emi': emi,
    'total_emis': totalEmis,
    'emis_paid': emisPaid,
    'first_emi_month': firstEmiMonth,
    'emi_day': emiDay,
    'note': note,
  };

  factory Loan.fromMap(Map<String, Object?> m) => Loan(
    id: _in(m['id']),
    name: _s(m['name']),
    type: _s(m['type']),
    principal: _dn(m['principal']),
    emi: _d(m['emi']),
    totalEmis: _in(m['total_emis']) ?? 0,
    emisPaid: _in(m['emis_paid']) ?? 0,
    firstEmiMonth: _sn(m['first_emi_month']),
    emiDay: _in(m['emi_day']),
    note: _s(m['note']),
  );

  Loan copyWith({int? emisPaid}) => Loan(
    id: id,
    name: name,
    type: type,
    principal: principal,
    emi: emi,
    totalEmis: totalEmis,
    emisPaid: emisPaid ?? this.emisPaid,
    firstEmiMonth: firstEmiMonth,
    emiDay: emiDay,
    note: note,
  );
}

class Investment {
  Investment({
    this.id,
    required this.name,
    required this.type,
    this.monthly,
    this.invested,
    this.currentValue,
    this.units,
    this.avgPrice,
    this.currentPrice,
    this.valueUpdated,
    this.startMonth,
    this.growthPct,
    this.maturityMonth,
    this.payUntilMonth,
    this.fromSalary = false,
    this.note = '',
    this.fundName = '',
    this.paused = false,
  });

  final int? id;
  final String name;
  final String type;
  final double? monthly;

  /// The fund or plan, e.g. "Parag Parikh Flexi Cap – Direct Growth".
  final String fundName;

  /// A paused SIP stops adding its monthly amount until resumed.
  final bool paused;

  /// Null until the user fills it in (shown as "Add amount", not ₹0).
  final double? invested;
  final double? currentValue;
  final double? units;
  final double? avgPrice;
  final double? currentPrice;
  final String? valueUpdated; // YYYY-MM-DD
  final String? startMonth; // YYYY-MM

  /// Expected growth a year, in percent (e.g. 8.25). Null: not projected.
  final double? growthPct;

  /// YYYY-MM when it matures or pays out (EPF: age 58). Optional. It keeps
  /// growing until then.
  final String? maturityMonth;

  /// YYYY-MM of the last monthly payment, when that's before maturity (e.g.
  /// pay in for 10 years, withdraw after 20). Null: pay in until maturity.
  final String? payUntilMonth;

  /// The month payments stop: the earlier of [payUntilMonth] and
  /// [maturityMonth]. Null: they don't stop.
  String? get payEnd {
    final p = payUntilMonth, m = maturityMonth;
    if (p == null) return m;
    if (m == null) return p;
    return p.compareTo(m) < 0 ? p : m;
  }

  /// Money comes straight from salary (EPF): adding to it logs no spending.
  final bool fromSalary;
  final String note;

  /// True when either amount is still empty.
  bool get amountsMissing => invested == null || currentValue == null;
  double get investedAmount => invested ?? 0;
  double get worthAmount => currentValue ?? 0;
  double get gain => worthAmount - investedAmount;
  double? get gainPct => !amountsMissing && investedAmount > 0
      ? gain / investedAmount * 100
      : null;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'type': type,
    'monthly': monthly,
    'invested': invested,
    'current_value': currentValue,
    'units': units,
    'avg_price': avgPrice,
    'current_price': currentPrice,
    'value_updated': valueUpdated,
    'start_month': startMonth,
    'growth_pct': growthPct,
    'maturity_month': maturityMonth,
    'pay_until_month': payUntilMonth,
    'from_salary': fromSalary ? 1 : 0,
    'note': note,
    'fund_name': fundName,
    'paused': paused ? 1 : 0,
  };

  factory Investment.fromMap(Map<String, Object?> m) => Investment(
    id: _in(m['id']),
    name: _s(m['name']),
    type: _s(m['type']),
    monthly: _dn(m['monthly']),
    invested: _dn(m['invested']),
    currentValue: _dn(m['current_value']),
    units: _dn(m['units']),
    avgPrice: _dn(m['avg_price']),
    currentPrice: _dn(m['current_price']),
    valueUpdated: _sn(m['value_updated']),
    startMonth: _sn(m['start_month']),
    growthPct: _dn(m['growth_pct']),
    maturityMonth: _sn(m['maturity_month']),
    payUntilMonth: _sn(m['pay_until_month']),
    fromSalary: (_in(m['from_salary']) ?? 0) == 1,
    note: _s(m['note']),
    fundName: _s(m['fund_name']),
    paused: (_in(m['paused']) ?? 0) == 1,
  );
}

class Shortcut {
  Shortcut({
    this.id,
    required this.label,
    required this.kind,
    required this.category,
    this.amount,
    this.party = '',
    this.account = 'Bank',
    this.sortOrder = 0,
  });

  final int? id;
  final String label;
  final String kind;
  final String category;
  final double? amount;
  final String party;
  final String account;
  final int sortOrder;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'label': label,
    'kind': kind,
    'category': category,
    'amount': amount,
    'party': party,
    'account': account,
    'sort_order': sortOrder,
  };

  factory Shortcut.fromMap(Map<String, Object?> m) => Shortcut(
    id: _in(m['id']),
    label: _s(m['label']),
    kind: _s(m['kind']),
    category: _s(m['category']),
    amount: _dn(m['amount']),
    party: _s(m['party']),
    account: _s(m['account']),
    sortOrder: _in(m['sort_order']) ?? 0,
  );
}

class ImportRecord {
  ImportRecord({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.count,
    this.firstDate,
    this.lastDate,
  });
  final int id;
  final String name;
  final int createdAt;
  final int count;
  final String? firstDate;
  final String? lastDate;
}

class NetWorthPoint {
  NetWorthPoint(this.month, this.saved, this.owed);
  final String month;
  final double saved;
  final double owed;
  double get net => saved - owed;
}

/// Thrown when input fails validation. [message] is shown to the user.
class ValidationException implements Exception {
  ValidationException(this.message);
  final String message;
  @override
  String toString() => message;
}
