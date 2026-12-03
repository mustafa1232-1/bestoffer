import 'dart:async';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:jwt_decoder/jwt_decoder.dart';

import '../../../core/forms/backend_field_error_parser.dart'
    show ParsedBackendFieldErrors;
import '../../../core/files/local_image_file.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/phone_verification_prompt.dart';
import '../../../core/network/session_invalidation.dart';
import '../../../core/media/media_cache_service.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../core/settings/app_settings_controller.dart';
import '../../../core/platform/app_flavor.dart';
import '../data/auth_api.dart';
import '../data/auth_repo_impl.dart';
import '../domain/auth_repo.dart';
import '../domain/login_error_mapper.dart';
import '../models/user_model.dart';

final secureStoreProvider = Provider<SecureStore>((ref) {
  return SecureStore(flavor: ref.watch(appFlavorProvider));
});

final dioClientProvider = Provider<DioClient>(
  (ref) => DioClient(ref.read(secureStoreProvider)),
);

final authRepoProvider = Provider<AuthRepo>((ref) {
  final client = ref.read(dioClientProvider);
  return AuthRepoImpl(api: AuthApi(client.dio), store: client.store);
});

class AuthState {
  final bool loading;
  final UserModel? user;
  final String? token;
  final bool guestMode;
  final String? error;
  final ParsedBackendFieldErrors? validationError;
  final String? errorCode;
  final bool sessionRecoveryPending;
  final SessionRestoreStatus? sessionRestoreStatus;
  final String? pendingDeviceApprovalToken;
  final DateTime? pendingDeviceApprovalExpiresAt;

  const AuthState({
    this.loading = false,
    this.user,
    this.token,
    this.guestMode = false,
    this.error,
    this.validationError,
    this.errorCode,
    this.sessionRecoveryPending = false,
    this.sessionRestoreStatus,
    this.pendingDeviceApprovalToken,
    this.pendingDeviceApprovalExpiresAt,
  });

  bool get isAuthed => token != null && token!.isNotEmpty;
  bool get isGuest => guestMode && !isAuthed;
  bool get isSessionRecoveryInProgress =>
      loading ||
      sessionRecoveryPending ||
      sessionRestoreStatus == SessionRestoreStatus.pending;

  bool get isAdmin => _resolveRole() == 'admin';

  bool get isOwner => _resolveRole() == 'owner';

  bool get isCustomer {
    final role = _resolveRole();
    return role == 'user' || role == 'customer';
  }

  bool get isTaxiCaptain {
    final role = _resolveRole();
    if (role == 'delivery') return false;
    if (role == 'taxi_captain') return true;
    if (user?.isTaxiCaptain == true) return true;
    return _resolveTaxiCaptainClaim();
  }

  bool get isDelivery => _resolveRole() == 'delivery' && !isTaxiCaptain;

  bool get isAccountant => _resolveRole() == 'accountant';

  bool get isHr => _resolveRole() == 'hr';

  bool get isDeputyAdmin => _resolveRole() == 'deputy_admin';

  bool get isCompanyPortal => _resolveRole() == 'company_portal';

  bool get isServiceProvider => _resolveRole() == 'service_provider';

  bool get isMaslakiServicesOperator {
    return user?.isServicesOperator == true;
  }

  /// Employee accounts: a dedicated back-office role that lands on the
  /// permission-gated admin dashboard (seeing only what their job grants) and is
  /// fully separate from the customer surface.
  bool get isStaff => _resolveRole() == 'staff';

  bool get isBackoffice => isAdmin || isDeputyAdmin || isSuperAdmin;

  /// Anyone who lands on the admin dashboard shell (admins + employees).
  bool get isAdminDashboardUser => isBackoffice || isStaff;

  bool get isCompanyBackoffice =>
      isBackoffice || isAccountant || isHr || isCompanyPortal;

  bool get isSuperAdmin {
    if (user?.isSuperAdmin == true) return true;
    if (_resolveRole() == 'super_admin') return true;

    final currentToken = token;
    if (currentToken == null || currentToken.isEmpty) return false;
    try {
      final claims = JwtDecoder.decode(currentToken);
      return claims['sa'] == true;
    } catch (_) {
      return false;
    }
  }

  String _resolveRole() {
    final roleFromUser = user?.role.toLowerCase();
    if (roleFromUser != null && roleFromUser.isNotEmpty) return roleFromUser;

    final currentToken = token;
    if (currentToken == null || currentToken.isEmpty) return '';

    try {
      final claims = JwtDecoder.decode(currentToken);
      return '${claims['role'] ?? ''}'.toLowerCase();
    } catch (_) {
      return '';
    }
  }

