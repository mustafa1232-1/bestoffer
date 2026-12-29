import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/files/local_image_file.dart';

class AuthApi {
  final Dio dio;

  AuthApi(this.dio);

  static final Options _anonymousAuthOptions = Options(
    extra: const {
      'skipAuth': true,
      'skipSigning': true,
      'skipAuthRefresh': true,
      'skipTerminalSessionInvalidation': true,
    },
  );

  Future<Map<String, dynamic>> register(
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
  }) async {
    final requestData = await _withOptionalFiles(
      body,
      files: {'imageFile': imageFile},
    );
    final response = await dio.post(
      '/api/auth/register',
      data: requestData,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> extractResidenceCard({
    required LocalImageFile cardImageFile,
  }) async {
    final requestData = await _withOptionalFiles(
      const <String, dynamic>{},
      files: {'cardImageFile': cardImageFile},
    );
    final response = await dio.post(
      '/api/auth/ocr/extract-residence-card',
      data: requestData,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> registerWithCard(
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
    required LocalImageFile cardImageFile,
  }) async {
    final requestData = await _withOptionalFiles(
      body,
      files: {'imageFile': imageFile, 'cardImageFile': cardImageFile},
    );
    final response = await dio.post(
      '/api/auth/register-with-card',
      data: requestData,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> login(Map<String, dynamic> body) async {
    final response = await dio.post(
      '/api/auth/login',
      data: body,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> deviceApprovalStatus(String token) async {
    final response = await dio.get(
      '/api/auth/device-approvals/$token/status',
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> requestDeviceOtpFallback(String token) async {
    final response = await dio.post(
      '/api/auth/device-approvals/$token/otp-fallback',
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> completeDeviceLogin({
    required String token,
    String? otpProof,
  }) async {
    final response = await dio.post(
      '/api/auth/device-approvals/$token/complete',
      data: {'otpProof': ?otpProof},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> pendingDeviceApprovals() async {
    final response = await dio.get('/api/auth/device-approvals');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> decideDeviceApproval({
    required String token,
    required bool approve,
  }) async {
    final response = await dio.post(
      '/api/auth/device-approvals/$token/decision',
      data: {'approve': approve},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> requestOtp({
    required String phone,
    String purpose = 'register',
    String channel = 'sms',
  }) async {
    final response = await dio.post(
      '/api/auth/otp/request',
      data: {'phone': phone, 'purpose': purpose, 'channel': channel},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> verifyOtp({
    required String phone,
    required String requestId,
    required String code,
    String purpose = 'register',
  }) async {
    final response = await dio.post(
      '/api/auth/otp/verify',
      data: {
        'phone': phone,
        'purpose': purpose,
        'requestId': requestId,
        'code': code,
      },
      // Keep authentication/session recovery active for the signed-in phone
      // verification flow. Registration and PIN recovery must remain usable
      // without a session.
      options: purpose == 'phone_verify' ? null : _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> resetPinWithOtp({
    required String phone,
    required String proof,
    required String newPin,
  }) async {
    final response = await dio.post(
      '/api/auth/pin-reset/otp-complete',
      data: {'phone': phone, 'proof': proof, 'newPin': newPin},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> restoreAccountWithOtp({
    required String phone,
    required String proof,
  }) async {
    final response = await dio.post(
      '/api/auth/account/restore-with-otp',
      data: {'phone': phone, 'proof': proof},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> requestPinReset(String phone) async {
    final response = await dio.post(
      '/api/auth/pin-reset/request',
      data: {'phone': phone},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> completeTemporaryPinChange({
    required String currentPin,
    required String newPin,
  }) async {
    final response = await dio.post(
      '/api/auth/pin-reset/complete',
      data: {'currentPin': currentPin, 'newPin': newPin},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> recoverSession(Map<String, dynamic> body) async {
    final response = await dio.post(
      '/api/auth/session/recover',
      data: body,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> registerOwner(
    Map<String, dynamic> body, {
    LocalImageFile? ownerImageFile,
    LocalImageFile? merchantImageFile,
  }) async {
    final requestData = await _withOptionalFiles(
      body,
      files: {
        'ownerImageFile': ownerImageFile,
        'merchantImageFile': merchantImageFile,
      },
    );
    final response = await dio.post(
      '/api/owner/register',
      data: requestData,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> registerDelivery(
    Map<String, dynamic> body, {
    LocalImageFile? profileImageFile,
    LocalImageFile? carImageFile,
  }) async {
    final requestData = await _withOptionalFiles(
      body,
      files: {
        'profileImageFile': profileImageFile,
        'carImageFile': carImageFile,
      },
    );
    final response = await dio.post(
      '/api/taxi/captain/register',
      data: requestData,
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> listTaxiVehicleCatalog() async {
    final response = await dio.get(
      '/api/taxi/vehicle-catalog',
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createTaxiVehicleMake(String name) async {
    final response = await dio.post(
      '/api/taxi/vehicle-catalog/makes',
      data: {'name': name.trim()},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createTaxiVehicleModel({
    required int makeId,
    required String name,
  }) async {
    final response = await dio.post(
      '/api/taxi/vehicle-catalog/models',
      data: {'makeId': makeId, 'name': name.trim()},
      options: _anonymousAuthOptions,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> me() async {
    late Map<String, dynamic> data;
    try {
      final response = await dio.get('/api/users/me');
      data = Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
      final fallback = await dio.get('/api/me');
      data = Map<String, dynamic>.from(fallback.data as Map);
    }
    try {
      final status = await phoneVerificationStatus();
      final rawUser = data['user'];
      if (rawUser is Map) {
        final user = Map<String, dynamic>.from(rawUser);
        user['phoneVerified'] = status['verified'] == true;
        // `required` means the policy is enabled for customer accounts. It
        // does not mean a successfully verified user must verify again.
        user['phoneVerificationRequired'] =
            status['needsVerification'] == true ||
            (status['required'] == true && status['verified'] != true);
        user['phoneVerificationVersion'] = status['version'] ?? 0;
        data['user'] = user;
      }
    } catch (_) {
      // Backward compatible while the OTP migration/endpoint is rolling out.
    }
    return data;
  }

  Future<Map<String, dynamic>> updateAccount(Map<String, dynamic> body) async {
    // Profile updates and credential updates are different contracts. The
    // users profile endpoint intentionally ignores PIN fields, so credential
    // changes must always use the authenticated account endpoint.
    final response = await dio.patch('/api/auth/account', data: body);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> phoneVerificationStatus() async {
    final response = await dio.get('/api/auth/phone-verification/status');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> completePhoneVerification(String proof) async {
    final response = await dio.post(
      '/api/auth/phone-verification/complete',
      data: {'proof': proof},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> logout() async {
    await dio.post('/api/auth/logout');
  }

  Future<void> logoutAll() async {
    await dio.post('/api/auth/logout-all');
  }

  Future<List<Map<String, dynamic>>> listSessions() async {
    try {
      final response = await dio.get('/api/users/me/sessions');
      final rows = List<dynamic>.from(response.data as List? ?? const []);
      return rows
          .map((entry) => Map<String, dynamic>.from(entry as Map))
          .toList();
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
      final fallback = await dio.get('/api/auth/sessions');
      final rows = List<dynamic>.from(fallback.data as List? ?? const []);
      return rows
          .map((entry) => Map<String, dynamic>.from(entry as Map))
          .toList();
    }
  }

  Future<void> revokeSession(int sessionId) async {
    await dio.delete('/api/users/me/sessions/$sessionId');
  }

  Future<Map<String, dynamic>> deleteMyAccount({
    required String otpProof,
    String? reasonCode,
    String? note,
  }) async {
    final response = await dio.delete(
      '/api/users/me',
      data: {
        'otpProof': otpProof,
        if (reasonCode != null && reasonCode.trim().isNotEmpty)
          'reasonCode': reasonCode.trim(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map? ?? const {});
  }
}

Future<Object> _withOptionalFiles(
  Map<String, dynamic> body, {
  required Map<String, LocalImageFile?> files,
}) async {
  final hasAnyFile = files.values.any((f) => f != null);
  if (!hasAnyFile) return body;

  final map = <String, dynamic>{};
  body.forEach((key, value) {
    if (value == null) return;
    if (value is Map || value is List) {
      map[key] = jsonEncode(value);
      return;
    }
    map[key] = value;
  });

  for (final entry in files.entries) {
    final file = entry.value;
    if (file == null) continue;
    map[entry.key] = await file.toMultipartFile();
  }

  return FormData.fromMap(map);
}
