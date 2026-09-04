import 'package:dio/dio.dart';

Future<Dio> createBackendDio(BaseOptions options) async => Dio(options);