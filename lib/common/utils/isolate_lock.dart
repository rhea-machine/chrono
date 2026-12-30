import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:clock_app/developer/logic/logger.dart';

/// A reentrant mutex shared by all the isolates of the app.
///
/// [IsolateNameServer] accepts a single port per name, so the isolate that
/// manages to register [name] owns the lock. A lock whose owner was killed or
/// got stuck is taken over, so waiting for it always ends.
class IsolateLock {
  IsolateLock(
    this.name, {
    this.livenessTimeout = const Duration(seconds: 5),
    this.maxHoldDuration = const Duration(seconds: 30),
  });

  static const _pollInterval = Duration(milliseconds: 20);

  final String name;

  /// How long an owner can go without answering before it is considered dead.
  final Duration livenessTimeout;

  /// How long to wait for a single owner, even if it is still alive.
  final Duration maxHoldDuration;

  /// Runs [action] while holding the lock. Calls nested in [action] run
  /// directly, as the lock is already held.
  Future<T> synchronized<T>(Future<T> Function() action) async {
    // Work that outlives the action that started it inherits its zone, but no
    // longer owns the lock.
    final currentHold = Zone.current[this] as _Hold?;
    if (currentHold != null && currentHold.isActive) return action();

    final hold = await _acquire();
    try {
      return await runZoned(action, zoneValues: {this: hold});
    } finally {
      hold.release();
    }
  }

  Future<_Hold> _acquire() async {
    while (true) {
      final hold = _Hold.tryAcquire(name);
      if (hold != null) return hold;

      final owner = IsolateNameServer.lookupPortByName(name);
      if (owner == null) continue;

      final isReleased = await _waitForRelease(owner);
      // Check again that the owner is the same, as another waiting isolate may
      // have already taken the lock over.
      if (!isReleased && IsolateNameServer.lookupPortByName(name) == owner) {
        logger
            .w("[IsolateLock] Taking over '$name' from an unresponsive owner");
        IsolateNameServer.removePortNameMapping(name);
      }
    }
  }

  /// Returns false if [owner] is dead or has held the lock for too long.
  Future<bool> _waitForRelease(SendPort owner) async {
    final waitTime = Stopwatch()..start();
    final silenceTime = Stopwatch()..start();
    final replyPort = ReceivePort()..listen((_) => silenceTime.reset());

    try {
      while (IsolateNameServer.lookupPortByName(name) == owner) {
        if (silenceTime.elapsed > livenessTimeout ||
            waitTime.elapsed > maxHoldDuration) {
          return false;
        }
        owner.send(replyPort.sendPort);
        await Future.delayed(_pollInterval);
      }
      return true;
    } finally {
      replyPort.close();
    }
  }
}

class _Hold {
  _Hold._(this._name, this._port) {
    // Answer the isolates that check whether this one is still alive.
    _port.listen((message) => (message as SendPort).send(null));
  }

  final String _name;
  final ReceivePort _port;
  bool _isReleased = false;

  bool get isActive => !_isReleased;

  static _Hold? tryAcquire(String name) {
    final port = ReceivePort();
    if (IsolateNameServer.registerPortWithName(port.sendPort, name)) {
      return _Hold._(name, port);
    }
    port.close();
    return null;
  }

  void release() {
    _isReleased = true;
    // The lock may have been taken over in the meantime.
    if (IsolateNameServer.lookupPortByName(_name) == _port.sendPort) {
      IsolateNameServer.removePortNameMapping(_name);
    }
    _port.close();
  }
}

/// Guards the stored alarms and timers, along with their schedules. Hold it
/// while reading, changing and saving them.
final scheduleLock = IsolateLock('scheduleLock');
