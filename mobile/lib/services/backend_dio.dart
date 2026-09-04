import 'package:dio/dio.dart';

export 'backend_dio_stub.dart'
  if (dart.library.io) 'backend_dio_native.dart'
  if (dart.library.html) 'backend_dio_web.dart';

BaseOptions backendDioOptions(Duration timeout) => BaseOptions(
  connectTimeout: timeout,
  receiveTimeout: timeout,
  sendTimeout: timeout,
  responseType: ResponseType.plain,
  validateStatus: (_) => true,
);