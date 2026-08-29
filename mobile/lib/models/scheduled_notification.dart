import 'package:sophie/models/alert.dart';

class ScheduledNotification {
  final int id;
  final String body;
  final DateTime scheduledDateTime;
  final String taskId;
  final bool manualRepeat;
  late final AlertType alertType;
  bool muted;
  bool rescheduled = false;
  bool active = false;

  ScheduledNotification({
    required this.id,
    required this.body,
    required this.scheduledDateTime,
    required this.muted,
    required this.taskId,
    required this.manualRepeat,
    this.rescheduled = false,
  });

  factory ScheduledNotification.fromJson(Map<String, dynamic> m) =>
      ScheduledNotification(
          id: m['id'] as int,
          body: m['body'] as String,
          scheduledDateTime: DateTime.parse(m['scheduledDateTime'] as String),
          muted: m['muted'] as bool,
          taskId: m['taskId'] as String,
          rescheduled: m['rescheduled'] as bool,
          manualRepeat: m['manualRepeat'] as bool? ?? false,
        )
        ..alertType = AlertType.fromJson(m['alertType'] as String)
        ..active = m['active'] as bool? ?? false;

  Map<String, dynamic> toJson() => {
    'id': id,
    'body': body,
    'scheduledDateTime': scheduledDateTime.toIso8601String(),
    'muted': muted,
    'taskId': taskId,
    'alertType': alertType.toJson(),
    'manualRepeat': manualRepeat,
    'rescheduled': rescheduled,
    'active': active,
  };
}