  bool _resolveTaxiCaptainClaim() {
    final currentToken = token;
    if (currentToken == null || currentToken.isEmpty) return false;
    try {
      final claims = JwtDecoder.decode(currentToken);
      final raw =
          claims['is_taxi_captain'] ??
          claims['isTaxiCaptain'] ??
          claims['taxi_captain'] ??
          claims['tc'];
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      final normalized = '${raw ?? ''}'.trim().toLowerCase();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    } catch (_) {
      return false;
    }
  }

  AuthState copyWith({
    bool? loading,
    UserModel? user,
    String? token,
    bool clearUser = false,
    bool clearToken = false,
    bool? guestMode,
    String? error,
    ParsedBackendFieldErrors? validationError,
    String? errorCode,
    bool? sessionRecoveryPending,
    SessionRestoreStatus? sessionRestoreStatus,
    bool clearValidationError = false,
    bool clearErrorCode = false,
    bool clearSessionRestoreStatus = false,
    String? pendingDeviceApprovalToken,
    DateTime? pendingDeviceApprovalExpiresAt,
    bool clearPendingDeviceApproval = false,
  }) {
    return AuthState(
      loading: loading ?? this.loading,
      user: clearUser ? null : user ?? this.user,
      token: clearToken ? null : token ?? this.token,
      guestMode: guestMode ?? this.guestMode,
      error: error,
      validationError: clearValidationError
          ? null
          : (validationError ?? this.validationError),
      errorCode: clearErrorCode ? null : (errorCode ?? this.errorCode),
      sessionRecoveryPending:
          sessionRecoveryPending ?? this.sessionRecoveryPending,
      sessionRestoreStatus: clearSessionRestoreStatus
          ? null
          : (sessionRestoreStatus ?? this.sessionRestoreStatus),
      pendingDeviceApprovalToken: clearPendingDeviceApproval
          ? null
          : (pendingDeviceApprovalToken ?? this.pendingDeviceApprovalToken),
      pendingDeviceApprovalExpiresAt: clearPendingDeviceApproval
          ? null
          : (pendingDeviceApprovalExpiresAt ??
                this.pendingDeviceApprovalExpiresAt),
    );
  }
}

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) => AuthController(ref),
);

const Duration kAuthSessionVerifyTimeout = Duration(seconds: 20);
const Duration kAuthStorageReadTimeout = Duration(seconds: 3);

class AuthController extends StateNotifier<AuthState> {
  final Ref ref;

  AuthController(this.ref) : super(const AuthState());

  Future<void>? _bootstrapInFlight;

  /// Optional UI hook awaited after the server accepted the credentials and
  /// before the authenticated state is committed (committing swaps the login
  /// screen away). The login screen uses it to play Mimo's success reaction.
  /// Receives the signed-in user (the session token is already stored, so the
  /// hook may call authenticated APIs). Bounded by a timeout so a UI hook can
  /// never block sign-in.
  Future<void> Function(UserModel user)? beforeLoginCommit;
  Timer? _sessionRetryTimer;
  int _sessionRetryAttempt = 0;

  void _syncPhoneVerificationGate(UserModel? user) {
    final role = user?.role.trim().toLowerCase();
    final isCustomer = role == 'user' || role == 'customer';
    if (isCustomer && user?.phoneVerified != true) {
      PhoneVerificationPromptCoordinator.instance.request();
      return;
    }
    PhoneVerificationPromptCoordinator.instance.clear();
  }

