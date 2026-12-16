import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../seed_personal.dart';
import '../services/ai_reader.dart';
import '../services/backup.dart';
import '../services/drive_backup.dart';
import '../services/export.dart';
import '../services/notifications.dart';
import '../services/platform.dart';
import '../services/pro.dart';
import '../services/secrets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/paywall.dart';
import 'settings_pages.dart';

// ───────────────────────────── helpers ─────────────────────────────

/// Writes [bytes] to a temporary file and opens the share sheet.
Future<void> shareBytes(
  BuildContext context,
  Uint8List bytes,
  String fileName,
  String mime,
) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$fileName');
  await f.writeAsBytes(bytes, flush: true);
  final box = context.mounted ? context.findRenderObject() as RenderBox? : null;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(f.path, mimeType: mime, name: fileName)],
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

/// A small dialog with one text field. Returns null on cancel.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String? message,
  String placeholder = '',
  bool obscure = false,
  String action = 'OK',
  String initial = '',
}) async {
  final t = context.colors;
  final ctrl = TextEditingController(text: initial);
  final r = await showCupertinoDialog<String>(
    context: context,
    builder: (ctx) => t.wrap(
      CupertinoTheme(
        data: t.cupertino(),
        child: CupertinoAlertDialog(
          title: Text(title),
          content: Column(
            children: [
              if (message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(message),
                ),
              CupertinoTextField(
                controller: ctrl,
                autofocus: true,
                obscureText: obscure,
                placeholder: placeholder,
                style: TextStyle(color: t.text),
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: Text(action),
            ),
          ],
        ),
      ),
    ),
  );
  ctrl.dispose();
  return r;
}

/// A simple busy overlay while [work] runs.
Future<T> withBusy<T>(
  BuildContext context,
  String text,
  Future<T> Function() work,
) async {
  final t = context.colors;
  final nav = Navigator.of(context, rootNavigator: true);
  var shown = true;
  unawaited(
    showCupertinoDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => t.wrap(
        CupertinoTheme(
          data: t.cupertino(),
          child: CupertinoAlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CupertinoActivityIndicator(),
                const SizedBox(width: 12),
                Flexible(child: Text(text)),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => shown = false),
  );
  try {
    return await work();
  } finally {
    if (shown) nav.pop();
  }
}

String _summaryText(BackupSummary s) {
  final range = s.firstDate == null
      ? ''
      : '\n${fmtDate(s.firstDate)} – ${fmtDate(s.lastDate)}';
  return '${s.entries} entries, ${s.loans} loans, ${s.investments} investments, ${s.bills} bills, ${s.dues} people$range'
      '\nSaved ${fmtDate(ymd(s.createdAt.toLocal()))} by version ${s.appVersion}.'
      '\n\nThis replaces everything on this phone.';
}

/// Shows the summary, confirms and restores. Returns true when restored.
Future<bool> confirmAndRestore(BuildContext context, BackupData data) async {
  final app = context.appRead;
  final ok = await confirm(
    context,
    title: 'Restore this backup?',
    message: _summaryText(data.summary()),
    action: 'Restore',
  );
  if (!ok || !context.mounted) return false;
  try {
    await withBusy(context, 'Restoring…', () => app.backups.restore(data));
  } on BackupError catch (e) {
    if (context.mounted) {
      await showMessage(context, "Couldn't restore", e.message);
    }
    return false;
  }
  await app.load();
  app.afterBigChange();
  if (context.mounted) showToast(context, 'Backup restored.');
  return true;
}

/// Pick a .mtbak file, check it, ask for the password if needed, restore.
Future<bool> restoreFromFileFlow(BuildContext context) async {
  final app = context.appRead;
  final file = await FilePicker.pickFile(
    dialogTitle: 'Choose a Money Tracker backup',
  );
  if (file == null || !context.mounted) return false;
  final bytes = await file.readAsBytes();
  String? password;
  if (BackupService.isEncrypted(bytes)) {
    if (!context.mounted) return false;
    password = await askText(
      context,
      title: 'Backup password',
      message: 'This backup is protected. Enter its password.',
      obscure: true,
      action: 'Open',
    );
    if (password == null) return false;
  }
  if (!context.mounted) return false;
  try {
    final data = await withBusy(
      context,
      'Checking the backup…',
      () => app.backups.open(bytes, password: password),
    );
    if (!context.mounted) return false;
    return await confirmAndRestore(context, data);
  } on BackupError catch (e) {
    if (context.mounted) {
      await showMessage(context, "Couldn't open the backup", e.message);
    }
    return false;
  }
}

/// Sign in to Google, list backups in the app's Drive folder, restore one.
/// Free for everyone, so backups stay restorable if Pro ends.
Future<bool> restoreFromDriveFlow(BuildContext context) async {
  final app = context.appRead;
  GoogleDriveStore store;
  List<DriveFile> files;
  try {
    store = await GoogleDriveStore.signIn();
    if (!context.mounted) return false;
    files = await withBusy(context, 'Looking for backups…', store.list);
  } catch (e) {
    if (context.mounted) {
      await showMessage(
        context,
        "Couldn't reach Google Drive",
        'Check the internet connection and try again.\n\n${errorText(e)}',
      );
    }
    return false;
  }
  if (!context.mounted) return false;
  if (files.isEmpty) {
    await showMessage(
      context,
      'No backups found',
      'This Google account has no Money Tracker backups.',
    );
    return false;
  }
  final labels = [
    for (final f in files)
      '${fmtDate(ymd(f.created))} ${_time(f.created)}'
          '${f.entries != null ? ' · ${f.entries} entries' : ''}'
          '${f.size != null ? ' · ${(f.size! / 1024).ceil()} KB' : ''}',
  ];
  final i = await pickFromList(context, labels, 0, title: 'Choose a backup');
  if (i == null || !context.mounted) return false;
  final password = await askText(
    context,
    title: 'Backup password',
    message: 'Enter the backup password you set for Drive backups.',
    obscure: true,
    action: 'Open',
  );
  if (password == null || !context.mounted) return false;
  try {
    final data = await withBusy(
      context,
      'Downloading…',
      () => app.drive.fetch(store, files[i].id, password),
    );
    if (!context.mounted) return false;
    final ok = await confirmAndRestore(context, data);
    if (ok) await app.secrets.write(SecretKeys.backupPassword, password);
    return ok;
  } on BackupError catch (e) {
    if (context.mounted) {
      await showMessage(context, "Couldn't open the backup", e.message);
    }
  } catch (e) {
    if (context.mounted) {
      await showMessage(context, "Couldn't download the backup", errorText(e));
    }
  }
  return false;
}

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String lastBackedUpText(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return 'Never';
  final day = ymd(d) == today() ? 'today' : fmtDate(ymd(d));
  return '$day ${_time(d)}';
}

// ───────────────────────────── Settings ─────────────────────────────

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _seedLoaded = true;

  @override
  void initState() {
    super.initState();
    personalSeedLoaded(context.appRead.repo).then((v) {
      if (mounted) setState(() => _seedLoaded = v);
    });
  }

  Future<void> _toggleReminders(bool on) async {
    final app = context.appRead;
    if (on) {
      if (!await app.pro.canUseTimed(TimedFeature.reminders)) {
        if (mounted) {
          await showPaywall(
            context,
            reason: 'Bill reminders were free for 7 days. Pro keeps them on.',
          );
        }
        return;
      }
      final allowed = await Notifier.instance.requestPermission();
      if (!allowed) {
        if (mounted) {
          await showMessage(
            context,
            'Notifications are off',
            'Allow notifications for Money Tracker in your phone’s settings, then try again.',
          );
        }
        return;
      }
      await app.pro.markTimedStart(TimedFeature.reminders);
      await app.setSetting('reminders_on', '1');
      await Notifier.instance.scheduleBills(
        await app.repo.bills(currentMonth()),
      );
      if (mounted) {
        showToast(context, 'Reminders at 9 AM the day before each bill.');
      }
    } else {
      await app.setSetting('reminders_on', null);
      await Notifier.instance.cancelBills();
    }
    setState(() {});
  }

  Future<void> _toggleLock(bool on) async {
    final app = context.appRead;
    if (on && !await app.pro.canUseTimed(TimedFeature.appLock)) {
      if (mounted) {
        await showPaywall(
          context,
          reason: 'The app lock was free for 7 days. Pro keeps it on.',
        );
      }
      return;
    }
    final ok = await app.lock.setEnabled(on);
    if (!ok) {
      if (mounted) {
        await showMessage(
          context,
          "Couldn't turn on the lock",
          'Set up a fingerprint, face or screen lock PIN on this phone first.',
        );
      }
      return;
    }
    if (on) await app.pro.markTimedStart(TimedFeature.appLock);
    await app.setSetting('lock_enabled', on ? '1' : null);
    await PlatformBridge.setSecure(on);
    setState(() {});
  }

  Future<void> _exportCsv() async {
    final app = context.appRead;
    if (await app.repo.entryCount() == 0) {
      if (mounted) {
        await showMessage(
          context,
          'Nothing to export',
          'Add some entries first.',
        );
      }
      return;
    }
    final bytes = await exportAllCsv(app.repo);
    if (mounted) {
      await shareBytes(
        context,
        bytes,
        'MoneyTracker-entries-${today()}.csv',
        'text/csv',
      );
    }
  }

  Future<void> _pdf() async {
    if (!await checkLimit(
      context,
      Limit.pdfReports,
      'Free makes 2 PDF reports. Pro makes as many as you like.',
    )) {
      return;
    }
    if (!mounted) return;
    final app = context.appRead;
    final p = currentMonth().split('-');
    final d = await pickDate(
      context,
      DateTime(int.parse(p[0]), int.parse(p[1])),
      monthOnly: true,
      title: 'Report for',
    );
    if (d == null || !mounted) return;
    final month = ym(d);
    final bytes = await monthReportPdf(app.repo, month);
    await app.pro.recordUse(Limit.pdfReports);
    if (mounted) {
      await shareBytes(
        context,
        bytes,
        'MoneyTracker-${fmtMonth(month).replaceAll(' ', '-')}.pdf',
        'application/pdf',
      );
    }
  }

  Future<void> _seed() async {
    final app = context.appRead;
    final repo = app.repo;
    final source = await loadSeedJson();
    if (source == null) {
      if (mounted) {
        await showMessage(
          context,
          'No starting data in this build',
          'Put your file at assets/seed/my_data.json and build again.',
        );
      }
      return;
    }
    final plan = await planSeed(repo, source);
    if (!mounted) return;
    final edited = plan.editedLabels;
    if (plan.inserts == 0 && plan.updates == 0 && edited.isEmpty) {
      await applySeed(repo, plan, replaceEdited: false);
      if (mounted) {
        showToast(context, 'Your starting data is already up to date.');
      }
      return;
    }
    final ok = await confirm(
      context,
      title: 'Import my starting data?',
      message: [
        if (plan.inserts > 0) 'Adds ${plan.inserts} items.',
        if (plan.updates > 0) 'Updates ${plan.updates}.',
        if (edited.isNotEmpty)
          'You changed ${edited.length} in the app; you choose next.',
        'Nothing is added twice.',
      ].join(' '),
      action: 'Import',
      destructive: false,
    );
    if (!ok || !mounted) return;
    var replace = false;
    if (edited.isNotEmpty) {
      replace = await confirm(
        context,
        title: 'Replace your changes?',
        message:
            'These differ from your starting data:\n${edited.join('\n')}\n\n'
            'Replace them with the values from the file, or keep yours?',
        action: 'Replace',
      );
      if (!mounted) return;
    }
    final r = await applySeed(repo, plan, replaceEdited: replace);
    await app.load();
    if (plan.reminders.isNotEmpty &&
        await Notifier.instance.requestPermission()) {
      await Notifier.instance.scheduleIncome(plan.reminders);
    }
    if (!mounted) return;
    setState(() => _seedLoaded = true);
    showToast(
      context,
      [
        'Added ${r.added}, updated ${r.updated}${r.kept > 0 ? ', kept ${r.kept} of yours' : ''}.',
        if (plan.skipped.isNotEmpty)
          'The app has no ${plan.skipped.join(', ')}, so they were skipped.',
      ].join(' '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    final pro = app.pro;
    // The personal copy is Pro for good, so a trial started there by mistake
    // must not make it look temporary.
    final proText = pro.owned
        ? 'Pro · thank you!'
        : personalProBuild
        ? 'Pro (personal copy)'
        : pro.trialActive
        ? 'Pro trial · ${pro.trialDaysLeft} ${pro.trialDaysLeft == 1 ? 'day' : 'days'} left'
        : pro.isPro
        ? 'Pro (debug build)'
        : 'Free';
    return SubPage(
      title: 'Settings',
      children: [
        const SizedBox(height: 8),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.star_fill, color: t.accent),
              title: 'Money Tracker Pro',
              subtitle: proText,
              onTap: () => showPaywall(
                context,
                reason: 'Everything in the free version, plus:',
              ),
            ),
          ],
        ),
        const SectionHeader('Look'),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.paintbrush, color: t.accent),
              title: 'Appearance',
              subtitle:
                  '${themeNames[app.shownTheme]} · ${appearanceNames[app.appearance]}',
              onTap: () => pushPage<void>(context, const AppearancePage()),
            ),
          ],
        ),
        const SectionHeader('Your data'),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.cloud_upload, color: t.accent),
              title: 'Backup & restore',
              subtitle:
                  'Last backup file: ${app.lastBackup == null ? 'never' : fmtDate(app.lastBackup)}',
              onTap: () => pushPage<void>(context, const BackupScreen()),
            ),
            RowTile(
              leading: Icon(CupertinoIcons.arrow_down_doc, color: t.accent),
              title: 'Import from Excel or CSV',
              onTap: () => pushPage<void>(context, const ImportPage()),
            ),
            RowTile(
              leading: Icon(CupertinoIcons.share, color: t.accent),
              title: 'Export all entries (CSV)',
              chevron: false,
              onTap: _exportCsv,
            ),
            RowTile(
              leading: Icon(CupertinoIcons.doc_richtext, color: t.accent),
              title: 'PDF month report',
              chevron: false,
              onTap: _pdf,
            ),
            RowTile(
              leading: Icon(CupertinoIcons.creditcard, color: t.accent),
              title: 'Accounts',
              subtitle: 'Bank, cards and wallets you pay from',
              onTap: () => pushPage<void>(context, const AccountsPage()),
            ),
            if (kDebugMode || personalProBuild)
              RowTile(
                leading: Icon(CupertinoIcons.tray_arrow_down, color: t.accent),
                title: 'Import my starting data',
                subtitle: _seedLoaded ? 'Loaded · run again to update' : null,
                chevron: false,
                onTap: _seed,
              ),
          ],
        ),
        const SectionHeader('Screenshots'),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.sparkles, color: t.accent),
              title: 'AI screenshot reading',
              subtitle: app.aiEnabled
                  ? 'On · ${aiProviderNames[app.aiProvider]}'
                  : 'Off',
              onTap: () => pushPage<void>(context, const AiSettingsPage()),
            ),
          ],
        ),
        const SectionHeader('Reminders & privacy'),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.bell, color: t.accent),
              title: 'Bill reminders',
              subtitle: '9 AM the day before',
              chevron: false,
              trailing: CupertinoSwitch(
                value: app.setting('reminders_on') == '1',
                activeTrackColor: t.accent,
                onChanged: _toggleReminders,
              ),
            ),
            RowTile(
              leading: Icon(CupertinoIcons.lock, color: t.accent),
              title: 'App lock',
              subtitle: 'Fingerprint, face or phone PIN',
              chevron: false,
              trailing: CupertinoSwitch(
                value: app.lock.enabled,
                activeTrackColor: t.accent,
                onChanged: _toggleLock,
              ),
            ),
          ],
        ),
        const SectionHeader('Help'),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.question_circle, color: t.accent),
              title: 'How to use',
              onTap: () => pushPage<void>(context, const HelpPage()),
            ),
            RowTile(
              leading: Icon(CupertinoIcons.lock_shield, color: t.accent),
              title: 'Privacy policy',
              onTap: () => pushPage<void>(context, const PrivacyPolicyPage()),
            ),
            RowTile(
              leading: Icon(CupertinoIcons.info, color: t.accent),
              title: 'About',
              subtitle: 'Version $appVersion',
              onTap: () => pushPage<void>(context, const AboutPage()),
            ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ───────────────────────────── Backup ─────────────────────────────

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _protect = false;
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  String? _error;
  bool _hasDrivePassword = false;

  @override
  void initState() {
    super.initState();
    _loadPw();
  }

  Future<void> _loadPw() async {
    final p = await context.appRead.secrets.read(SecretKeys.backupPassword);
    if (mounted) setState(() => _hasDrivePassword = p != null && p.isNotEmpty);
  }

  @override
  void dispose() {
    _pw.dispose();
    _pw2.dispose();
    super.dispose();
  }

  /// Checks the password fields and makes the backup, or null when the
  /// password needs fixing.
  Future<Uint8List?> _makeBackup() async {
    final app = context.appRead;
    String? password;
    if (_protect) {
      if (_pw.text.length < 6) {
        setState(() => _error = 'Use at least 6 characters.');
        return null;
      }
      if (_pw.text != _pw2.text) {
        setState(() => _error = "The passwords don't match.");
        return null;
      }
      password = _pw.text;
    }
    setState(() => _error = null);
    return withBusy(
      context,
      'Making the backup…',
      () => app.backups.create(password: password),
    );
  }

  /// Saves the backup with the system save dialog (Downloads, a folder on the
  /// phone, or Drive if the user picks it). Nothing leaves the phone unless
  /// they choose a cloud folder.
  Future<void> _saveToPhone() async {
    final app = context.appRead;
    final bytes = await _makeBackup();
    if (bytes == null || !mounted) return;
    final Uri? saved;
    try {
      saved = await FilePicker.saveFile(
        dialogTitle: 'Save backup',
        fileName: backupFileName(DateTime.now()),
        bytes: bytes,
      );
    } catch (_) {
      if (mounted) {
        await showMessage(
          context,
          "Couldn't save the backup",
          'Try another folder, or use Share backup file.',
        );
      }
      return;
    }
    if (saved == null) return; // cancelled
    await app.markBackedUp();
    if (!mounted) return;
    setState(() {});
    showToast(context, 'Backup saved.');
  }

  Future<void> _shareFile() async {
    final app = context.appRead;
    final bytes = await _makeBackup();
    if (bytes == null || !mounted) return;
    await shareBytes(
      context,
      bytes,
      backupFileName(DateTime.now()),
      'application/octet-stream',
    );
    await app.markBackedUp();
    if (mounted) setState(() {});
  }

  Future<bool> _setDrivePassword() async {
    final app = context.appRead;
    final a = await askText(
      context,
      title: 'Backup password',
      message: 'Drive backups are encrypted with this password, so Google can’t read them. You’ll need it on a new phone. If you forget it, the backups can’t be opened.',
      obscure: true,
      placeholder: 'At least 6 characters',
      action: 'Next',
    );
    if (a == null || !mounted) return false;
    if (a.length < 6) {
      await showMessage(context, 'Too short', 'Use at least 6 characters.');
      return false;
    }
    final b = await askText(
      context,
      title: 'Type it again',
      obscure: true,
      action: 'Save',
    );
    if (b == null || !mounted) return false;
    if (a != b) {
      await showMessage(context, "Passwords don't match", 'Try again.');
      return false;
    }
    await app.secrets.write(SecretKeys.backupPassword, a);
    setState(() => _hasDrivePassword = true);
    return true;
  }

  Future<void> _toggleDrive(bool on) async {
    final app = context.appRead;
    if (on) {
      if (!await checkPro(
        context,
        'Automatic, encrypted backups to your own Google Drive come with Pro.',
      )) {
        return;
      }
      if (!mounted) return;
      if (!_hasDrivePassword && !await _setDrivePassword()) return;
      if (!mounted) return;
      try {
        final store = await GoogleDriveStore.signIn();
        await app.setSetting('drive_enabled', '1');
        if (!mounted) return;
        await withBusy(
          context,
          'Backing up to Drive…',
          () => app.drive.backupNow(store),
        );
      } catch (e) {
        if (mounted) {
          await showMessage(
            context,
            "Couldn't connect to Google Drive",
            errorText(e),
          );
        }
        if (app.setting('drive_enabled') != '1') return;
      }
    } else {
      await app.setSetting('drive_enabled', null);
    }
    await app.load();
    await app.rescheduleDrive();
    if (mounted) setState(() {});
  }

  Future<void> _backupNow() async {
    final app = context.appRead;
    try {
      final store = await GoogleDriveStore.signIn();
      if (!mounted) return;
      await withBusy(
        context,
        'Backing up to Drive…',
        () => app.drive.backupNow(store),
      );
      await app.load();
      if (mounted) showToast(context, 'Backed up to Google Drive.');
    } catch (e) {
      if (mounted) {
        await showMessage(context, 'Drive backup failed', errorText(e));
      }
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    final driveOn = app.setting('drive_enabled') == '1';
    return SubPage(
      title: 'Backup & restore',
      children: [
        const SectionHeader('Backup file'),
        Text(
          'One file with everything in the app. Save it to your phone (Downloads is easy to find), or share it to Drive, email or your new phone with Quick Share.',
          style: AppText.sub(t),
        ),
        const SizedBox(height: 10),
        Group(
          children: [
            RowTile(
              title: 'Last backup file',
              chevron: false,
              trailing: Text(
                app.lastBackup == null ? 'Never' : fmtDate(app.lastBackup),
                style: AppText.sub(t),
              ),
            ),
            RowTile(
              title: 'Protect with a password',
              chevron: false,
              trailing: CupertinoSwitch(
                value: _protect,
                activeTrackColor: t.accent,
                onChanged: (v) => setState(() => _protect = v),
              ),
            ),
            if (_protect) ...[
              FieldRow(
                label: 'Password',
                child: CupertinoTextField.borderless(
                  controller: _pw,
                  obscureText: true,
                  placeholder: 'At least 6 characters',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: t.text),
                ),
              ),
              FieldRow(
                label: 'Again',
                child: CupertinoTextField.borderless(
                  controller: _pw2,
                  obscureText: true,
                  placeholder: 'Type it again',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: t.text),
                ),
              ),
            ],
          ],
        ),
        if (_protect)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              'If you forget this password, the backup can’t be opened by anyone, including you.',
              style: TextStyle(color: t.warning, fontSize: 14),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(_error!, style: TextStyle(color: t.moneyOut)),
          ),
        const SizedBox(height: 12),
        PrimaryButton(
          'Save to phone',
          icon: CupertinoIcons.arrow_down_to_line,
          onPressed: _saveToPhone,
        ),
        const SizedBox(height: 10),
        PrimaryButton(
          'Share backup file',
          tinted: true,
          icon: CupertinoIcons.square_arrow_up,
          onPressed: _shareFile,
        ),
        const SizedBox(height: 10),
        PrimaryButton(
          'Restore from file',
          tinted: true,
          icon: CupertinoIcons.arrow_down_doc,
          onPressed: () => restoreFromFileFlow(context),
        ),
        const SizedBox(height: 6),
        Text(
          'Restoring never brings the AI key or the app lock. Set those again after restoring.',
          style: AppText.small(t),
        ),
        const SectionHeader('Google Drive (Pro)'),
        Text(
          'Encrypted backups to a hidden folder in your own Google Drive. The app can’t see your other files.',
          style: AppText.sub(t),
        ),
        const SizedBox(height: 10),
        Group(
          children: [
            RowTile(
              title: 'Back up automatically',
              chevron: false,
              trailing: CupertinoSwitch(
                value: driveOn,
                activeTrackColor: t.accent,
                onChanged: _toggleDrive,
              ),
            ),
            if (driveOn) ...[
              RowTile(
                title: 'How often',
                trailing: Text(
                  app.setting('drive_frequency') == 'weekly'
                      ? 'Weekly'
                      : 'Daily',
                  style: AppText.sub(t),
                ),
                onTap: () async {
                  final i = await pickFromList(
                    context,
                    const ['Daily', 'Weekly'],
                    app.setting('drive_frequency') == 'weekly' ? 1 : 0,
                    title: 'How often',
                  );
                  if (i == null) return;
                  await app.setSetting(
                    'drive_frequency',
                    i == 1 ? 'weekly' : null,
                  );
                  await app.rescheduleDrive();
                  setState(() {});
                },
              ),
              RowTile(
                title: 'Wi-Fi only',
                chevron: false,
                trailing: CupertinoSwitch(
                  value: app.setting('drive_any_network') != '1',
                  activeTrackColor: t.accent,
                  onChanged: (v) async {
                    await app.setSetting('drive_any_network', v ? null : '1');
                    await app.rescheduleDrive();
                    setState(() {});
                  },
                ),
              ),
              RowTile(
                title: 'Last backed up',
                chevron: false,
                trailing: Text(
                  lastBackedUpText(app.setting('drive_last_backup')),
                  style: AppText.sub(t),
                ),
              ),
              RowTile(title: 'Back up now', onTap: _backupNow),
              RowTile(
                title: 'Change backup password',
                onTap: _setDrivePassword,
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        PrimaryButton(
          'Restore from Google Drive',
          tinted: true,
          icon: CupertinoIcons.cloud_download,
          onPressed: () => restoreFromDriveFlow(context),
        ),
        const SizedBox(height: 6),
        Text(
          'Keeps the newest 10 backups. Restoring from Drive works even without Pro.',
          style: AppText.small(t),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ─────────────────────────── AI reading ───────────────────────────

class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key});
  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  final _key = TextEditingController();
  String? _saved; // masked
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final k = await context.appRead.secrets.read(SecretKeys.aiKey);
    if (mounted) {
      setState(() => _saved = k == null || k.isEmpty ? null : maskSecret(k));
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _saveKey() async {
    final k = _key.text.trim();
    if (k.length < 20) {
      await showMessage(
        context,
        'That doesn’t look like a key',
        'Paste the whole key from your provider’s website.',
      );
      return;
    }
    await context.appRead.secrets.write(SecretKeys.aiKey, k);
    _key.clear();
    await _load();
    if (mounted) showToast(context, 'Key saved on this phone.');
  }

  Future<void> _test() async {
    final app = context.appRead;
    setState(() => _busy = true);
    try {
      await app.ai.testKey(app.aiConfig);
      if (mounted) {
        await showMessage(
          context,
          'The key works',
          'You can read screenshots with AI now.',
        );
      }
    } on AiError catch (e) {
      if (mounted) await showMessage(context, 'The key didn’t work', e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    if (!await confirm(
      context,
      title: 'Remove the key?',
      message: 'AI reading turns off until you add a key again.',
      action: 'Remove',
    )) {
      return;
    }
    if (!mounted) return;
    final app = context.appRead;
    await app.secrets.delete(SecretKeys.aiKey);
    await app.setAi(enabled: false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    final models = aiModels[app.aiProvider]!;
    final known = models.any((m) => m.id == app.aiModel);
    final modelLabels = [for (final m in models) m.label, 'Other model ID…'];
    return SubPage(
      title: 'AI reading',
      children: [
        const SizedBox(height: 8),
        Text(
          'Optional. Uses your own API key, so you pay the provider directly (usually well under ₹1 a screenshot). '
          'The screenshot goes straight from this phone to the provider you choose, only when you tap “Read with AI”. '
          'Your key is kept in the phone’s secure storage and never in backups or exports.',
          style: AppText.sub(t),
        ),
        if (!app.pro.isPro) ...[
          const SizedBox(height: 10),
          PrimaryButton(
            'AI reading comes with Pro',
            tinted: true,
            onPressed: () => showPaywall(
              context,
              reason: 'Read messy screenshots with AI, using your own key.',
            ),
          ),
        ],
        const SectionHeader('Provider'),
        Group(
          children: [
            RowTile(
              title: 'Provider',
              trailing: Text(
                aiProviderNames[app.aiProvider]!,
                style: AppText.sub(t),
              ),
              onTap: () async {
                final ps = AiProvider.values;
                final i = await pickFromList(
                  context,
                  [for (final p in ps) aiProviderNames[p]!],
                  ps.indexOf(app.aiProvider),
                  title: 'Provider',
                );
                if (i == null || ps[i] == app.aiProvider) return;
                if (_saved != null && context.mounted) {
                  final ok = await confirm(
                    context,
                    title: 'Switch provider?',
                    message: 'Your saved key is for the other provider, so it will be removed.',
                    action: 'Switch',
                  );
                  if (!ok) return;
                  await app.secrets.delete(SecretKeys.aiKey);
                }
                await app.setAi(provider: ps[i], enabled: false);
                await _load();
              },
            ),
            RowTile(
              title: 'Model',
              trailing: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  known
                      ? models.firstWhere((m) => m.id == app.aiModel).label
                      : app.aiModel,
                  style: AppText.sub(t),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              onTap: () async {
                final cur = known
                    ? models.indexWhere((m) => m.id == app.aiModel)
                    : models.length;
                final i = await pickFromList(
                  context,
                  modelLabels,
                  cur,
                  title: 'Model',
                );
                if (i == null || !context.mounted) return;
                if (i < models.length) {
                  await app.setAi(model: models[i].id);
                } else {
                  final id = await askText(
                    context,
                    title: 'Model ID',
                    message:
                        'Type the exact model ID from your provider’s docs.',
                    initial: app.aiModel,
                  );
                  if (id != null && id.trim().isNotEmpty) {
                    await app.setAi(model: id.trim());
                  }
                }
              },
            ),
          ],
        ),
        const SectionHeader('Your key'),
        Group(
          children: [
            if (_saved != null)
              RowTile(
                title: 'Saved key',
                chevron: false,
                trailing: Text(_saved!, style: AppText.sub(t)),
              ),
            FieldRow(
              label: _saved == null ? 'API key' : 'New key',
              child: CupertinoTextField.borderless(
                controller: _key,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                placeholder: 'Paste your key',
                textAlign: TextAlign.right,
                style: TextStyle(color: t.text),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        PrimaryButton('Save key', onPressed: _saveKey),
        if (_saved != null) ...[
          const SizedBox(height: 10),
          Group(
            children: [
              RowTile(
                title: 'Use AI reading',
                chevron: false,
                trailing: CupertinoSwitch(
                  value: app.aiEnabled,
                  activeTrackColor: t.accent,
                  onChanged: (v) async {
                    if (v &&
                        !await checkPro(
                          context,
                          'Read messy screenshots with AI, using your own key.',
                        )) {
                      return;
                    }
                    await app.setAi(enabled: v);
                  },
                ),
              ),
              RowTile(
                title: _busy ? 'Testing…' : 'Test key',
                onTap: _busy ? null : _test,
              ),
              RowTile(
                title: 'Remove key',
                titleStyle: TextStyle(color: t.moneyOut, fontSize: 17),
                chevron: false,
                onTap: _remove,
              ),
            ],
          ),
        ],
        const SectionHeader('Where to get a key'),
        Group(
          children: [
            RowTile(
              title: 'Create a key',
              subtitle: aiKeyUrls[app.aiProvider],
              onTap: () => PlatformBridge.openUrl(aiKeyUrls[app.aiProvider]!),
            ),
            RowTile(
              title: 'Set a spending limit',
              subtitle: aiLimitUrls[app.aiProvider],
              onTap: () => PlatformBridge.openUrl(aiLimitUrls[app.aiProvider]!),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Tip: set a small monthly limit on the provider’s website so a mistake can never cost much.',
          style: AppText.small(t),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
