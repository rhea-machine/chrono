import 'dart:io';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:clock_app/alarm/logic/alarm_isolate.dart';
import 'package:clock_app/alarm/logic/alarm_reminder_notifications.dart';
import 'package:clock_app/alarm/types/alarm_event.dart';
import 'package:clock_app/common/types/notification_type.dart';
import 'package:clock_app/common/types/schedule_id.dart';
import 'package:clock_app/common/utils/date_time.dart';
import 'package:clock_app/common/utils/isolate_lock.dart';
import 'package:clock_app/common/utils/list_storage.dart';
import 'package:clock_app/common/utils/time_of_day.dart';
import 'package:clock_app/developer/logic/logger.dart';
import 'package:clock_app/settings/data/settings_schema.dart';
import 'package:flutter/foundation.dart';

/// Whether alarms are sent to the system. Off by default in tests, as the
/// plugins are not available there.
@visibleForTesting
bool isSchedulingEnabled = !Platform.environment.containsKey('FLUTTER_TEST');

String _getScheduleIdsKey(ScheduledNotificationType type) =>
    type == ScheduledNotificationType.alarm
        ? 'alarm_schedule_ids'
        : 'timer_schedule_ids';

Future<void> scheduleAlarm(
  int scheduleId,
  DateTime startDate,
  String description, {
  ScheduledNotificationType type = ScheduledNotificationType.alarm,
  bool alarmClock = true,
  bool snooze = false,
}) async {
  DateTime now = DateTime.now();
  if (startDate.isBefore(now)) {
    throw Exception(
        'Attempted to schedule alarm in the past. Schedule time: $startDate, current time: $now');
  }

  if (isSchedulingEnabled) {
    await scheduleLock.synchronized(() async {
      String name = _getScheduleIdsKey(type);
      List<ScheduleId> scheduleIds = await loadList<ScheduleId>(name);
      final isUnchanged = scheduleIds.any((id) =>
          id.id == scheduleId &&
          id.startDate?.millisecondsSinceEpoch ==
              startDate.millisecondsSinceEpoch &&
          id.alarmClock == alarmClock);

      if (!isUnchanged) {
        await _logAlarmEvent(scheduleId, startDate, description, type);

        // We store all scheduled ids so we can cancel them all if needed
        scheduleIds.removeWhere((id) => id.id == scheduleId);
        scheduleIds.add(ScheduleId(
            id: scheduleId, startDate: startDate, alarmClock: alarmClock));
        await saveList<ScheduleId>(name, scheduleIds);
      }

      // Scheduling the actual alarm. This replaces any alarm with the same id,
      // so there is no need to cancel it first. Unchanged alarms are also sent
      // to the system, as it may have lost them (e.g. after a force stop).
      final isScheduled = await AndroidAlarmManager.oneShotAt(
        startDate,
        scheduleId,
        triggerScheduledNotification,
        allowWhileIdle: true,
        alarmClock: alarmClock,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
        params: <String, String>{
          'scheduleId': scheduleId.toString(),
          'timeOfDay': startDate.toTimeOfDay().encode(),
          'type': type.name,
        },
      );

      if (!isScheduled) {
        logger.e('Failed to schedule alarm $scheduleId for $startDate');
      } else if (!isUnchanged) {
        logger.t(
            'Scheduled alarm $scheduleId for $startDate of type ${type.name}: $description');
      }
    });
  }
}

Future<void> _logAlarmEvent(int scheduleId, DateTime startDate,
    String description, ScheduledNotificationType type) async {
  List<AlarmEvent> alarmEvents = await loadList<AlarmEvent>('alarm_events');
  for (var event in alarmEvents) {
    if (event.scheduleId == scheduleId) {
      event.isActive = false;
    }
  }
  alarmEvents.insert(
      0,
      AlarmEvent(
        scheduleId: scheduleId,
        description: description,
        startDate: startDate,
        eventTime: DateTime.now(),
        notificationType: type,
        isActive: true,
      ));
  int maxLogs = appSettings
      .getGroup('Developer Options')
      .getSetting('Max logs')
      .value
      .floor();
  while (alarmEvents.length > maxLogs) {
    alarmEvents.removeLast();
  }
  await saveList<AlarmEvent>('alarm_events', alarmEvents);
}

Future<void> cancelAlarm(int scheduleId, ScheduledNotificationType type) async {
  if (isSchedulingEnabled) {
    await scheduleLock.synchronized(() async {
      List<AlarmEvent> alarmEvents = await loadList<AlarmEvent>('alarm_events');
      for (var event in alarmEvents) {
        if (event.scheduleId == scheduleId) {
          event.isActive = false;
        }
      }
      await saveList<AlarmEvent>('alarm_events', alarmEvents);

      String name = _getScheduleIdsKey(type);
      List<ScheduleId> scheduleIds = await loadList<ScheduleId>(name);
      scheduleIds.removeWhere((id) => id.id == scheduleId);
      await saveList<ScheduleId>(name, scheduleIds);

      if (type == ScheduledNotificationType.alarm) {
        await cancelAlarmReminderNotification(scheduleId);
      }

      await AndroidAlarmManager.cancel(scheduleId);

      logger.i('Canceled alarm $scheduleId of type ${type.name}');
    });
  }
}

enum AlarmStopAction {
  dismiss,
  snooze,
}

Future<void> scheduleSnoozeAlarm(int scheduleId, Duration delay,
    ScheduledNotificationType type, String description) async {
  await scheduleAlarm(scheduleId, DateTime.now().add(delay), description,
      type: type, snooze: true);
  if (isSchedulingEnabled) {
    await createSnoozeNotification(scheduleId, DateTime.now().add(delay));
  }

  logger.t(
      'Scheduled snooze alarm $scheduleId for ${DateTime.now().add(delay)} with type ${type.name}: $description');
}
