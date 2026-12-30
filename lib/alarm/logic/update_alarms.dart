import 'dart:isolate';
import 'dart:ui';

import 'package:clock_app/alarm/logic/alarm_isolate.dart';
import 'package:clock_app/alarm/logic/schedule_alarm.dart';
import 'package:clock_app/alarm/types/alarm.dart';
import 'package:clock_app/common/types/notification_type.dart';
import 'package:clock_app/common/types/schedule_id.dart';
import 'package:clock_app/common/utils/isolate_lock.dart';
import 'package:clock_app/common/utils/list_storage.dart';

Future<void> cancelAllAlarms() => scheduleLock.synchronized(() async {
      List<ScheduleId> scheduleIds =
          await loadList<ScheduleId>('alarm_schedule_ids');
      for (var scheduleId in scheduleIds) {
        await cancelAlarm(scheduleId.id, ScheduledNotificationType.alarm);
      }
      scheduleIds.clear();
      await saveList('alarm_schedule_ids', scheduleIds);
    });

// Update the state of all the alarms and save them to the disk
// This is called both when an alarm triggers, as well as when the device boots
// up, so we can check for alarms that rung when the device was off
// Alarms are rescheduled in place, so they stay scheduled during the update
//
// Alarms that are due are left as they are, otherwise they would be moved to
// their next date before they get to ring. The update that follows the ringing
// handles them, by passing the schedule that triggered as [triggeredId].
Future<void> updateAlarms(String description, {int? triggeredId}) =>
    scheduleLock.synchronized(() async {
      List<Alarm> alarms = await loadList("alarms");

      for (Alarm alarm in alarms) {
        final isTriggered =
            triggeredId != null && alarm.hasScheduleWithId(triggeredId);
        if (alarm.isDue && !isTriggered) continue;

        await alarm.update(description);
        if (alarm.isMarkedForDeletion) {
          await alarm.disable();
        }
      }

      alarms.removeWhere((alarm) => alarm.isMarkedForDeletion);

      await saveList("alarms", alarms);
      await _cancelOrphanedSchedules(alarms);

      _notifyAlarmsChanged();
    });

/// Cancels the schedules that do not belong to any of [alarms] anymore.
Future<void> _cancelOrphanedSchedules(List<Alarm> alarms) async {
  final activeIds = alarms.expand((alarm) => alarm.scheduledIds).toSet();
  final scheduleIds = await loadList<ScheduleId>('alarm_schedule_ids');
  for (final scheduleId in scheduleIds) {
    if (!activeIds.contains(scheduleId.id)) {
      await cancelAlarm(scheduleId.id, ScheduledNotificationType.alarm);
    }
  }
}

Future<void> updateAlarmById(
        int scheduleId, Future<void> Function(Alarm) callback) =>
    scheduleLock.synchronized(() async {
      List<Alarm> alarms = await loadList("alarms");
      int alarmIndex =
          alarms.indexWhere((alarm) => alarm.hasScheduleWithId(scheduleId));
      if (alarmIndex == -1) {
        return;
      }
      Alarm alarm = alarms[alarmIndex];
      await callback(alarm);
      if (alarm.isMarkedForDeletion) {
        await alarm.disable();
        alarms.removeAt(alarmIndex);
      } else {
        alarms[alarmIndex] = alarm;
      }
      await saveList("alarms", alarms);

      _notifyAlarmsChanged();
    });

/// Applies [edit] to the stored alarms with the given [ids] and saves them.
///
/// Returns the edited alarms. Alarms that no longer exist are ignored.
Future<List<Alarm>> editAlarms(
        Iterable<int> ids, Future<void> Function(List<Alarm> alarms) edit) =>
    scheduleLock.synchronized(() async {
      final idSet = ids.toSet();
      final alarms = await loadList<Alarm>('alarms');
      final editedAlarms =
          alarms.where((alarm) => idSet.contains(alarm.id)).toList();
      await edit(editedAlarms);
      await saveList('alarms', alarms);
      return editedAlarms;
    });

/// Schedules [alarm] and stores it at [index].
Future<void> addAlarm(Alarm alarm, String description, {int? index}) =>
    scheduleLock.synchronized(() async {
      final alarms = await loadList<Alarm>('alarms');
      await alarm.update(description);
      alarms.insert((index ?? alarms.length).clamp(0, alarms.length), alarm);
      await saveList('alarms', alarms);
    });

/// Cancels [alarm] and removes it from the stored alarms.
Future<void> deleteAlarm(Alarm alarm) => scheduleLock.synchronized(() async {
      final alarms = await loadList<Alarm>('alarms');
      final id = alarm.id;
      // The stored alarm may have been rescheduled since [alarm] was loaded.
      for (final storedAlarm in alarms.where((alarm) => alarm.id == id)) {
        await storedAlarm.disable();
      }
      await alarm.disable();
      alarms.removeWhere((alarm) => alarm.id == id);
      await saveList('alarms', alarms);
    });

// Notify other isolates that are listening for alarm updates
void _notifyAlarmsChanged() {
  SendPort? sendPort = IsolateNameServer.lookupPortByName(updatePortName);
  sendPort?.send("updateAlarms");
}
