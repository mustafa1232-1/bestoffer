import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:maslaki/core/network/auth_session_token_cache.dart';
import 'package:maslaki/core/network/request_signing.dart';
import 'package:maslaki/core/network/secure_networking_config.dart';
import 'package:maslaki/core/platform/app_flavor.dart';
import 'package:maslaki/core/platform/ios_store_policy.dart';
import 'package:maslaki/core/storage/secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../utils/parsers.dart';
import 'secure_http_adapter_stub.dart'
    if (dart.library.io) 'secure_http_adapter_io.dart';
import 'phone_verification_prompt.dart';
import 'session_invalidation.dart';

class DioClient {
  DioClient(this.store)
    : dio = Dio(
        BaseOptions(
          baseUrl: Api.baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          responseType: ResponseType.json,
          headers: {'Accept': 'application/json; charset=utf-8'},
        ),
      ) {
    configureSecureHttpAdapter(dio, SecureNetworkingConfig.current());
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final skipAuth = options.extra['skipAuth'] == true;
            final sessionGateExempt =
                skipAuth || isSessionInvalidationExemptRequest(options);
            if (!skipAuth &&
                PhoneVerificationPromptCoordinator.instance.active &&
                !isPhoneVerificationGateExemptRequest(options)) {
              return handler.reject(_phoneVerificationRequiredError(options));
            }
            var token = skipAuth ? null : await _readUsableAccessToken();
            if (!skipAuth &&
                options.extra['requiresAuth'] == true &&
                (token == null || token.isEmpty)) {
              return handler.reject(_missingRequiredSessionError(options));
            }
            if (!skipAuth) {
              if (token != null && token.isNotEmpty) {
                if (_sessionInvalidated && token == _rejectedAccessToken) {
                  if (_terminalSessionBlocked && !sessionGateExempt) {
                    return handler.reject(_rejectedSessionError(options));
                  }
                  if (!sessionGateExempt && !_canRetryRejectedToken()) {
                    return handler.reject(_rejectedSessionError(options));
                  }
                  if (!sessionGateExempt) {
                    try {
                      final recovered = await _refreshAccessToken(
                        token,
                        allowExpired: true,
                      );
                      if (recovered != null &&
                          recovered.isNotEmpty &&
                          recovered != token) {
                        token = recovered;
                        _clearRejectedSessionGate();
                      } else {
                        _deferRejectedTokenRetry();
                        return handler.reject(_rejectedSessionError(options));
                      }
                    } on DioException {
                      _deferRejectedTokenRetry();
                      return handler.reject(_rejectedSessionError(options));
                    }
                  }
                } else if (_rejectedAccessToken != null &&
                    token != _rejectedAccessToken) {
                  // Login/refresh produced a genuinely new token.
                  _clearRejectedSessionGate();
                }
              } else if (_sessionInvalidated && !sessionGateExempt) {
                return handler.reject(_rejectedSessionError(options));
              }
            }
            if (!skipAuth && token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
            final deviceId = await _ensureDeviceId(store);
            options.headers['X-Device-Id'] = deviceId;
            options.headers['X-Client-Platform'] =
                store.flavor.clientPlatformTag;
            options.headers['X-App-Flavor'] = store.flavor.key;
            if (!skipAuth &&
                token != null &&
                token.isNotEmpty &&
                options.extra['skipSigning'] != true) {
              await _attachRequestSignature(options, token);
            }
            return handler.next(options);
          } catch (error) {
            return handler.reject(
              error is DioException
                  ? error
                  : DioException(
                      requestOptions: options,
                      error: error,
                      type: DioExceptionType.unknown,
                    ),
            );
          }
        },
        onResponse: (response, handler) {
          response.data = _normalizePayload(response.data);
          response.data = applyIosStoreResponsePolicy(
            method: response.requestOptions.method,
            path: response.requestOptions.path,
            data: response.data,
          );
          return handler.next(response);
        },
        onError: (error, handler) async {
          if (shouldPromptForPhoneVerification(error)) {
            PhoneVerificationPromptCoordinator.instance.request();
          }
          try {
            final refreshed = await _tryResolveUnauthorizedWithRefresh(error);
            if (refreshed != null) {
              return handler.resolve(refreshed);
            }
          } on DioException catch (refreshError) {
            return handler.next(refreshError);
          }

          await _gateUnresolvedSessionFailure(error);

          if (!_isRetryableConnectionError(error)) {
            return handler.next(error);
          }

          final request = error.requestOptions;
          if (request.extra['skipBaseUrlFallback'] == true) {
            return handler.next(error);
          }
          final fallbackUrls = Api.fallbackBaseUrls;
          if (fallbackUrls.length <= 1) {
            return handler.next(error);
          }

          final tried = _readTriedBaseUrls(request);
          for (final url in fallbackUrls) {
            if (tried.contains(url)) continue;

            try {
              final retryOptions = request.copyWith(
                baseUrl: url,
                extra: {
                  ...request.extra,
                  '_triedBaseUrls': [...tried, url],
                },
              );

              final response = await dio.fetch<dynamic>(retryOptions);
              dio.options.baseUrl = url;
              response.data = _normalizePayload(response.data);
              return handler.resolve(response);
            } on DioException catch (retryError) {
              if (!_isRetryableConnectionError(retryError)) {
                return handler.next(retryError);
              }
            }
          }

          return handler.next(error);
        },
      ),
    );
  }

  final Dio dio;
  final SecureStore store;

  static const _deviceIdKey = 'device_id';

  RequestSigningMaterial? _cachedSigningMaterial;
  Future<RequestSigningMaterial?>? _signingRefreshFuture;

  /// Guards a token that the server has definitively rejected. Session storage
  /// remains intact so device recovery and an explicit re-login stay possible;
  /// protected background pollers are held locally until a retry window opens.
  bool _sessionInvalidated = false;
  bool _terminalSessionBlocked = false;
  String? _rejectedAccessToken;
  DateTime? _rejectedTokenRetryAt;
  SessionRestoreResult? _latestSessionRestoreResult;

  static const _rejectedTokenRetryDelay = Duration(seconds: 30);

  /// Returns the result already produced while the interceptor tried to
  /// recover a rejected request. Consuming it prevents the bootstrap layer
  /// from sending the same refresh/recovery sequence a second time.
  SessionRestoreResult? takeLatestSessionRestoreResult() {
    final result = _latestSessionRestoreResult;
    _latestSessionRestoreResult = null;
    return result;
  }

  Future<String?> recoverStoredSession() async {
    final result = await restoreStoredSession();
    return result.isRecovered ? result.token : null;
  }

  Future<SessionRestoreResult> restoreStoredSession() async {
    final refreshToken = await store.readRefreshToken();
    if (refreshToken != null && refreshToken.isNotEmpty) {
      try {
        final token = await _refreshAccessToken(null);
        if (token != null && token.isNotEmpty) {
          return SessionRestoreResult.recovered(token);
        }
      } on DioException catch (error) {
        return _restoreFailureResult(error);
      } catch (error) {
        return SessionRestoreResult.pending(message: '$error');
      }
      if (!await _hasDeviceRecoveryBundle()) {
        return const SessionRestoreResult.blocked(
          code: 'SESSION_RESTORE_FAILED',
        );
      }
    }
    if (!await _hasDeviceRecoveryBundle()) {
      return const SessionRestoreResult.noStoredSession();
    }
    return _recoverAccessTokenResult(null);
  }

  Future<String?> _readUsableAccessToken() async {
    final token = await _readCachedOrStoredAccessToken();
    if (token == null || token.isEmpty) {
      final refreshToken = await store.readRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        return _refreshAccessToken(null);
      }
      return _recoverAccessToken(null);
    }
    if (!_shouldRefreshAccessToken(token)) return token;
    try {
      final refreshed = await _refreshAccessToken(token, allowExpired: true);
      if (refreshed != null && refreshed.isNotEmpty) return refreshed;
      return _isAccessTokenExpired(token) ? null : token;
    } on DioException {
      if (_isAccessTokenExpired(token)) rethrow;
      return token;
    }
  }

  Future<String?> _readCachedOrStoredAccessToken() async {
    final cached = AuthSessionTokenCache.currentToken(flavor: store.flavor);
    if (cached != null && cached.isNotEmpty) return cached;
    return store.readToken();
  }

  bool _shouldRefreshAccessToken(String token) {
    try {
      final expiry = JwtDecoder.getExpirationDate(token);
      final remaining = expiry.difference(DateTime.now());
      return remaining <= const Duration(minutes: 5);
    } catch (_) {
      return false;
    }
  }

  bool _isAccessTokenExpired(String token) {
    try {
      return JwtDecoder.isExpired(token);
    } catch (_) {
      return false;
    }
  }

  Future<String?> _refreshAccessToken(
    String? currentAccessToken, {
    bool allowExpired = false,
  }) async {
    return SessionRecoveryCoordinator.instance.runRefreshOnce(
      key: await _sessionCoordinationKey(),
      task: () => _refreshAccessTokenOnce(
        currentAccessToken,
        allowExpired: allowExpired,
      ),
    );
  }

  Future<String?> _refreshAccessTokenOnce(
    String? currentAccessToken, {
    bool allowExpired = false,
  }) async {
    final refreshToken = await store.readRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return await _recoverAccessToken(currentAccessToken) ??
          (allowExpired ? null : currentAccessToken);
    }

    try {
      final deviceId = await _ensureDeviceId(store);
      final response = await dio.fetch<dynamic>(
        RequestOptions(
          path: '/api/auth/refresh',
          method: 'POST',
          baseUrl: dio.options.baseUrl,
          data: {'refreshToken': refreshToken},
          headers: {
            'Accept': 'application/json; charset=utf-8',
            if (currentAccessToken != null && currentAccessToken.isNotEmpty)
              'Authorization': 'Bearer $currentAccessToken',
            'X-Device-Id': deviceId,
            'X-Client-Platform': store.flavor.clientPlatformTag,
            'X-App-Flavor': store.flavor.key,
          },
          extra: const {
            'skipAuth': true,
            'skipSigning': true,
            'skipAuthRefresh': true,
            'skipBaseUrlFallback': true,
            'skipTerminalSessionInvalidation': true,
          },
        ),
      );
      final raw = response.data;
      if (raw is! Map) return null;
      final accessToken =
          '${raw['token'] ?? raw['accessToken'] ?? raw['access_token'] ?? ''}'
              .trim();
      final nextRefreshToken =
          '${raw['refreshToken'] ?? raw['refresh_token'] ?? ''}'.trim();
      final sessionId = '${raw['sessionId'] ?? raw['session_id'] ?? ''}'.trim();
      final deviceSessionId =
          '${raw['deviceSessionId'] ?? raw['device_session_id'] ?? ''}'.trim();
      final deviceRecoverySecret =
          '${raw['deviceRecoverySecret'] ?? raw['device_recovery_secret'] ?? ''}'
              .trim();
      if (accessToken.isEmpty) return null;
      await store.saveAuthTokens(
        accessToken: accessToken,
        refreshToken: nextRefreshToken.isEmpty
            ? refreshToken
            : nextRefreshToken,
        sessionId: sessionId.isEmpty ? null : sessionId,
        deviceSessionId: deviceSessionId.isEmpty ? null : deviceSessionId,
        deviceRecoverySecret: deviceRecoverySecret.isEmpty
            ? null
            : deviceRecoverySecret,
      );
      _latestSessionRestoreResult = null;
      return accessToken;
    } on DioException catch (error) {
      if (_isInvalidRefreshFailure(error)) {
        final currentRefreshToken = await store.readRefreshToken();
        final decision = SessionRecoveryCoordinator.instance.classify(
          error,
          expectedRefreshToken: refreshToken,
          currentRefreshToken: currentRefreshToken,
        );
        if (decision == SessionRecoveryDecision.staleFailure) {
          error.requestOptions.extra['skipTerminalSessionInvalidation'] = true;
          final storedAccessToken = await store.readToken();
          if (storedAccessToken != null &&
              storedAccessToken.isNotEmpty &&
              storedAccessToken != currentAccessToken) {
            return storedAccessToken;
          }
          return null;
        }
        return await _recoverAccessToken(currentAccessToken);
      }
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _recoverAccessToken(String? currentAccessToken) async {
    final result = await _recoverAccessTokenResult(currentAccessToken);
    if (result.isRecovered) {
      _latestSessionRestoreResult = null;
      return result.token;
    }
    _latestSessionRestoreResult = result;
    if (currentAccessToken != null &&
        currentAccessToken.isNotEmpty &&
        result.status != SessionRestoreStatus.pending) {
      // Both the refresh token and the device-recovery bundle were rejected.
      // Do not let background pollers restart the refresh/recover cycle before
      // AuthController has cleared the stale credentials and shown login.
      _sessionInvalidated = true;
      _terminalSessionBlocked = true;
      _rejectedAccessToken = currentAccessToken;
      _rejectedTokenRetryAt = null;
      // Notify the auth bootstrap once so it can clear the definitively stale
      // credentials and show login. Without this, local request blocking would
      // be correct but the user could remain on a loading screen.
      await SessionRecoveryCoordinator.instance.runRecovery(
        cleanup: () async {},
      );
    }
    if (result.status == SessionRestoreStatus.pending) {
      throw DioException(
        requestOptions: RequestOptions(path: '/api/auth/session/recover'),
        type: DioExceptionType.connectionError,
        error: result.message ?? result.code ?? 'SESSION_RECOVERY_PENDING',
      );
    }
    return null;
  }

  Future<SessionRestoreResult> _recoverAccessTokenResult(
    String? currentAccessToken,
  ) async {
    return SessionRecoveryCoordinator.instance.runSessionRestoreOnce(
      key: await _sessionCoordinationKey(),
      task: () => _recoverAccessTokenOnce(currentAccessToken),
    );
  }

  Future<String> _sessionCoordinationKey() async {
    final sessionId = await store.readSessionId();
    if (sessionId != null && sessionId.isNotEmpty) {
      return '${store.flavor.key}:session:$sessionId';
    }
    final deviceSessionId = await store.readDeviceSessionId();
    if (deviceSessionId != null && deviceSessionId.isNotEmpty) {
      return '${store.flavor.key}:device:$deviceSessionId';
    }
    return '${store.flavor.key}:anonymous';
  }

  Future<SessionRestoreResult> _recoverAccessTokenOnce(
    String? currentAccessToken,
  ) async {
    final deviceSessionId = await store.readDeviceSessionId();
    final recoverySecret = await store.readDeviceRecoverySecret();
    if (deviceSessionId == null ||
        deviceSessionId.isEmpty ||
        recoverySecret == null ||
        recoverySecret.isEmpty) {
      return const SessionRestoreResult.noStoredSession();
    }

    try {
      final deviceId = await _ensureDeviceId(store);
      final response = await dio.fetch<dynamic>(
        RequestOptions(
          path: '/api/auth/session/recover',
          method: 'POST',
          baseUrl: dio.options.baseUrl,
          data: {
            'deviceSessionId': deviceSessionId,
            'deviceRecoverySecret': recoverySecret,
            'deviceId': deviceId,
            'appFlavor': store.flavor.key,
          },
          headers: {
            'Accept': 'application/json; charset=utf-8',
            if (currentAccessToken != null && currentAccessToken.isNotEmpty)
              'Authorization': 'Bearer $currentAccessToken',
            'X-Device-Id': deviceId,
            'X-Client-Platform': store.flavor.clientPlatformTag,
            'X-App-Flavor': store.flavor.key,
          },
          extra: const {
            'skipAuth': true,
            'skipSigning': true,
            'skipAuthRefresh': true,
            'skipBaseUrlFallback': true,
            'skipTerminalSessionInvalidation': true,
          },
        ),
      );
      final raw = response.data;
      if (raw is! Map) {
        return const SessionRestoreResult.blocked(
          code: 'INVALID_RECOVERY_RESPONSE',
        );
      }
      final accessToken =
          '${raw['token'] ?? raw['accessToken'] ?? raw['access_token'] ?? ''}'
              .trim();
      final refreshToken =
          '${raw['refreshToken'] ?? raw['refresh_token'] ?? ''}'.trim();
      final sessionId = '${raw['sessionId'] ?? raw['session_id'] ?? ''}'.trim();
      final nextDeviceSessionId =
          '${raw['deviceSessionId'] ?? raw['device_session_id'] ?? ''}'.trim();
      final nextRecoverySecret =
          '${raw['deviceRecoverySecret'] ?? raw['device_recovery_secret'] ?? ''}'
              .trim();
      if (accessToken.isEmpty) {
        return const SessionRestoreResult.blocked(
          code: 'INVALID_RECOVERY_RESPONSE',
        );
      }
      await store.saveAuthTokens(
        accessToken: accessToken,
        refreshToken: refreshToken.isEmpty ? null : refreshToken,
        sessionId: sessionId.isEmpty ? null : sessionId,
        deviceSessionId: nextDeviceSessionId.isEmpty
            ? null
            : nextDeviceSessionId,
        deviceRecoverySecret: nextRecoverySecret.isEmpty
            ? null
            : nextRecoverySecret,
      );
      _clearRejectedSessionGate();
      return SessionRestoreResult.recovered(accessToken);
    } on DioException catch (error) {
      return _restoreFailureResult(error);
    } catch (_) {
      return const SessionRestoreResult.pending(
        code: 'SESSION_RECOVERY_FAILED',
      );
    }
  }

  Future<bool> _hasDeviceRecoveryBundle() async {
    final deviceSessionId = await store.readDeviceSessionId();
    final recoverySecret = await store.readDeviceRecoverySecret();
    return deviceSessionId != null &&
        deviceSessionId.isNotEmpty &&
        recoverySecret != null &&
        recoverySecret.isNotEmpty;
  }

  SessionRestoreResult _restoreFailureResult(DioException error) {
    final status = error.response?.statusCode ?? 0;
    final code = _extractAuthCode(error.response?.data);
    final message = _extractAuthMessage(error.response?.data) ?? '$error';
    if (_isRetryableConnectionError(error) || status == 0 || status >= 500) {
      return SessionRestoreResult.pending(code: code, message: message);
    }
    switch (code) {
      case 'DEVICE_REVERIFICATION_REQUIRED':
      case 'DEVICE_BINDING_MISMATCH':
        return SessionRestoreResult.reVerificationRequired(
          code: code,
          message: message,
        );
      case 'ACCOUNT_DISABLED':
        return SessionRestoreResult.accountDisabled(
          code: code,
          message: message,
        );
      case 'APP_SURFACE_MISMATCH':
        return SessionRestoreResult.surfaceMismatch(
          code: code,
          message: message,
        );
      default:
        return SessionRestoreResult.blocked(code: code, message: message);
    }
  }

  Future<Response<dynamic>?> _tryResolveUnauthorizedWithRefresh(
    DioException error,
  ) async {
    final request = error.requestOptions;
    if (error.response?.statusCode != 401) return null;
    if (request.extra['skipAuth'] == true ||
        request.extra['skipAuthRefresh'] == true ||
        request.extra['_authRefreshRetried'] == true) {
      return null;
    }

    final responseCode = _extractAuthCode(error.response?.data);
    if (!isSessionAuthFailureCode(responseCode)) {
      return null;
    }

    final currentToken = await _readCachedOrStoredAccessToken();

    final requestToken = _readBearerHeader(request.headers['Authorization']);
    final nextToken =
        requestToken != null &&
            currentToken != null &&
            currentToken.isNotEmpty &&
            requestToken != currentToken
        ? currentToken
        : await _refreshAccessToken(currentToken);
    if (nextToken == null || nextToken.isEmpty || nextToken == requestToken) {
      return null;
    }

    final retryOptions = request.copyWith(
      headers: Map<String, dynamic>.from(request.headers),
      extra: {...request.extra, '_authRefreshRetried': true},
    );
    retryOptions.headers['Authorization'] = 'Bearer $nextToken';
    retryOptions.headers['X-Device-Id'] = await _ensureDeviceId(store);
    retryOptions.headers['X-Client-Platform'] = store.flavor.clientPlatformTag;
    retryOptions.headers['X-App-Flavor'] = store.flavor.key;
    for (final header in const [
      'X-Request-Key-Id',
      'X-Request-Timestamp',
      'X-Request-Nonce',
      'X-Request-Signature',
    ]) {
      retryOptions.headers.remove(header);
    }
    if (retryOptions.extra['skipSigning'] != true) {
      await _attachRequestSignature(retryOptions, nextToken);
    }

    try {
      final response = await dio.fetch<dynamic>(retryOptions);
      response.data = _normalizePayload(response.data);
      return response;
    } on DioException {
      return null;
    }
  }

  Future<void> _gateUnresolvedSessionFailure(DioException error) async {
    final request = error.requestOptions;
    if (error.response?.statusCode != 401 ||
        request.extra['skipTerminalSessionInvalidation'] == true ||
        isSessionInvalidationExemptRequest(request)) {
      return;
    }

    final code = _extractAuthCode(error.response?.data);
    if (!isSessionAuthFailureCode(code)) return;

    final rejectedToken = _readBearerHeader(request.headers['Authorization']);
    if (rejectedToken == null || rejectedToken.isEmpty) return;

    final currentToken = await _readCachedOrStoredAccessToken();
    if (currentToken != null &&
        currentToken.isNotEmpty &&
        currentToken != rejectedToken) {
      // A parallel refresh/login already replaced the failed request token.
      return;
    }

    final shouldNotify =
        !_sessionInvalidated || _rejectedAccessToken != rejectedToken;
    _sessionInvalidated = true;
    _rejectedAccessToken = rejectedToken;
    _deferRejectedTokenRetry();

    if (shouldNotify) {
      await SessionRecoveryCoordinator.instance.runRecovery(
        cleanup: () async {},
      );
    }
  }

  bool _canRetryRejectedToken() {
    final retryAt = _rejectedTokenRetryAt;
    return retryAt == null || !DateTime.now().isBefore(retryAt);
  }

  void _deferRejectedTokenRetry() {
    _rejectedTokenRetryAt = DateTime.now().add(_rejectedTokenRetryDelay);
  }

  void _clearRejectedSessionGate() {
    _sessionInvalidated = false;
    _terminalSessionBlocked = false;
    _rejectedAccessToken = null;
    _rejectedTokenRetryAt = null;
    SessionRecoveryCoordinator.instance.reset();
  }

  DioException _rejectedSessionError(RequestOptions options) {
    return DioException(
      requestOptions: options,
      response: Response<dynamic>(
        requestOptions: options,
        statusCode: 401,
        data: const {'message': 'SESSION_RECOVERY_REQUIRED'},
      ),
      type: DioExceptionType.badResponse,
    );
  }

  DioException _phoneVerificationRequiredError(RequestOptions options) {
    return DioException(
      requestOptions: options,
      response: Response<dynamic>(
        requestOptions: options,
        statusCode: 428,
        data: const {
          'message': 'PHONE_VERIFICATION_REQUIRED',
          'details': {'action': 'verify_phone'},
        },
      ),
      type: DioExceptionType.badResponse,
      error: 'PHONE_VERIFICATION_REQUIRED',
    );
  }

  DioException _missingRequiredSessionError(RequestOptions options) {
    return DioException(
      requestOptions: options,
      response: Response<dynamic>(
        requestOptions: options,
        statusCode: 401,
        data: const {'message': 'SIGN_IN_REQUIRED'},
      ),
      type: DioExceptionType.badResponse,
      error: 'SIGN_IN_REQUIRED',
    );
  }

  Future<void> _attachRequestSignature(
    RequestOptions options,
    String accessToken,
  ) async {
    if (!requiresRequestSigning(
      method: options.method,
      path: resolveRequestPath(options),
    )) {
      return;
    }

    final sessionBinding = _readSessionBinding(accessToken);
    if (sessionBinding == null) return;

    final material = await _ensureSigningMaterial(
      accessToken,
      sessionBinding: sessionBinding,
    );
    if (material == null) return;

    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final nonce = _generateNonce();
    final bodyHash = buildRequestBodyHash(options.data);
    final canonical = buildRequestSigningCanonical(
      method: options.method,
      path: resolveRequestPath(options),
      timestamp: timestamp,
      nonce: nonce,
      sessionId: sessionBinding.sessionId,
      deviceFingerprint: sessionBinding.deviceFingerprint,
      bodyHash: bodyHash,
    );
    final signature = buildRequestSignature(
      secret: material.secret,
      canonical: canonical,
    );

    options.headers['X-Request-Key-Id'] = material.keyId;
    options.headers['X-Request-Timestamp'] = timestamp;
    options.headers['X-Request-Nonce'] = nonce;
    options.headers['X-Request-Signature'] = signature;
  }

  Future<RequestSigningMaterial?> _ensureSigningMaterial(
    String accessToken, {
    required _RequestSessionBinding sessionBinding,
  }) async {
    final cached = await _readStoredSigningMaterial();
    if (cached != null && !cached.shouldRefreshSoon) {
      return cached;
    }
    if (_signingRefreshFuture != null) {
      return _signingRefreshFuture;
    }
    _signingRefreshFuture = _refreshSigningMaterial(
      accessToken,
      sessionBinding: sessionBinding,
    );
    try {
      return await _signingRefreshFuture;
    } finally {
      _signingRefreshFuture = null;
    }
  }

  Future<RequestSigningMaterial?> _refreshSigningMaterial(
    String accessToken, {
    required _RequestSessionBinding sessionBinding,
  }) async {
    try {
      final response = await dio.fetch<dynamic>(
        RequestOptions(
          path: '/api/security/signing-material',
          method: 'POST',
          baseUrl: dio.options.baseUrl,
          headers: {'Authorization': 'Bearer $accessToken'},
          extra: const {
            'skipAuth': true,
            'skipSigning': true,
            'skipBaseUrlFallback': true,
          },
        ),
      );
      final raw = response.data;
      if (raw is! Map) return null;
      final material = RequestSigningMaterial.fromResponse(
        Map<String, dynamic>.from(raw),
      );
      _cachedSigningMaterial = material;
      await _persistSigningMaterial(material);
      _cachedBindingKey = sessionBinding.bindingKey;
      return material;
    } on DioException catch (error) {
      final messageCode = _extractMessageCode(error.response?.data);
      if (error.response?.statusCode == 503 &&
          messageCode == 'REQUEST_SIGNING_DISABLED') {
        await _clearSigningMaterial();
        return null;
      }
      if (_isRetryableConnectionError(error) ||
          (error.response?.statusCode ?? 0) >= 500 ||
          isRecoverableSessionAuthCode(messageCode)) {
        return null;
      }
      rethrow;
    }
  }

  String? _cachedBindingKey;

  Future<RequestSigningMaterial?> _readStoredSigningMaterial() async {
    final token = await _readCachedOrStoredAccessToken();
    if (token == null || token.isEmpty) {
      await _clearSigningMaterial();
      return null;
    }
    final binding = _readSessionBinding(token);
    if (binding == null) {
      await _clearSigningMaterial();
      return null;
    }
    if (_cachedSigningMaterial != null &&
        _cachedBindingKey == binding.bindingKey &&
        !_cachedSigningMaterial!.isExpired) {
      return _cachedSigningMaterial;
    }

    final material = RequestSigningMaterial.fromStorageMap({
      requestSigningKeyIdStorageKey: await store.readString(
        requestSigningKeyIdStorageKey,
      ),
      requestSigningSecretStorageKey: await store.readString(
        requestSigningSecretStorageKey,
      ),
      requestSigningIssuedAtStorageKey: await store.readString(
        requestSigningIssuedAtStorageKey,
      ),
      requestSigningExpiresAtStorageKey: await store.readString(
        requestSigningExpiresAtStorageKey,
      ),
      requestSigningAlgorithmStorageKey: await store.readString(
        requestSigningAlgorithmStorageKey,
      ),
      requestSigningRefreshWindowStorageKey: await store.readString(
        requestSigningRefreshWindowStorageKey,
      ),
    });

    if (material == null || material.isExpired) {
      await _clearSigningMaterial();
      return null;
    }

    _cachedBindingKey = binding.bindingKey;
    _cachedSigningMaterial = material;
    return material;
  }

  Future<void> _persistSigningMaterial(RequestSigningMaterial material) async {
    for (final entry in material.toStorageMap().entries) {
      await store.writeString(entry.key, entry.value);
    }
  }

  Future<void> _clearSigningMaterial() async {
    _cachedSigningMaterial = null;
    _cachedBindingKey = null;
    for (final key in <String>[
      requestSigningKeyIdStorageKey,
      requestSigningSecretStorageKey,
      requestSigningIssuedAtStorageKey,
      requestSigningExpiresAtStorageKey,
      requestSigningAlgorithmStorageKey,
      requestSigningRefreshWindowStorageKey,
    ]) {
      await store.delete(key);
    }
  }

  _RequestSessionBinding? _readSessionBinding(String token) {
    try {
      final claims = JwtDecoder.decode(token);
      final sessionId = '${claims['sid'] ?? ''}'.trim();
      final deviceFingerprint = '${claims['dvh'] ?? ''}'.trim();
      if (sessionId.isEmpty || deviceFingerprint.isEmpty) {
        return null;
      }
      return _RequestSessionBinding(
        sessionId: sessionId,
        deviceFingerprint: deviceFingerprint,
      );
    } catch (_) {
      return null;
    }
  }

  String _generateNonce() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }
}

