import 'dart:convert';
import 'package:collection/collection.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/models/dashboard_data.dart';
import 'package:sophie/models/note_history_entry.dart';
import 'package:sophie/models/scheduled_notification.dart';
import 'package:sophie/models/settings.dart';
import 'package:sophie/services/event_storage.dart';
import 'package:sophie/services/note_events.dart';
import 'package:sophie/services/task_events.dart';

class Storage {
  static const String _csrfTokenKey = 'csrf_token';
  static const String _offlineModeKey = 'offline_mode';
  static const String _serverUrlKey = 'server_url';
  static const String _dashboardCacheKey = 'cached_dashboard';
  static const String _taskAlertsMapKey = 'task_alerts_map';
  static const String _mutedUntilKey = 'muted_until';
  static const String _offlineNoteEventsKey = 'offline_note_events';
  static const String _offlineTaskEventsKey = 'offline_task_events';
  static const String _settingsKey = 'settings';
  static const String _noteBackupKey = 'note_backups';
  static const String _alertTemplateKey = 'alert_template';
  static const String _fullScreenIntentDialogDismissedKey =
      'full_screen_intent_dialog_dismissed';
  static const String _lastKnownBuildNumberKey = 'last_known_build_number';

  static late SharedPreferences _prefs;
  static late EventStorage<NoteEvent> noteEvents;
  static late EventStorage<TaskEvent> taskEvents;

  static String? get csrfToken => _prefs.getString(_csrfTokenKey);
  static bool get offlineMode => _prefs.getBool(_offlineModeKey) ?? false;
  static String? get serverUrl => _prefs.getString(_serverUrlKey);

  // Device-level choice, not tied to the logged-in account, so it is not
  // cleared on logout.
  static bool get fullScreenIntentDialogDismissed =>
      _prefs.getBool(_fullScreenIntentDialogDismissedKey) ?? false;

  static Future<void> setFullScreenIntentDialogDismissed(bool value) async {
    await _prefs.setBool(_fullScreenIntentDialogDismissedKey, value);
  }

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();

    await _resetSettingsOnAppUpgrade();

    noteEvents = EventStorage<NoteEvent>(
      _prefs,
      _offlineNoteEventsKey,
      (map) => NoteEvent.fromJson(map),
    );

