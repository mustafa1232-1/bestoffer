import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/api_error_mapper.dart';
import '../data/auth_api.dart';
import '../domain/auth_input_normalizer.dart';
import 'otp_delivery_channel.dart';

Future<bool> showOtpPinResetDialog({
  required BuildContext context,
  required AuthApi api,
  String initialPhone = '',
}) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _OtpPinResetDialog(api: api, initialPhone: initialPhone),
      ) ??
      false;
}

class _OtpPinResetDialog extends StatefulWidget {
  const _OtpPinResetDialog({required this.api, required this.initialPhone});

  final AuthApi api;
  final String initialPhone;

  @override
  State<_OtpPinResetDialog> createState() => _OtpPinResetDialogState();
}

class _OtpPinResetDialogState extends State<_OtpPinResetDialog> {
  late final TextEditingController _phoneCtrl;
  final _codeCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();
  Timer? _timer;
  String? _requestId;
  String? _proof;
  String? _error;
  bool _busy = false;
  int _retrySeconds = 0;
  OtpDeliveryChannel _channel = OtpDeliveryChannel.whatsapp;

  @override
  void initState() {
    super.initState();
    _phoneCtrl = TextEditingController(text: widget.initialPhone.trim());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phoneCtrl.dispose();
    _codeCtrl.dispose();
    _pinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  void _startTimer([int seconds = 60]) {
    _timer?.cancel();
    setState(() => _retrySeconds = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      if (_retrySeconds <= 1) {
        timer.cancel();
        setState(() => _retrySeconds = 0);
      } else {
        setState(() => _retrySeconds -= 1);
      }
    });
  }

  Future<void> _sendOtp() async {
    if (_busy) return;
    final phone = _phoneCtrl.text.trim();
    final phoneIssue = validateIraqiPhoneForAuth(phone);
    if (phoneIssue != null) {
      setState(() => _error = iraqiPhoneValidationMessageAr(phoneIssue));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.requestOtp(
        phone: phone,
        purpose: 'pin_reset',
        channel: _channel.apiValue,
      );
      if (!mounted) return;
      setState(() {
        _requestId = result['requestId']?.toString();
        _codeCtrl.clear();
      });
      _startTimer((result['retryAfter'] as num?)?.toInt() ?? 60);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = mapAnyError(
            error,
            fallback:
                'تعذر إرسال الرمز ${_channel.destinationLabel}. حاول مرة أخرى.',
            customMessages: {
              'OTP_PROVIDER_BALANCE_LOW':
                  'خدمة التحقق غير متاحة مؤقتًا. يرجى التواصل مع الدعم.',
              'OTP_WHATSAPP_UNAVAILABLE':
                  'خدمة إرسال الرمز غير متاحة حاليًا. حاول لاحقًا.',
              'OTP_DELIVERY_UNAVAILABLE':
                  'خدمة ${_channel.label} غير متاحة حاليًا. حاول لاحقًا.',
              'OTP_RATE_LIMITED':
                  'تم طلب الرمز عدة مرات. انتظر قليلًا ثم أعد المحاولة.',
              'OTP_PHONE_OR_CHANNEL_INVALID':
                  'رقم الهاتف غير صالح للإرسال ${_channel.destinationLabel}.',
            },
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_busy) return;
    if (_requestId == null || _requestId!.isEmpty) {
      setState(() => _error = 'أرسل رمز OTP أولاً.');
      return;
    }
    final code = _codeCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'أدخل رمز OTP المكون من 6 أرقام.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.verifyOtp(
        phone: _phoneCtrl.text.trim(),
        purpose: 'pin_reset',
        requestId: _requestId!,
        code: code,
      );
      if (!mounted) return;
      setState(() => _proof = result['proof']?.toString());
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = mapAnyError(
            error,
            fallback: 'الرمز غير صحيح أو انتهت صلاحيته.',
            customMessages: const {
              'OTP_CODE_INCORRECT': 'رمز OTP غير صحيح.',
              'OTP_EXPIRED': 'انتهت صلاحية الرمز. اطلب رمزًا جديدًا.',
              'OTP_REQUEST_NOT_FOUND': 'طلب التحقق غير موجود. أعد إرسال الرمز.',
              'OTP_RATE_LIMITED':
                  'تم تجاوز عدد المحاولات. اطلب رمزًا جديدًا لاحقًا.',
            },
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePin() async {
    final pin = _pinCtrl.text.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(pin) || pin == '1234') {
      setState(
        () => _error = 'اختر رمزًا جديدًا من 4 إلى 8 أرقام، ولا تستخدم 1234.',
      );
      return;
    }
    if (pin != _confirmPinCtrl.text.trim()) {
      setState(() => _error = 'تأكيد الرمز الجديد غير مطابق.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.resetPinWithOtp(
        phone: _phoneCtrl.text.trim(),
        proof: _proof!,
        newPin: pin,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = mapAnyError(
            error,
            fallback: 'تعذر تغيير الرمز. حاول مرة أخرى.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final awaitingOtp = _requestId != null && _proof == null;
    final choosingPin = _proof != null;
    return AlertDialog(
      title: Text(
        choosingPin
            ? 'اختر رمزًا جديدًا'
            : awaitingOtp
            ? 'أدخل رمز SMS'
            : 'نسيت الرمز الخاص بي',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!awaitingOtp && !choosingPin)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'رقم الهاتف',
                      hintText: '07XXXXXXXXX',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OtpDeliveryChannelSelector(
                    value: _channel,
                    enabled: !_busy,
                    onChanged: (value) => setState(() => _channel = value),
                  ),
                ],
              ),
            if (awaitingOtp) ...[
              Text(
                'أرسلنا رمز التحقق ${_channel.destinationLabel} إلى ${_phoneCtrl.text.trim()}',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _codeCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(
                  labelText: 'رمز OTP',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
              ),
              TextButton(
                onPressed: _busy || _retrySeconds > 0 ? null : _sendOtp,
                child: Text(
                  _retrySeconds > 0
                      ? 'إعادة الإرسال بعد $_retrySeconds ثانية'
                      : 'إعادة إرسال الرمز',
                ),
              ),
            ],
            if (choosingPin) ...[
              TextField(
                controller: _pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'الرمز الجديد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirmPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'تأكيد الرمز الجديد',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _busy
              ? null
              : choosingPin
              ? _savePin
              : awaitingOtp
              ? _verifyOtp
              : _sendOtp,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  choosingPin
                      ? 'حفظ'
                      : awaitingOtp
                      ? 'تحقق'
                      : 'موافق',
                ),
        ),
      ],
    );
  }
}
