import 'dart:io';

import 'package:clock_app/alarm/logic/update_alarms.dart';
import 'package:clock_app/alarm/types/alarm.dart';
import 'package:clock_app/alarm/types/alarm_event.dart';
import 'package:clock_app/alarm/types/schedules/weekly_alarm_schedule.dart';
import 'package:clock_app/common/types/time.dart';
import 'package:clock_app/common/utils/list_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../utils/fake_alarm_manager.dart';
import '../../utils/fake_path_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late List<Alarm> alarms;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('update_alarms_test');
    await initializeFakeAppDataDirectory(directory.path);
    alarms = List.generate(4, (i) => Alarm(Time(hour: i, minute: 30)));
    await saveList('alarms', alarms);
  });

  tearDown(() => directory.delete(recursive: true));

  test('concurrent edits and updates are all kept', () async {
    await Future.wait([
      for (final alarm in alarms) ...[
        editAlarms([alarm.id], (alarms) => alarms.single.enable('test')),
        updateAlarms('test'),
      ],
    ]);

    final stored = await loadList<Alarm>('alarms');
    expect(stored, hasLength(4));
    expect(stored.every((alarm) => alarm.isEnabled), true);
  });

  test('adding stores a scheduled alarm at the given position', () async {
    final alarm = Alarm(const Time(hour: 9, minute: 0));
    await alarm.enable('test');
    await addAlarm(alarm, 'test', index: 1);

    final stored = await loadList<Alarm>('alarms');
    expect(stored.map((alarm) => alarm.id),
        [alarms[0].id, alarm.id, ...alarms.skip(1).map((alarm) => alarm.id)]);
    expect(stored[1].currentScheduleDateTime, isNotNull);
  });

  test('a deleted alarm is not restored by a concurrent update', () async {
    await Future.wait([updateAlarms('test'), deleteAlarm(alarms.first)]);

    final stored = await loadList<Alarm>('alarms');
    expect(stored.map((alarm) => alarm.id),
        alarms.skip(1).map((alarm) => alarm.id));
  });

  group('system alarms', () {
    late FakeAlarmManager alarmManager;

    setUp(() async {
      alarmManager = FakeAlarmManager()..install();
      await saveList<AlarmEvent>('alarm_events', []);
      await saveTextFile('time_format_string', 'h:mm a');
      await editAlarms(alarms.map((alarm) => alarm.id), (alarms) async {
        for (final alarm in alarms) {
          await alarm.enable('test');
        }
      });
    });

    test('are neither canceled nor logged again by an update', () async {
      final scheduledAlarms = {...alarmManager.scheduledAlarms};
      expect(scheduledAlarms, hasLength(4));

      await updateAlarms('test');

      expect(alarmManager.canceledIds, isEmpty);
      expect(alarmManager.scheduledAlarms, scheduledAlarms);
      expect(await loadList<AlarmEvent>('alarm_events'), hasLength(4));
    });

    test('are restored by an update if the system lost them', () async {
      final scheduledAlarms = {...alarmManager.scheduledAlarms};
      alarmManager.scheduledAlarms.clear();

      await updateAlarms('test');

      expect(alarmManager.scheduledAlarms, scheduledAlarms);
    });

    test('are canceled by an update when their alarm is gone', () async {
      await saveList(
          'alarms',
          await loadList<Alarm>('alarms')
            ..removeAt(0));

      await updateAlarms('test');

      expect(alarmManager.canceledIds, [alarms.first.id]);
      expect(alarmManager.scheduledAlarms, hasLength(3));
    });

    test('are kept by an update when a weekly alarm is snoozed', () async {
      const weeklyTypeIndex = 2;
      final alarm = Alarm(const Time(hour: 9, minute: 0))
        ..setSettingWithoutNotify('Type', weeklyTypeIndex);
      expect(alarm.scheduleType, WeeklyAlarmSchedule);
      await alarm.enable('test');
      await alarm.snooze();
      await addAlarm(alarm, 'test');
      expect(alarmManager.scheduledAlarms, contains(alarm.id));

      await updateAlarms('test');

      expect(alarmManager.scheduledAlarms, contains(alarm.id));
      expect(alarmManager.canceledIds, isEmpty);
    });
  });
}
