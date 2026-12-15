/// Popular places to pay, by category. Names only: no logos are bundled or
/// drawn; each pick shows its category's generic icon. Edit freely.
library;

const Map<String, List<String>> merchantsByCategory = {
  'Groceries': [
    'Blinkit',
    'Zepto',
    'Swiggy Instamart',
    'BigBasket',
    'Flipkart Minutes',
    'JioMart',
    'DMart',
  ],
  'Food & eating out': [
    'Swiggy',
    'Zomato',
    'District',
    'EatSure',
    "Domino's",
    "McDonald's",
  ],
  'Shopping': ['Amazon', 'Flipkart', 'Myntra', 'Meesho', 'Ajio', 'Nykaa'],
  'Entertainment': [
    'District',
    'BookMyShow',
    'Netflix',
    'Prime Video',
    'JioHotstar',
    'Spotify',
    'YouTube Premium',
  ],
  'Travel & fuel': [
    'Uber',
    'Ola',
    'Rapido',
    'IRCTC',
    'MakeMyTrip',
    'redBus',
    'Petrol pump',
  ],
  'Phone & internet': ['Jio', 'Airtel', 'Vi', 'BSNL', 'Broadband'],
  'Rent': ['Landlord', 'NoBroker', 'CRED RentPay'],
  'Credit card bill': ['CRED'], // plus the user's own cards, added at runtime
  'Insurance': ['LIC', 'Policybazaar', 'ACKO'],
  'Investments': ['Groww', 'Zerodha', 'Upstox', 'INDmoney', 'Kuvera'],
};

/// Shown for any category without its own list.
const List<String> popularMerchants = [
  'Blinkit',
  'Zepto',
  'Swiggy',
  'Zomato',
  'Amazon',
  'Flipkart',
  'District',
  'Uber',
];

/// The category a place belongs to (first list it appears in).
final Map<String, String> merchantCategory = () {
  final m = <String, String>{};
  merchantsByCategory.forEach((cat, list) {
    for (final name in list) {
      m.putIfAbsent(name, () => cat);
    }
  });
  return m;
}();

/// Categories that are "generic": picking a place there also switches the
/// category to match the place.
bool isGenericCategory(String category) =>
    !merchantsByCategory.containsKey(category);

/// The picks for [category], with the user's most used places first.
/// [cards] are the user's card accounts (for Credit card bill).
List<String> merchantsFor(
  String category, {
  Map<String, int> useCounts = const {},
  List<String> cards = const [],
}) {
  final base = merchantsByCategory[category];
  final list = <String>[
    ...(base ?? popularMerchants),
    if (category == 'Credit card bill') ...cards,
  ];
  final seen = <String>{};
  final unique = [
    for (final m in list)
      if (seen.add(m)) m,
  ];
  final indexed = unique.asMap().entries.toList()
    ..sort((a, b) {
      final ca = useCounts[a.value] ?? 0, cb = useCounts[b.value] ?? 0;
      return ca != cb ? cb.compareTo(ca) : a.key.compareTo(b.key);
    });
  return [for (final e in indexed) e.value];
}
