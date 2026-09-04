import 'package:dio/dio.dart';

class BackendNoteFile {
  final Duration timeout;
  final String baseUrl;
  final Future<void> Function(int statusCode) checkUnauthorized;
  final Dio dio;

  BackendNoteFile({
    required this.baseUrl,
    required this.checkUnauthorized,
    required this.timeout,
    required this.dio,
  });

  String downloadUrl(String fileId) =>
      '$baseUrl/api/files?id=${Uri.encodeQueryComponent(fileId)}';

  Future<void> downloadFileTo(String fileId, String destPath) async {
    final streamed = await dio.download(
      '$baseUrl/api/files',
      destPath,
      queryParameters: {'id': fileId},
    );

    await checkUnauthorized(streamed.statusCode!);
    if (streamed.statusCode == 403) throw Exception('Forbidden');
    if (streamed.statusCode == 404) throw Exception('File not found');
    if (streamed.statusCode != 200) {
      throw Exception('Failed to download file: ${streamed.statusCode}');
    }
  }

  Future<void> deleteFile(String fileId) async {
    final response = await dio.delete(
      '$baseUrl/api/files',
      queryParameters: {'id': fileId},
    );

    await checkUnauthorized(response.statusCode!);
    if (response.statusCode == 403) throw Exception('Forbidden');
    if (response.statusCode == 404) throw Exception('File not found');
    if (response.statusCode != 204) {
      throw Exception('Failed to delete file: ${response.statusCode}');
    }
  }
}
