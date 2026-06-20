// lib/services/notification_service.dart
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:flutter_timezone/flutter_timezone.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// Initialize the notification service
  Future<void> init() async {
    if (_initialized) return;

    // Initialize timezone with device location
    try {
      tz_data.initializeTimeZones();
      if (!kIsWeb) {
        final String timeZoneName = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(timeZoneName));
        debugPrint('🔔 Timezone initialized: $timeZoneName');
      }
    } catch (e) {
      debugPrint('⚠️ Timezone initialization failed: $e');
      // Fallback to UTC if fails to prevent crash
      tz.setLocalLocation(tz.getLocation('UTC'));
    }

    // Android settings
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    // iOS settings
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTap,
    );

    _initialized = true;
    debugPrint('🔔 Notification service initialized');
  }

  /// Handle notification tap
  void _onNotificationTap(NotificationResponse response) {
    debugPrint('🔔 Notification tapped: ${response.payload}');
    // Payload contains reminder ID - can be used to mark as complete
  }

  /// Request notification permissions (call on app start)
  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;

    final android =
        _notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();

    if (android != null) {
      final granted = await android.requestNotificationsPermission();
      debugPrint('🔔 Android notification permission: $granted');
      return granted ?? false;
    }

    return true;
  }

  /// Schedule a reminder notification
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required DateTime dueTime,
  }) async {
    if (kIsWeb) return;

    // Don't schedule if due time is in the past
    if (dueTime.isBefore(DateTime.now())) {
      debugPrint('🔔 Skipping past reminder: $title');
      return;
    }

    // WhatsApp-style Android notification settings
    final androidDetails = AndroidNotificationDetails(
      'reminders', // channel id
      'Reminders', // channel name
      channelDescription: 'Reminder notifications from your personal assistant',
      importance: Importance.max, // Maximum importance for heads-up
      priority: Priority.max, // Maximum priority
      playSound: true,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([
        0,
        500,
        200,
        500,
      ]), // WhatsApp style vibration
      enableLights: true,
      ledColor: const Color(0xFF00FF00), // Green LED
      ledOnMs: 1000,
      ledOffMs: 500,
      fullScreenIntent: true, // Shows even when phone is locked
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public, // Show on lock screen
      ticker: 'Reminder Alert!',
      autoCancel: true,
      ongoing: false,
      showWhen: true,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final scheduledTime = tz.TZDateTime.from(dueTime, tz.local);

    await _notifications.zonedSchedule(
      id,
      '⏰ Reminder',
      title,
      scheduledTime,
      details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: id.toString(),
    );

    debugPrint('🔔 Scheduled notification for $title at $dueTime');
  }

  /// Cancel a specific reminder notification
  Future<void> cancelReminder(int id) async {
    await _notifications.cancel(id);
    debugPrint('🔔 Cancelled notification: $id');
  }

  /// Cancel all notifications
  Future<void> cancelAll() async {
    await _notifications.cancelAll();
    debugPrint('🔔 Cancelled all notifications');
  }

  /// Show an immediate notification (for testing)
  Future<void> showNow(String title, String body) async {
    const androidDetails = AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Reminder notifications',
      importance: Importance.high,
      priority: Priority.high,
    );

    const details = NotificationDetails(android: androidDetails);

    await _notifications.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      details,
    );
  }
}