class _RequestSessionBinding {
  const _RequestSessionBinding({
    required this.sessionId,
    required this.deviceFingerprint,
  });

  final String sessionId;
  final String deviceFingerprint;

  String get bindingKey => '$sessionId:$deviceFingerprint';
}

final Expando<Future<String>> _deviceIdFutureByStore = Expando<Future<String>>(
  'deviceIdFuture',
);

Future<String> _ensureDeviceId(SecureStore store) {
  final existing = _deviceIdFutureByStore[store];
  if (existing != null) return existing;
  final future = _loadDeviceId(store)
      .catchError((Object error, StackTrace stackTrace) {
        _deviceIdFutureByStore[store] = null;
        Error.throwWithStackTrace(error, stackTrace);
      });
  _deviceIdFutureByStore[store] = future;
  return future;
}

Future<String> _loadDeviceId(SecureStore store) async {
  final key = store.storageKey(DioClient._deviceIdKey);
  final existing = await store
      .readString(DioClient._deviceIdKey)
      .timeout(const Duration(milliseconds: 800), onTimeout: () => null);
  if (existing != null && existing.trim().isNotEmpty) {
    return existing.trim();
  }
  try {
    final prefs = await SharedPreferences.getInstance().timeout(
      const Duration(milliseconds: 500),
    );
    final fallback = prefs.getString(key);
    if (fallback != null && fallback.trim().isNotEmpty) {
      final normalized = fallback.trim();
      unawaited(
        store
            .writeString(DioClient._deviceIdKey, normalized)
            .timeout(const Duration(milliseconds: 800))
            .catchError((_) {}),
      );
      return normalized;
    }
  } catch (_) {
    // SecureStore will get a fresh device id below; SharedPreferences is only
    // a best-effort fallback for platform migrations.
  }
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  final value = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  unawaited(
    store
        .writeString(DioClient._deviceIdKey, value)
        .timeout(const Duration(milliseconds: 800))
        .catchError((_) {}),
  );
  unawaited(_persistDeviceIdFallback(key, value));
  return value;
}

