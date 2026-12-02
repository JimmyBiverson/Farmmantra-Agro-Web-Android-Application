import 'package:farmmantra/services/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'synced unread notifications remain visible and schedule a reminder',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'initialize' || 'requestNotificationsPermission' => true,
          'getActiveNotifications' => <Object?>[],
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final notifications = NotificationService();
      await notifications.init();
      await notifications.registerAuthenticatedDevice('test-account');
      await tester.pump();
      await notifications.setUnreadCount(3);

      final alert = calls.lastWhere((call) => call.method == 'show');
      expect(alert.arguments['body'], 'You have 3 unread notifications.');
      expect(alert.arguments['platformSpecifics']['number'], 3);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      final reminder = calls.lastWhere(
        (call) => call.method == 'periodicallyShowWithDuration',
      );
      expect(reminder.arguments['repeatIntervalMilliseconds'], 600000);
      expect(reminder.arguments['platformSpecifics']['number'], 3);

      final start = calls.length;
      await notifications.setUnreadCount(0);
      expect(
        calls
            .skip(start)
            .where((call) => call.method == 'cancel')
            .map((call) => call.arguments['id']),
        containsAll([alert.arguments['id'], reminder.arguments['id']]),
      );
      await notifications.clearAuthenticatedDevice();
    },
  );
}
