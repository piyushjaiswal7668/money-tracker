# Build: Money Tracker (Flutter, offline-first, no login)

You are working in an empty folder on my MacBook. Build a complete, tested, bug-free personal money tracker app in Flutter, and finish with a release Android APK installed on my Android phone. Work through every phase below in order and don't stop until the final checklist passes. Fix problems yourself. Only stop to ask me when you need my password, a click on my phone, or a download that needs my approval.

`money-tracker.html` in this folder is a working web version. Use it as the reference for features, screens, colours and wording, but rebuild everything natively in Flutter (no WebView).

---

## Phase 1: Set up the machine (install anything missing)

1. **Homebrew.** Check for it with `brew --version`. If it's missing, install it from brew.sh. That needs my password, so ask me to type it.
2. **Flutter.** Check for it with `flutter --version`. If it's missing, run `brew install --cask flutter`.
3. **Java 17.** Run `brew install --cask zulu@17` if it's missing.
4. **Android SDK.**
   - If Android Studio is missing, run `brew install --cask android-studio`.
   - Make sure the SDK command-line tools, platform-tools, the latest stable platform and build-tools are installed. Use `sdkmanager`, or ask me to open Android Studio once to finish its setup wizard.
   - Point Flutter at the SDK with `flutter config --android-sdk <path>`.
   - Accept the licences: `yes | flutter doctor --android-licenses`.
5. **Doctor.** Run `flutter doctor -v` and fix every Android item until it's green. Ignore the iOS, Xcode, Chrome and Windows items for now; just list them for me at the end.
6. **My phone.**
   - Run `flutter devices` and `adb devices`.
   - If my phone isn't listed, tell me exactly what to do: turn on Developer options by tapping Build number seven times, turn on USB debugging, plug the phone in, and allow the prompt that appears.
   - Then wait and check again.
7. **Emulator.** Also create and boot an emulator (Pixel, recent API level) so you can test without the phone.

## Phase 2: Create the project

- Run `flutter create --org com.personal --project-name money_tracker --platforms=android,ios,macos .`
- Set the app's display name to "Money Tracker".
- Use the latest stable versions of only these packages:
  - `sqflite` and `path` for the local database
  - `intl` for Indian ₹ formatting, like ₹1,02,904
  - `flutter_local_notifications` and `timezone` for bill reminders
  - `google_mlkit_text_recognition` and `image_picker` for reading screenshots offline
  - `fl_chart` for the net worth charts
  - `in_app_purchase` for the Pro upgrade through Google Play Billing
  - `google_sign_in`, `googleapis` and `workmanager` for the Pro automatic Drive backup, and `cryptography` for encrypted backups
  - `flutter_secure_storage` for the optional AI key, `http` for the optional AI request, and `local_auth` for the optional app lock
  - `share_plus`, `path_provider` and `file_picker` for export and backup
  - `flutter_test`, `integration_test` and `sqflite_common_ffi` (dev only) for tests
- Show me the planned folder structure before you write the screens. Don't wait for my reply; carry on.

Use this structure:
```
lib/
  main.dart
  theme.dart              # colours, text styles
  models/                 # Entry, Due, Bill (with toMap/fromMap)
  data/database.dart      # sqflite open, migrations, seed
  data/repository.dart    # all queries; screens never touch SQL
  utils/money.dart        # ₹ formatting, month helpers
  screens/log_screen.dart
  screens/summary_screen.dart
  screens/owed_screen.dart
  screens/bills_screen.dart
  widgets/                # shared widgets (grouped list, category icon, bars)
test/                     # unit + widget tests
integration_test/         # end-to-end test
```

## Phase 3: Fully offline, with a local database

- **Offline-first, no account:**
  - No login, no sign-up, no server, no Firebase, no analytics, no ads, no tracking SDKs.
  - Every feature works in airplane mode.
  - The only network call in the whole app is the optional "Read with AI" request (see below). It is sent only when the user has saved their own key, turned AI on, and tapped the button.
  - Keep the `INTERNET` permission for that call, but put all network code in one file, `lib/services/ai_reader.dart`, so it's easy to audit.
