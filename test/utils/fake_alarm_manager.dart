import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:clock_app/alarm/logic/schedule_alarm.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records the alarms sent to the system instead of scheduling them.
class FakeAlarmManager {
  /// The start time of each scheduled alarm, by id.
  final scheduledAlarms = <int, DateTime>{};
  final canceledIds = <int>[];

  void install() {
    const alarmChannel = MethodChannel(
        'dev.fluttercommunity.plus/android_alarm_manager', JSONMethodCodec());
    const notificationChannel = MethodChannel('awesome_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(alarmChannel, (call) async {
      final arguments = call.arguments as List;
      if (call.method == 'Alarm.oneShotAt') {
        scheduledAlarms[arguments[0]] =
            DateTime.fromMillisecondsSinceEpoch(arguments[5]);
      } else if (call.method == 'Alarm.cancel') {
        scheduledAlarms.remove(arguments[0]);
        canceledIds.add(arguments[0]);
      }
      return true;
    });
    messenger.setMockMethodCallHandler(
        notificationChannel, (call) async => true);
    AndroidAlarmManager.setTestOverrides(
        getCallbackHandle: (_) => CallbackHandle.fromRawHandle(1));
    isSchedulingEnabled = true;

    addTearDown(() {
      isSchedulingEnabled = false;
      messenger.setMockMethodCallHandler(alarmChannel, null);
      messenger.setMockMethodCallHandler(notificationChannel, null);
    });
  }
}
