import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_api.dart';
import '../state/auth_controller.dart';
import 'otp_proof_dialog.dart';

class DeviceApprovalScreen extends ConsumerStatefulWidget {
  const DeviceApprovalScreen({super.key, required this.approvalToken});
  final String approvalToken;

  @override
  ConsumerState<DeviceApprovalScreen> createState() =>
      _DeviceApprovalScreenState();
}

class _DeviceApprovalScreenState extends ConsumerState<DeviceApprovalScreen> {
  Timer? _timer;
  bool _busy = false;
  String? _message;

  AuthApi get _api => AuthApi(ref.read(dioClientProvider).dio);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _check());
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_busy || !mounted) return;
    try {
      final data = await _api.deviceApprovalStatus(widget.approvalToken);
      final status = '${data['status'] ?? ''}';
      if (status == 'pending' &&
          data['otpFallbackAllowed'] == true &&
          mounted) {
        setState(
          () => _message = 'لا توجد جلسة نشطة على الجهاز القديم؛ يمكنك المتابعة عبر واتساب OTP.',
        );
      }
      if (status == 'approved') await _complete();
      if (status == 'rejected' && mounted) {
        _timer?.cancel();
        setState(
          () =>
              _message = 'تم رفض تسجيل الدخول. لا يمكن استخدام OTP لمدة ساعة.',
        );
      }
      if (status == 'expired' && mounted) {
        _timer?.cancel();
        setState(() => _message = 'انتهت مهلة الموافقة. أعد تسجيل الدخول.');
      }
    } catch (_) {
      // Polling is best effort; temporary network failures must not close flow.
    }
  }

  Future<void> _complete({String? otpProof}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await ref
        .read(authControllerProvider.notifier)
        .completeDeviceLogin(
          approvalToken: widget.approvalToken,
          otpProof: otpProof,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop(true);
  }

  Future<void> _useOtp() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final data = await _api.requestDeviceOtpFallback(widget.approvalToken);
      final phone = '${data['phone'] ?? ''}';
      if (!mounted) return;
      setState(() => _busy = false);
      final proof = await showOtpProofDialog(
        context: context,
        ref: ref,
        phone: phone,
        purpose: 'new_device',
        title: 'تأكيد الجهاز الجديد',
      );
      if (proof != null && mounted) await _complete(otpProof: proof);
    } on DioException catch (e) {
      if (!mounted) return;
      final code = e.response?.data is Map
          ? '${e.response?.data['message'] ?? ''}'
          : '';
      setState(() {
        _busy = false;
        _message = code == 'DEVICE_LOGIN_REJECTED_BLOCKED'
            ? 'تم رفض المحاولة من الجهاز القديم. انتظر ساعة كاملة.'
            : 'تعذر تفعيل التحقق البديل حالياً.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('اعتماد جهاز جديد')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.devices_rounded, size: 72),
                const SizedBox(height: 18),
                const Text(
                  'وافق من جهازك القديم لإكمال تسجيل الدخول، أو استخدم واتساب إذا لم يعد الجهاز متاحاً.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                if (_busy) const CircularProgressIndicator(),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(_message!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: _busy ? null : _useOtp,
                  child: const Text('لا أملك جهازي القديم — استخدم واتساب OTP'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
