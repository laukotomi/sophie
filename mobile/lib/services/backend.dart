import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:sophie/events/app_logout_event.dart';
import 'package:sophie/models/dashboard_data.dart';
import 'package:sophie/services/app_events.dart';
import 'package:sophie/services/backend_note.dart';
import 'package:sophie/services/backend_note_file.dart';
import 'package:sophie/services/backend_task.dart';
import 'package:sophie/services/backend_dio.dart';

class NotFoundException implements Exception {
  const NotFoundException();
}

class UnauthorizedException implements Exception {
  const UnauthorizedException();
}

class BackendClient {
  final Duration _timeout;

  final String baseUrl;
  String? _csrfToken;
  final Dio _dio;

  BackendClient._({
    required this.baseUrl,
    this._csrfToken,
    this._timeout = const Duration(seconds: 10),
    required this._dio,
  }) {
    if (_csrfToken != null) {
      _dio.options.headers['X-CSRF-Token'] = _csrfToken!;
    }
  }

  static Future<BackendClient> create({
    required String baseUrl,
    String? csrfToken,
    Duration timeout = const Duration(seconds: 10),
  }) async => BackendClient._(
    baseUrl: baseUrl,
    csrfToken: csrfToken,
    timeout: timeout,
    dio: await createBackendDio(backendDioOptions(timeout)),
  );

  Future<void> _checkUnauthorized(int statusCode) async {
    if (statusCode == 401) {
      await AppEventBus.instance.emit(AppLogoutEvent());
      throw const UnauthorizedException();
    }
  }

  BackendTask get task => BackendTask(
    baseUrl: baseUrl,
    checkUnauthorized: _checkUnauthorized,
    timeout: _timeout,
    dio: _dio,
  );

  BackendNote get note => BackendNote(
    baseUrl: baseUrl,
    checkUnauthorized: _checkUnauthorized,
    timeout: _timeout,
    dio: _dio,
  );

  BackendNoteFile get noteFile => BackendNoteFile(
    baseUrl: baseUrl,
    checkUnauthorized: _checkUnauthorized,
    timeout: _timeout,
    dio: _dio,
  );

  Future<void> logout() async {
    try {
      await _dio.delete('$baseUrl/api/token');
    } catch (_) {
      // Best-effort: local logout proceeds regardless of network/server errors.
    }
  }

  Future<String> login(String email, String password) async {
    final response = await _dio.post(
      '$baseUrl/api/token',
      data: jsonEncode({'email': email, 'password': password}),
      options: Options(contentType: Headers.jsonContentType),
    );

    await _checkUnauthorized(response.statusCode!);
    if (response.statusCode != 200) {
      throw Exception('Login failed: ${response.statusCode}');
    }

    await acquireCsrfToken();
    return _csrfToken!;
  }

  String get csrfToken => _csrfToken!;

  Future<String> acquireCsrfToken() async {
    final response = await _dio.get('$baseUrl/api/token/csrf');
    await _checkUnauthorized(response.statusCode!);
    if (response.statusCode != 200) {
      throw Exception('Failed to acquire CSRF token: ${response.statusCode}');
    }
    final json = jsonDecode(response.data as String) as Map<String, dynamic>;
    _csrfToken = json['csrfToken'] as String;
    _dio.options.headers['X-CSRF-Token'] = _csrfToken!;
    return _csrfToken!;
  }

  Future<DashboardData> getDashboardData() async {
    final response = await _dio.get('$baseUrl/api/dashboard');

    await _checkUnauthorized(response.statusCode!);
    if (response.statusCode != 200) {
      throw Exception('Failed to load dashboard data: ${response.statusCode}');
    }

    return DashboardData.fromJson(
      jsonDecode(response.data as String) as Map<String, dynamic>,
    );
  }
}
