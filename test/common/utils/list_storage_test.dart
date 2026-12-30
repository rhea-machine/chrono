import 'dart:io';
import 'dart:isolate';

import 'package:clock_app/common/data/paths.dart';
import 'package:clock_app/common/types/schedule_id.dart';
import 'package:clock_app/common/utils/list_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../utils/fake_path_provider.dart';

const _itemCount = 500;

Future<void> _writeRepeatedly(String directory) async {
  await initializeFakeAppDataDirectory(directory);
  for (int i = 0; i < 150; i++) {
    await saveList<ScheduleId>(
        'items', List.generate(_itemCount, (id) => ScheduleId(id: id)));
  }
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('list_storage_test');
    await initializeFakeAppDataDirectory(directory.path);
  });

  tearDown(() => directory.delete(recursive: true));

  test('readers never see a partial file while other isolates write', () async {
    await saveList<ScheduleId>(
        'items', List.generate(_itemCount, (id) => ScheduleId(id: id)));

    final path = directory.path;
    bool isWriting = true;
    final writers = Future.wait([
      for (int i = 0; i < 2; i++) Isolate.run(() => _writeRepeatedly(path)),
    ]).whenComplete(() => isWriting = false);

    int reads = 0;
    while (isWriting) {
      expect(await loadList<ScheduleId>('items'), hasLength(_itemCount));
      reads++;
    }
    await writers;

    expect(reads, greaterThan(0));
    expect(
        Directory(getAppDataDirectoryPathSync())
            .listSync()
            .where((file) => file.path.endsWith('.tmp')),
        isEmpty);
  });
}
