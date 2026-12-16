import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:sqflite/sqflite.dart' show DatabaseFactory;

import '../data/repository.dart';
import '../services/ai_reader.dart';
import '../services/app_lock.dart';
import '../services/backup.dart';
import '../services/drive_backup.dart';
import '../services/notifications.dart';
import '../services/platform.dart';
import '../services/pro.dart';
import '../services/secrets.dart';
import '../theme.dart';
import '../utils/money.dart';

const String appVersion = '1.7.0';

/// App-wide state: settings, theme, Pro, lock and services. Loaded before
/// the first frame so the right theme shows immediately.
class AppState extends ChangeNotifier {
  AppState({
    required this.repo,
    required this.pro,
    required this.secrets,
    required this.lock,
    this.notifications = true,
    DatabaseFactory? dbFactory,
    AiReader? ai,
  }) : backups = BackupService(
         repo,
         appVersion: appVersion,
         dbFactory: dbFactory,
       ),
       ai = ai ?? AiReader(secrets: secrets) {
    drive = DriveBackupService(
      repo: repo,
      backups: backups,
      secrets: secrets,
      isPro: () async => pro.isPro,
      onRepeatedFailure: notifications ? Notifier.instance.backupFailed : null,
    );
    repo.addListener(_onData);
    pro.addListener(_onPro);
    lock.addListener(notifyListeners);
  }

  final Repository repo;
  final ProService pro;
  final SecretStore secrets;
  final AppLockController lock;
  final BackupService backups;
  final AiReader ai;
  late final DriveBackupService drive;

  /// Whether to talk to the notification plugin (off in widget tests).
  final bool notifications;

  Map<String, String> _settings = {};

  ThemeId _theme = ThemeId.classic;
  AccentId _accent = AccentId.theme;
  Appearance _appearance = Appearance.system;
  AppIconId _icon = AppIconId.blue;

  // Live preview (Settings → Appearance). Never saved for free users.
  ThemeId? _previewTheme;
  AccentId? _previewAccent;

  int dataVersion = 0;

  Future<void> load() async {
    _settings = await repo.allSettings();
    _theme = ThemeId.values.asNameMap()[_settings['theme']] ?? ThemeId.classic;
    _accent =
        AccentId.values.asNameMap()[_settings['accent']] ?? AccentId.theme;
    _appearance =
        Appearance.values.asNameMap()[_settings['appearance']] ??
        Appearance.system;
    _icon =
        AppIconId.values.asNameMap()[_settings['app_icon']] ?? AppIconId.blue;
    lock.load(enabled: _settings['lock_enabled'] == '1');
    if (lock.enabled) await PlatformBridge.setSecure(true);
    // Imports never bring in plans: clear imported entries dated after
    // today, including any an older backup brings back.
    await repo.removeFutureImported();
    await repo.snapshotNetWorth(currentMonth());
  }

  String? setting(String key) => _settings[key];

  Future<void> setSetting(String key, String? value) async {
    if (value == null) {
      _settings.remove(key);
    } else {
      _settings[key] = value;
    }
    await repo.setSetting(key, value);
  }

  void _onData() {
    dataVersion++;
    notifyListeners();
  }

  /// If Pro is lost (a refund), Pro themes and icons fall back to Classic.
  Future<void> _onPro() async {
    if (!pro.isPro) {
      if (isProChoice(_theme, _accent)) {
        _theme = ThemeId.classic;
        _accent = AccentId.theme;
        await repo.setSetting('theme', null, notify: false);
        await repo.setSetting('accent', null, notify: false);
      }
      if (_icon != AppIconId.blue) {
        _icon = AppIconId.blue;
        await repo.setSetting('app_icon', null, notify: false);
        await PlatformBridge.setAppIcon(AppIconId.blue);
      }
    }
    notifyListeners();
  }

  // ─────────────────────────── theme ───────────────────────────

  static bool isProChoice(ThemeId t, AccentId a) =>
      t != ThemeId.classic || (a != AccentId.theme && a != AccentId.blue);

  ThemeId get savedTheme => _theme;
  AccentId get savedAccent => _accent;
  Appearance get appearance => _appearance;
  AppIconId get appIcon => _icon;

  ThemeId get shownTheme => _previewTheme ?? _theme;
  AccentId get shownAccent => _previewAccent ?? _accent;

  /// True while a free user is trying a Pro theme.
  bool get previewing =>
      (_previewTheme != null || _previewAccent != null) &&
      isProChoice(shownTheme, shownAccent) &&
      !pro.isPro;

  AppTheme themeFor(Brightness platform) {
    final b = switch (_appearance) {
      Appearance.light => Brightness.light,
      Appearance.dark => Brightness.dark,
      Appearance.system => platform,
    };
    return AppTheme.build(shownTheme, shownAccent, b);
  }