    taskEvents = EventStorage<TaskEvent>(
      _prefs,
      _offlineTaskEventsKey,
      (map) => TaskEvent.fromJson(map),
    );
  }

  // Some settings (e.g. system permissions revoked by the OEM on update)
  // should be re-checked whenever the installed build actually changed.
  static Future<void> _resetSettingsOnAppUpgrade() async {
    final buildNumber = (await PackageInfo.fromPlatform()).buildNumber;
    final lastKnownBuildNumber = _prefs.getString(_lastKnownBuildNumberKey);

    if (lastKnownBuildNumber != null && lastKnownBuildNumber != buildNumber) {
      await _prefs.remove(_fullScreenIntentDialogDismissedKey);
    }

    await _prefs.setString(_lastKnownBuildNumberKey, buildNumber);
  }

  static Future<void> saveDashboardData(DashboardData data) async {
    await _prefs.setString(_dashboardCacheKey, jsonEncode(data.toJson()));
  }

  static Future<void> clear() async {
    await _prefs.remove(_csrfTokenKey);
    await _prefs.remove(_offlineModeKey);
    await _prefs.remove(_dashboardCacheKey);
    await _prefs.remove(_taskAlertsMapKey);
    await _prefs.remove(_mutedUntilKey);
    await _prefs.remove(_offlineNoteEventsKey);
    await _prefs.remove(_offlineTaskEventsKey);
    await _prefs.remove(_settingsKey);
    await _prefs.remove(_noteBackupKey);
    await _prefs.remove(_alertTemplateKey);
    await _prefs.remove(_fullScreenIntentDialogDismissedKey);
  }

  static DashboardData? getDashboardData() {
    final raw = _prefs.getString(_dashboardCacheKey);
    if (raw == null) return null;
    try {
      return DashboardData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setCsrfToken(String token) async {
    await _prefs.setString(_csrfTokenKey, token);
  }

  static Future<void> setOfflineMode(bool value) async {
    await _prefs.setBool(_offlineModeKey, value);
  }

  static Future<void> setServerUrl(String url) async {
    await _prefs.setString(_serverUrlKey, url);
  }

  /////////////////////////////////////////////////////////////////////////////
  // Task alerts
  /////////////////////////////////////////////////////////////////////////////

  static Map<String, List<ScheduledNotification>> getTaskAlertsMap() {
    final raw = _prefs.getString(_taskAlertsMapKey);
    if (raw == null) return {};

    final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);

    return decoded.map(
      (taskId, value) => MapEntry(
        taskId,
        (value as List)
            .cast<Map<String, dynamic>>()
            .map(ScheduledNotification.fromJson)
            .toList(),
      ),
    );
  }

  static Future<void> setTaskAlertsMap(
    Map<String, List<ScheduledNotification>> map,
  ) async {
    await _prefs.setString(_taskAlertsMapKey, jsonEncode(map));
  }

  static List<ScheduledNotification> getAllScheduledNotifications() {
    final map = getTaskAlertsMap();
    return map.values.expand((list) => list).toList();
  }

  static List<ScheduledNotification> getTaskAlerts(String taskId) {
    final map = getTaskAlertsMap();
    return map[taskId] ?? [];
  }

  static ScheduledNotification? getScheduledNotification(
    String taskId,
    int alarmId,
  ) {
    final map = getTaskAlertsMap();
    final alerts = map[taskId];
    if (alerts == null) return null;
    return alerts.firstWhereOrNull((e) => e.id == alarmId);
  }

  static Future<void> setTaskAlerts(
    String taskId,
    List<ScheduledNotification> alerts,
  ) async {
    final map = getTaskAlertsMap();
    map[taskId] = alerts;
    await setTaskAlertsMap(map);
  }

  static Future<void> updateTaskAlerts(
    List<ScheduledNotification> alerts,
  ) async {
    final map = getTaskAlertsMap();

    for (final alert in alerts) {
      final taskAlerts = map[alert.taskId];
      if (taskAlerts == null) continue;

      final index = taskAlerts.indexWhere((e) => e.id == alert.id);
      if (index == -1) continue;
      taskAlerts[index] = alert;
    }

    await setTaskAlertsMap(map);
  }

  static Future<void> removeTaskAlerts(String taskId) async {
    final map = getTaskAlertsMap()..remove(taskId);
    await setTaskAlertsMap(map);
  }

  static Future<void> removeTaskAlert(String taskId, int alarmId) async {
    final map = getTaskAlertsMap();
    final alerts = map[taskId];

    if (alerts == null) return;

    alerts.removeWhere((e) => e.id == alarmId);

    if (alerts.isEmpty) {
      map.remove(taskId);
    }
    await setTaskAlertsMap(map);
  }

  // ---------------------------------------------------------------------------
  // Mute
  // ---------------------------------------------------------------------------

  /// Returns the muted-until time, or null if not muted / already expired.
  static DateTime? get mutedUntil {
    final s = _prefs.getString(_mutedUntilKey);
    if (s == null) return null;
    try {
      final dt = DateTime.parse(s);
      return dt.isAfter(DateTime.now()) ? dt : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setMutedUntil(DateTime until) async {
    await _prefs.setString(_mutedUntilKey, until.toIso8601String());
  }

  static Future<void> clearMutedUntil() async {
    await _prefs.remove(_mutedUntilKey);
  }

  ///////////////////////////////////////////////////////////////////////////////
  /// Settings
  ///////////////////////////////////////////////////////////////////////////////
  static Future<void> setSettings(Settings settings) async {
    await _prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  static Settings getSettings() {
    final raw = _prefs.getString(_settingsKey);
    if (raw == null) return Settings();
    try {
      return Settings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return Settings();
    }
  }

  ////////////////////////////////////////////////////////////////////////////////
  /// Note backups
  ////////////////////////////////////////////////////////////////////////////////
  static const int _maxNoteBackups = 50;

  static List<NoteHistoryEntry> getNoteBackups(String noteId) {
    final raw = _prefs.getString(_noteBackupKey);
    if (raw == null) return [];
    try {
      return ((jsonDecode(raw) as Map<String, dynamic>)[noteId] as List?)
              ?.cast<Map<String, dynamic>>()
              .reversed
              .map(NoteHistoryEntry.fromJson)
              .toList() ??
          [];
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveNoteBackup(String noteId, String text) async {
    final raw = _prefs.getString(_noteBackupKey);
    final Map<String, dynamic> map = raw == null
        ? {}
        : jsonDecode(raw) as Map<String, dynamic>;
    final history = (map[noteId] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final entry = NoteHistoryEntry(
      id: history.length,
      text: text,
      createdAt: DateTime.now(),
    );
    final updated = [...history, entry.toJson()];
    map[noteId] = updated.length > _maxNoteBackups
        ? updated.sublist(updated.length - _maxNoteBackups)
        : updated;
    await _prefs.setString(_noteBackupKey, jsonEncode(map));
  }

  ////////////////////////////////////////////////////////////////////////////////
  /// Alert template
  ////////////////////////////////////////////////////////////////////////////////
  static Future<void> setAlertTemplate(List<Alert> alerts) async {
    await _prefs.setString(
      _alertTemplateKey,
      jsonEncode(alerts.map((a) => a.toJson()).toList()),
    );
  }

  static List<Alert> getAlertTemplate() {
    final raw = _prefs.getString(_alertTemplateKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(Alert.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }
}
