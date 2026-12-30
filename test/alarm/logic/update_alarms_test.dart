import 'dart:io';

import 'package:clock_app/alarm/logic/update_alarms.dart';
import 'package:clock_app/alarm/types/alarm.dart';
import 'package:clock_app/common/types/time.dart';
import 'package:clock_app/common/utils/list_storage.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
