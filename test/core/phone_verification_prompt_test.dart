import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/network/auth_session_token_cache.dart';
import 'package:maslaki/core/network/dio_client.dart';
import 'package:maslaki/core/network/phone_verification_prompt.dart';
import 'package:maslaki/core/storage/secure_storage.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';

class _MemoryStore extends SecureStore {
  @override
  Future<String?> readToken() async => 'test-access-token';

  @override
  Future<String?> readString(String key) async =>
      key == 'device_id' ? 'test-device' : null;
}

class _UnverifiedAuthController extends AuthController {
  _UnverifiedAuthController(super.ref) {
    state = AuthState(
      token: 'test-access-token',
      user: UserModel.fromJson({
        'id': 123,
        'role': 'user',
        'phoneVerified': false,
        'phoneVerificationRequired': true,
      }),
    );
  }
}

class _VerificationAdapter implements HttpClientAdapter {
  _VerificationAdapter({this.legacyMe = false, this.rejectProof = false});

  final bool legacyMe;
  final bool rejectProof;
  final requests = <RequestOptions>[];
  bool verified = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    expect(options.headers['Authorization'], 'Bearer test-access-token');
    if (options.path == '/api/auth/phone-verification/complete') {
      expect(options.data, {'proof': 'test-proof'});
      if (rejectProof) return _json(400, {'message': 'OTP_PROOF_INVALID'});
      verified = true;
      return _json(200, {'verified': true});
    }
    if (options.path == '/api/users/me' || options.path == '/api/me') {
      if (legacyMe && options.path == '/api/users/me') {
        return _json(404, {'message': 'NOT_FOUND'});
      }
      return _json(200, {
        'user': {'id': 123, 'role': 'user', 'phoneVerified': verified},
      });
    }
    if (options.path == '/api/auth/phone-verification/status') {
      return _json(200, {
        'required': true,
        'verified': verified,
        'needsVerification': !verified,
        'version': 1,
      });
    }
    if (options.path == '/api/orders/my' && verified) {
      return _json(200, {'orders': []});
    }
    throw StateError('Unexpected HTTP request: ${options.path}');
  }

  ResponseBody _json(int status, Map<String, Object?> data) =>
      ResponseBody.fromString(
        jsonEncode(data),
        status,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() {
    PhoneVerificationPromptCoordinator.instance.clear();
    AuthSessionTokenCache.clearAll();
  });

  tearDown(() {
    PhoneVerificationPromptCoordinator.instance.clear();
    AuthSessionTokenCache.clearAll();
  });

  test('recognizes only the backend phone verification gate', () {
    final request = RequestOptions(path: '/api/orders/my');
    final required = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 428,
        data: {'message': 'PHONE_VERIFICATION_REQUIRED'},
      ),
    );
    final unrelated = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 428,
        data: {'message': 'OTHER_PRECONDITION'},
      ),
    );

    expect(shouldPromptForPhoneVerification(required), isTrue);
    expect(shouldPromptForPhoneVerification(unrelated), isFalse);
  });

  test('coordinator preserves a prompt until the UI consumes it', () {
    final coordinator = PhoneVerificationPromptCoordinator.instance;
    coordinator.clear();

    coordinator.request();

    expect(coordinator.takePending(), isTrue);
    expect(coordinator.takePending(), isFalse);
    expect(coordinator.active, isTrue);

    coordinator.clear();
    expect(coordinator.active, isFalse);
  });

  test('keeps verification and logout requests available while gated', () {
    expect(
      isPhoneVerificationGateExemptRequest(
        RequestOptions(path: '/api/auth/phone-verification/status'),
      ),
      isTrue,
    );
    expect(
      isPhoneVerificationGateExemptRequest(
        RequestOptions(path: '/api/auth/otp/request'),
      ),
      isTrue,
    );
    expect(
      isPhoneVerificationGateExemptRequest(
        RequestOptions(path: '/api/orders/my'),
      ),
      isFalse,
    );
  });

  for (final legacyMe in [false, true]) {
    test('completing verification refreshes the profile and unlocks requests '
        '(legacy profile: $legacyMe)', () async {
      final adapter = _VerificationAdapter(legacyMe: legacyMe);
      final client = DioClient(_MemoryStore());
      client.dio.httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          dioClientProvider.overrideWithValue(client),
          authControllerProvider.overrideWith(_UnverifiedAuthController.new),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(() => client.dio.close(force: true));
      final controller = container.read(authControllerProvider.notifier);
      final gate = PhoneVerificationPromptCoordinator.instance;
      gate.request();

      await expectLater(
        client.dio.get('/api/orders/my'),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            428,
          ),
        ),
      );
      expect(adapter.requests, isEmpty);

      expect(await controller.completePhoneVerification('test-proof'), isTrue);
      expect(
        container.read(authControllerProvider).user?.phoneVerified,
        isTrue,
      );
      expect(
        container.read(authControllerProvider).user?.phoneVerificationRequired,
        isFalse,
      );
      expect(gate.active, isFalse);
      expect(gate.takePending(), isFalse);
      expect(adapter.requests.map((r) => r.path), [
        '/api/auth/phone-verification/complete',
        '/api/users/me',
        if (legacyMe) '/api/me',
        '/api/auth/phone-verification/status',
      ]);
      expect((await client.dio.get('/api/orders/my')).statusCode, 200);
    });
  }

  test('rejected proof keeps the verification gate active', () async {
    final adapter = _VerificationAdapter(rejectProof: true);
    final client = DioClient(_MemoryStore());
    client.dio.httpClientAdapter = adapter;
    final container = ProviderContainer(
      overrides: [
        dioClientProvider.overrideWithValue(client),
        authControllerProvider.overrideWith(_UnverifiedAuthController.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() => client.dio.close(force: true));
    final gate = PhoneVerificationPromptCoordinator.instance;
    gate.request();

    expect(
      await container
          .read(authControllerProvider.notifier)
          .completePhoneVerification('test-proof'),
      isFalse,
    );
    expect(gate.active, isTrue);
    await expectLater(
      client.dio.get('/api/orders/my'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests.map((r) => r.path), [
      '/api/auth/phone-verification/complete',
    ]);
  });

  test('profile recovery exempts only exact GET routes', () {
    for (final path in [
      '/api/users/me',
      '/api/me',
      '/api/users/me?refresh=1',
    ]) {
      expect(
        isPhoneVerificationGateExemptRequest(RequestOptions(path: path)),
        isTrue,
      );
      expect(
        isPhoneVerificationGateExemptRequest(
          RequestOptions(path: path, method: 'PATCH'),
        ),
        isFalse,
      );
    }
    expect(
      isPhoneVerificationGateExemptRequest(
        RequestOptions(path: '/api/users/me/addresses'),
      ),
      isFalse,
    );
  });
}
