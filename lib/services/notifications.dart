/// Local notifications: bill reminders at 9 AM the day before each due day,
/// and a quiet note when Drive backups keep failing. All on the phone.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/logic.dart';
import '../models/models.dart';
import '../utils/money.dart';
import 'platform.dart';

/// When the reminder for [b] should fire in [month]: 9 AM the day before the
/// (effective) due day. Due on the 1st → last day of the previous month.
DateTime reminderTime(Bill b, String month) {
  final p = month.split('-');
  final due = DateTime(
    int.parse(p[0]),
    int.parse(p[1]),
    effectiveDueDay(b.dueDay, month),
  );
  final dayBefore = due.subtract(const Duration(days: 1));
  return DateTime(dayBefore.year, dayBefore.month, dayBefore.day, 9);
}

/// Reminders to schedule over the next two months, skipping paid, ended and
/// past ones.
List<({int id, Bill bill, DateTime at, String month})> plannedReminders(
  List<Bill> bills,
  DateTime now,
) {
  final out = <({int id, Bill bill, DateTime at, String month})>[];
  final thisMonth = ym(now);
  for (final b in bills) {
    for (var k = 0; k < 3; k++) {
      final m = addMonths(thisMonth, k);
      if (!billActive(b, m)) continue;
      if (k == 0 && b.paidThisMonth) continue;
      final at = reminderTime(b, m);
      if (!at.isAfter(now)) continue;
      out.add((id: 1000 + (b.id ?? 0) * 4 + k, bill: b, at: at, month: m));
    }
  }
  return out;
}

/// The next time a repeating income reminder fires after [now]: every day
/// at [hour], or on [day] of each month at [hour].
DateTime nextIncomeReminder(DateTime now, {required int hour, int? day}) {
  if (day == null) {
    final today = DateTime(now.year, now.month, now.day, hour);
    return today.isAfter(now) ? today : today.add(const Duration(days: 1));
  }
  var at = DateTime(now.year, now.month, day, hour);
  if (!at.isAfter(now)) at = DateTime(now.year, now.month + 1, day, hour);
  return at;
}

class Notifier {
  Notifier._();
  static final Notifier instance = Notifier._();

  final FlutterLocalNotificationsPlugin _p = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const _billChannel = AndroidNotificationDetails(
    'bills',
    'Bill reminders',
    channelDescription: 'A reminder the day before a bill is due',
    importance: Importance.defaultImportance,
  );
  static const _backupChannel = AndroidNotificationDetails(
    'backup',
    'Backup',
    channelDescription: 'When automatic backups need attention',
    importance: Importance.low,
  );

  Future<void> init() async {
    if (_ready || kIsWeb) return;
    tzdata.initializeTimeZones();
    final name = await PlatformBridge.timeZone();
    try {
      if (name != null) tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      // Unknown zone: fall back to UTC offsets below.
    }
    await _p.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  /// Asks for permission properly (Android 13+ shows the system prompt).
  Future<bool> requestPermission() async {
    await init();
    final android = _p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _p
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    return true;
  }

  /// Replaces all bill reminders with fresh ones.
  Future<void> scheduleBills(List<Bill> bills) async {
    await init();
    await cancelBills();
    for (final r in plannedReminders(bills, clock())) {
      await _p.zonedSchedule(
        id: r.id,
        title: '${r.bill.name} is due tomorrow',
        body: '${inr(r.bill.amount)} · ${r.bill.paidWith}',
        scheduledDate: tz.TZDateTime.from(r.at, tz.local),
        notificationDetails: const NotificationDetails(android: _billChannel),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  Future<void> cancelBills() async {
    await init();
    final pending = await _p.pendingNotificationRequests();
    for (final n in pending) {
      if (n.id >= 1000) await _p.cancel(id: n.id);
    }
  }

  static const _incomeChannel = AndroidNotificationDetails(
    'income',
    'Income reminders',
    channelDescription: 'A nudge to log money that comes in',
    importance: Importance.defaultImportance,
  );

  /// Repeating reminders to log income (ids 900–949): `daily` at `hour`, or
  /// monthly on `day` at `hour`. Replaces any set before.
  Future<void> scheduleIncome(List<Map<String, Object?>> reminders) async {
    await init();
    final pending = await _p.pendingNotificationRequests();
    for (final n in pending) {
      if (n.id >= 900 && n.id < 950) await _p.cancel(id: n.id);
    }
    final now = clock();
    for (final (k, r) in reminders.indexed) {
      final hour = (r['hour'] as num?)?.toInt() ?? 9;
      final daily = r['daily'] == true;
      final day = (r['day'] as num?)?.toInt();
      if (!daily && day == null) continue;
      final at = nextIncomeReminder(now, hour: hour, day: daily ? null : day);
      await _p.zonedSchedule(
        id: 900 + k,
        title: '${r['title']}',
        body: '${r['body'] ?? ''}',
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: const NotificationDetails(android: _incomeChannel),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: daily
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfMonthAndTime,
      );
    }
  }

  Future<void> backupFailed(String reason) async {
    await init();
    await _p.show(
      id: 7,
      title: 'Automatic backup needs attention',
      body: 'Drive backup failed 3 times ($reason). Open Settings → Backup.',
      notificationDetails: const NotificationDetails(android: _backupChannel),
    );
  }
}
