import 'package:sophie/utils/time_utils.dart';

enum AlertType {
  alarm,
  gentle,
  silent;

  static AlertType fromJson(String value) => switch (value) {
    'alarm' => AlertType.alarm,
    'gentle' => AlertType.gentle,
    'silent' => AlertType.silent,
    _ => throw ArgumentError('Unknown alert type: $value'),
  };

  String toJson() => name;
}

class Alert {
  final DateTime? alertAt;
  final Duration? timeBefore;
  AlertType type;

  bool get isAbsolute => alertAt != null;
  bool get isRelative => timeBefore != null;

  Alert._({this.alertAt, this.timeBefore, this.type = AlertType.alarm});

  static Alert absolute(DateTime alertAt, AlertType type) =>
      Alert._(alertAt: alertAt, type: type);

  static Alert relative(Duration timeBefore, AlertType type) =>
      Alert._(timeBefore: timeBefore, type: type);

  Map<String, dynamic> toJson() => {
    'alertAt': alertAt?.toIso8601String(),
    'timeBefore': timeBefore != null
        ? TimeUtils.durationToTime(timeBefore!)
        : null,
    'type': type.toJson(),
  };

  factory Alert.fromJson(Map<String, dynamic> json) {
    final type = AlertType.fromJson(json['type'] as String? ?? 'alarm');
    final alertAtStr = json['alertAt'] as String?;
    if (alertAtStr != null) {
      return Alert.absolute(DateTime.parse(alertAtStr), type);
    }

    final timeBeforeStr = json['timeBefore'] as String?;
    if (timeBeforeStr != null) {
      return Alert.relative(TimeUtils.timeToDuration(timeBeforeStr), type);
    } else {
      throw Exception('Could not parse Alert from JSON: $json');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Alert &&
      alertAt == other.alertAt &&
      timeBefore == other.timeBefore &&
      type == other.type;

  @override
  int get hashCode => Object.hash(alertAt, timeBefore, type);
}
