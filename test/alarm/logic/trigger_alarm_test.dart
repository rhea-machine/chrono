import 'dart:convert';
import 'dart:io';

import 'package:clock_app/alarm/logic/alarm_isolate.dart';
import 'package:clock_app/alarm/logic/update_alarms.dart';
import 'package:clock_app/alarm/types/alarm.dart';
import 'package:clock_app/alarm/types/alarm_event.dart';
import 'package:clock_app/alarm/types/ringing_manager.dart';
import 'package:clock_app/common/types/file_item.dart';
import 'package:clock_app/common/types/time.dart';
import 'package:clock_app/common/utils/list_storage.dart';
import 'package:clock_app/common/utils/time_of_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../utils/fake_alarm_manager.dart';
import '../../utils/fake_path_provider.dart';

const _dailyTypeIndex = 1;

/// Moves the next ringing time of the stored alarms.
Future<void> _setStoredScheduleTime(DateTime time) async {
  final alarms = json.decode(await loadTextFile('alarms')) as List;
  for (final alarm in alarms) {
    for (final schedule in alarm['schedules']) {
      if (schedule['alarmRunner']['currentScheduleDateTime'] != 0) {
        schedule['alarmRunner']['currentScheduleDateTime'] =
            time.millisecondsSinceEpoch;
      }
    }
  }
  await saveTextFile('alarms', json.encode(alarms));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late FakeAlarmManager alarmManager;
  late Alarm alarm;

  Future<void> trigger() => triggerAlarm(alarm.id, {
        'type': 'alarm',
        'timeOfDay': const TimeOfDay(hour: 9, minute: 0).encode(),
      });

  Future<Alarm> loadAlarm() async => (await loadList<Alarm>('alarms')).single;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('trigger_alarm_test');
    await initializeFakeAppDataDirectory(directory.path);
    alarmManager = FakeAlarmManager()..install();
    RingingManager.stopAlarm();

    await saveList<Alarm>('alarms', []);
    await saveList<AlarmEvent>('alarm_events', []);
    await saveList<FileItem>('ringtones', []);
    await saveTextFile('time_format_string', 'h:mm a');
  });

  tearDown(() => directory.delete(recursive: true));

  Future<void> addDueAlarm({
    Duration delay = const Duration(seconds: 1),
    int typeIndex = 0,
  }) async {
    alarm = Alarm(const Time(hour: 9, minute: 0))
      ..setSettingWithoutNotify('Type', typeIndex);
    await alarm.enable('test');
    await addAlarm(alarm, 'test');
    await _setStoredScheduleTime(DateTime.now().subtract(delay));
  }

  test('rings, then disables a one-time alarm', () async {
    await addDueAlarm();

    await trigger();

    expect(RingingManager.ringingAlarmId, alarm.id);
    expect((await loadAlarm()).isEnabled, false);
  });

  test('rings even if the update fails', () async {
    await addDueAlarm(typeIndex: _dailyTypeIndex);
    await saveTextFile('alarm_schedule_ids', '');

    await trigger();

    expect(RingingManager.ringingAlarmId, alarm.id);
  });

  for (final typeIndex in [0, _dailyTypeIndex]) {
    test('rings after a simultaneous background update (type $typeIndex)',
        () async {
      await addDueAlarm(typeIndex: typeIndex);

      await updateAlarms('background');
      expect(alarmManager.canceledIds, isEmpty);
      await trigger();

      expect(RingingManager.ringingAlarmId, alarm.id);
      final stored = await loadAlarm();
      expect(stored.isEnabled, typeIndex == _dailyTypeIndex);
      expect(stored.isDue, false);
    });
  }

  test('an update handles an alarm that was missed long ago', () async {
    await addDueAlarm(delay: const Duration(hours: 2));

    await updateAlarms('background');

    expect((await loadAlarm()).isEnabled, false);
  });
}