Future<void> _persistDeviceIdFallback(String key, String value) async {
  try {
    final prefs = await SharedPreferences.getInstance().timeout(
      const Duration(milliseconds: 500),
    );
    await prefs.setString(key, value);
  } catch (_) {
    // The in-memory SecureStore fallback still covers the current process.
  }
}

bool _isRetryableConnectionError(DioException error) {
  return error.type == DioExceptionType.connectionError ||
      error.type == DioExceptionType.connectionTimeout ||
      error.type == DioExceptionType.sendTimeout ||
      error.type == DioExceptionType.receiveTimeout;
}

bool shouldPromptForPhoneVerification(DioException error) {
  if (error.response?.statusCode != 428) return false;
  final data = error.response?.data;
  if (data is! Map) return false;
  final code = data['message'] ?? data['code'];
  return '$code'.trim().toUpperCase() == 'PHONE_VERIFICATION_REQUIRED';
}

bool _isInvalidRefreshFailure(DioException error) {
  final status = error.response?.statusCode;
  if (status != 400 && status != 401) return false;
  final data = error.response?.data;
  final rawMessage = data is Map ? (data['message'] ?? data['code']) : data;
  final message = '$rawMessage'.trim().toUpperCase();
  return isSessionAuthFailureCode(message);
}

String? _readBearerHeader(Object? value) {
  final raw = '$value'.trim();
  if (raw.isEmpty) return null;
  const prefix = 'Bearer ';
  if (!raw.toLowerCase().startsWith(prefix.toLowerCase())) return null;
  final token = raw.substring(prefix.length).trim();
  return token.isEmpty ? null : token;
}