  Future<String?> _readStoredTokenOrNull(SecureStore store) async {
    try {
      final token = await store.readToken().timeout(kAuthStorageReadTimeout);
      final text = token?.trim();
      return text == null || text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _readGuestModeOrFalse(SecureStore store) async {
    try {
      return await store.readGuestMode().timeout(
        kAuthStorageReadTimeout,
        onTimeout: () => false,
      );
    } catch (_) {
      return false;
    }
  }

  Future<SessionRestoreResult> _restoreRejectedSession() async {
    final client = ref.read(dioClientProvider);
    final interceptorResult = client.takeLatestSessionRestoreResult();
    if (interceptorResult != null) return interceptorResult;
    return client.restoreStoredSession().timeout(kAuthSessionVerifyTimeout);
  }

  void _setSessionRecoveryPending(String? token) {
    state = AuthState(
      token: token,
      guestMode: false,
      sessionRecoveryPending: true,
      sessionRestoreStatus: SessionRestoreStatus.pending,
    );
  }

  Future<void> _clearRejectedSession(
    SecureStore store,
    SessionRestoreResult restore,
  ) async {
    await store.clear();
    PhoneVerificationPromptCoordinator.instance.clear();
    ref.read(dioClientProvider).takeLatestSessionRestoreResult();
    SessionRecoveryCoordinator.instance.reset();
    state = AuthState(
      guestMode: false,
      sessionRecoveryPending: false,
      sessionRestoreStatus: restore.status,
      error: restore.status == SessionRestoreStatus.accountDisabled
          ? _accountDisabledMessage()
          : _sessionExpiredMessage(),
      errorCode: restore.code,
    );
  }

  Future<void> _commitVerifiedSession(
    SecureStore store,
    String fallbackToken,
  ) async {
    final user = await ref
        .read(authRepoProvider)
        .me()
        .timeout(kAuthSessionVerifyTimeout);
    final latestToken = await _readStoredTokenOrNull(store) ?? fallbackToken;
    await _applyPreferredLocale(user);
    await store.saveGuestMode(false);
    SessionRecoveryCoordinator.instance.reset();
    state = AuthState(user: user, token: latestToken, guestMode: false);
    _syncPhoneVerificationGate(user);
  }

  Future<void> bootstrap() {
    final inFlight = _bootstrapInFlight;
    if (inFlight != null) return inFlight;

    _sessionRetryTimer?.cancel();
    final future = _bootstrapOnce();
    _bootstrapInFlight = future;
    return future.whenComplete(() {
      if (identical(_bootstrapInFlight, future)) {
        _bootstrapInFlight = null;
      }
      if (state.sessionRecoveryPending) {
        _scheduleSessionRetry();
      } else {
        _cancelSessionRetry();
      }
    });
  }

  Future<void> _bootstrapOnce() async {
    final store = ref.read(secureStoreProvider);
    state = state.copyWith(
      loading: true,
      clearValidationError: true,
      clearErrorCode: true,
    );
    var token = await _readStoredTokenOrNull(store);
    if (token == null || token.isEmpty) {
      late final SessionRestoreResult restore;
      try {
        restore = await ref
            .read(dioClientProvider)
            .restoreStoredSession()
            .timeout(kAuthSessionVerifyTimeout);
      } catch (_) {
        // Timeout / unexpected failure while restoring. This is NOT a terminal
        // auth error: never surface an internal code and never clear a
        // potentially-valid stored session. Stay silent and pending; a later
        // launch (or silent retry) can still recover it.
        state = state.copyWith(
          loading: false,
          guestMode: false,
          sessionRecoveryPending: true,
          sessionRestoreStatus: SessionRestoreStatus.pending,
          error: null,
          clearValidationError: true,
          clearErrorCode: true,
        );
        return;
      }

      switch (restore.status) {
        case SessionRestoreStatus.recovered:
          token = restore.token;
          break;
        case SessionRestoreStatus.noStoredSession:
          // Fresh install / no stored session. A normal state, never an error
          // and never a session-recovery attempt.
          state = state.copyWith(
            loading: false,
            clearUser: true,
            clearToken: true,
            guestMode: await _readGuestModeOrFalse(store),
            sessionRecoveryPending: false,
            sessionRestoreStatus: SessionRestoreStatus.noStoredSession,
            error: null,
            clearValidationError: true,
            clearErrorCode: true,
          );
          return;
        case SessionRestoreStatus.pending:
          // Recoverable / temporary failure (network, 5xx). Keep the stored
          // session untouched and stay silent — no error, no code. A later
          // launch or silent retry can still recover it.
          state = state.copyWith(
            loading: false,
            guestMode: false,
            sessionRecoveryPending: true,
            sessionRestoreStatus: SessionRestoreStatus.pending,
            error: null,
            clearValidationError: true,
            clearErrorCode: true,
          );
          return;
        case SessionRestoreStatus.accountDisabled:
          // A terminal account state must not leave rejected credentials in
          // storage, otherwise startup repeats the same failed recovery.
          await _clearRejectedSession(store, restore);
          return;
        case SessionRestoreStatus.reVerificationRequired:
        case SessionRestoreStatus.surfaceMismatch:
        case SessionRestoreStatus.blocked:
          // Clear credentials that the server definitively rejected and return
          // to login with a localized message instead of retrying on a timer.
          await _clearRejectedSession(store, restore);
          return;
      }
    }

    state = state.copyWith(
      token: token,
      clearValidationError: true,
      clearErrorCode: true,
      clearSessionRestoreStatus: true,
    );

    try {
      await _commitVerifiedSession(store, token!);
      return;
    } catch (e) {
      if (e is DioException) {
        final decision = SessionRecoveryCoordinator.instance.classify(e);
        if (decision == SessionRecoveryDecision.needsRecovery) {
          late final SessionRestoreResult restore;
          try {
            restore = await _restoreRejectedSession();
          } catch (_) {
            _setSessionRecoveryPending(
              await _readStoredTokenOrNull(store) ?? token,
            );
            return;
          }

          switch (restore.status) {
            case SessionRestoreStatus.recovered:
              final restoredToken = restore.token;
              if (restoredToken == null || restoredToken.isEmpty) {
                await _clearRejectedSession(
                  store,
                  const SessionRestoreResult.blocked(
                    code: 'INVALID_RECOVERY_RESPONSE',
                  ),
                );
                return;
              }
              try {
                await _commitVerifiedSession(store, restoredToken);
              } catch (_) {
                _setSessionRecoveryPending(restoredToken);
              }
              return;
            case SessionRestoreStatus.pending:
              _setSessionRecoveryPending(
                await _readStoredTokenOrNull(store) ?? token,
              );
              return;
            case SessionRestoreStatus.noStoredSession:
            case SessionRestoreStatus.reVerificationRequired:
            case SessionRestoreStatus.accountDisabled:
            case SessionRestoreStatus.surfaceMismatch:
            case SessionRestoreStatus.blocked:
              await _clearRejectedSession(store, restore);
              return;
          }
        }

        if (decision == SessionRecoveryDecision.staleFailure ||
            decision == SessionRecoveryDecision.recoverable) {
          final latestToken = await _readStoredTokenOrNull(store) ?? token;
          _setSessionRecoveryPending(latestToken);
          return;
        }
      }
      // Non-auth failure (network / timeout) while verifying an existing token.
      // Keep the stored session — a temporary outage must never clear it — and
      // stay silent; recovery is retried on the next resume/launch.
      _setSessionRecoveryPending(await _readStoredTokenOrNull(store) ?? token);
      return;
    }
  }

  Future<void> login(String phone, String pin) async {
    _cancelSessionRetry();
    state = const AuthState(loading: true);

    try {
      final user = await ref
          .read(authRepoProvider)
          .login(phone: phone, pin: pin);
      final token = await ref.read(secureStoreProvider).readToken();
      ref.read(dioClientProvider).takeLatestSessionRestoreResult();
      await _applyPreferredLocale(user);
      await ref.read(secureStoreProvider).saveGuestMode(false);
      SessionRecoveryCoordinator.instance.reset();
      final hook = beforeLoginCommit;
      if (hook != null) {
        try {
          await hook(user).timeout(const Duration(seconds: 7));
        } catch (_) {
          // Cosmetic only; never let the hook affect authentication.
        }
      }
      state = state.copyWith(
        loading: false,
        user: user,
        token: token,
        guestMode: false,
        error: null,
        sessionRecoveryPending: false,
        clearValidationError: true,
        clearErrorCode: true,
        clearSessionRestoreStatus: true,
      );
      _syncPhoneVerificationGate(user);
    } on DeviceApprovalRequiredException catch (e) {
      state = AuthState(
        pendingDeviceApprovalToken: e.approvalToken,
        pendingDeviceApprovalExpiresAt: e.expiresAt,
      );
    } on DioException catch (e) {
      final parsed = parseBackendFieldErrors(e);
      state = AuthState(
        error: _mapLoginError(e),
        validationError: parsed,
        errorCode: parsed.messageCode,
      );
    } catch (e) {
      state = AuthState(
        error: mapAnyError(e, fallback: 'Login failed. Please try again.'),
      );
    }
  }

  Future<bool> completeDeviceLogin({
    required String approvalToken,
    String? otpProof,
  }) async {
    try {
      final user = await ref
          .read(authRepoProvider)
          .completeDeviceLogin(
            approvalToken: approvalToken,
            otpProof: otpProof,
          );
      final token = await ref.read(secureStoreProvider).readToken();
      state = AuthState(user: user, token: token, guestMode: false);
      _syncPhoneVerificationGate(user);
      return true;
    } on DioException catch (e) {
      state = state.copyWith(
        error: mapDioError(e, fallback: 'تعذر اعتماد الجهاز.'),
      );
      return false;
    }
  }

  Future<void> requestPinReset(String phone) async {
    await ref.read(authRepoProvider).requestPinReset(phone: phone);
  }

  Future<void> completeTemporaryPinChange(
    String currentPin,
    String newPin,
  ) async {
    final user = await ref
        .read(authRepoProvider)
        .completeTemporaryPinChange(currentPin: currentPin, newPin: newPin);
    state = state.copyWith(user: user, loading: false, error: null);
    _syncPhoneVerificationGate(user);
  }

  Future<void> register(
    Map<String, dynamic> dto, {
    LocalImageFile? imageFile,
  }) async {
    state = state.copyWith(
      loading: true,
      error: null,
      clearValidationError: true,
      clearErrorCode: true,
    );

    try {
      final user = await ref
          .read(authRepoProvider)
          .register(
            fullName: dto['fullName']!.trim(),
            phone: dto['phone']!.trim(),
            pin: dto['pin']!.trim(),
            block: dto['block']!.trim(),
            buildingNumber: dto['buildingNumber']!.trim(),
            apartment: dto['apartment']!.trim(),
            workTitle: '${dto['workTitle'] ?? ''}'.trim(),
            workCompany: '${dto['workCompany'] ?? ''}'.trim(),
            latitude: dto['latitude'] is num
                ? (dto['latitude'] as num).toDouble()
                : null,
            longitude: dto['longitude'] is num
                ? (dto['longitude'] as num).toDouble()
                : null,
            referralCode: '${dto['referralCode'] ?? ''}'.trim(),
            otpProof: '${dto['otpProof'] ?? ''}'.trim(),
            analyticsConsentAccepted: dto['analyticsConsentAccepted'] == true,
            analyticsConsentVersion:
                '${dto['analyticsConsentVersion'] ?? 'analytics_v1'}',
            imageFile: imageFile,
          );

      final token = await ref.read(secureStoreProvider).readToken();
      await _applyPreferredLocale(user);
      await ref.read(secureStoreProvider).saveGuestMode(false);
      SessionRecoveryCoordinator.instance.reset();
      state = state.copyWith(
        loading: false,
        user: user,
        token: token,
        guestMode: false,
        error: null,
        clearValidationError: true,
        clearErrorCode: true,
      );
      _syncPhoneVerificationGate(user);
    } on DioException catch (e) {
      final parsed = parseBackendFieldErrors(e);
      state = state.copyWith(
        loading: false,
        error: _mapRegisterError(e),
        validationError: parsed,
        errorCode: parsed.messageCode,
      );
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapAnyError(e, fallback: 'Account creation failed.'),
        clearValidationError: true,
        clearErrorCode: true,
      );
    }
  }

  Future<void> registerOwner(
    Map<String, dynamic> dto, {
    LocalImageFile? ownerImageFile,
    LocalImageFile? merchantImageFile,
  }) async {
    state = state.copyWith(
      loading: true,
      error: null,
      clearValidationError: true,
      clearErrorCode: true,
    );

    try {
      String? optionalTrimmed(dynamic value) {
        if (value == null) return null;
        final text = '$value'.trim();
        return text.isEmpty ? null : text;
      }

      String requiredTrimmed(String key) {
        final value = optionalTrimmed(dto[key]);
        if (value == null) {
          throw StateError('MISSING_REQUIRED_FIELD:$key');
        }
        return value;
      }

      final merchantName = requiredTrimmed('merchantName');
      final fullName = optionalTrimmed(dto['fullName']) ?? merchantName;
      final merchantPhone =
          optionalTrimmed(dto['merchantPhone']) ?? requiredTrimmed('phone');
      final merchantType = optionalTrimmed(dto['merchantType']) ?? 'market';
      final merchantActivityType = requiredTrimmed('merchantActivityType');
      final user = await ref
          .read(authRepoProvider)
          .registerOwner(
            fullName: fullName,
            phone: requiredTrimmed('phone'),
            pin: requiredTrimmed('pin'),
            block: optionalTrimmed(dto['block']),
            buildingNumber: optionalTrimmed(dto['buildingNumber']),
            apartment: optionalTrimmed(dto['apartment']),
            merchantName: merchantName,
            merchantType: merchantType,
            merchantActivityType: merchantActivityType,
            merchantDepartment: optionalTrimmed(dto['merchantDepartment']),
            merchantDiscoverySubcategory: optionalTrimmed(
              dto['merchantDiscoverySubcategory'],
            ),
            merchantDiscoverySubcategories:
                dto['merchantDiscoverySubcategories'] is List
                ? List<String>.from(
                    dto['merchantDiscoverySubcategories'] as List,
                  )
                : null,
            merchantDiscoverySelectAll:
                dto['merchantDiscoverySelectAll'] is bool
                ? dto['merchantDiscoverySelectAll'] as bool
                : null,
            merchantDescription:
                optionalTrimmed(dto['merchantDescription']) ?? '',
            merchantPhone: merchantPhone,
            merchantImageUrl: optionalTrimmed(dto['merchantImageUrl']),
            merchantServiceFlags: dto['merchantServiceFlags'] is Map
                ? Map<String, dynamic>.from(dto['merchantServiceFlags'] as Map)
                : null,
            merchantBadges: dto['merchantBadges'] is List
                ? List<String>.from(dto['merchantBadges'] as List)
                : null,
            merchantSupportsChat: dto['merchantSupportsChat'] is bool
                ? dto['merchantSupportsChat'] as bool
                : null,
            merchantSupportsAttachments:
                dto['merchantSupportsAttachments'] is bool
                ? dto['merchantSupportsAttachments'] as bool
                : null,
            merchantSupportsPharmacyWorkflow:
                dto['merchantSupportsPharmacyWorkflow'] is bool
                ? dto['merchantSupportsPharmacyWorkflow'] as bool
                : null,
            latitude: dto['latitude'] is num
                ? (dto['latitude'] as num).toDouble()
                : null,
            longitude: dto['longitude'] is num
                ? (dto['longitude'] as num).toDouble()
                : null,
            analyticsConsentAccepted: dto['analyticsConsentAccepted'] == true,
            analyticsConsentVersion:
                '${dto['analyticsConsentVersion'] ?? 'analytics_v1'}',
            ownerImageFile: ownerImageFile,
            merchantImageFile: merchantImageFile,
          );

      final token = await ref.read(secureStoreProvider).readToken();
      await _applyPreferredLocale(user);
      await ref.read(secureStoreProvider).saveGuestMode(false);
      SessionRecoveryCoordinator.instance.reset();
      state = state.copyWith(
        loading: false,
        user: user,
        token: token,
        guestMode: false,
        error: null,
        clearValidationError: true,
        clearErrorCode: true,
      );
    } on DioException catch (e) {
      final parsed = parseBackendFieldErrors(e);
      state = state.copyWith(
        loading: false,
        error: _mapOwnerRegisterError(e),
        validationError: parsed,
        errorCode: parsed.messageCode,
      );
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapAnyError(e, fallback: 'Owner account creation failed.'),
        clearValidationError: true,
        clearErrorCode: true,
      );
    }
  }

