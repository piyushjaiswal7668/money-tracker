import 'package:intl/intl.dart';

/// The app's idea of "now". Always the phone's local time, never UTC.
/// Tests replace it to pin a date.
DateTime Function() clock = DateTime.now;

final NumberFormat _inr0 = NumberFormat.decimalPattern('en_IN')
  ..maximumFractionDigits = 0;
final NumberFormat _inr2 = NumberFormat.decimalPattern('en_IN')
  ..minimumFractionDigits = 2
  ..maximumFractionDigits = 2;

/// ₹1,02,904 style. Rounds only for display.
String inr(num n) {
  final rounded = n.round();
  final s = _inr0.format(rounded.abs());
  return rounded < 0 ? '−₹$s' : '₹$s';
}

/// Like [inr] but with paise when there are any: ₹1,234 or ₹1,234.50
/// (prices, NAVs).
String inr2(num n) {
  final a = n.abs();
  final whole = (a * 100).round() % 100 == 0;
  final s = whole ? _inr0.format(a.round()) : _inr2.format(a);
  return n < 0 ? '−₹$s' : '₹$s';
}

/// "+₹500" / "−₹500".
String signedInr(num n) => n < 0 ? '−${inr(-n)}' : '+${inr(n)}';

String _pad(int n) => n.toString().padLeft(2, '0');

/// YYYY-MM-DD for a local date.
String ymd(DateTime d) => '${d.year}-${_pad(d.month)}-${_pad(d.day)}';

/// YYYY-MM for a local date.
String ym(DateTime d) => '${d.year}-${_pad(d.month)}';

String today() => ymd(clock());
String currentMonth() => ym(clock());

final RegExp _ymdRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final RegExp _ymRe = RegExp(r'^(\d{4})-(\d{2})$');

/// Parses YYYY-MM-DD strictly; returns null for impossible dates like 2026-02-30.
DateTime? parseYmd(String? s) {
  if (s == null) return null;
  final m = _ymdRe.firstMatch(s);
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final dt = DateTime(y, mo, d);
  if (dt.year != y || dt.month != mo || dt.day != d) return null;
  return dt;
}

bool isValidYmd(String? s) => parseYmd(s) != null;

bool isValidYm(String? s) {
  if (s == null) return false;
  final m = _ymRe.firstMatch(s);
  if (m == null) return false;
  final mo = int.parse(m[2]!);
  return mo >= 1 && mo <= 12;
}

/// Adds [n] months to a YYYY-MM string.
String addMonths(String month, int n) {
  final p = month.split('-');
  final d = DateTime(int.parse(p[0]), int.parse(p[1]) + n, 1);
  return ym(d);
}

int daysInMonth(String month) {
  final p = month.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0).day;
}

/// Number of months from [a] to [b] (b − a).
int monthsBetween(String a, String b) {
  final pa = a.split('-'), pb = b.split('-');
  return (int.parse(pb[0]) - int.parse(pa[0])) * 12 +
      int.parse(pb[1]) -
      int.parse(pa[1]);
}

/// "Dec 2026".
String fmtMonth(String? month) {
  if (!isValidYm(month)) return '–';
  final p = month!.split('-');
  return DateFormat('MMM yyyy')
      .format(DateTime(int.parse(p[0]), int.parse(p[1])));
}

/// "Dec".
String shortMonth(String month) {
  final p = month.split('-');
  return DateFormat('MMM').format(DateTime(int.parse(p[0]), int.parse(p[1])));
}

/// "Tue, 15 Dec".
String fmtDay(String? date) {
  final d = parseYmd(date);
  if (d == null) return '–';
  return DateFormat('EEE, d MMM').format(d);
}

/// "15 Dec 2026".
String fmtDate(String? date) {
  final d = parseYmd(date);
  if (d == null) return '–';
  return DateFormat('d MMM yyyy').format(d);
}

/// 1st, 2nd, 3rd, 4th, 11th, 21st…
String ordinal(int d) {
  if (d % 100 >= 11 && d % 100 <= 13) return '${d}th';
  switch (d % 10) {
    case 1:
      return '${d}st';
    case 2:
      return '${d}nd';
    case 3:
      return '${d}rd';
    default:
      return '${d}th';
  }
}

/// Parses user-typed or spreadsheet money: "₹1,02,904.50", "Rs. 500", "(200)", "300 Dr".
double? parseAmount(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  var s = v.toString().trim();
  if (s.isEmpty) return null;
  s = s.replaceAll(RegExp(r'₹|rs\.?|inr|,|\s', caseSensitive: false), '');
  var neg =
      RegExp(r'^\(.*\)$').hasMatch(s) ||
      RegExp(r'dr$', caseSensitive: false).hasMatch(s) ||
      s.startsWith('-') ||
      s.startsWith('−');
  s = s
      .replaceAll(RegExp(r'[()]'), '')
      .replaceAll(RegExp(r'(cr|dr)$', caseSensitive: false), '')
      .replaceAll('−', '-')
      .replaceFirst(RegExp(r'^-'), '');
  final n = double.tryParse(s);
  if (n == null) return null;
  if (n == 0) neg = false;
  return neg ? -n : n;
}
