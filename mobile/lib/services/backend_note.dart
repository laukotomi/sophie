import 'package:dio/dio.dart';
import 'package:sophie/events/note_saved_event.dart';
import 'package:sophie/models/note_collaborator.dart';
import 'dart:convert';

import 'package:sophie/models/note_history_entry.dart';
import 'package:sophie/models/note_lock_result.dart';
import 'package:sophie/services/backend.dart';

class NoteLockedException implements Exception {
  const NoteLockedException();
}

class BackendNote {
  final Duration timeout;
  final String baseUrl;
  final Future<void> Function(int statusCode) checkUnauthorized;
  final Dio dio;

  BackendNote({
    required this.baseUrl,
    required this.checkUnauthorized,
    required this.timeout,
    required this.dio,
  });

  Future<MultipartFile> _buildMultipartFile(
    String path,
    String filename,
  ) async {
    // On web, file_picker may return a data URL in `path`.
    if (path.startsWith('data:')) {
      final commaIndex = path.indexOf(',');
      if (commaIndex == -1) {
        throw Exception('Invalid data URL for file upload: missing payload.');
      }

      final metadata = path.substring(0, commaIndex);
      final payload = path.substring(commaIndex + 1);

      if (!metadata.contains(';base64')) {
        throw Exception(
          'Unsupported data URL for file upload: expected base64 payload.',
        );
      }

      final bytes = base64Decode(Uri.decodeComponent(payload));
      return MultipartFile.fromBytes(bytes, filename: filename);
    }

    return MultipartFile.fromFile(path, filename: filename);
  }

  Future<FormData> _buildNoteRequest({
    required String method,
    required String noteId,
    required String text,
    required List<({String userId, CollaboratorRight right})> collaborators,
    required int? fixedPosition,
    required String? color,
    required bool dontFold,
    required bool todoList,
    required List<({String id, String path, String name})> files,
    required DateTime timestamp,
  }) async {
    final request = FormData.fromMap({
      'text': text,
      'timestamp': timestamp.toUtc().toIso8601String(),
      'noteId': noteId,
      'dontFold': dontFold.toString(),
      'todoList': todoList.toString(),
    });

    if (collaborators.isNotEmpty) {
      request.fields.add(MapEntry('collaborators', jsonEncode(
        collaborators
            .map((c) => {'userId': c.userId, 'right': c.right.toJson()})
            .toList(),
          )));
    }
    if (fixedPosition != null) {
      request.fields.add(MapEntry('fixedPosition', fixedPosition.toString()));
    }
    if (color != null) {
      request.fields.add(MapEntry('color', color));
    }

    for (final file in files) {
      request.fields.add(MapEntry('fileIds', file.id));
      request.files.add(MapEntry(
        'files',
        await _buildMultipartFile(file.path, file.name),
      ));
    }
    return request;
  }

  /// Creates a new note when [noteId] is null, or updates an existing one.
  Future<void> saveNote(NoteSavedEvent event) async {
    final request = await _buildNoteRequest(
      method: event.isNew ? 'POST' : 'PUT',
      noteId: event.noteId,
      text: event.text,
      collaborators: event.collaborators,
      fixedPosition: event.fixedPosition,
      color: event.color,
      dontFold: event.dontFold,
      todoList: event.todoList,
      files: event.newFiles,
      timestamp: event.createdAt,
    );

    final response = await dio.request(
      '$baseUrl/api/notes',
      data: request,
      options: Options(method: event.isNew ? 'POST' : 'PUT'),
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 403) throw UnauthorizedException();
    if (response.statusCode == 404) throw NotFoundException();
    if (response.statusCode != (event.isNew ? 201 : 204)) {
      throw Exception('Failed to save note: ${response.statusCode}');
    }
  }

  /// Acquires the edit lock for [noteId].
  /// Returns the latest note text on success.
  /// Throws [NoteLockedException] if another user holds the lock.
  Future<NoteLockResult> acquireNoteLock(String noteId) async {
    final response = await dio.post(
      '$baseUrl/api/notes/edit',
      data: jsonEncode({'noteId': noteId}),
      options: Options(contentType: Headers.jsonContentType),
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 423) throw NoteLockedException();
    if (response.statusCode == 403) throw UnauthorizedException();
    if (response.statusCode == 404) throw NotFoundException();
    if (response.statusCode != 200) {
      throw Exception('Failed to acquire note lock: ${response.statusCode}');
    }
    final json = jsonDecode(response.data as String) as Map<String, dynamic>;
    return NoteLockResult.fromJson(json);
  }

  Future<void> releaseNoteLock(String noteId) async {
    await dio.delete(
      '$baseUrl/api/notes/edit',
      data: jsonEncode({'noteId': noteId}),
      options: Options(contentType: Headers.jsonContentType),
    );
    // Fire-and-forget: ignore errors — lock will expire on its own.
  }

  Future<void> refreshNoteLock(String noteId) async {
    final response = await dio.patch(
      '$baseUrl/api/notes/edit',
      data: jsonEncode({'noteId': noteId}),
      options: Options(contentType: Headers.jsonContentType),
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 409) throw Exception('Lock not held');
    if (response.statusCode != 204) {
      throw Exception('Failed to refresh note lock: ${response.statusCode}');
    }
  }

  Future<void> deleteNote(String noteId) async {
    final response = await dio.delete(
      '$baseUrl/api/notes',
      data: jsonEncode({'noteId': noteId}),
      options: Options(contentType: Headers.jsonContentType),
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 403) throw UnauthorizedException();
    if (response.statusCode == 404) throw NotFoundException();
    if (response.statusCode != 204) {
      throw Exception('Failed to delete note: ${response.statusCode}');
    }
  }

  Future<List<NoteHistoryEntry>> getNoteHistory(String noteId) async {
    final response = await dio.get(
      '$baseUrl/api/notes/history',
      queryParameters: {'noteId': noteId},
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 403) throw UnauthorizedException();
    if (response.statusCode == 404) throw NotFoundException();
    if (response.statusCode != 200) {
      throw Exception('Failed to load note history: ${response.statusCode}');
    }

    final list = jsonDecode(response.data as String) as List<dynamic>;
    return list
        .map((e) => NoteHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
