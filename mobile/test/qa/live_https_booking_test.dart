import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salao_da_lu_mobile/core/config/app_environment.dart';
import 'package:salao_da_lu_mobile/core/network/api_client.dart';
import 'package:salao_da_lu_mobile/core/result/result.dart';
import 'package:salao_da_lu_mobile/core/storage/app_storage_keys.dart';
import 'package:salao_da_lu_mobile/features/appointments/domain/entities/create_client_appointment_command.dart';
import 'package:salao_da_lu_mobile/features/appointments/infrastructure/datasources/appointments_remote_data_source.dart';
import 'package:salao_da_lu_mobile/features/auth/domain/entities/auth_session.dart';
import 'package:salao_da_lu_mobile/features/auth/infrastructure/datasources/auth_local_data_source.dart';
import 'package:salao_da_lu_mobile/features/auth/infrastructure/datasources/auth_remote_data_source.dart';
import 'package:salao_da_lu_mobile/features/auth/infrastructure/repositories/auth_repository_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

const qaCa = String.fromEnvironment('LU_QA_CA');
const qaEndpoint = 'https://127.0.0.1:3443/api';
const email = 'mobile-qa@example.invalid';
const password = 'SalonMobileQa-Only-429!';

class _DirectHttpOverrides extends HttpOverrides {}

void main() {
  test(
    'Flutter uses live TLS, two scoped sessions and two independent bookings',
    () => runLiveBookingSuite(useDevicePreferences: false),
    skip: qaCa.isEmpty ? 'Requires the isolated API test fixture.' : false,
  );
}

Future<void> runLiveBookingSuite({required bool useDevicePreferences}) async {
  // Never send test requests anywhere other than the runner/emulator loopback.
  expect(qaCa, isNotEmpty);
  expect(AppEnvironment.apiBaseUrl, qaEndpoint);
  if (!useDevicePreferences) {
    SharedPreferences.setMockInitialValues({});
  }
  final preferences = await SharedPreferences.getInstance();
  await preferences.clear();
  final factory = _DirectHttpOverrides();
  final rejectUnknown = factory.createHttpClient(
    SecurityContext(withTrustedRoots: false),
  )..connectionTimeout = const Duration(seconds: 10);
  try {
    await expectLater(
      rejectUnknown.getUrl(Uri.parse('$qaEndpoint/health/ready')),
      throwsA(isA<HandshakeException>()),
    );
  } finally {
    rejectUnknown.close(force: true);
  }
  debugPrint('PASS TLS rejects the fixture without its CA');

  final trust = SecurityContext(withTrustedRoots: false)
    ..setTrustedCertificatesBytes(base64Decode(qaCa));
  final dio = Dio(
    BaseOptions(
      baseUrl: AppEnvironment.apiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'Content-Type': 'application/json'},
    ),
  );
  // Test-only: trusts only this temporary CA; does not disable validation.
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () => factory.createHttpClient(trust),
  );
  addTearDown(() => dio.close(force: true));
  final api = ApiClient(dio, preferences);
  final remote = AppointmentsRemoteDataSource(api);
  final auth = AuthRepositoryImpl(
    remoteDataSource: AuthRemoteDataSource(api),
    localDataSource: AuthLocalDataSource(preferences),
  );

  Future<AuthSession> signIn(String company) async {
    final result = await auth.signIn(
      tenantSubdomain: 'qa-$company',
      email: email,
      password: password,
    );
    expect(result, isA<Success<AuthSession>>(), reason: 'fixture $company');
    final session = (result as Success<AuthSession>).value;
    expect(session.user.id, isNotEmpty);
    expect(session.user.tenantId, isNotEmpty);
    expect(session.user.name, 'Cliente $company');
    expect(preferences.getString(AppStorageKeys.userId), session.user.id);
    expect(preferences.getString(AppStorageKeys.tenantId), session.user.tenantId);
    return session;
  }

  Future<String> book(String company, AuthSession session) async {
    final token = session.accessToken;
    final services = await remote.getServiceOptions(token);
    expect(services.map((item) => item.name), ['Servico exclusivo $company']);
    final serviceId = services.single.id;
    final professionals = await remote.getAvailableProfessionals(
      accessToken: token,
      serviceId: serviceId,
    );
    expect(professionals, hasLength(1));
    final professionalId = professionals.single.id;
    final slots = await remote.getAvailableSlots(
      accessToken: token,
      serviceId: serviceId,
      professionalId: professionalId,
      date: DateTime.now().add(const Duration(days: 3)),
    );
    expect(slots, isNotEmpty);
    final item = await remote.bookAppointment(
      accessToken: token,
      command: CreateClientAppointmentCommand(
        serviceId: serviceId,
        professionalId: professionalId,
        scheduledAt: slots.first.startAt,
        notes: 'Synthetic QA booking $company',
      ),
    );
    expect(item.id, isNotEmpty);
    expect(item.serviceName, 'Servico exclusivo $company');
    expect(item.professionalName, 'Profissional $company');
    expect(item.totalAmount, 25);
    final appointments = await remote.getMyAppointments(token);
    expect(appointments.map((row) => row.id), [item.id]);
    return item.id;
  }

  final alfa = await signIn('alfa');
  final alfaBooking = await book('alfa', alfa);
  final badSignIn = await auth.signIn(
    tenantSubdomain: 'qa-beta',
    email: email,
    password: 'WrongSyntheticPassword429!',
  );
  expect(badSignIn, isA<FailureResult<AuthSession>>());
  expect(preferences.getString(AppStorageKeys.refreshToken), alfa.refreshToken,
      reason: 'an unsuccessful login must not renew a previous local session');

  final beta = await signIn('beta');
  expect(beta.user.tenantId, isNot(alfa.user.tenantId));
  expect(beta.user.id, isNot(alfa.user.id));
  expect(await remote.getMyAppointments(beta.accessToken), isEmpty);
  final betaBooking = await book('beta', beta);
  expect(betaBooking, isNot(alfaBooking));

  final alfaAgain = await signIn('alfa');
  expect(alfaAgain.user.id, alfa.user.id);
  final own = await remote.getMyAppointments(alfaAgain.accessToken);
  expect(own.map((booking) => booking.id), [alfaBooking]);
  expect(own.map((booking) => booking.id), isNot(contains(betaBooking)));

  await auth.signOut();
  expect(preferences.getString(AppStorageKeys.accessToken), isNull);
  expect(preferences.getString(AppStorageKeys.userId), isNull);
  debugPrint('PASS 2 separate logins, 2 persisted bookings, account switch and logout');
}