String? _extractAuthCode(dynamic data) {
  if (data is Map) {
    final raw = data['message'] ?? data['code'];
    final normalized = '$raw'.trim().toUpperCase();
    return normalized.isEmpty ? null : normalized;
  }
  if (data is String) {
    final normalized = data.trim().toUpperCase();
    return normalized.isEmpty ? null : normalized;
  }
  return null;
}

String? _extractAuthMessage(dynamic data) {
  if (data is Map) {
    final raw = data['message'] ?? data['error'] ?? data['code'];
    final text = '$raw'.trim();
    return text.isEmpty ? null : text;
  }
  if (data is String) {
    final text = data.trim();
    return text.isEmpty ? null : text;
  }
  return null;
}

List<String> _readTriedBaseUrls(RequestOptions request) {
  final raw = request.extra['_triedBaseUrls'];
  if (raw is List) {
    return raw.map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();
  }

  final current = request.baseUrl.trim().isEmpty
      ? Api.baseUrl
      : request.baseUrl;
  return [current];
}

dynamic _normalizePayload(dynamic value) {
  if (value is String) {
    return normalizeText(value);
  }

  if (value is List) {
    return value.map(_normalizePayload).toList();
  }

  if (value is Map) {
    return value.map((k, v) => MapEntry(k, _normalizePayload(v)));
  }

  return value;
}

String _extractMessageCode(dynamic responseData) {
  if (responseData is Map) {
    return '${responseData['message'] ?? ''}'.trim().toUpperCase();
  }
  return '';
}