  Future<bool> registerDelivery(
    Map<String, dynamic> dto, {
    LocalImageFile? profileImageFile,
    LocalImageFile? carImageFile,
  }) async {
    state = state.copyWith(
      loading: true,
      error: null,
      clearValidationError: true,
      clearErrorCode: true,
    );

    try {
      await ref
          .read(authRepoProvider)
          .registerDelivery(
            fullName: dto['fullName']!.trim(),
            phone: dto['phone']!.trim(),
            pin: dto['pin']!.trim(),
            block: dto['block']!.trim(),
            buildingNumber: dto['buildingNumber']!.trim(),
            apartment: dto['apartment']!.trim(),
            vehicleType: dto['vehicleType']!.trim(),
            carMake: dto['carMake']!.trim(),
            carModel: dto['carModel']!.trim(),
            carYear: int.parse('${dto['carYear']}'),
            plateNumber: dto['plateNumber']!.trim(),
            plateGovernorate: dto['plateGovernorate']?.toString(),
            plateCategory: dto['plateCategory']?.toString(),
            plateLetter: dto['plateLetter']?.toString(),
            plateDigits: dto['plateDigits']?.toString(),
            carColor: dto['carColor']?.toString(),
            latitude: dto['latitude'] is num
                ? (dto['latitude'] as num).toDouble()
                : null,
            longitude: dto['longitude'] is num
                ? (dto['longitude'] as num).toDouble()
                : null,
            analyticsConsentAccepted: dto['analyticsConsentAccepted'] == true,
            analyticsConsentVersion:
                '${dto['analyticsConsentVersion'] ?? 'analytics_v1'}',
            profileImageFile: profileImageFile,
            carImageFile: carImageFile,
          );

      state = state.copyWith(
        loading: false,
        clearUser: true,
        clearToken: true,
        error: null,
        clearValidationError: true,
        clearErrorCode: true,
      );
      return true;
    } on DioException catch (e) {
      final parsed = parseBackendFieldErrors(e);
      state = state.copyWith(
        loading: false,
        error: _mapDeliveryRegisterError(e),
        validationError: parsed,
        errorCode: parsed.messageCode,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapAnyError(
          e,
          fallback: 'Taxi captain account creation failed.',
        ),
        clearValidationError: true,
        clearErrorCode: true,
      );
      return false;
    }
  }

