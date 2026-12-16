/// A ready-made CSV layout for Settings → Import, and a prompt the user can
/// paste into any AI chat (their own, outside this app) to turn their data
/// into that layout. Nothing here uses the network.
library;

import '../models/catalog.dart';

const String importTemplateName = 'MoneyTracker-import-template.csv';

const List<String> importColumns = [
  'Date',
  'Type',
  'Amount',
  'Category',
  'From/To',
  'Paid from',
  'Note',
];

/// The template: the header row and three example rows.
String importTemplateCsv() => [
  importColumns.join(','),
  '2026-12-01,in,60000,Salary,Employer,Bank,December salary',
  '2026-12-03,out,1250.50,Groceries,Local store,UPI,',
  '2026-12-05,out,9345,EMI,Personal loan,Bank,"EMI 3 of 8"',
].join('\n');

/// Instructions for an AI chat that converts the user's own records.
String importAiPrompt() =>
    '''
Convert my money records below into a CSV file for the Money Tracker app.

Rules:
- Use exactly these columns, in this order, with this header row:
  ${importColumns.join(',')}
- Date: YYYY-MM-DD (for example 2026-12-05). If only a month is known, use the 1st.
- Leave out planned or future rows: only money that has already come in or gone out. Rows dated after today are skipped on import.
- Type: "in" for money received, "out" for money spent or paid.
- Amount: a plain positive number, no ₹ sign, no commas (for example 1250.50).
- Category for "out" rows, one of: ${outCategories.join(', ')}.
- Category for "in" rows, one of: ${inCategories.join(', ')}.
  If nothing fits, use Other.
- From/To: who paid me or whom I paid (shop, person, company). Can be empty.
- Paid from: the account used, such as Bank, Cash, UPI or a card name. Use Bank if unknown.
- Note: anything else worth keeping. Can be empty.
- One row per transaction. Skip totals, balances and empty rows.
- Put any field that contains a comma in double quotes.
- Reply with only the CSV, nothing before or after it.

Example:
${importTemplateCsv()}

My records:
[paste your records, bank statement text or spreadsheet here]
''';
