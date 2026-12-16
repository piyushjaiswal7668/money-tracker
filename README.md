# Money Tracker

A private, offline personal money tracker for Android (Flutter, Cupertino look).
No login, no server, no ads, no analytics. Everything lives in a SQLite database on the phone.

**Tabs:** Log · Summary · Owed · Loans & SIPs · Bills. Settings is the gear on the Log tab.

## Build and run

Requirements: Flutter 3.50+ (Dart 3.14), Android SDK with platform 37, JDK 17.

```sh
flutter pub get
flutter analyze          # 0 issues expected
flutter test             # unit + widget tests (198)
flutter run -d <device>  # debug build: Pro is unlocked automatically (kDebugMode)
flutter test integration_test -d <device>   # end-to-end on a real phone (debug only)
flutter build apk --release                 # build/app/outputs/flutter-apk/app-release.apk
```

For a smaller download per phone: `flutter build apk --release --split-per-abi`.
For Google Play: `flutter build appbundle --release`.

**Your personal copy (Pro unlocked):** `flutter build apk --release --dart-define=PERSONAL_PRO=true`,
then `adb install -r build/app/outputs/flutter-apk/app-release.apk` (`-r` keeps your data).
Settings shows "Pro (personal copy)". Always use this flag for your own phone, because a
build without it falls back to the free limits. Never use it for a Play Store build: that
build must leave the flag off so Pro comes only from Google Play.

## Release signing

`android/key.properties` points at the upload keystore. Both are ignored by git and must never be committed.

```
storePassword=…
keyPassword=…
keyAlias=upload
storeFile=/absolute/path/to/money-tracker-upload.jks
```

**Back up the keystore and key.properties somewhere safe** (a password manager or an encrypted drive).
Without them you can't publish updates to the same app. If `key.properties` is missing, release builds fall back to the debug key.

## Where the network is used (and only there)

| File | When |
|---|---|
| `lib/services/ai_reader.dart` | Only after the user saves their own Anthropic/OpenAI key, turns AI reading on (Pro), and taps **Read with AI** or **Test key**. |
| `lib/services/drive_backup.dart` | Only when the user turns on Drive backup (Pro), or taps **Back up now** / **Restore from Google Drive**. |

A unit test (`test/theme_misc_test.dart`) fails the build if network code appears anywhere else, or if an analytics/ads SDK is added.
The AI key, the Drive backup password and lock data live only in `flutter_secure_storage`, never in SQLite, backups, exports or logs.

## One-time setup outside the code

- **Google Play Billing:** create the non-consumable product `pro_lifetime` (₹299) in Play Console. Test with licence testers.
- **Google Drive backup:** in a Google Cloud project, enable the Drive API. Create an OAuth client of type *Android* with package `com.piyushjaiswal.moneytracker` and the SHA-1 of your upload key (`keytool -list -v -keystore <jks> -alias upload`).
  - The app only asks for `drive.appdata`. Check Google's verification requirements before launch.
  - Play App Signing uses a different SHA-1: add that one too.
- **Feedback email:** set `feedbackEmail` in `lib/screens/settings_pages.dart`. It's empty by default, so the mail app opens with only the subject filled in.

## Personal starting data

`lib/seed_personal.dart` holds your own bills, loans, investments, shortcuts and two friend loans. A fresh install starts empty.
Load it once from **Settings → Import my starting data**. Fill in the amounts marked "fill in" / "confirm" in the app afterwards.

## Project layout

```
lib/
  main.dart, app.dart          start-up, tabs, lock, onboarding gate
  data/                        database.dart (versioned migrations), repository.dart, logic.dart (pure rules)
  models/                      models.dart, catalog.dart (categories, accounts, loan types)
  services/                    backup, drive_backup, ai_reader, holdings_parser, importer, export, pro,
                               notifications, app_lock, secrets, platform
  screens/                     log, summary, owed, wealth (+forms, scan), bills, settings (+pages), onboarding
  widgets/                     common UI, charts, paywall, data_builder, entry_form
  theme.dart, icons.dart, merchants.dart, seed_personal.dart
android/app/src/main/kotlin/…/MainActivity.kt   app icons (activity-aliases), FLAG_SECURE, links, time zone
```

## Known limits and deliberate choices

- The 7-day Pro trial is local, because Play has no free trials for one-time products. It resets on reinstall, like the use counters.
- Light mode uses the accessible green #248A3D and red #D70015, since #34C759 fails 3:1 on white. Dark mode uses #34C759 and #FF453A.
- The app lock uses the phone's own fingerprint, face or PIN through `local_auth`. There is no separate app PIN.
- Old binary `.xls` files can't be read by the `excel` package. The app asks you to save them as `.xlsx` or `.csv`.
- The PDF month report uses a small built-in PDF writer, so no extra package is needed. "₹" prints as "Rs." in the PDF's standard font.
- Android Lint's release-only check is skipped for third-party plugin modules (it crashes inside image_picker and in_app_purchase). The app module keeps it.

## iPhone and Mac

The code is cross-platform, but these builds need extra setup that hasn't been done:
- Xcode with an Apple developer account.
- `NSFaceIDUsageDescription` and `NSPhotoLibraryUsageDescription` in `Info.plist`.
- An iOS OAuth client for Drive.
- StoreKit products in place of Play Billing.
- Alternate app icons via `CFBundleAlternateIcons`.
