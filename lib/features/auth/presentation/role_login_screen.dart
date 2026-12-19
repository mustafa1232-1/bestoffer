// ignore_for_file: deprecated_member_use

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/app_localizations_context.dart';
import '../../../core/i18n/locale_text.dart';
import '../../../core/settings/app_settings_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/maslaki_brand_mark.dart';
import '../../../core/widgets/maslaki_wordmark.dart';
import '../state/auth_controller.dart';
import 'mandatory_pin_change_screen.dart';
import 'owner_register_screen.dart';
import 'taxi_captain_register_screen.dart';

enum RoleLoginScope { owner, delivery, taxiCaptain }

class RoleLoginScreen extends ConsumerStatefulWidget {
  final RoleLoginScope scope;

  const RoleLoginScreen({super.key, required this.scope});

  @override
  ConsumerState<RoleLoginScreen> createState() => _RoleLoginScreenState();
}

class _RoleLoginScreenState extends ConsumerState<RoleLoginScreen> {
  final phoneCtrl = TextEditingController();
  final pinCtrl = TextEditingController();
  String? _phoneError;
  String? _pinError;

  @override
  void dispose() {
    phoneCtrl.dispose();
    pinCtrl.dispose();
    super.dispose();
  }

  String? _validatePhone(BuildContext context, String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      return context.l10n.authPhoneRequired;
    }
    final digitsOnly = normalized.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.length < 10) {
      return context.l10n.authPhoneIncomplete;
    }
    return null;
  }

  String? _validatePin(BuildContext context, String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      return context.l10n.authPinRequired;
    }
    if (!RegExp(r'^[0-9]{4,8}$').hasMatch(normalized)) {
      return context.l10n.authPinInvalidFormat;
    }
    return null;
  }

  Future<void> _submitLogin(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final l10n = context.l10n;
    FocusScope.of(context).unfocus();

    final phoneError = _validatePhone(context, phoneCtrl.text);
    final pinError = _validatePin(context, pinCtrl.text);
    setState(() {
      _phoneError = phoneError;
      _pinError = pinError;
    });
    if (phoneError != null || pinError != null) return;

    if (widget.scope == RoleLoginScope.owner) {
      await ref.read(secureStoreProvider).clear();
    }

    await ref
        .read(authControllerProvider.notifier)
        .login(phoneCtrl.text, pinCtrl.text);

    if (!mounted) return;
    final authAfter = ref.read(authControllerProvider);
    if (!authAfter.isAuthed && authAfter.error != null) {
      setState(() {
        _pinError = authAfter.error;
      });
      return;
    }

    final isValidRole = switch (widget.scope) {
      RoleLoginScope.owner => authAfter.isOwner,
      RoleLoginScope.delivery => authAfter.isDelivery,
      RoleLoginScope.taxiCaptain => authAfter.isTaxiCaptain,
    };

    if (isValidRole) {
      if (authAfter.user?.mustChangePin == true && mounted) {
        await navigator.push(
          MaterialPageRoute(
            builder: (_) => MandatoryPinChangeScreen(initialPin: pinCtrl.text),
          ),
        );
      }
      return;
    }

    if (authAfter.isAuthed) {
      await ref.read(authControllerProvider.notifier).logout();
      if (!mounted) return;
      final mismatch = switch (widget.scope) {
        RoleLoginScope.owner => l10n.authOwnerOnlyAppError,
        RoleLoginScope.delivery => l10n.authDeliveryOnlyAppError,
        RoleLoginScope.taxiCaptain => l10n.authTaxiCaptainOnlyAppError,
      };
      messenger.showSnackBar(SnackBar(content: Text(mismatch)));
    }
  }

  Future<void> _requestPinReset(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final phoneError = _validatePhone(context, phoneCtrl.text);
    if (phoneError != null) {
      setState(() => _phoneError = phoneError);
      return;
    }

    try {
      await ref
          .read(authControllerProvider.notifier)
          .requestPinReset(phoneCtrl.text);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'تم إرسال طلب إعادة تعيين الرمز. بعد موافقة الإدارة استخدم الرمز المؤقت 1234.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('تعذر إرسال الطلب، تحقق من الاتصال وحاول مرة أخرى.'),
        ),
      );
    }
  }

  String _title(BuildContext context) {
    final l10n = context.l10n;
    return switch (widget.scope) {
      RoleLoginScope.owner => l10n.storePortalWindowTitle,
      RoleLoginScope.delivery => l10n.deliveryAppTitle,
      RoleLoginScope.taxiCaptain => l10n.taxiCaptainAppTitle,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final auth = ref.watch(authControllerProvider);

    return Scaffold(
      body: Stack(
        children: [
          const _MeshBackground(),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: tokens.borderSubtle.withValues(alpha: 0.80),
                          ),
                          color: tokens.cardPrimary.withValues(alpha: 0.96),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 24,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Row(
                                children: [
                                  MaslakiBrandMark(size: 46, borderRadius: 14),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: MaslakiWordmark(
                                      arabicSize: 22,
                                      latinSize: 9.5,
                                      latinLetterSpacing: 3.6,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _title(context),
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 21,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: context.l10n.commonLanguage,
                                    icon: Icon(
                                      Icons.translate_rounded,
                                      color: tokens.textPrimary,
                                    ),
                                    onSelected: (code) {
                                      ref
                                          .read(
                                            appSettingsControllerProvider
                                                .notifier,
                                          )
                                          .setLocale(Locale(code));
                                    },
                                    itemBuilder: (menuContext) => [
                                      PopupMenuItem(
                                        value: 'ar',
                                        child: Text(
                                          menuContext.l10n.commonArabic,
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'en',
                                        child: Text(
                                          menuContext.l10n.commonEnglish,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Text(
                                context.l10n.authLoginTagline,
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                              _Field(
                                controller: phoneCtrl,
                                label: context.l10n.authPhoneLabel,
                                hint: '0770xxxxxxx',
                                keyboardType: TextInputType.phone,
                                textDirection: TextDirection.ltr,
                                errorText: _phoneError,
                                onChanged: (_) {
                                  if (_phoneError == null) return;
                                  setState(() => _phoneError = null);
                                },
                              ),
                              const SizedBox(height: 12),
                              _Field(
                                controller: pinCtrl,
                                label: context.l10n.authPinLabel,
                                hint: '****',
                                keyboardType: TextInputType.number,
                                obscure: true,
                                textDirection: TextDirection.ltr,
                                errorText: _pinError,
                                onChanged: (_) {
                                  if (_pinError == null) return;
                                  setState(() => _pinError = null);
                                },
                              ),
                              const SizedBox(height: 14),
                              if (auth.error != null && _pinError != auth.error)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(
                                    auth.error!,
                                    style: TextStyle(color: tokens.danger),
                                    textAlign: TextAlign.start,
                                  ),
                                ),
                              ElevatedButton(
                                onPressed: auth.loading
                                    ? null
                                    : () => _submitLogin(context),
                                child: auth.loading
                                    ? const SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(context.l10n.authLogin),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: auth.loading
                                    ? null
                                    : () => _requestPinReset(context),
                                child: Text(
                                  'نسيت الرمز الخاص بي',
                                  style: TextStyle(color: tokens.textPrimary),
                                ),
                              ),
                              const SizedBox(height: 4),
                              if (widget.scope == RoleLoginScope.owner)
                                _CreateAccountButton(
                                  label: context.l10n.authCreateOwnerAccount,
                                  builder: (_) => const OwnerRegisterScreen(),
                                ),
                              if (widget.scope == RoleLoginScope.taxiCaptain)
                                _CreateAccountButton(
                                  label: context.lt(
                                    ar: 'إنشاء حساب كابتن',
                                    en: 'Create a captain account',
                                  ),
                                  builder: (_) =>
                                      const TaxiCaptainRegisterScreen(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateAccountButton extends StatelessWidget {
  const _CreateAccountButton({required this.label, required this.builder});

  final String label;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return OutlinedButton.icon(
      key: const ValueKey('role-login-create-account'),
      style: OutlinedButton.styleFrom(
        foregroundColor: tokens.textPrimary,
        side: BorderSide(color: tokens.primaryAccent, width: 1.5),
        minimumSize: const Size.fromHeight(50),
      ),
      onPressed: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: builder)),
      icon: const Icon(Icons.person_add_alt_1_rounded),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final TextInputType keyboardType;
  final bool obscure;
  final TextDirection textDirection;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  const _Field({
    required this.controller,
    required this.label,
    required this.hint,
    required this.keyboardType,
    required this.textDirection,
    this.obscure = false,
    this.errorText,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Directionality(
      textDirection: textDirection,
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        obscureText: obscure,
        onChanged: onChanged,
        style: TextStyle(color: tokens.textPrimary),
        decoration: InputDecoration(
          labelText: label,
          errorText: errorText,
          hintText: hint,
          hintStyle: TextStyle(color: tokens.textMuted),
          labelStyle: TextStyle(color: tokens.textSecondary),
          filled: true,
          fillColor: tokens.surfacePrimary.withValues(alpha: 0.95),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: tokens.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: tokens.primaryAccent),
          ),
        ),
      ),
    );
  }
}

class _MeshBackground extends StatelessWidget {
  const _MeshBackground();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.expand();
  }
}