  Future<void> setAppearance(Appearance a) async {
    _appearance = a;
    await repo.setSetting('appearance', a.name, notify: false);
    notifyListeners();
  }

  /// Applies a theme/accent. Pro users keep it; free users get a preview.
  Future<void> chooseTheme({ThemeId? theme, AccentId? accent}) async {
    final t = theme ?? shownTheme, a = accent ?? shownAccent;
    if (!isProChoice(t, a) || pro.isPro) {
      _theme = t;
      _accent = a;
      _previewTheme = null;
      _previewAccent = null;
      await repo.setSetting(
        'theme',
        t == ThemeId.classic ? null : t.name,
        notify: false,
      );
      await repo.setSetting(
        'accent',
        a == AccentId.theme ? null : a.name,
        notify: false,
      );
    } else {
      _previewTheme = t;
      _previewAccent = a;
    }
    notifyListeners();
  }

  /// Called when leaving Settings without buying: back to the saved theme.
  void endPreview() {
    if (_previewTheme == null && _previewAccent == null) return;
    if (pro.isPro) {
      // Bought during the preview: keep it.
      chooseTheme(theme: _previewTheme, accent: _previewAccent);
      return;
    }
    _previewTheme = null;
    _previewAccent = null;
    notifyListeners();
  }

  Future<bool> chooseIcon(AppIconId icon) async {
    if (icon != AppIconId.blue && !pro.isPro) return false;
    _icon = icon;
    await repo.setSetting(
      'app_icon',
      icon == AppIconId.blue ? null : icon.name,
      notify: false,
    );
    await PlatformBridge.setAppIcon(icon);
    notifyListeners();
    return true;
  }

  // ─────────────────────────── AI ───────────────────────────

  AiProvider get aiProvider =>
      AiProvider.values.asNameMap()[_settings['ai_provider']] ??
      AiProvider.anthropic;
  String get aiModel => _settings['ai_model'] ?? defaultModel(aiProvider);
  bool get aiEnabled => _settings['ai_enabled'] == '1';
  AiConfig get aiConfig => AiConfig(
    enabled: aiEnabled && pro.isPro,
    provider: aiProvider,
    model: aiModel,
  );

  Future<void> setAi({
    AiProvider? provider,
    String? model,
    bool? enabled,
  }) async {
    if (provider != null && provider != aiProvider) {
      await setSetting('ai_provider', provider.name);
      await setSetting('ai_model', model ?? defaultModel(provider));
    } else if (model != null) {
      await setSetting('ai_model', model);
    }
    if (enabled != null) await setSetting('ai_enabled', enabled ? '1' : null);
    notifyListeners();
  }

  // ─────────────────────────── Drive ───────────────────────────

  /// After an import or restore: back up to Drive if it's on. Never blocks.
  void afterBigChange() {
    if (setting('drive_enabled') != '1' || !pro.isPro) return;
    unawaited(drive.runAutomatic(GoogleDriveStore.silent));
  }

  /// Re-registers the background job to match the saved Drive settings.
  Future<void> rescheduleDrive() async {
    await scheduleDriveBackup(await DriveSettings.load(repo), isPro: pro.isPro);
  }

  // ─────────────────────────── misc ───────────────────────────

  bool get onboardingDone => _settings['onboarding_done'] == '1';
  Future<void> finishOnboarding() async {
    await setSetting('onboarding_done', '1');
    notifyListeners();
  }

  bool tipSeen(String tab) => _settings['tip_$tab'] == '1';
  Future<void> markTipSeen(String tab) => setSetting('tip_$tab', '1');

  String get chartMode => _settings['chart_mode'] ?? 'bars';
  Future<void> setChartMode(String m) async {
    await setSetting('chart_mode', m);
    notifyListeners();
  }

  /// Last manual backup date (YYYY-MM-DD) on this phone.
  String? get lastBackup => _settings['last_backup'];
  Future<void> markBackedUp() => setSetting('last_backup', today());

  /// A gentle monthly nudge to save a backup file.
  bool get backupReminderDue {
    if (_settings['backup_nudge_hidden'] == currentMonth()) return false;
    final last = parseYmd(lastBackup);
    if (last == null) return true;
    return clock().difference(last).inDays >= 30;
  }

  Future<void> hideBackupReminder() async {
    await setSetting('backup_nudge_hidden', currentMonth());
    notifyListeners();
  }

  @override
  void dispose() {
    repo.removeListener(_onData);
    pro.removeListener(_onPro);
    super.dispose();
  }
}

/// Makes [AppState] available to every screen.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension AppContext on BuildContext {
  AppState get app => AppScope.of(this);
  AppState get appRead => AppScope.read(this);
  AppTheme get colors => AppTheme.of(this);
}
