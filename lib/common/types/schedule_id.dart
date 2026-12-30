import 'package:clock_app/common/types/json.dart';

class ScheduleId extends JsonSerializable {
  late int id;

  /// When the schedule triggers. Null if it was saved by an older version.
  DateTime? startDate;
  bool? alarmClock;

  ScheduleId({
    required this.id,
    this.startDate,
    this.alarmClock,
  });

  ScheduleId.fromJson(Json? json) {
    if (json == null) {
      id = -1;
      return;
    }
    id = json['id'] ?? -1;
    final startMillis = json['startDate'] as int?;
    startDate = startMillis == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(startMillis);
    alarmClock = json['alarmClock'];
  }

  @override
  Json toJson() => {
        'id': id,
        'startDate': startDate?.millisecondsSinceEpoch,
        'alarmClock': alarmClock,
      };
}
