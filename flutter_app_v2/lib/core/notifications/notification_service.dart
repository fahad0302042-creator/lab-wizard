import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// A stable 31-bit notification id for [key].
///
/// `String.hashCode` is randomized per Dart process, so an id derived from it
/// cannot cancel or replace yesterday's low-stock notification after a restart.
/// FNV-1a is deterministic across runs and stays clear of the daily reminder's
/// reserved id of 90001.
int stableNotificationId(String key) {
  var hash = 0x811c9dc5;
  for (final codeUnit in key.codeUnits) {
    hash = (hash ^ codeUnit) * 0x01000193;
    hash &= 0xffffffff;
  }
  // 1000–80999: clear of the daily reminder's 90001 and of id 0.
  return (hash & 0x7fffffff) % 80000 + 1000;
}

/// Phone notifications, kept in one place.
///
/// The only thing the app sends today is a low-stock warning — and only when a
/// shelf crosses its own order level. An item with no level set never warns,
/// because "no level" means "nobody has said what low means yet", not "empty".
///
/// Failing to show a notification must never fail the action that caused it,
/// so every call here swallows its errors and reports success only when the
/// notification actually went out.
class NotificationService {
  NotificationService();

  /// The daily nudge. Separate from [_channelId] so it can be silenced without
  /// silencing the immediate low-stock warnings.
  static const _reminderChannelId = 'low_stock_daily';
  static const _dailyId = 90001;

  static const _channelId = 'low_stock';
  static const _channelName = 'Low stock';
  static const _channelDescription =
      'Tells you when a reagent or apparatus reaches its order level.';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _channelCreated = false;

  /// Where a tapped notification should take the app: `'order'` for a
  /// low-stock alert (open the order plan), `'daily'` for the daily nudge
  /// (just open the app). Screens subscribe with [onTap].
  final _tapListeners = <void Function(String payload)>[];

  /// The payload of the notification that launched the app, if any, so a
  /// cold start can route once a listener is attached.
  String? _launchPayload;

  void onTap(void Function(String payload) listener) {
    _tapListeners.add(listener);
    final pending = _launchPayload;
    if (pending != null) {
      _launchPayload = null;
      listener(pending);
    }
  }

  void removeTapListener(void Function(String payload) listener) {
    _tapListeners.remove(listener);
  }

  void _notifyTap(String payload) {
    if (_tapListeners.isEmpty) {
      _launchPayload = payload;
      return;
    }
    for (final listener in List.of(_tapListeners)) {
      listener(payload);
    }
  }

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<void> init() async {
    if (!isSupported || _ready) return;
    tzdata.initializeTimeZones();
    try {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) _notifyTap(payload);
        },
      );
      _ready = true;
      // A tap that cold-started the app arrives through the launch details
      // rather than the callback above.
      try {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        final payload = launch?.notificationResponse?.payload;
        if (launch?.didNotificationLaunchApp == true &&
            payload != null &&
            payload.isNotEmpty) {
          _launchPayload = payload;
        }
      } catch (_) {
        // Not every platform reports launch details; the callback still works.
      }
    } catch (error) {
      debugPrint('notifications unavailable: $error');
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android {
    if (!_ready) return null;
    return _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
  }

  /// Asks the phone for permission. Android 13 and later show a dialog; older
  /// versions grant it silently. Returns whether notifications may be posted.
  Future<bool> requestPermission() async {
    await init();
    final android = _android;
    if (android == null) return false;
    try {
      final granted = await android.requestNotificationsPermission();
      return granted ?? true;
    } catch (error) {
      debugPrint('notification permission failed: $error');
      return false;
    }
  }

  Future<void> _ensureChannel() async {
    if (_channelCreated) return;
    final android = _android;
    if (android == null) return;
    try {
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDescription,
          importance: Importance.defaultImportance,
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          _reminderChannelId,
          'Daily check',
          description:
              'One quiet reminder a day when something is below its order '
              'level.',
          importance: Importance.low,
        ),
      );
      _channelCreated = true;
    } catch (error) {
      debugPrint('notification channel failed: $error');
    }
  }

  /// Schedules an inexact daily reminder in the phone's current time zone.
  /// The IANA zone retains daylight-saving rules rather than a fixed offset.
  Future<bool> scheduleDailyReminder({
    required int hour,
    required String title,
    required String body,
  }) async {
    await init();
    if (_android == null) return false;
    await _ensureChannel();
    try {
      final zone = await const MethodChannel('lab_wizard/timezone')
          .invokeMethod<String>('localTimeZone');
      if (zone == null) return false;
      tz.setLocalLocation(tz.getLocation(zone));
      await _plugin.zonedSchedule(
        _dailyId,
        title,
        body,
        _nextInstanceOf(hour),
        NotificationDetails(
          android: AndroidNotificationDetails(
            _reminderChannelId,
            'Daily check',
            channelDescription:
                'One quiet reminder a day when something is below its order '
                'level.',
            importance: Importance.low,
            priority: Priority.low,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: 'daily',
      );
      return true;
    } catch (error) {
      debugPrint('daily reminder failed: $error');
      return false;
    }
  }

  Future<void> cancelDailyReminder() async {
    await init();
    if (_android == null) return;
    try {
      await _plugin.cancel(_dailyId);
    } catch (error) {
      debugPrint('could not cancel daily reminder: $error');
    }
  }

  /// The next occurrence in the phone's time zone, including DST rules.
  tz.TZDateTime _nextInstanceOf(int hour) {
    final now = tz.TZDateTime.now(tz.local);
    var next = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour);
    if (!next.isAfter(now)) {
      next = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, hour);
    }
    return next;
  }

  /// Posts one notification. [tag] keeps related notices from stacking up: a
  /// second warning about the same item replaces the first.
  Future<bool> show({
    required String title,
    required String body,
    required int id,
  }) async {
    await init();
    if (_android == null) return false;
    await _ensureChannel();
    try {
      await _plugin.show(
        id,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
        payload: 'order',
      );
      return true;
    } catch (error) {
      debugPrint('notification failed: $error');
      return false;
    }
  }
}

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);
