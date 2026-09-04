import 'package:dio/dio.dart';
import 'package:sophie/events/task_saved_event.dart';
import 'package:sophie/services/backend.dart';
import 'dart:convert';

import 'package:sophie/utils/time_utils.dart';

class TaskAlreadyDoneException implements Exception {
  const TaskAlreadyDoneException();
}

class BackendTask {
  final Duration timeout;
  final String baseUrl;
  final Future<void> Function(int statusCode) checkUnauthorized;
  final Dio dio;

  BackendTask({
    required this.baseUrl,
    required this.checkUnauthorized,
    required this.timeout,
    required this.dio,
  });

  Future<void> setTaskDone(String taskId, DateTime? doneAt) async {
    final response = await dio.patch(
          '$baseUrl/api/tasks',
          data: jsonEncode({
            'taskId': taskId,
            'doneAt': doneAt?.toUtc().toIso8601String(),
          }),
          options: Options(contentType: Headers.jsonContentType),
        );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 404) {
      throw const NotFoundException();
    }
    if (response.statusCode == 409) {
      throw const TaskAlreadyDoneException();
    }
    if (response.statusCode != 204) {
      throw Exception('Failed to update task: ${response.statusCode}');
    }
  }

  Future<bool> isTaskDone(String taskId) async {
    final response = await dio.get(
      '$baseUrl/api/tasks/$taskId/status',
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode != 200) {
      throw Exception('Failed to get task status: ${response.statusCode}');
    }

    final json = jsonDecode(response.data as String) as Map<String, dynamic>;
    final done = json['done'];
    if (done is! bool) {
      throw const FormatException('Invalid task status response');
    }

    return done;
  }

  Future<void> deleteTask(String taskId) async {
    final response = await dio.delete(
      '$baseUrl/api/tasks',
      data: jsonEncode({'taskId': taskId}),
      options: Options(contentType: Headers.jsonContentType),
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode != 204) {
      throw Exception('Failed to delete task: ${response.statusCode}');
    }
  }

  Future<void> deleteTaskGroup(String taskId) async {
    final response = await dio.delete(
      '$baseUrl/api/tasks/group',
      data: jsonEncode({'taskId': taskId}),
      options: Options(contentType: Headers.jsonContentType),
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode != 204) {
      throw Exception('Failed to delete task group: ${response.statusCode}');
    }
  }

  /// Creates a new task when [taskId] is null, or updates an existing one.
  Future<void> saveTask(TaskSavedEvent event) async {
    final body = jsonEncode({
      'taskId': event.taskId,
      'text': event.text,
      if (event.rrule != null && event.rrule!.isNotEmpty) 'rrule': event.rrule,
      if (event.dueAt != null) 'dueAt': event.dueAt!.toIso8601String(),
      'color': event.color,
      if (event.collaboratorIds.isNotEmpty)
        'collaboratorIds': event.collaboratorIds,
      if (event.alerts.isNotEmpty)
        'alerts': event.alerts
            .map(
              (a) => a.isAbsolute
                  ? {
                      'type': 'absolute',
                      'alertType': a.type.toJson(),
                      'alertAt': a.alertAt!.toUtc().toIso8601String(),
                    }
                  : {
                      'type': 'relative',
                      'alertType': a.type.toJson(),
                      'timeBefore': TimeUtils.durationToTime(a.timeBefore!),
                    },
            )
            .toList(),
      if (event.recurringGroupId != null)
        'recurringGroupId': event.recurringGroupId,
      'manualRepeat': event.manualRepeat,
      'timestamp': event.createdAt.toUtc().toIso8601String(),
    });

    final response =
        await (event.isNew
          ? dio.post('$baseUrl/api/tasks', data: body, options: Options(contentType: Headers.jsonContentType))
          : dio.put('$baseUrl/api/tasks', data: body, options: Options(contentType: Headers.jsonContentType)));

    await checkUnauthorized(response.statusCode!);
    final expectedStatus = event.isNew ? 201 : 204;
    if (response.statusCode != expectedStatus) {
      throw Exception('Failed to save task: ${response.statusCode}');
    }
  }
}