  Future<Map<String, dynamic>?> extractResidenceCard(
    LocalImageFile cardImageFile,
  ) async {
    final out = await ref
        .read(authRepoProvider)
        .extractResidenceCard(cardImageFile: cardImageFile);
    return out;
  }

  Future<void> registerWithCard(
    Map<String, dynamic> payload, {
    LocalImageFile? imageFile,
    required LocalImageFile cardImageFile,
  }) async {
    state = state.copyWith(
      loading: true,
      error: null,
      clearValidationError: true,
      clearErrorCode: true,
    );

    try {
      final user = await ref
          .read(authRepoProvider)
          .registerWithCard(
            payload: payload,
            imageFile: imageFile,
            cardImageFile: cardImageFile,
          );
      final token = await ref.read(secureStoreProvider).readToken();
      await _applyPreferredLocale(user);
      await ref.read(secureStoreProvider).saveGuestMode(false);
      state = state.copyWith(
        loading: false,
        user: user,
        token: token,
        guestMode: false,
        error: null,
        clearValidationError: true,
        clearErrorCode: true,
      );
    } on DioException catch (e) {
      final parsed = parseBackendFieldErrors(e);
      state = state.copyWith(
        loading: false,
        error: _mapRegisterError(e),
        validationError: parsed,
        errorCode: parsed.messageCode,
      );
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapAnyError(e, fallback: 'Account creation failed.'),
        clearValidationError: true,
        clearErrorCode: true,
      );
    }
  }

  Future<bool> registerTaxiCaptain(
    Map<String, dynamic> dto, {
    LocalImageFile? profileImageFile,
    LocalImageFile? carImageFile,
  }) {
    return registerDelivery(
      dto,
      profileImageFile: profileImageFile,
      carImageFile: carImageFile,
    );
  }

  Future<void> logout() async {
    _cancelSessionRetry();
    final userId = state.user?.id ?? 0;
    if (userId > 0) {
      await ref.read(mediaCacheServiceProvider).clearUserScopedCache(userId);
    }
    await ref.read(authRepoProvider).logout();
    await ref.read(secureStoreProvider).clear();
    PhoneVerificationPromptCoordinator.instance.clear();
    state = const AuthState();
  }

  /// Clean, localized "account disabled" message. Deliberately avoids returning
  /// any raw backend code (e.g. ACCOUNT_DISABLED / SESSION_RECOVERY_REQUIRED).
  /// Reads the active locale from [Intl] (plugin-free) rather than a provider so
  /// it is safe to call during early bootstrap.
  String _accountDisabledMessage() {
    final isArabic = Intl.getCurrentLocale().toLowerCase().startsWith('ar');
    return isArabic
        ? 'تم تعطيل هذا الحساب من قبل الإدارة.'
        : 'This account has been disabled by the administration.';
  }

  String _sessionExpiredMessage() {
    final isArabic = Intl.getCurrentLocale().toLowerCase().startsWith('ar');
    return isArabic
        ? 'انتهت جلستك. سجّل الدخول مرة أخرى للمتابعة.'
        : 'Your session has expired. Sign in again to continue.';
  }

  Future<void> continueAsGuest() async {
    _cancelSessionRetry();
    final store = ref.read(secureStoreProvider);
    await store.saveGuestMode(true);
    state = const AuthState(guestMode: true);
  }

  /// Permanently deletes the signed-in account, then clears the local session so
  /// the router redirects to login. Returns true on success.
  Future<bool> deleteAccount({
    required String otpProof,
    String? reasonCode,
    String? note,
  }) async {
    state = state.copyWith(
      loading: true,
      error: null,
      clearValidationError: true,
      clearErrorCode: true,
    );
    try {
      final api = AuthApi(ref.read(dioClientProvider).dio);
      await api.deleteMyAccount(
        otpProof: otpProof,
        reasonCode: reasonCode,
        note: note,
      );
      await logout();
      return true;
    } on DioException catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapDioError(
          e,
          fallback: 'Unable to delete your account.',
          appendRequestId: true,
        ),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapAnyError(e, fallback: 'Unable to delete your account.'),
      );
      return false;
    }
  }

  Future<bool> updateAccount({
    required String currentPin,
    String? newPhone,
    String? newPin,
    String? otpProof,
    String? oldPhoneOtpProof,
    String? newPhoneOtpProof,
  }) async {
    state = state.copyWith(
      loading: true,
      error: null,
      clearValidationError: true,
      clearErrorCode: true,
    );

    try {
      final updated = await ref
          .read(authRepoProvider)
          .updateAccount(
            currentPin: currentPin,
            newPhone: newPhone,
            newPin: newPin,
            otpProof: otpProof,
            oldPhoneOtpProof: oldPhoneOtpProof,
            newPhoneOtpProof: newPhoneOtpProof,
          );
      state = state.copyWith(
        loading: false,
        user: updated,
        error: null,
        clearValidationError: true,
        clearErrorCode: true,
      );
      _syncPhoneVerificationGate(updated);
      return true;
    } on DioException catch (e) {
      final parsed = parseBackendFieldErrors(e);
      state = state.copyWith(
        loading: false,
        error: _mapUpdateAccountError(e),
        validationError: parsed,
        errorCode: parsed.messageCode,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: mapAnyError(e, fallback: 'Unable to update account details.'),
        clearValidationError: true,
        clearErrorCode: true,
      );
      return false;
    }
  }

  Future<bool> completePhoneVerification(String proof) async {
    try {
      final api = AuthApi(ref.read(dioClientProvider).dio);
      await api.completePhoneVerification(proof);
      final refreshed = await ref.read(authRepoProvider).me();
      state = state.copyWith(user: refreshed, error: null);
      _syncPhoneVerificationGate(refreshed);
      return refreshed.phoneVerified;
    } on DioException catch (e) {
      state = state.copyWith(
        error: mapDioError(e, fallback: 'تعذر تأكيد رقم الهاتف.'),
      );
      return false;
    }
  }

  void updateLocalWorkProfile({String? workTitle, String? workCompany}) {
    final user = state.user;
    if (user == null) return;
    state = state.copyWith(
      user: user.copyWith(
        workTitle: workTitle,
        workCompany: workCompany,
        clearWorkTitle: workTitle == null || workTitle.trim().isEmpty,
        clearWorkCompany: workCompany == null || workCompany.trim().isEmpty,
      ),
    );
  }

  void _scheduleSessionRetry() {
    if (_sessionRetryTimer?.isActive == true) return;
    const delays = <Duration>[
      Duration(seconds: 3),
      Duration(seconds: 6),
      Duration(seconds: 12),
      Duration(seconds: 20),
      Duration(seconds: 30),
    ];
    final index = _sessionRetryAttempt.clamp(0, delays.length - 1);
    final delay = delays[index];
    _sessionRetryAttempt = (_sessionRetryAttempt + 1).clamp(0, delays.length);
    _sessionRetryTimer = Timer(delay, () {
      _sessionRetryTimer = null;
      if (!mounted || !state.sessionRecoveryPending) return;
      unawaited(bootstrap());
    });
  }

  void _cancelSessionRetry() {
    _sessionRetryTimer?.cancel();
    _sessionRetryTimer = null;
    _sessionRetryAttempt = 0;
  }

  @override
  void dispose() {
    _sessionRetryTimer?.cancel();
    super.dispose();
  }

  Future<void> _applyPreferredLocale(UserModel? user) async {
    final localeCode = switch (user?.preferredLocale?.trim().toLowerCase()) {
      'ar' => 'ar',
      'en' => 'en',
      _ => null,
    };
    if (localeCode == null) return;
    await ref
        .read(appSettingsControllerProvider.notifier)
        .applyRemoteLocale(Locale(localeCode));
  }

  String _mapLoginError(DioException e) {
    return mapLoginDioErrorForUser(e);
  }

  String _mapRegisterError(DioException e) {
    return mapDioError(
      e,
      fallback: 'Account creation failed.',
      appendRequestId: true,
    );
  }

  String _mapOwnerRegisterError(DioException e) {
    return mapDioError(
      e,
      fallback: 'Owner account creation failed.',
      customMessages: {
        'OWNER_ALREADY_HAS_MERCHANT': resolveLocalizedText(
          (l10n) => l10n.addMerchantOwnerAlreadyLinked,
        ),
        'OWNER_CONFLICT': resolveLocalizedText(
          (l10n) => l10n.addMerchantOwnerConflict,
        ),
        'OWNER_NOT_FOUND': resolveLocalizedText(
          (l10n) => l10n.addMerchantOwnerNotFound,
        ),
      },
      appendRequestId: true,
    );
  }

  String _mapDeliveryRegisterError(DioException e) {
    return mapDioError(
      e,
      fallback: 'Taxi captain account creation failed.',
      appendRequestId: true,
    );
  }

  String _mapUpdateAccountError(DioException e) {
    return mapDioError(
      e,
      fallback: 'Unable to update account details.',
      customMessages: const {
        'PIN_UNCHANGED': 'The new PIN must be different from the current one.',
        'NO_CHANGES': 'No changes were detected.',
      },
      appendRequestId: true,
    );
  }
}
