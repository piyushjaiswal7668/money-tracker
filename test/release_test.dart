import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/models/catalog.dart';
import 'package:money_tracker/privacy_policy.dart';
import 'package:money_tracker/services/import_template.dart';
import 'package:money_tracker/services/importer.dart';
import 'package:money_tracker/state/app_state.dart';

void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final m = RegExp(
      r'^version:\s*([\d.]+)\+',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(appVersion, m![1]);
  });

  test('the changelog has an entry for this version', () {
    expect(File('CHANGELOG.md').readAsStringSync(), contains('## $appVersion'));
  });

  test('the app id is the permanent store id', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(
      gradle,
      contains('applicationId = "com.piyushjaiswal.moneytracker"'),
    );
    expect(gradle, contains('namespace = "com.piyushjaiswal.moneytracker"'));
    expect(
      File(
        'android/app/src/main/kotlin/com/piyushjaiswal/moneytracker/MainActivity.kt',
      ).readAsStringSync(),
      startsWith('package com.piyushjaiswal.moneytracker'),
    );
  });

  test('store builds can never carry personal data or personal Pro', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('PERSONAL_PRO=true'));
    expect(gradle, contains('assets/seed/my_data.json'));
    final store = File('tool/build_store.sh').readAsStringSync();
    expect(store, isNot(contains('PERSONAL_PRO')));
    expect(store, contains('unzip -l'));
    expect(
      File('.gitignore').readAsStringSync(),
      contains('/assets/seed/my_data.json'),
    );
  });

  test('PRIVACY.md is the same text as the in-app privacy policy', () {
    expect(File('PRIVACY.md').readAsStringSync(), privacyPolicyMarkdown());
  });

  test('the import template imports cleanly', () {
    final p = parseImportFile(
      importTemplateName,
      Uint8List.fromList(utf8.encode(importTemplateCsv())),
    );
    expect(p.rows, hasLength(3));
    expect(p.skipped, 0);
    final salary = p.rows.first;
    expect(
      (salary.kind, salary.amount, salary.category),
      ('in', 60000.0, 'Salary'),
    );
    expect(p.rows[1].amount, 1250.5);
    expect(p.rows[2].note, 'EMI 3 of 8');
    for (final r in p.rows) {
      expect([...outCategories, ...inCategories], contains(r.category));
    }
  });

  test('the AI prompt lists every category and the exact columns', () {
    final prompt = importAiPrompt();
    for (final c in [...outCategories, ...inCategories]) {
      expect(prompt, contains(c));
    }
    expect(prompt, contains(importColumns.join(',')));
  });
}
