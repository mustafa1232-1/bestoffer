import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/auth_controller.dart';
import '../domain/auth_input_normalizer.dart';
import 'otp_proof_dialog.dart';

class MandatoryPhoneVerificationScreen extends ConsumerStatefulWidget {
  const MandatoryPhoneVerificationScreen({super.key, this.allowLogout = true});

  final bool allowLogout;

  @override
  ConsumerState<MandatoryPhoneVerificationScreen> createState() =>
      _MandatoryPhoneVerificationScreenState();
}

class _MandatoryPhoneVerificationScreenState
    extends ConsumerState<MandatoryPhoneVerificationScreen> {
  final _phoneController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  String _normalizedPhone(String value) => normalizeIraqiPhoneForAuth(value);

  Future<void> _verify() async {
    final user = ref.read(authControllerProvider).user;
    if (user == null || _busy) return;
    final enteredPhone = _normalizedPhone(_phoneController.text);
    final accountPhone = _normalizedPhone(user.phone);
    final phoneIssue = validateIraqiPhoneForAuth(_phoneController.text);
    if (phoneIssue != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(iraqiPhoneValidationMessageAr(phoneIssue))),
      );
      return;
    }
    if (enteredPhone != accountPhone) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اكتب رقم الهاتف المسجل في حسابك بصورة صحيحة.'),
        ),
      );
      return;
    }
    final proof = await showOtpProofDialog(
      context: context,
      ref: ref,
      phone: enteredPhone,
      purpose: 'phone_verify',
      title: 'تأكيد رقم حسابك',
    );
    if (proof == null || !mounted) return;
    setState(() => _busy = true);
    final ok = await ref
        .read(authControllerProvider.notifier)
        .completePhoneVerification(proof);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      final error = ref.read(authControllerProvider).error;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error ?? 'تعذر تأكيد الرقم.')));
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.verified_user_rounded, size: 72),
                  const SizedBox(height: 20),
                  Text(
                    'تأكيد رقم الهاتف',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'لحماية حسابك، اكتب رقم الهاتف المسجل ثم أكّده مرة واحدة برسالة SMS.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(
                      labelText: 'رقم الهاتف المسجل',
                      hintText: '07XXXXXXXXX',
                      prefixIcon: Icon(Icons.phone_rounded),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _busy ? null : _verify,
                    icon: const Icon(Icons.chat_rounded),
                    label: Text(_busy ? 'جاري التحقق...' : 'إرسال رمز SMS'),
                  ),
                  if (widget.allowLogout)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => ref
                                .read(authControllerProvider.notifier)
                                .logout(),
                      child: const Text('تسجيل الخروج'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
