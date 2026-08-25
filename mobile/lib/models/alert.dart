import 'package:sophie/utils/time_utils.dart';

class Alert {
  final DateTime? alertAt;
  final Duration? timeBefore;
  bool silent;

  bool get isAbsolute => alertAt != null;
  bool get isRelative => timeBefore != null;

  Alert._({this.alertAt, this.timeBefore, this.silent = false});

  static Alert absolute(DateTime alertAt, {bool silent = false}) =>
      Alert._(alertAt: alertAt, silent: silent);

  static Alert relative(Duration timeBefore, {bool silent = false}) =>
      Alert._(timeBefore: timeBefore, silent: silent);

  Map<String, dynamic> toJson() => {
    'alertAt': alertAt?.toIso8601String(),
    'timeBefore': timeBefore != null
        ? TimeUtils.durationToTime(timeBefore!)
        : null,
    'silent': silent,
  };

  factory Alert.fromJson(Map<String, dynamic> json) {
    final silent = json['silent'] as bool? ?? false;
    final alertAtStr = json['alertAt'] as String?;
    if (alertAtStr != null) {
      return Alert.absolute(DateTime.parse(alertAtStr), silent: silent);
    }

    final timeBeforeStr = json['timeBefore'] as String?;
    if (timeBeforeStr != null) {
      return Alert.relative(
        TimeUtils.timeToDuration(timeBeforeStr),
        silent: silent,
      );
    } else {
      throw Exception('Could not parse Alert from JSON: $json');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Alert &&
      alertAt == other.alertAt &&
      timeBefore == other.timeBefore &&
      silent == other.silent;

  @override
  int get hashCode => Object.hash(alertAt, timeBefore, silent);
}
