import 'package:flutter/foundation.dart';

class AppEnvironment {
  AppEnvironment._();

  static const String localApiBaseUrl = 'http://localhost:3100/api';
  static const String androidEmulatorApiBaseUrl = 'http://10.0.2.2:3100/api';
  static const String configuredApiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl => resolveApiBaseUrl(
    configured: configuredApiBaseUrl,
    isRelease: kReleaseMode,
    isWeb: kIsWeb,
    platform: defaultTargetPlatform,
  );

  @visibleForTesting
  static String resolveApiBaseUrl({
    required String configured,
    required bool isRelease,
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    if (configured.trim().isNotEmpty || isRelease) {
      final value = configured.trim();
      final uri = Uri.tryParse(value);
      if (uri == null ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          !['http', 'https'].contains(uri.scheme) ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          RegExp(r'\s').hasMatch(value)) {
        throw StateError('Informe uma API_BASE_URL válida e sem credenciais.');
      }

      if (isRelease) {
        final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
        final isLocal =
            host == 'localhost' ||
            host.endsWith('.localhost') ||
            host.startsWith('127.') ||
            host == '::1' ||
            host == '0.0.0.0' ||
            host == '10.0.2.2';
        if (uri.scheme != 'https' ||
            isLocal ||
            !uri.path.replaceFirst(RegExp(r'/+$'), '').endsWith('/api')) {
          throw StateError(
            'API_BASE_URL de release precisa usar HTTPS, um servidor real e o caminho /api.',
          );
        }
      }

      return value.replaceFirst(RegExp(r'/+$'), '');
    }

    if (!isWeb && platform == TargetPlatform.android) {
      return androidEmulatorApiBaseUrl;
    }

    return localApiBaseUrl;
  }
}
