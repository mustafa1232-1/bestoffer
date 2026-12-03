import 'dart:async';

import 'package:dio/dio.dart';

/// Bridges a backend phone-verification gate to the user-app navigator without
/// coupling the network layer to Flutter widgets.
class PhoneVerificationPromptCoordinator {
  PhoneVerificationPromptCoordinator._();

  static final instance = PhoneVerificationPromptCoordinator._();

  final StreamController<void> _requests = StreamController<void>.broadcast();
  bool _pending = false;
  bool _active = false;

  Stream<void> get requests => _requests.stream;
  bool get active => _active;

  void request() {
    // A 428 is a server-authoritative account gate, not a transient failure.
    // Keep it active until verification completes so background pollers cannot
    // keep sending protected calls while the verification UI is opening.
    if (_active) return;
    _active = true;
    _pending = true;
    _requests.add(null);
  }

  void clear() {
    _active = false;
    _pending = false;
  }

  bool takePending() {
    if (!_pending) return false;
    _pending = false;
    return true;
  }
}

/// Requests required to complete (or leave) the phone-verification gate must
/// remain available. Everything else is held locally after the first 428.
bool isPhoneVerificationGateExemptRequest(RequestOptions request) {
  if (request.extra['skipAuth'] == true) return true;
  final path = request.path.trim().toLowerCase().split('?').first;
  // Reading the profile is how the app learns that verification succeeded; the
  // server exempts the same read. Editing the profile stays gated.
  if (request.method.toUpperCase() == 'GET' &&
      (path == '/api/users/me' || path == '/api/me')) {
    return true;
  }
  return path == '/api/auth/logout' ||
      path == '/api/auth/logout-all' ||
      path == '/api/auth/phone-verification/status' ||
      path == '/api/auth/phone-verification/complete' ||
      path == '/api/auth/otp/request' ||
      path == '/api/auth/otp/verify' ||
      path == '/api/support' ||
      path.startsWith('/api/support/');
}