- **SQLite through `sqflite`.** Version the database and write a proper `onUpgrade` so future changes never wipe my data.
- **Tables:**
  - `entries`: id, kind ('in' or 'out'), amount REAL, category, party (who it came from, or who it was paid to), account (where it was paid from, or received into), date TEXT (YYYY-MM-DD), note, created_at
  - `dues`: id, person, direction ('they_owe' or 'i_owe'), amount, settled, due_date, note
  - `bills`: id, name, amount, due_day INT 1–31, category, paid_with, ends_month TEXT (YYYY-MM, may be NULL)
  - `bill_payments`: bill_id, month (YYYY-MM), with a unique key on both
  - `loans`: id, name, type (home, car, bike, personal, education, gold, card, gadget, business, other), principal (nullable), emi, total_emis, emis_paid, first_emi_month (YYYY-MM, nullable), emi_day (nullable), note
  - `investments`: id, name, type, monthly (nullable), invested, current_value, units (nullable), avg_price (nullable), current_price (nullable), value_updated (date), start_month (nullable)
  - `net_worth_history`: month (YYYY-MM, unique), saved, owed
  - `investment_values`: investment_id, date, value (history of manual value updates)
  - `settings`: key TEXT primary key, value TEXT (theme, accent, app icon, reminders on/off, last backup date and so on)
  - `shortcuts`: id, label, kind, category, amount (nullable), party, account, sort_order
- **Integrity.** Validate every insert: amounts must be greater than 0, dates must be valid, due days must be 1–31. Wrap multi-step changes, such as settling a due and adding its log entry, in a transaction.
- **Dates.** Always use the phone's local date, never UTC.
- **Money.** Store amounts as numbers and round only for display.

**Categories for money out:** EMI, Credit card bill, Rent, Groceries, Shopping, Entertainment, Phone & internet, Electricity, Insurance, Investments, Loan repaid, Personal, Food & eating out, Travel & fuel, Other.
**Categories for money in:** Salary, Family, Friend paid back, Refund or sale, Borrowed, Other.
**Accounts** (used for both "Paid from" and "Received in"): Bank, Cash, UPI, Google Pay, PhonePe, Paytm, Amazon Pay, HDFC card, SBI card, Axis card, IDFC card, Pay later. Users can add their own accounts in Settings, such as other banks or cards. Bills use Bank, Cash, UPI or Credit card.

**Starting data.** This is my personal data. Put it in `seed_personal.dart`, which I can load in the release app from Settings with an "Import my starting data" button (asking for confirmation, and only once). A normal fresh install starts completely empty, so other people get a clean app.

| Bill | Amount | Due day | Category | Paid with | Ends |
|---|---|---|---|---|---|
| Personal loan EMI (₹5 lakh) | 24011 | 5 | EMI | Bank | 2028-01 |
| Personal loan EMI (₹1 lakh) | 9345 | 5 | EMI | Bank | 2027-08 |
| Car loan EMI | 22548 | 5 | EMI | Bank | 2031-08 |
| Axis card EMI | 20000 | 30 | Credit card bill | Bank | 2027-06 |
| ULIP 1 | 10000 | 1 | Investments | Credit card | – |
| ULIP 2 | 5000 | 23 | Investments | Credit card | – |
| Term insurance | 1869 | 10 | Insurance | Credit card | – |
| Electricity | 2000 | 8 | Electricity | Credit card | – |
| SIP 1 | 1000 | 5 | Investments | Bank | – |
| SIP 2 | 1000 | 8 | Investments | Bank | – |

Shortcuts (only for my own copy; a fresh install for anyone else starts with none):
- Family money: in, Family, ₹1,000, from Parents, into Bank
- Salary: in, Salary, ₹85,000, from Employer, into Bank
- Groceries: out, Groceries, no amount, from HDFC card
- Personal: out, Personal, no amount, from Cash

Loans:
- Cred loan (₹5 lakh): EMI 24011, 24 EMIs, 11 paid, first EMI 2026-02, day 5
- Car loan: EMI 22548, 60 EMIs, 4 paid, first EMI 2026-09, day 5 (loan amount to be filled in)
- Personal loan (₹1 lakh): EMI 9345, 8 left (total and paid to be confirmed), day 5
- Axis card EMI: EMI 20000, 6 EMIs, 0 paid, first EMI 2027-01, day 30

