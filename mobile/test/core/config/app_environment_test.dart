import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salao_da_lu_mobile/core/config/app_environment.dart';

String resolve(String value, {bool release = false, bool web = false}) {
  return AppEnvironment.resolveApiBaseUrl(
    configured: value,
    isRelease: release,
    isWeb: web,
    platform: TargetPlatform.android,
  );
}

void main() {
  test('development keeps existing emulator and web defaults', () {
    expect(resolve(''), 'http://10.0.2.2:3100/api');
    expect(resolve('', web: true), 'http://localhost:3100/api');
    expect(resolve('http://localhost:3100/api/'), 'http://localhost:3100/api');
  });

  test('release uses only the configured HTTPS API and normalizes slashes', () {
    expect(
      resolve(' https://agenda.example.test/v1/api/ ', release: true),
      'https://agenda.example.test/v1/api',
    );
  });

  for (final invalid in [
    '',
    '   ',
    'example.test/api',
    'https:/api',
    'http://agenda.example.test/api',
    'https://localhost/api',
    'https://localhost./api',
    'https://127.0.0.1/api',
    'https://10.0.2.2/api',
    'https://[::1]/api',
    'https://0.0.0.0/api',
    'https://agenda.example.test/',
    'https://user@agenda.example.test/api',
    'https://agenda.example.test/a pi/api',
    'https://agenda.example.test/api?query=1',
    'https://agenda.example.test/api#fragment',
  ]) {
    test('release rejects `$invalid` instead of using a fallback', () {
      expect(() => resolve(invalid, release: true), throwsStateError);
    });
  }
}
