/// Fixed lists the app offers. Users can add their own accounts in Settings.
library;

const List<String> outCategories = [
  'EMI',
  'Credit card bill',
  'Rent',
  'Groceries',
  'Shopping',
  'Entertainment',
  'Phone & internet',
  'Electricity',
  'Insurance',
  'Investments',
  'Loan repaid',
  'Personal',
  'Food & eating out',
  'Travel & fuel',
  'Other',
];

const List<String> inCategories = [
  'Salary',
  'Family',
  'Friend paid back',
  'Refund or sale',
  'Borrowed',
  'Other',
];

const List<String> defaultAccounts = [
  'Bank',
  'Cash',
  'UPI',
  'Google Pay',
  'PhonePe',
  'Paytm',
  'Amazon Pay',
  'HDFC card',
  'SBI card',
  'Axis card',
  'IDFC card',
  'Pay later',
];

const List<String> billPaidWith = ['Bank', 'Cash', 'UPI', 'Credit card'];

const List<String> investmentTypes = [
  'SIP / Mutual fund',
  'ULIP',
  'Stocks',
  'FD / RD',
  'PPF / EPF / NPS',
  'Gold',
  'Insurance (LIC)',
  'Other',
];

const List<String> loanTypeKeys = [
  'home',
  'car',
  'bike',
  'personal',
  'education',
  'gold',
  'card',
  'gadget',
  'business',
  'other',
];

const Map<String, String> loanTypeNames = {
  'home': 'Home loan',
  'car': 'Car loan',
  'bike': 'Bike or scooter',
  'personal': 'Personal loan',
  'education': 'Education loan',
  'gold': 'Gold loan',
  'card': 'Credit card EMI',
  'gadget': 'Phone or gadget EMI',
  'business': 'Business loan',
  'other': 'Other loan',
};

/// Guesses a loan type from its name ("SBI home loan" → home, "Activa" → bike).
String? guessLoanType(String name) {
  final n = ' ${name.toLowerCase()} ';
  bool has(String re) => RegExp(re).hasMatch(n);
  if (has(r'home|house|housing|flat|plot|\bhl\b')) return 'home';
  if (has(r'\bcar\b|\bsuv\b|sedan|hatchback')) return 'car';
  if (has(
    r'bike|scooter|scooty|two.?wheeler|activa|bullet|splendor|pulsar|ola s1|ather|jupiter|royal enfield',
  )) {
    return 'bike';
  }
  if (has(r'educat|student|study|college|university|tuition')) {
    return 'education';
  }
  if (has(r'\bgold\b')) return 'gold';
  if (has(
    r'iphone|phone|mobile|laptop|macbook|\btv\b|fridge|gadget|ipad|tablet|washing|\bac\b',
  )) {
    return 'gadget';
  }
  if (has(r'card|axis|hdfc|\bsbi\b|idfc|icici|amex|kotak')) return 'card';
  if (has(r'business|shop|msme|mudra')) return 'business';
  if (has(
    r'personal|cred|navi|money ?view|kreditbee|fibe|cheq|niyo|\bloan\b',
  )) {
    return 'personal';
  }
  return null;
}

/// Names that get the family icon on the Owed tab.
final RegExp familyNames = RegExp(
  r'\b(mom|mum|mummy|maa|mother|papa|dad|daddy|father|parents?|bhai|bhaiya|bhaiyya|didi|di|sister|brother|uncle|aunty|auntie|chacha|chachi|mama|mami|nana|nani|dada|dadi|bua|mausi|family|wife|husband)\b',
  caseSensitive: false,
);