Investments (amounts to be filled in): ULIP 1 (₹10,000 a month), ULIP 2 (₹5,000 a month), Mutual fund SIPs (₹2,000 a month), LIC policy

Dues:
- Friend (wedding loan): I owe ₹20,000, due 2027-01-20.
- Friend I lent ₹10,000: they owe me ₹10,000, due 2027-01-25.

## Phase 4: Screens, in Apple / iOS style on every platform

- **Look.** Use `CupertinoApp` and Cupertino widgets everywhere, including on Android: a large navigation title, a bottom `CupertinoTabBar` with 5 tabs (Log, Summary, Owed, Loans & SIPs, Bills), and grouped inset lists with 12px corners.
- **Colours.** Background #F2F2F7 (dark #000000), cards #FFFFFF (dark #1C1C1E), accent #007AFF, money in #34C759, money out #FF3B30. Follow the phone's light and dark mode.
- **Icons everywhere, never letters.** Every category, loan type, bill, person and import gets a small white line icon on a rounded-square coloured tile (34×34, 9px corners), as in the HTML file. Use the same colour and icon every time a thing appears.
  - **Categories:**
    - EMI: a calendar
    - Credit card bill: a card
    - Rent: a house
    - Groceries: a cart
    - Electricity: a bolt
    - Insurance: a shield with a tick
    - Investments: a rising chart
    - Loan repaid: an arrow out
    - Personal: a person
    - Food & eating out: a fork and knife
    - Travel & fuel: a fuel pump
    - Other: a tag
    - Salary: a wallet
    - Family: a family group
    - Friend paid back: two people
    - Refund or sale: circular arrows
    - Borrowed: an arrow down
    - Shopping: a bag
    - Entertainment: a film strip
    - Phone & internet: a wifi signal
  - **Loan types**, each with its own colour:
    - Home loan: a house, indigo
    - Car loan: a car, blue
    - Bike or scooter: a two-wheeler, teal
    - Personal loan: a person, orange
    - Education loan: a graduation cap, purple
    - Gold loan: stacked coins, gold
    - Credit card EMI: a card, pink
    - Phone or gadget EMI: a phone, graphite
    - Business loan: a briefcase, brown
    - Other loan: a document, grey
  - **The loan form** has a Type picker that shows the icon next to it, and guesses the type from the name as I type ("SBI home loan" becomes Home, "Activa" becomes Bike, "iPhone EMI" becomes Gadget) until I pick a type myself.
  - **The Owed tab** shows the family icon for names like Mom, Papa, Bhaiya or Didi, and the friends icon for everyone else.
  - **Icon set:** use one consistent set, such as `CupertinoIcons` plus `lucide_icons` or Material symbols for the ones Cupertino lacks (two-wheeler, fuel pump, graduation cap). Check that every icon name exists, and keep all the mappings in one `icons.dart` file.
  - **Tests:** every category and loan type has an icon and colour, and no two neighbouring categories share a colour.

