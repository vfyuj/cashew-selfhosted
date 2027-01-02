import 'dart:io';

import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

final _plugin = FlutterLocalNotificationsPlugin();

/// What the last tapped notification was about, until it is opened.
String? _tapped;

/// The reminders take ids 0–14, the payments the ones from 100 on.
const _reminders = 15, _firstPayment = 100, _payments = 100;

Future<void> initializeNotifications() async {
  if (kIsWeb) return;
  await _plugin.initialize(
    InitializationSettings(
      android:
          const AndroidInitializationSettings('notification_icon_android2'),
      iOS: DarwinInitializationSettings(
          onDidReceiveLocalNotification: (_, __, ___, ____) {}),
    ),
    onDidReceiveBackgroundNotificationResponse: _onTap,
    onDidReceiveNotificationResponse: _onTap,
  );
  final launch = await _plugin.getNotificationAppLaunchDetails();
  _tapped = launch?.notificationResponse?.payload;
}

@pragma('vm:entry-point')
void _onTap(NotificationResponse response) {
  _tapped = response.payload;
  if (uiShellKey.currentContext != null) openNotification();
}

/// Opens what the tapped notification is about, once the shell is there.
void openNotification() {
  final payload = _tapped;
  _tapped = null;
  if (payload == null || payload.isEmpty) return;
  WidgetsBinding.instance
    ..addPostFrameCallback((_) => UiGo.outside(payload))
    ..scheduleFrame();
}

/// Asks the system for the right to show notifications. False without it.
Future<bool> askToNotify() async {
  if (kIsWeb) return false;
  try {
    if (Platform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (Platform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
  } catch (error) {
    print('Could not ask for notifications: $error');
  }
  return false;
}

NotificationDetails _details(String id, String name) => NotificationDetails(
      android: AndroidNotificationDetails(id, name,
          importance: Importance.max, priority: Priority.high),
      iOS: DarwinNotificationDetails(threadIdentifier: id),
    );

Future<void> _schedule(int id, String title, String text, DateTime at,
        NotificationDetails details, String payload) =>
    _plugin.zonedSchedule(
      id,
      title,
      text,
      tz.TZDateTime(tz.local, at.year, at.month, at.day, at.hour, at.minute),
      details,
      payload: payload,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      // An exact time needs a permission meant for calendars and alarms.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );

/// The hour the person chose for reminders, on the day [days] from now.
DateTime _atHour(DateTime day, int days) => DateTime(
    day.year,
    day.month,
    day.day + days,
    appStateSettings['notificationHour'] as int? ?? 20,
    appStateSettings['notificationMinute'] as int? ?? 0);

Future<void> cancelDailyNotifications() async {
  if (kIsWeb) return;
  for (var i = 0; i < _reminders; i++) {
    await _plugin.cancel(i);
  }
}

/// Two weeks of reminders ahead. Opening the app skips the one for today.
Future<void> setDailyNotifications() async {
  if (kIsWeb || appStateSettings['notifications'] != true) return;
  try {
    await cancelDailyNotifications();
    final details = _details('transactionReminders', 'Transaction Reminders');
    for (var i = 1; i < _reminders; i++) {
      await _schedule(
          i,
          'notification-reminder-title'.tr(),
          'ui-reminder-text'.tr(),
          _atHour(DateTime.now(), i),
          details,
          'addTransaction');
    }
  } catch (error) {
    print('Could not schedule reminders: $error');
  }
}

Future<void> cancelUpcomingNotifications() async {
  if (kIsWeb) return;
  for (var i = 0; i < _payments; i++) {
    await _plugin.cancel(_firstPayment + i);
  }
}

/// A warning the day before each of the nearest payments.
Future<void> setUpcomingNotifications() async {
  if (kIsWeb || appStateSettings['notificationsUpcomingTransactions'] != true) {
    return;
  }
  try {
    await cancelUpcomingNotifications();
    final details = _details('upcomingTransactions', 'Upcoming Transactions');
    final now = DateTime.now();
    final due = await database.getAllUpcomingTransactions(
        startDate: now, endDate: DateTime(now.year + 1, now.month, now.day));
    var id = _firstPayment;
    for (final t in due) {
      if (id >= _firstPayment + _payments) break;
      final at = _atHour(t.dateCreated, -1);
      if (!at.isAfter(now)) continue;
      await _schedule(
          id++,
          'notification-upcoming-transaction-title'.tr(),
          t.name.trim().isNotEmpty
              ? t.name
              : (await database.getCategoryInstanceOrNull(t.categoryFk))
                      ?.name ??
                  '',
          at,
          details,
          'upcomingTransaction');
    }
  } catch (error) {
    print('Could not schedule payments: $error');
  }
}
