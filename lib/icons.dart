/// Every icon and tile colour in one place. Cupertino icons first; Material
/// icons only where Cupertino has none (fork & knife, fuel pump, two-wheeler,
/// graduation cap, wallet, rising chart, coins).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'models/catalog.dart';

class TileStyle {
  const TileStyle(this.icon, this.color);
  final IconData icon;
  final Color color;
}

const Map<String, TileStyle> categoryStyles = {
  // Money out, in list order. Neighbours never share a colour.
  'EMI': TileStyle(CupertinoIcons.calendar, Color(0xFF5856D6)),
  'Credit card bill': TileStyle(CupertinoIcons.creditcard, Color(0xFFFF2D55)),
  'Rent': TileStyle(CupertinoIcons.house, Color(0xFFA2845E)),
  'Groceries': TileStyle(CupertinoIcons.cart, Color(0xFF34C759)),
  'Shopping': TileStyle(CupertinoIcons.bag, Color(0xFFBF5AF2)),
  'Entertainment': TileStyle(CupertinoIcons.film, Color(0xFFE8590C)),
  'Phone & internet': TileStyle(CupertinoIcons.wifi, Color(0xFF0A84FF)),
  'Electricity': TileStyle(CupertinoIcons.bolt, Color(0xFFE0A800)),
  'Insurance': TileStyle(CupertinoIcons.checkmark_shield, Color(0xFF00897B)),
  'Investments': TileStyle(Icons.trending_up, Color(0xFF6E8B3D)),
  'Loan repaid': TileStyle(
    CupertinoIcons.square_arrow_right,
    Color(0xFFB3261E),
  ),
  'Personal': TileStyle(CupertinoIcons.person, Color(0xFF8E8E93)),
  'Food & eating out': TileStyle(Icons.restaurant, Color(0xFFFF9500)),
  'Travel & fuel': TileStyle(Icons.local_gas_station, Color(0xFF30B0C7)),
  'Other': TileStyle(CupertinoIcons.tag, Color(0xFF636366)),
  // Money in.
  'Salary': TileStyle(Icons.account_balance_wallet_outlined, Color(0xFF248A3D)),
  'Family': TileStyle(CupertinoIcons.person_3, Color(0xFFFF9500)),
  'Friend paid back': TileStyle(CupertinoIcons.person_2, Color(0xFF007AFF)),
  'Refund or sale': TileStyle(
    CupertinoIcons.arrow_2_circlepath,
    Color(0xFF5AC8FA),
  ),
  'Borrowed': TileStyle(CupertinoIcons.arrow_down_to_line, Color(0xFFFF3B30)),
  // Extras.
  'Import': TileStyle(CupertinoIcons.doc_text, Color(0xFF636366)),
};

const TileStyle _fallback = TileStyle(CupertinoIcons.tag, Color(0xFF636366));

TileStyle categoryStyle(String category) =>
    categoryStyles[category] ?? _fallback;

const Map<String, TileStyle> loanTypeStyles = {
  'home': TileStyle(CupertinoIcons.house, Color(0xFF5856D6)), // indigo
  'car': TileStyle(CupertinoIcons.car_detailed, Color(0xFF007AFF)), // blue
  'bike': TileStyle(Icons.two_wheeler, Color(0xFF30B0C7)), // teal
  'personal': TileStyle(CupertinoIcons.person, Color(0xFFFF9500)), // orange
  'education': TileStyle(Icons.school_outlined, Color(0xFFAF52DE)), // purple
  'gold': TileStyle(Icons.toll, Color(0xFFC99700)), // gold, stacked coins
  'card': TileStyle(CupertinoIcons.creditcard, Color(0xFFFF2D55)), // pink
  'gadget': TileStyle(
    CupertinoIcons.device_phone_portrait,
    Color(0xFF636366),
  ), // graphite
  'business': TileStyle(CupertinoIcons.briefcase, Color(0xFFA2845E)), // brown
  'other': TileStyle(CupertinoIcons.doc, Color(0xFF8E8E93)), // grey
};

TileStyle loanTypeStyle(String type) =>
    loanTypeStyles[type] ?? loanTypeStyles['other']!;

/// Family icon for Mom, Papa, Bhaiya, Didi…; the friends icon for everyone else.
TileStyle personStyle(String name) => familyNames.hasMatch(name)
    ? categoryStyles['Family']!
    : categoryStyles['Friend paid back']!;

const TileStyle investmentStyle = TileStyle(
  Icons.trending_up,
  Color(0xFF6E8B3D),
);

/// Icons for the bottom tab bar.
class TabIcons {
  static const IconData log = CupertinoIcons.list_bullet;
  static const IconData summary = CupertinoIcons.chart_bar;
  static const IconData owed = CupertinoIcons.person_2;
  static const IconData wealth = Icons.trending_up;
  static const IconData bills = CupertinoIcons.calendar;
}

/// Colours for donut slices when two categories would clash.
const List<Color> chartFallbackPalette = [
  Color(0xFF007AFF),
  Color(0xFFFF9500),
  Color(0xFF34C759),
  Color(0xFFAF52DE),
  Color(0xFFFF2D55),
  Color(0xFF5AC8FA),
  Color(0xFFE0A800),
  Color(0xFF8E8E93),
];