### Log (home tab)
- A summary card at the top: "Left this month" in large type, with money in and money out under it.
- A horizontal row of **shortcuts** at the top. These belong to each user; nothing is hard-coded in the app.
  - Tapping a shortcut only pre-fills the form (type, category, amount if saved, From / Paid to, account, today's date). Nothing is saved until I tap Add entry, and every field stays editable.
  - Under the form, a "Save as shortcut" button saves the current form as a new shortcut. Its label is the From / Paid to name, or the category if that's empty. Refuse a duplicate label of the same type.
  - An "Edit" chip at the end of the row switches to edit mode: tapping a shortcut deletes it (with a confirmation), and shortcuts can be reordered by drag. "Done" leaves edit mode.
  - When there are no shortcuts, show a short hint explaining how to make one.
  - Money-in shortcuts are blue with a "+", money-out shortcuts are plain.
- An add form:
  - A Money out / Money in segmented control
  - Amount, using a numeric keyboard
  - Category, using a picker
  - For money out: "Paid to" (the shop, person or service) and "Paid from" (the account)
  - For money in: "From" (the person or company) and "Received in" (the account)
  - The Paid to / From field suggests names I've used before
  - **Popular places:** for money out, a scrollable row of picks under the form, matched to the chosen category. Tapping one fills "Paid to", and if the category is generic it also sets the category to match the place.
    - Groceries: Blinkit, Zepto, Swiggy Instamart, BigBasket, Flipkart Minutes, JioMart, DMart
    - Food & eating out: Swiggy, Zomato, District, EatSure, Domino's, McDonald's
    - Shopping: Amazon, Flipkart, Myntra, Meesho, Ajio, Nykaa
    - Entertainment: District, BookMyShow, Netflix, Prime Video, JioHotstar, Spotify, YouTube Premium
    - Travel & fuel: Uber, Ola, Rapido, IRCTC, MakeMyTrip, redBus, Petrol pump
    - Phone & internet: Jio, Airtel, Vi, BSNL, Broadband
    - Rent: Landlord, NoBroker, CRED RentPay
    - Credit card bill: CRED, plus the user's own cards
    - Insurance: LIC, Policybazaar, ACKO
    - Investments: Groww, Zerodha, Upstox, INDmoney, Kuvera
    - Any other category: the most popular ones (Blinkit, Zepto, Swiggy, Zomato, Amazon, Flipkart, District, Uber)
  - **No brand logos.** Each pick shows the generic icon of its category (a cart for grocery apps, a fork and knife for food apps, a bag for shopping) and the name as plain text. Never bundle or draw any company's logo.
  - Keep the list in one `merchants.dart` file so it's easy to update. The places the user picks most often move to the front of the row.
  - Date, defaulting to today, using a Cupertino date picker
  - Note
- This month's entries, grouped by day, newest first. Each row shows the category, "From X into Bank" or "To Y · HDFC card", the note and the amount.
  - Swipe left to delete, with a confirmation.
  - Tap an entry to edit it.
- After adding, show a short confirmation and clear the form.

### Summary
- A month picker, defaulting to this month.
- **Chart style switch:** a Bars / Donut segmented control under the month picker, remembered between visits. It applies to "Where the money went" and "Where it came from".
  - **Bars:** a coloured bar per category, using the category's own colour.
  - **Donut:** the total in the centre, the 7 biggest categories plus "Others", each in its category colour with no two slices the same colour, and a legend listing name, % and ₹.
  - Animate between the two (`fl_chart` PieChart and BarChart). Tapping a slice or bar highlights it and shows its amount.
- The top 8 people or places I paid, and the top 8 who paid me, are always shown as bars.
- **Last 12 months:** a line chart of money in (green) and money out (red) for the 12 months ending at the chosen month, with dots on each month, a legend showing the 12-month totals, and tap-to-see values.
- **Spending through the month:** a running total of money out, day by day, for the chosen month (a filled blue line, stopping at today for the current month) against last month (a dashed grey line), with a legend showing both totals.
- Spending by account (bank, cash, cards, UPI apps) as bars.
- **Premium touches:** charts animate in, values count up, light and dark mode and every theme work, and an empty chart shows a friendly hint instead of a blank box.
- Free users get all of these. The Pro themes recolour them.
- A "Family money" card: the total received, how many days of the month it came in, and progress towards ₹1,000 a day.

### Owed
- Two sections: "Owed to me" and "I owe".
- Each row shows the person, how much is settled out of the total, how much is left, the due date and a progress bar.
- A row shows an Overdue state in red when it's past its due date with money still left.
- The "Got money" / "Paid" button opens a sheet asking for an amount (defaulting to what's left). It adds that amount to settled, capped at the total. In the same transaction it adds a log entry: "Friend paid back" (money in) or "Loan repaid" (money out), with the person's name as From / Paid to.
- A form to add a person. Swipe to delete, with a confirmation.

### Loans & investments (a 5th tab between Owed and Bills)
- Everything here is entered and updated by hand. No market data, no APIs.
- **Net worth (top of the tab):**
  - Three figures: saved & invested (total worth now), still owe (total left on all loans), and net worth (the first minus the second).
  - A line chart of the next 24 months:
    - A red line for what I owe, going down as each EMI is paid, worked out from each loan's EMIs left.
    - A green line for savings, going up by the total monthly investment amount, with no market growth assumed.
    - Draw it with `CustomPainter` or `fl_chart`, label both lines at their ends, and put month labels at 0, 12 and 24.
  - A line under the chart: "Debt-free by <month>" (the latest last-EMI month).
  - Save a monthly net-worth snapshot in a `net_worth_history` table (month, saved, owed) on first launch each month, and add a second chart of the real history once there are 2 or more months.
- **Update from a screenshot (fully offline, on the phone):**
  - Pick an image or take a photo, then run `google_mlkit_text_recognition`. It runs offline with no API key; turn off any model download that needs the internet by bundling the Latin model.
  - Parse the recognised text into holdings: name, units or quantity, average or buy price, current price or LTP or NAV, invested and current value. Recognise the usual layouts of Zerodha / Groww / Upstox holdings screens and ULIP fund statements (fund name, units, NAV, fund value), using keyword and number heuristics.
  - Show an editable review sheet where every field can be fixed. Match each holding by name to an existing investment ("Updates X") or mark it new.
  - Save only after I confirm. Store units, avg price and current price on the investment, and add the value to its history.
  - If nothing can be read, say so and offer manual entry.
- **Optional: "Read with AI" (bring your own key).** This is free in the app. Users pay their AI provider directly, and the developer runs no server and pays for nothing.
  - **Settings → AI screenshot reading.** Off by default.
    - Pick a provider: Anthropic (Claude) or OpenAI (ChatGPT).
    - Paste an API key, with a "Test key" button.
    - Choose the model from a short list, with a sensible default and an "other" text field. Check each provider's current API docs for the model names and the image request format; don't hard-code from memory.
    - "Remove key" deletes it.
  - **Explain clearly on that screen:**
    - The key is the user's own and is billed by the provider per use; a screenshot usually costs very little.
    - When AI is used, the screenshot is sent to that provider. Offline reading never sends anything.
    - Links: where to get a key, and how to set a monthly spending limit on the provider's site.
  - **Store the key only in `flutter_secure_storage`.**
    - Never in SQLite, backups, exports, logs or crash messages.
    - Show only its last 4 characters after saving.
    - Never put a key in the source code.
  - **Using it:** when AI is on, the screenshot sheet shows two buttons, "Read offline" and "Read with AI".
    - The AI request sends the image with a strict prompt that asks for a JSON array of {name, type, units, avgPrice, currentPrice, invested, currentValue}, using null for anything not visible.
    - Parse it defensively, then show the **same editable review sheet**. Nothing saves without confirmation.
  - **Errors:** show plain messages for a bad key (401), no credit or rate limit (429), no internet, a timeout of 60s, and an unreadable reply. Each one offers offline reading instead.
  - **Tests:** unit test the JSON parsing with mocked replies (a good reply, JSON wrapped in text, a bad reply, and an empty array), and confirm that no request is ever made while AI is off.
  - Unit test the parser against at least 4 sample texts (broker holdings, a mutual fund app, a ULIP statement, and messy OCR with commas, ₹ signs and line breaks).
- Investment cards also show "N units · avg ₹X · now ₹Y" when units are known.
- **Loans:**
  - A summary at the top: total EMIs each month, total still to pay, and the number of active loans.
  - One card per loan: name, loan amount, EMI and EMI day, "X of N paid" with a progress bar, EMIs left, amount left to pay, last EMI month, paid so far, total payable, and interest (total payable minus loan amount, when the loan amount is known).
  - Work out the last EMI as first EMI month + total − 1, or this month + EMIs left − 1 when there's no start month.
  - "Paid this month's EMI" adds 1 to EMIs paid and adds an EMI log entry ("EMI 12 of 24"). Hide it once the loan is closed.
  - Edit and delete buttons, and a form to add a loan with every field. Refuse EMIs paid greater than total EMIs.
- **Investments:**
  - A summary at the top: total invested, total worth now, and total gain.
  - One card per investment: type, start month, monthly amount, amount invested, worth now, gain in ₹ and %, and when the value was last updated.
  - "Add money" asks for an amount, adds it to both invested and worth now, and logs an Investments entry.
  - "Update value" asks for the current value, saves it with today's date, and adds it to the value history.
  - Edit and delete buttons, and a form to add an investment.

### Bills
- Monthly bills sorted by due day, each with a round tick-circle.
- Ticking a bill marks it paid for this month.
  - If it's paid from Bank, Cash or UPI, also add a money-out log entry, with the bill's name as Paid to.
  - If it's on a credit card, don't add one, because it gets counted when the card bill is paid. Show a note saying so.
- Unticking removes the payment mark. Offer to delete the matching log entry too.
- A status pill on each bill: Upcoming, Overdue (past its due day and unpaid this month) or Paid.
- Hide bills whose end month has passed.
- A form to add a bill, and swipe to delete.

### Free and Pro (Google Play Billing, no server)
- **One Pro product,** a non-consumable `pro_lifetime` (launch price ₹299), with a 7-day free trial set up in Play Console.
  - Check ownership locally through `in_app_purchase` on every launch, and restore the purchase automatically after a reinstall.
  - No server and no login.
- **Free limits:**
  - Loans: 2 free, unlimited with Pro
  - Investments: 3 free
  - Offline screenshot reads: 3 free
  - Excel/CSV imports: 1 free
  - PDF month reports: 2 free
  - Reminders and the app lock: 7 days free
  - Automatic Google Drive backup, AI reading with your own key, the 24-month net worth chart and its history, and Pro themes, accent colours and app icons: Pro only (System, Light and Dark stay free)
  - Everything else, including backup and restore, is always free.
- **Paywall moments:** show a calm Pro sheet only at the moment a limit is hit, such as adding a 3rd loan or the 4th screenshot. It lists what Pro adds, the price, "Start 7-day free trial", "Restore purchase" and "Not now". Never show it on first launch and never as a pop-up.
- **Use counters:** keep them in the local database. They reset on reinstall; that's accepted.
- **Developer unlock:** when `kDebugMode` is true, Pro is always on. Release builds rely only on Google Play (use Play Console licence testers for testing). No hard-coded emails, device IDs or secret codes.
- **Tests:**
  - each limit and its paywall
  - a mocked purchase unlocking Pro
  - restore
  - the trial ending
  - that a release build never has the debug unlock

### Theme selector (Settings → Appearance)
- **Free for everyone:** appearance set to System, Light or Dark, using the Classic theme (the colours above).
- **Pro themes:** every theme works in both light and dark.
  - **Accent colours:** Classic Blue #007AFF, Indigo #5856D6, Purple #AF52DE, Pink #FF2D55, Orange #FF9500, Teal #30B0C7, Graphite #8E8E93.
  - **Full themes:**
    - Midnight: true black #000000 everywhere, an OLED battery saver, with a blue accent
    - Sand: warm off-white #F5F1E8 background, brown accent #A2845E, and a dark version
    - Royal: deep navy cards in dark mode with a gold accent #D4A017
- **Money colours stay fixed** in every theme: money in is green and money out is red, so the numbers always mean the same thing. No accent may be red or green.
- **Alternative app icons (Pro):** blue, black, sand and gold, using Android activity-aliases. Note that the launcher may take a moment to refresh.
- **The picker:** a grid of swatches, each showing a mini preview of the summary card. Tapping one applies it instantly.
  - Free users can try any Pro theme live, with a "Preview" banner and an "Unlock with Pro" button.
  - Leaving Settings without buying goes back to Classic.
- **How it's built:** colours live in one `AppTheme` class in `theme.dart`, exposed as a `ThemeExtension` (background, card, text, secondary text, separator, accent, money in, money out). No screen uses a hard-coded colour.
  - Save the choice in the `settings` table, and apply it before the first frame, so there's no flash of the wrong theme.
  - If Pro is lost (a refund), fall back to Classic.
- **Tests:**
  - every screen at the 3 phone sizes in every theme, light and dark, with no overflow or exceptions
  - a contrast check that body text against its background is at least 4.5:1 and money in/out against the card is at least 3:1, in every theme
  - the preview reverting for free users
  - the theme surviving a restart

### First launch, help and privacy (no login)
- **Welcome:** 3 short swipeable screens on first launch, each skippable:
  1. "Track every rupee: what came in, what went out, who it was from or to."
  2. "Loans, SIPs and net worth in one place."
  3. "Private by design: no account, no ads, your data stays on this phone."
  - The last screen has two buttons: "Start fresh", or "Import from Excel/CSV".
  - Ask for nothing else up front. No sign-up and no permissions until a feature needs them.
- **Help (Settings → How to use):** short illustrated cards, written in plain English and searchable:
  - adding an entry
  - making shortcuts
  - bills and the credit-card rule
  - tracking loans and EMIs
  - adding investments and updating values
  - reading a screenshot, offline or with AI
  - importing a spreadsheet
  - backing up and restoring
  - moving to a new phone
- **Empty states and tips:** every empty list explains what to do next in one line, with a button. On a tab's first visit, show a one-time tip pointing at its main action.
- **App lock (optional, Settings):** fingerprint or face with a PIN fallback (`local_auth`), and hide the app's content in the recent-apps screen when it's on.
- **Backup reminders:** since there's no cloud, show a gentle monthly reminder to save a backup file (to Google Drive, email or another phone through the share sheet). Show the date of the last backup in Settings.
- **About:** version, "Your data never leaves this phone unless you export it or use AI reading", and a link to send feedback by email.

### Settings (a gear icon in the Log tab's navigation bar)
- Import entries from a CSV or Excel file (.csv, .xlsx, .xls, .xlsm) using the `excel` and `csv` packages.
  - Find the header row in the first 15 rows. It needs a Date column, plus either an Amount column or Debit and Credit columns (as in a bank statement).
  - Optional columns: Type (in or out), Category, From/To, Paid from, Note.
  - Read dates as dd/mm/yyyy, yyyy-mm-dd, '15 Dec 2026' or Excel date numbers.
  - Show a preview (count, date range, money in and out, rows skipped) before importing.
  - Keep a list of imported files, each of which can be removed in one go.
- Export all entries to a CSV file through the share sheet.
- **Moving to a new phone: manual backup (free for everyone)**
  - Settings → Backup → "Save backup file": writes one file, `MoneyTracker-backup-YYYY-MM-DD.mtbak` (zipped JSON of every table, plus the app version and schema version), and opens the Android share sheet. The user can save it to Google Drive, Files, email or WhatsApp, or send it with Quick Share to the new phone.
  - Optional "Protect with a password": encrypts the file with AES-256-GCM, using a key derived from the password with PBKDF2 or Argon2 (the `cryptography` package). Warn clearly that a forgotten password means the backup can't be opened.
  - Settings → Backup → "Restore from file", or a "Restore a backup" button on the welcome screen of a fresh install: pick the file and check it (format, schema version, password if any). Show a summary (entries, loans, investments, date range), confirm "This replaces everything on this phone", then restore in one transaction. Migrate older schema versions forward.
  - Restoring never brings the AI key or the app lock PIN. The user sets those again.
  - **Tests:** a round trip of backup then restore gives identical data, with and without a password; a wrong password, a damaged file and a newer schema version all show clear errors.
- **Pro: automatic Google Drive backup**
  - Settings → Backup → "Back up to Google Drive automatically": the user signs in with their own Google account (`google_sign_in`), asking only for the `drive.appdata` scope.
    - The app saves into its hidden app-data folder in the user's own Drive. It can't see their other files, and the developer runs no server and pays nothing.
    - Create the OAuth client in a free Google Cloud project, and check whether Google needs app verification for this scope before launch.
  - **Frequency:** daily (default) or weekly, plus a backup after big changes such as an import or restore. Run it with `workmanager`, only on Wi-Fi by default, with an option for any network.
  - Keep the last 10 backups in Drive and delete older ones. Show "Last backed up: today 9:14 PM" in Settings, plus a "Back up now" button.
  - **Encryption:** Drive backups are encrypted by default with a backup password the user sets once, kept in `flutter_secure_storage`, so Google can't read the data either. Warn that it's needed on the new phone.
  - **New phone:** install the app, tap "Restore from Google Drive" on the welcome screen, sign in with the same Google account, pick a backup from the list (date, size, number of entries), enter the backup password, and it's restored.
  - **Failures:** a quiet notification if backups fail 3 times in a row (no internet, signed out, Drive full). Never block the app.
  - If Pro ends, stop automatic backups but keep existing Drive backups restorable, and keep manual backup free.
  - This is the only other network use besides AI reading. Keep it in `lib/services/drive_backup.dart`, and make sure it does nothing unless the user turned it on.
  - **Tests:** a mocked Drive (upload, list, prune to 10, download and restore), the schedule, Wi-Fi-only, and an encrypted round trip.
- Turn bill reminders on or off. These are local notifications at 9 AM the day before each bill's due day. Ask for notification permission properly, including on Android 13 and later.

## Phase 5: Quality: no bugs, no UI glitches

1. **Static checks.** `flutter analyze` must report 0 issues, and `dart format .` must be clean. Turn on strict lints in `analysis_options.yaml`: `strict-casts`, `strict-inference`, `strict-raw-types`.
2. **Unit tests** (with `sqflite_common_ffi`) covering:
   - ₹ formatting
   - month totals
   - category sums
   - overdue logic, including bills due on the 29th–31st in short months
   - ended bills being hidden
   - the credit-card bill rule
   - settling a due: the cap and the matching log entry
   - seed data loading only once
   - backup then restore giving identical data
   - rejecting invalid input
   - the AI key never appearing in backups or exports
   - the app lock
   - onboarding showing only once
3. **Widget tests** for every screen. Run each at three phone sizes (360×640, 393×852 and 430×932), in both light and dark mode, and at text scale 1.0 and 1.3. There must be no overflow errors ("RenderFlex overflowed"), no clipped text and no exceptions. Long names and amounts like ₹10,00,000 must fit or wrap cleanly.
4. **Integration test** (`integration_test/app_test.dart`), run on the emulator:
   - launch
   - add an expense and an income entry
   - check the totals
   - tick a bill
   - settle a due
   - change the month in Summary
   - delete an entry
   - restart the app and confirm everything was kept
5. **Run it.** Run the app in debug on the emulator and on my phone. Look at every screen, including with the keyboard open, and fix anything that looks wrong.
6. Re-run everything until it all passes. Don't skip or delete a failing test to make it pass.

## Phase 6: Release build and install

- Create a release signing key with `keytool`, and configure `android/app/build.gradle` to use it through `key.properties`.
  - Add `key.properties` and the keystore to `.gitignore`.
  - Tell me where the key is and to back it up. Without it, I can't update the app later.
- **App icon:** if `MoneyTracker-icons.zip` is in this folder, unzip it into the project (it holds `assets/icon/`) and follow its `ICONS_README.md`: run `flutter_launcher_icons` with `icon_blue.png`, the adaptive layers and `monochrome.png`. The Pro alternative icons are `icon_black`, `icon_sand` and `icon_gold`, with their adaptive layers, switched with activity-aliases. Check on the phone that the Flutter logo is gone everywhere (launcher, recent apps, notification icon, splash screen). Use `play_store_icon_512.png` for the store listing. If the zip isn't there, make a blue (#007AFF) rounded square with a white ₹ sign.
- Run `flutter build apk --release` and install it on my phone with `flutter install` or `adb install -r`.
- Open the installed release app on the phone. Check that it launches, works with Wi-Fi and mobile data turned off, and still has its data after I close and reopen it.

## Final checklist (report each item as pass or fail)

- [ ] `flutter doctor`: all Android items green
- [ ] `flutter analyze`: 0 issues
- [ ] all unit, widget and integration tests pass (give the count)
- [ ] no overflow or exceptions at any tested size, theme or text scale
- [ ] the only network code is in `ai_reader.dart` and `drive_backup.dart`; with AI and Drive backup off, the app makes zero network requests (prove it with a test or a proxy check)
- [ ] every feature works in airplane mode; onboarding, help and app lock work
- [ ] release APK built: give its path and size
- [ ] installed and opened on my phone, works offline, and data survives a restart
- [ ] backup: a manual round trip (with and without a password) and a mocked Drive round trip both restore identical data on a fresh install
- [ ] themes: every theme passes the contrast and layout tests; the choice survives a restart; free users can preview but not keep a Pro theme
- [ ] Pro: the debug build is fully unlocked; the paywall appears at each limit; a licence-tester purchase in a release build unlocks Pro and restores after reinstall
- [ ] what I'd need to also run it on iPhone (Xcode, an Apple developer account) and on Mac

Finally, write a short `README.md` with how to run, test, build and back up the app.
