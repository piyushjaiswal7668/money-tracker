/// Turns text read from a screenshot (on-device OCR) into holdings, using
/// keyword and number heuristics for the usual layouts: Zerodha / Groww /
/// Upstox holdings, mutual fund apps and ULIP fund statements.
library;

/// One holding read from a screenshot, before the user reviews it.
class Holding {
  Holding({
    this.name = '',
    this.type = 'Other',
    this.units,
    this.avgPrice,
    this.currentPrice,
    this.invested,
    this.currentValue,
  });

  String name;
  String type;
  double? units;
  double? avgPrice;
  double? currentPrice;
  double? invested;
  double? currentValue;

  /// Fills invested/value from units × price when they weren't shown.
  void complete() {
    if (invested == null && units != null && avgPrice != null) {
      invested = _round2(units! * avgPrice!);
    }
    if (currentValue == null && units != null && currentPrice != null) {
      currentValue = _round2(units! * currentPrice!);
    }
  }

  bool get usable =>
      name.trim().isNotEmpty && (invested != null || currentValue != null);

  @override
  String toString() =>
      'Holding($name, $type, units=$units, avg=$avgPrice, now=$currentPrice, inv=$invested, val=$currentValue)';
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

enum _Field { units, avg, price, invested, value }

/// Keywords for each field. Order matters: longer phrases first.
final List<(RegExp, _Field)> _keywords =
    <(String, _Field)>[
          (
            r'(?:cur(?:rent)?\.?\s*val(?:ue)?|market\s*value|mkt\.?\s*val(?:ue)?|fund\s*value|present\s*value|current\s*amount|value\s*now|total\s*value)',
            _Field.value,
          ),
          (
            r'(?:invested(?:\s*amount|\s*value)?|amount\s*invested|investment\s*amount|buy\s*value|cost\s*value|total\s*cost|purchase\s*value)',
            _Field.invested,
          ),
          (
            r'(?:avg\.?\s*(?:buy\s*)?(?:price|cost|nav)?|average\s*(?:buy\s*)?(?:price|cost|nav)?|buy\s*(?:avg\.?|price)|purchase\s*(?:nav|price))',
            _Field.avg,
          ),
          (
            r'(?:ltp|cmp|last\s*traded\s*price|market\s*price|current\s*price|current\s*nav|latest\s*nav|nav)',
            _Field.price,
          ),
          (
            r'(?:qty\.?|quantity|units|no\.?\s*of\s*units|shares)',
            _Field.units,
          ),
        ]
        .map((e) => (RegExp('^${e.$1}\\b[:\\s.]*', caseSensitive: false), e.$2))
        .toList();

/// Standalone "current"/"invested" labels used by MF apps (Groww, Kuvera…).
final RegExp _bareCurrent = RegExp(r'^current\b[:\s]*', caseSensitive: false);

/// Lines that are never a holding's name.
final RegExp _noise = RegExp(
  r'^(holdings?|positions?|portfolio|investments?|dashboard|overview|summary|total|overall|returns?|p\s*&\s*l|p&l|pnl|day.?s?\s*(p&l|change|gain)|today|1d|xirr|cagr|abs\.?\s*returns?|equity|stocks?|mutual\s*funds?|funds?|sort|filter|search|analytics|watchlist|orders?|account|profile|nse|bse|nfo|gain|loss|unrealised|realised|current|invested|units|nav|fund\s*name|scheme|qty|ltp|avg|value|amount|date|as\s*on|statement|policy|ulip|sip|lumpsum|see\s*all|view\s*all|explore|home|kite|console|coin|groww|zerodha|upstox|insurance|premium|allocation|charges)\b.*$',
  caseSensitive: false,
);

final RegExp _number = RegExp(
  r'[-+−]?\s*(?:₹|rs\.?|inr)?\s*\d[\d,]*(?:\.\d+)?',
  caseSensitive: false,
);

double? _num(String s) {
  final cleaned = s
      .replaceAll(RegExp(r'₹|rs\.?|inr|,|\s', caseSensitive: false), '')
      .replaceAll('−', '-');
  return double.tryParse(cleaned);
}

/// Cleans up common OCR noise: "1, 02,904" → "1,02,904", "₹\n500" → "₹500".
String normaliseOcr(String raw) {
  var s = raw.replaceAll('\r', '');
  s = s.replaceAllMapped(RegExp(r'(\d)\s*,\s+(\d)'), (m) => '${m[1]},${m[2]}');
  s = s.replaceAllMapped(RegExp(r'(\d)\s+\.\s*(\d)'), (m) => '${m[1]}.${m[2]}');
  s = s.replaceAllMapped(
    RegExp(r'(₹|Rs\.?)\s*\n\s*(\d)'),
    (m) => '${m[1]}${m[2]}',
  );
  // "O" or "o" read inside numbers.
  final oInNumber = RegExp(r'(?<=\d)[Oo](?=[\d,.Oo\s]|$)|(?<=[\d,.])[Oo]');
  for (var i = 0; i < 6 && oInNumber.hasMatch(s); i++) {
    s = s.replaceAll(oInNumber, '0');
  }
  // Separators used between fields on one line.
  s = s.replaceAll(RegExp(r'\s*[•·|]\s*'), '\n');
  return s;
}

bool _isPercentOrGain(String line) {
  final l = line.trim();
  return RegExp(r'%\)?\s*$').hasMatch(l) ||
      RegExp(r'^[-+−]\s*(₹|rs)?\s*\d', caseSensitive: false).hasMatch(l) ||
      RegExp(r'^\(?[-+−]?\d[\d,.]*%\)?$').hasMatch(l);
}

/// A line that looks like a fund/stock name rather than numbers or labels.
bool _looksLikeName(String line) {
  final l = line.trim();
  if (l.length < 2 || l.length > 80) return false;
  final letters = RegExp(r'[A-Za-z]').allMatches(l).length;
  final digits = RegExp(r'\d').allMatches(l).length;
  if (letters < 2) return false;
  if (digits > letters) return false;
  if (_noise.hasMatch(l)) return false;
  for (final k in _keywords) {
    if (k.$1.hasMatch(l)) return false;
  }
  if (RegExp(r'^\d').hasMatch(l)) return false;
  if (RegExp(r'^\d+\s*shares?', caseSensitive: false).hasMatch(l)) return false;
  return true;
}

String _guessType(String name, {bool ulipContext = false}) {
  final n = name.toLowerCase();
  if (ulipContext) return 'ULIP';
  if (RegExp(
    r'\bfund\b|growth|direct|regular|idcw|dividend|\bplan\b|flexi|index|elss|liquid|debt|hybrid|bluechip|small cap|mid cap|large cap',
  ).hasMatch(n)) {
    return 'SIP / Mutual fund';
  }
  if (RegExp(r'^[A-Z0-9&\-]{2,15}$').hasMatch(name.trim()) ||
      RegExp(r'\b(ltd|limited|industries|bank|corp)\b').hasMatch(n)) {
    return 'Stocks';
  }
  return 'Other';
}

/// Parses OCR text into holdings. Returns only rows with a name and a value.
List<Holding> parseHoldingsText(String raw) {
  final text = normaliseOcr(raw);
  final ulip = RegExp(
    r'\b(ulip|fund\s*value|policy|unit\s*statement)\b',
    caseSensitive: false,
  ).hasMatch(text);
  final lines = text
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  // ULIP / statement tables: "Equity Growth Fund 1,234.5678 45.6789 56,390.12".
  final table = _parseTable(lines, ulip);
  if (table.isNotEmpty) return table;

  final out = <Holding>[];
  var cur = Holding();
  final filled = <_Field>{};
  var pendingField = <_Field>[];
  var sawDataAfterName = false;

  void finish() {
    cur.complete();
    if (cur.usable) {
      cur.type = _guessType(cur.name, ulipContext: ulip);
      out.add(cur);
    }
    cur = Holding();
    filled.clear();
    pendingField = [];
    sawDataAfterName = false;
  }

  void set(_Field f, double v) {
    if (filled.contains(f)) {
      // The same field again means a new holding has started.
      finish();
    }
    filled.add(f);
    if (cur.name.isNotEmpty) sawDataAfterName = true;
    switch (f) {
      case _Field.units:
        cur.units = v;
      case _Field.avg:
        cur.avgPrice = v;
      case _Field.price:
        cur.currentPrice = v;
      case _Field.invested:
        cur.invested = v;
      case _Field.value:
        cur.currentValue = v;
    }
  }

  for (var line in lines) {
    // "10 shares" / "12.5 units" (Groww).
    final sharesM = RegExp(
      r'^(\d[\d,]*(?:\.\d+)?)\s*(shares?|units?|qty)\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (sharesM != null) {
      set(_Field.units, _num(sharesM[1]!)!);
      line = line.substring(sharesM.end).trim();
      if (line.isEmpty) continue;
    }

    // Keyword lines, possibly several on one line ("Qty 10 Avg 1520.50").
    var matchedKeyword = false;
    var rest = line;
    while (rest.isNotEmpty) {
      (RegExp, _Field)? hit;
      RegExpMatch? m;
      for (final k in _keywords) {
        m = k.$1.firstMatch(rest);
        if (m != null) {
          hit = k;
          break;
        }
      }
      if (hit == null && _bareCurrent.hasMatch(rest)) {
        m = _bareCurrent.firstMatch(rest);
        hit = (_bareCurrent, _Field.value);
      }
      if (hit == null || m == null) break;
      matchedKeyword = true;
      rest = rest.substring(m.end);
      final n = _number.matchAsPrefix(rest.trimLeft());
      if (n != null) {
        final v = _num(n[0]!);
        if (v != null) set(hit.$2, v.abs());
        rest = rest
            .trimLeft()
            .substring(n.end)
            .replaceFirst(RegExp(r'^\s*\([^)]*\)'), '')
            .trim();
      } else {
        // The number is on the next line.
        pendingField.add(hit.$2);
        break;
      }
    }
    if (matchedKeyword) continue;

    // A bare number line: fill a pending keyword, or treat as the value.
    final whole = RegExp(
      r'^[-+−]?\s*(?:₹|rs\.?)?\s*\d[\d,]*(?:\.\d+)?$',
      caseSensitive: false,
    ).hasMatch(line);
    if (whole) {
      if (_isPercentOrGain(line) && pendingField.isEmpty) continue;
      final v = _num(line);
      if (v == null) continue;
      if (pendingField.isNotEmpty) {
        set(pendingField.removeAt(0), v.abs());
      } else if (cur.name.isNotEmpty &&
          cur.currentValue == null &&
          RegExp(r'₹|rs|\.\d{1,2}$', caseSensitive: false).hasMatch(line)) {
        set(_Field.value, v.abs());
      }
      continue;
    }
    if (_isPercentOrGain(line)) continue;

    if (_looksLikeName(line)) {
      final name = line
          .replaceAll(RegExp(r'\s+(NSE|BSE|EQ)$', caseSensitive: false), '')
          .trim();
      if (cur.name.isNotEmpty && (sawDataAfterName || filled.isNotEmpty)) {
        finish();
      } else if (cur.name.isNotEmpty) {
        // Two name lines in a row: a long fund name wrapped over two lines.
        cur.name = '${cur.name} $name';
        continue;
      }
      cur.name = name;
    }
  }
  finish();
  return out;
}

/// Statement tables where each row has a name followed by 2–4 numbers.
List<Holding> _parseTable(List<String> lines, bool ulip) {
  // Column order from a header such as "Fund Name Units NAV Fund Value".
  var order = <_Field>[];
  final rows = <Holding>[];
  for (final line in lines) {
    final l = line.toLowerCase();
    if (RegExp(r'\bunits?\b').hasMatch(l) &&
        RegExp(r'\bnav\b|price|value').hasMatch(l) &&
        !RegExp(r'\d').hasMatch(l)) {
      final cols = <(int, _Field)>[];
      void add(RegExp re, _Field f) {
        final m = re.firstMatch(l);
        if (m != null) cols.add((m.start, f));
      }

      add(RegExp(r'\bunits?\b|\bqty\b'), _Field.units);
      add(RegExp(r'\bnav\b|\bprice\b'), _Field.price);
      add(RegExp(r'(fund\s*)?value'), _Field.value);
      add(RegExp(r'invested|cost'), _Field.invested);
      cols.sort((a, b) => a.$1.compareTo(b.$1));
      order = [for (final c in cols) c.$2];
      continue;
    }
    final m = RegExp(
      r'^([A-Za-z][A-Za-z0-9&().\-\s]{2,}?)\s+((?:[\d,]+(?:\.\d+)?\s+){1,3}[\d,]+(?:\.\d+)?)$',
    ).firstMatch(line);
    if (m == null) continue;
    final nums = RegExp(r'[\d,]+(?:\.\d+)?')
        .allMatches(m[2]!)
        .map((x) => _num(x[0]!)!)
        .toList();
    final h = Holding(name: m[1]!.trim());
    final cols = order.isNotEmpty && order.length == nums.length
        ? order
        : nums.length == 3
        ? [_Field.units, _Field.price, _Field.value]
        : nums.length == 4
        ? [_Field.units, _Field.avg, _Field.price, _Field.value]
        : [_Field.units, _Field.value];
    for (var i = 0; i < nums.length && i < cols.length; i++) {
      switch (cols[i]) {
        case _Field.units:
          h.units = nums[i];
        case _Field.avg:
          h.avgPrice = nums[i];
        case _Field.price:
          h.currentPrice = nums[i];
        case _Field.invested:
          h.invested = nums[i];
        case _Field.value:
          h.currentValue = nums[i];
      }
    }
    h.complete();
    if (h.usable) {
      h.type = _guessType(h.name, ulipContext: ulip);
      rows.add(h);
    }
  }
  return rows;
}
