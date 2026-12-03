import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_api.dart';
import '../state/auth_controller.dart';
import 'otp_delivery_channel.dart';

/// Lets the user choose WhatsApp or SMS, then verifies the single-use OTP.
Future<String?> showOtpProofDialog({
  required BuildContext context,
  required WidgetRef ref,
  required String phone,
  required String purpose,
  String? title,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _OtpProofDialog(
      api: AuthApi(ref.read(dioClientProvider).dio),
      phone: phone,
      purpose: purpose,
      title: title,
    ),
  );
}

class _OtpProofDialog extends StatefulWidget {
  const _OtpProofDialog({
    required this.api,
    required this.phone,
    required this.purpose,
    this.title,
  });
  final AuthApi api;
  final String phone;
  final String purpose;
  final String? title;

  @override
  State<_OtpProofDialog> createState() => _OtpProofDialogState();
}

class _OtpProofDialogState extends State<_OtpProofDialog> {
  final _code = TextEditingController();
  String? _requestId;
  String? _error;
  bool _busy = false;
  int _seconds = 0;
  Timer? _timer;
  OtpDeliveryChannel _channel = OtpDeliveryChannel.whatsapp;

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startTimer([int value = 60]) {
    _timer?.cancel();
    setState(() => _seconds = value);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      if (_seconds <= 1) {
        timer.cancel();
        setState(() => _seconds = 0);
      } else {
        setState(() => _seconds--);
      }
    });
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await widget.api.requestOtp(
        phone: widget.phone,
        purpose: widget.purpose,
        channel: _channel.apiValue,
      );
      if (!mounted) return;
      _requestId = '${data['requestId'] ?? data['request_id'] ?? ''}';
      if (_requestId!.isEmpty) {
        throw const FormatException('OTP_REQUEST_FAILED');
      }
      _startTimer();
    } on DioException catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذر إرسال رمز التحقق. حاول مجدداً.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    if (_busy) return;
    final code = _code.text.trim();
    if (_requestId == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(
        () => _error = 'أدخل رمز التحقق المرسل ${_channel.destinationLabel}.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await widget.api.verifyOtp(
        phone: widget.phone,
        requestId: _requestId!,
        code: code,
        purpose: widget.purpose,
      );
      final proof = '${data['proof'] ?? data['otpProof'] ?? ''}';
      if (proof.isEmpty) throw const FormatException('OTP_PROOF_MISSING');
      if (mounted) Navigator.of(context).pop(proof);
    } on DioException catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر التحقق من الرمز.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(DioException e) {
    final code = e.response?.data is Map
        ? '${e.response?.data['message'] ?? ''}'
        : '';
    if (code.contains('EXPIRED')) {
      return 'انتهت صلاحية الرمز. أرسل رمزاً جديداً.';
    }
    if (code.contains('OTP_CODE_INCORRECT') ||
        code.contains('OTP_CODE_INVALID') ||
        code.contains('INVALID')) {
      return 'رمز التحقق غير صحيح.';
    }
    if (e.response?.statusCode == 429) {
      return 'محاولات كثيرة. انتظر قليلاً ثم أعد المحاولة.';
    }
    return 'تعذر إكمال التحقق ${_channel.destinationLabel}.';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title ?? 'تأكيد رقم الهاتف'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_requestId == null)
          OtpDeliveryChannelSelector(
            value: _channel,
            enabled: !_busy,
            onChanged: (value) => setState(() => _channel = value),
          )
        else ...[
          Text('أرسلنا رمزاً ${_channel.destinationLabel} إلى ${widget.phone}'),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'رمز OTP'),
            onSubmitted: (_) => _verify(),
          ),
        ],
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_requestId != null)
          TextButton(
            onPressed: (_busy || _seconds > 0) ? null : _send,
            child: Text(
              _seconds > 0
                  ? 'إعادة الإرسال بعد $_seconds ثانية'
                  : 'إعادة إرسال الرمز',
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: _busy ? null : (_requestId == null ? _send : _verify),
        child: _busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(_requestId == null ? 'إرسال الرمز' : 'تأكيد'),
      ),
    ],
  );
}
