import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/icons.dart';
import 'package:money_tracker/models/catalog.dart';
import 'package:money_tracker/services/export.dart';
import 'package:money_tracker/services/importer.dart';
import 'package:money_tracker/theme.dart';

import 'helpers.dart';

void main() {
  setUp(useTestClock);

  group('themes', () {
    for (final id in ThemeId.values) {
      for (final a in AccentId.values) {
        for (final b in Brightness.values) {
          test('contrast: ${id.name} / ${a.name} / ${b.name}', () {
            final t = AppTheme.build(id, a, b);
            expect(
              contrastRatio(t.text, t.background),
              greaterThanOrEqualTo(4.5),
            );
            expect(contrastRatio(t.text, t.card), greaterThanOrEqualTo(4.5));
            expect(
              contrastRatio(t.secondaryText, t.card),
              greaterThanOrEqualTo(4.5),
            );
            expect(contrastRatio(t.moneyIn, t.card), greaterThanOrEqualTo(3));
            expect(contrastRatio(t.moneyOut, t.card), greaterThanOrEqualTo(3));
            expect(
              contrastRatio(t.accentText, t.card),
              greaterThanOrEqualTo(4.5),
            );
            expect(
              contrastRatio(t.onAccent, t.accent),
              greaterThanOrEqualTo(3),
            );
          });
        }
      }
    }

    test('money colours are fixed in every theme', () {
      for (final b in Brightness.values) {
        final base = AppTheme.build(ThemeId.classic, AccentId.theme, b);
        for (final id in ThemeId.values) {
          for (final a in AccentId.values) {
            final t = AppTheme.build(id, a, b);
            expect(t.moneyIn, base.moneyIn);
            expect(t.moneyOut, base.moneyOut);
          }
        }
      }
    });

    test('no accent is red or green', () {
      for (final (l, d) in accentColors.values) {
        for (final c in [l, d]) {
          final hsl = HSLColor.fromColor(c);
          // Within 10° of pure red (#FF3B30 is ~3°); the spec’s Pink #FF2D55 is ~349°.
          final red = (hsl.hue < 10 || hsl.hue > 350) && hsl.saturation > 0.4;
          final green = hsl.hue > 90 && hsl.hue < 160 && hsl.saturation > 0.4;
          expect(red || green, isFalse, reason: '$c');
        }
      }
    });

    test('Midnight is true black', () {
      expect(
        AppTheme.build(
          ThemeId.midnight,
          AccentId.theme,
          Brightness.dark,
        ).background,
        const Color(0xFF000000),
      );
    });

    test('free users only preview Pro themes; leaving reverts', () async {
      final s = await makeState();
      await s.chooseTheme(theme: ThemeId.royal);
      expect(s.shownTheme, ThemeId.royal);
      expect(s.previewing, isTrue);
      expect(s.savedTheme, ThemeId.classic);
      s.endPreview();
      expect(s.shownTheme, ThemeId.classic);
      expect(await s.repo.getSetting('theme'), isNull);
    });

    test('the theme survives a restart', () async {
      final dir = Directory.systemTemp.createTempSync('mt');
      final path = '${dir.path}/t.db';
      final s = await makeState(
        repo: await openTestRepo(path: path),
        pro: true,
      );
      await s.chooseTheme(theme: ThemeId.sand, accent: AccentId.teal);
      await s.setAppearance(Appearance.dark);
      final again = await makeState(
        repo: await openTestRepo(path: path),
        pro: true,
      );
      expect(again.shownTheme, ThemeId.sand);
      expect(again.shownAccent, AccentId.teal);
      expect(again.appearance, Appearance.dark);
      // Losing Pro falls back to Classic.
      final free = await makeState(repo: await openTestRepo(path: path));
      expect(free.shownTheme, ThemeId.sand, reason: 'until Pro is checked');
      dir.deleteSync(recursive: true);
    });
  });

  group('icons and colours', () {
    test(
      'every category has its own icon tile; neighbours differ in colour',
      () {
        for (final c in [...outCategories, ...inCategories]) {
          expect(categoryStyles.containsKey(c), isTrue, reason: c);
        }
        for (var i = 1; i < outCategories.length; i++) {
          expect(
            categoryStyle(outCategories[i]).color,
            isNot(categoryStyle(outCategories[i - 1]).color),
            reason: outCategories[i],
          );
        }
        for (final k in loanTypeKeys) {
          expect(loanTypeStyles.containsKey(k), isTrue, reason: k);
        }
      },
    );
  });

  group('app lock and onboarding', () {
    test('the lock asks first, locks in the background, unlocks', () async {
      final auth = FakeAuth();
      final s = await makeState(auth: auth);
      expect(await s.lock.setEnabled(true), isTrue);
      expect(auth.calls, 1);
      s.lock.onBackground();
      expect(s.lock.locked, isTrue);
      auth.succeed = false;
      expect(await s.lock.unlock(), isFalse);
      expect(s.lock.locked, isTrue);
      auth.succeed = true;
      expect(await s.lock.unlock(), isTrue);
      expect(s.lock.locked, isFalse);
    });

    test('the lock refuses to turn on without a screen lock', () async {
      final s = await makeState(auth: FakeAuth(supported: false));
      expect(await s.lock.setEnabled(true), isFalse);
      expect(s.lock.enabled, isFalse);
    });

    test('a locked app starts locked', () async {
      final r = await openTestRepo();
      await r.setSetting('lock_enabled', '1');
      final s = await makeState(repo: r);
      expect(s.lock.locked, isTrue);
    });

    test('onboarding shows once', () async {
      final r = await openTestRepo();
      final s = await makeState(repo: r);
      expect(s.onboardingDone, isFalse);
      await s.finishOnboarding();
      expect((await makeState(repo: r)).onboardingDone, isTrue);
    });
  });

  group('import', () {
    Uint8List csv(String s) => Uint8List.fromList(utf8.encode(s));

    test('CSV with Date and Amount, header below a title', () {
      final p = parseImportFile(
        'mine.csv',
        csv(
          'My money\n\nDate,Type,Amount,Category,From/To,Note\n15/12/2026,out,450,Food & eating out,Swiggy,\n2026-12-01,in,"60,000",Salary,Employer,\n,,,,,\n',
        ),
      );
      expect(p.rows, hasLength(2));
      expect(p.totalIn, 60000);
      expect(p.totalOut, 450);
      expect(p.firstDate, '2026-12-01');
      expect(p.lastDate, '2026-12-15');
    });

    test('rows dated after today are left out', () {
      useTestClock(DateTime(2026, 12, 17, 10));
      final p = parseImportFile(
        'plan.csv',
        csv(
          'Date,Type,Amount,Category\n2026-12-01,in,50000,Salary\n2026-12-17,out,100,Groceries\n2026-12-18,out,200,Groceries\n2027-01-01,in,50000,Salary\n',
        ),
      );
      expect(p.rows.map((e) => e.date), ['2026-12-01', '2026-12-17']);
      expect(p.future, 2);
      expect(
        () => parseImportFile(
          'plan.csv',
          csv('Date,Amount\n2027-01-01,500\n2027-02-01,500\n'),
        ),
        throwsA(isA<ImportException>()),
      );
    });

    test('bank statement with Debit and Credit columns', () {
      final p = parseImportFile(
        'bank.csv',
        csv(
          'Txn Date;Narration;Debit;Credit\n14 Dec 2026;UPI-BLINKIT;1,234.50;\n15 Dec 2026;NEFT SALARY;;80000\n',
        ),
      );
      expect(p.rows.map((e) => e.kind), ['out', 'in']);
      expect(p.rows.first.amount, 1234.5);
    });

    test('dates in every supported form', () {
      expect(parseImportDate('15/12/2026'), '2026-12-15');
      expect(parseImportDate('2026-12-15'), '2026-12-15');
      expect(parseImportDate('15 Dec 2026'), '2026-12-15');
      expect(parseImportDate('Dec 15, 2026'), '2026-12-15');
      expect(parseImportDate(46371), '2026-12-15');
      expect(parseImportDate('31/02/2026'), isNull);
    });

    test('Excel files', () {
      final book = Excel.createExcel();
      final sheet = book['Sheet1'];
      sheet.appendRow([
        TextCellValue('Date'),
        TextCellValue('Amount'),
        TextCellValue('Category'),
      ]);
      sheet.appendRow([
        DateCellValue(year: 2026, month: 12, day: 3),
        IntCellValue(-250),
        TextCellValue('Fuel'),
      ]);
      sheet.appendRow([
        TextCellValue('04/12/2026'),
        DoubleCellValue(99.5),
        TextCellValue('Groceries'),
      ]);
      final p = parseImportFile(
        'book.xlsx',
        Uint8List.fromList(book.encode()!),
      );
      expect(p.rows, hasLength(2));
      expect(p.rows.first.date, '2026-12-03');
    });

    test('clear errors for unusable files', () {
      expect(
        () => parseImportFile('x.csv', csv('a,b\n1,2\n')),
        throwsA(isA<ImportException>()),
      );
      expect(
        () => parseImportFile('x.xls', csv('not excel')),
        throwsA(
          isA<ImportException>().having(
            (e) => e.message,
            'm',
            contains('.xlsx'),
          ),
        ),
      );
      expect(
        () => parseImportFile('x.pdf', csv('')),
        throwsA(isA<ImportException>()),
      );
    });

    test('an export can be imported back', () async {
      final Repository r = await openTestRepo();
      await r.addEntry(
        out(450, 'Food & eating out', party: 'Swiggy, Koramangala'),
      );
      await r.addEntry(inn(1000, 'Salary'));
      final p = parseImportFile('export.csv', await exportAllCsv(r));
      expect(p.rows, hasLength(2));
      expect(
        p.rows.firstWhere((e) => e.kind == 'out').party,
        'Swiggy, Koramangala',
      );
    });
  });

  test('network code lives only in ai_reader.dart and drive_backup.dart', () {
    final allowed = {'ai_reader.dart', 'drive_backup.dart'};
    final net = RegExp(
      r'package:http/|package:googleapis|package:google_sign_in|dart:io.*HttpClient|HttpClient\(|Socket\.connect|WebSocket',
    );
    for (final f
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final name = f.uri.pathSegments.last;
      if (allowed.contains(name)) continue;
      expect(
        net.hasMatch(f.readAsStringSync()),
        isFalse,
        reason: '${f.path} must not use the network',
      );
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final banned in [
      'firebase',
      'analytics',
      'crashlytics',
      'sentry',
      'admob',
      'google_mobile_ads',
      'mixpanel',
      'amplitude',
    ]) {
      expect(pubspec.contains(banned), isFalse, reason: banned);
    }
  });
}
