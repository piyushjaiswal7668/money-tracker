# Changelog

Versions follow `MAJOR.MINOR.PATCH`. The app's `version:` in `pubspec.yaml`
matches the git tag (`v1.0.0` ↔ `1.0.0+1`).

## 1.7.0 — 2026-12-17

- **Imports bring in only what has happened**: rows dated after today are
  left out of an import, and the preview says how many. The AI prompt and
  the Import page say so too.
- **Planned rows removed**: imported entries dated after today (from an
  import, or the spreadsheet starting data) are removed when the app opens,
  including any that an older backup brings back. Entries typed in by hand
  are never touched. Future months now show only bills and EMIs.
- **Swipe to delete**: the row leaves the list as soon as the delete is
  confirmed, and comes back with a message if the delete fails.

## 1.6.0 — 2026-12-17

- **Edit owed money**: tap a person in the Owed tab to change their name,
  who owes whom, the amount, how much has been got back or paid so far, the
  due date and the note. The amount can't go below what's already settled.
  Entries already in the log aren't changed; edit those in the Log tab.

## 1.5.0 — 2026-12-16

- **Permanent app ID** `com.piyushjaiswal.moneytracker` for the Play Store
  (Android, iOS and macOS). The personal copy uses the same ID.
- **Store builds can't carry personal data**: `tool/build_store.sh` builds
  the Play Store bundle with the personal seed file left out and checks the
  bundle afterwards. The Gradle build refuses a personal (`PERSONAL_PRO`)
  bundle, and a release build while the personal seed file is present.
  `tool/build_personal.sh` builds and installs the personal copy.
- **Save to phone**: a backup can be saved straight to a folder on the phone
  (e.g. Downloads), besides sharing the file.
- **Personal copy label**: Settings shows "Pro (personal copy)" even if a
  trial was started, and the Pro sheet says everything is already on
  instead of offering a trial or purchase.
- **Accounts as pots** (e.g. "Family account"): Summary shows each account's
  balance (came in − spent, all time). Tapping an account, here or in
  Settings → Accounts, opens its balance, spending by category and entries
  by month, with **Share statement** as plain text.
- A bill's "Paid with" can be one of your own accounts.

## 1.4.0 — 2026-12-16

- **Pay in until / Matures**: an investment can stop taking monthly payments
  before it matures (e.g. pay in for 10 years, withdraw after 20). Payments
  stop at "Pay in until"; it keeps growing until "Matures". Leaving "Pay in
  until" empty pays in until maturity, as before. Paying in can't end after
  it matures.
- **Growth graph ranges**: Next 5 years / Paying until … / Matures …, each
  shown when it applies. "You put in" stops at the pay-in end, and the
  expected text says when payments stop and when it matures.
- The estimate for today stops adding payments after the pay-in end but
  keeps growing.
- Database version 4 adds the pay-in end; older databases and backups are
  upgraded on open or restore.

## 1.3.0 — 2026-12-16

- **Growth graph range**: investments ending more than 5 years away show the
  next 5 years first, so recent values are readable, with a switch to see
  until the end date. The legend's expected amount follows the range shown.
- Month labels along the graph are spaced so they don't run into each other.

## 1.2.0 — 2026-12-16

- **Edit a bill**: tap a bill to change its name, amount, due day, category,
  how it's paid, and its new **Starts** / **Ends** months. Months already
  ticked stay ticked. A bill can't end before it starts.
- **Investment page**: with no amounts yet, the graph and expected value ask
  for them instead of starting from ₹0. A line asks for the start month when
  it's missing. Dashed legend marks for the expected and put-in lines.

## 1.1.0 — 2026-12-16

- **Investment page**: tap an investment to see invested, worth now, return so
  far, an estimate for today, the expected value and return by its end date
  (or in 10 years), and a graph of real values plus the expected path.
- **Keeps growing until paused**: a SIP or ULIP adds its monthly amount every
  month after its last real value (at its growth rate) until paused or its end
  date. Update the real value any time (a nudge appears after 7 days); the
  months added are saved as invested. **Pause / Resume** for SIPs.
- **Fund / plan name** on investments. "Matures" is now "Invest until".
- **Import help**: share a CSV template, or copy a prompt to paste into any AI
  chat to convert your records into that layout (the app itself sends nothing).
- **Privacy policy** page in Settings and About, also in `PRIVACY.md` for the
  store listings. Version shown on Settings → About.
- "Send feedback" is hidden until a feedback email is set.

## 1.0.0 — 2026-12-16

First release. Everything in `BUILD_INSTRUCTIONS.md`, plus changes made while
testing on a real phone:

- **Daily log, Summary, Owed, Loans & SIPs, Bills** tabs, offline, no account.
- **Import** from CSV / Excel (.csv, .xlsx, .xls, .xlsm); remove an import in one tap.
- **Export** entries as CSV, PDF month report, backup file, optional Google Drive backup.
- **Read on this phone**: holdings from screenshots with on-device text recognition;
  optional "Read with AI" using the user's own key.
- **EPF passbook import**: the EPFO PDF (one or more years) or screenshots, read
  on the phone. Grows the EPF balance without adding Log entries (it comes from salary).
- **Expected returns**: yearly growth, maturity month and "from salary" on
  investments; net worth projection uses the growth rates.
- **Bills**: start month, one-time bills, notes; browse past and future months.
- **Income reminders** (daily or monthly) and an "expected soon" note on the Log.
- Investment and loan amounts can be left empty until known (shown as "Add amount").
- Leaving a tab and coming back shows that tab's main page.
- Personal copy build (`--dart-define=PERSONAL_PRO=true`) with the owner's
  starting data loaded from Settings; the data file is kept out of git.
- Database version 3 (repairs databases from early test builds).
- Release builds keep ML Kit classes so on-device reading works after shrinking.
