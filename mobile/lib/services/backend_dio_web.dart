import 'package:dio/dio.dart';
import 'package:dio_web_adapter/dio_web_adapter.dart';

Future<Dio> createBackendDio(BaseOptions options) async {
  final dio = Dio(options);
  dio.httpClientAdapter = BrowserHttpClientAdapter()..withCredentials = true;
  return dio;
}
