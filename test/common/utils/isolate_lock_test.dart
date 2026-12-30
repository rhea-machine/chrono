import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:clock_app/common/utils/isolate_lock.dart';
import 'package:flutter_test/flutter_test.dart';

const _lockName = 'testLock';

Future<void> _incrementRepeatedly(String path) async {
  final lock = IsolateLock(_lockName);
  final file = File(path);
  for (int i = 0; i < 25; i++) {
    await lock.synchronized(() async {
      final count = int.parse(await file.readAsString());
      await Future.delayed(const Duration(milliseconds: 1));
      await file.writeAsString('${count + 1}');
    });
  }
}

Future<void> _acquireAndExit(SendPort onAcquired) async {
  await IsolateLock(_lockName).synchronized(() async {
    Isolate.exit(onAcquired);
  });
}

void main() {
  tearDown(() => IsolateNameServer.removePortNameMapping(_lockName));

  test('loses no update when isolates compete for the lock', () async {
    final directory = await Directory.systemTemp.createTemp('lock_test');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/count';
    await File(path).writeAsString('0');

    await Future.wait([
      for (int i = 0; i < 4; i++) Isolate.run(() => _incrementRepeatedly(path)),
    ]);

    expect(await File(path).readAsString(), '100');
  });

  test('excludes concurrent callers of the same isolate', () async {
    final lock = IsolateLock(_lockName);
    final events = <String>[];
    Future<void> run(String id) => lock.synchronized(() async {
          events.add('start $id');
          await Future.delayed(const Duration(milliseconds: 30));
          events.add('end $id');
        });

    await Future.wait([run('a'), run('b')]);

    expect(events, ['start a', 'end a', 'start b', 'end b']);
  });

  test('is reentrant', () async {
    final lock = IsolateLock(_lockName);
    expect(await lock.synchronized(() => lock.synchronized(() async => 1)), 1);
  });

  test('is not held anymore by work that outlives the action', () async {
    final lock = IsolateLock(_lockName);
    late Future<bool> isLocked;
    await lock.synchronized(() async {
      isLocked = Future.delayed(
        const Duration(milliseconds: 20),
        () => lock.synchronized(
            () async => IsolateNameServer.lookupPortByName(_lockName) != null),
      );
    });
    expect(await isLocked, true);
  });

  test('is released when the action throws', () async {
    final lock = IsolateLock(_lockName);
    await expectLater(lock.synchronized(() async => throw StateError('failed')),
        throwsStateError);
    expect(await lock.synchronized(() async => 1), 1);
  });

  test('is taken over when its owner is killed', () async {
    final exitPort = ReceivePort();
    await Isolate.spawn(_acquireAndExit, exitPort.sendPort,
        onExit: exitPort.sendPort);
    await exitPort.first;
    expect(IsolateNameServer.lookupPortByName(_lockName), isNotNull);

    final lock = IsolateLock(_lockName,
        livenessTimeout: const Duration(milliseconds: 200));
    expect(await lock.synchronized(() async => 1), 1);
  });

  test('is taken over when its owner is stuck', () async {
    final stuckLock = IsolateLock(_lockName);
    final stuck = stuckLock
        .synchronized(() => Future.delayed(const Duration(milliseconds: 600)));

    final lock = IsolateLock(_lockName,
        maxHoldDuration: const Duration(milliseconds: 200));
    await lock.synchronized(() async {
      // The late release of the previous owner must not free this lock.
      await stuck;
      expect(IsolateNameServer.lookupPortByName(_lockName), isNotNull);
    });
  });
}
