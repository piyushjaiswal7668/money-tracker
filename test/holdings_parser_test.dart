import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/services/holdings_parser.dart';

void main() {
  test('Zerodha Kite holdings (qty line before the name)', () {
    const text = '''
Holdings (2)
Qty. 10 • Avg. 1,520.50
INFY
+12.35%
+1,195.00
Invested 15,205.00
LTP 1,640.00 (+0.42%)
Qty. 25 • Avg. 245.30
ITC
Invested 6,132.50
LTP 452.10 (-0.20%)
''';
    final h = parseHoldingsText(text);
    expect(h, hasLength(2));
    expect(h[0].name, 'INFY');
    expect(h[0].units, 10);
    expect(h[0].avgPrice, 1520.5);
    expect(h[0].currentPrice, 1640);
    expect(h[0].invested, 15205);
    expect(h[0].currentValue, 16400);
    expect(h[0].type, 'Stocks');
    expect(h[1].name, 'ITC');
    expect(h[1].units, 25);
    expect(h[1].currentValue, closeTo(11302.5, 0.01));
  });

  test('Groww mutual fund app', () {
    const text = '''
Mutual Funds
Parag Parikh Flexi Cap Fund
Direct Growth
Current
₹1,25,430.50
Invested
₹1,00,000
Returns +₹25,430.50 (25.43%)
HDFC Index Fund Nifty 50 Plan
Current ₹52,300
Invested ₹48,000
''';
    final h = parseHoldingsText(text);
    expect(h, hasLength(2));
    expect(h[0].name, 'Parag Parikh Flexi Cap Fund Direct Growth');
    expect(h[0].currentValue, 125430.5);
    expect(h[0].invested, 100000);
    expect(h[0].type, 'SIP / Mutual fund');
    expect(h[1].name, 'HDFC Index Fund Nifty 50 Plan');
    expect(h[1].currentValue, 52300);
    expect(h[1].invested, 48000);
  });

  test('ULIP fund statement table', () {
    const text = '''
Unit Statement - ULIP
Fund Name Units NAV Fund Value
Equity Growth Fund 1,234.5678 45.6789 56,393.70
Balanced Fund II 512.1000 31.2000 15,977.52
''';
    final h = parseHoldingsText(text);
    expect(h, hasLength(2));
    expect(h[0].name, 'Equity Growth Fund');
    expect(h[0].units, 1234.5678);
    expect(h[0].currentPrice, 45.6789);
    expect(h[0].currentValue, 56393.70);
    expect(h[0].type, 'ULIP');
    expect(h[1].name, 'Balanced Fund II');
    expect(h[1].currentValue, 15977.52);
  });

  test('Messy OCR with commas, ₹ signs, O for 0 and line breaks', () {
    const text = '''
Reliance Industries
1O shares · Avg. ₹ 2, 4OO.50
Current value
₹
26,5OO.OO
+₹2,495 (10.39%)
Upstox
TATAMOTORS NSE
Qty 4 | Avg 980
LTP 1,012.25
Cur. val 4,049
''';
    final h = parseHoldingsText(text);
    expect(h, hasLength(2));
    expect(h[0].name, 'Reliance Industries');
    expect(h[0].units, 10);
    expect(h[0].avgPrice, 2400.5);
    expect(h[0].currentValue, 26500);
    expect(h[0].invested, 24005);
    expect(h[1].name, 'TATAMOTORS');
    expect(h[1].units, 4);
    expect(h[1].avgPrice, 980);
    expect(h[1].currentPrice, 1012.25);
    expect(h[1].currentValue, 4049);
  });

  test('Nothing readable gives an empty list', () {
    expect(parseHoldingsText('Good morning\nSettings\n12:45'), isEmpty);
    expect(parseHoldingsText(''), isEmpty);
  });
}
