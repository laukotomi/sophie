import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class _SecureCookieStorage extends Storage {
  static const _keyPrefix = 'sophie_cookie_';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<void> delete(String key) => _storage.delete(key: '$_keyPrefix$key');

  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final key in keys) {
      await delete(key);
    }
  }

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) => _storage.read(key: '$_keyPrefix$key');

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: '$_keyPrefix$key', value: value);
}

Future<Dio> createBackendDio(BaseOptions options) async {
  final cookieJar = PersistCookieJar(storage: _SecureCookieStorage());
  await cookieJar.forceInit();
  return Dio(options)..interceptors.add(CookieManager(cookieJar));
}