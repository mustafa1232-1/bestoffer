import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:maslaki/core/files/local_image_file.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/presentation/register_screen.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/l10n/app_localizations.dart';

class _RecordingAuthController extends AuthController {
  _RecordingAuthController(
    super.ref, {
    this.authenticateOnRegister = false,
    this.recoverCreatedAccount = false,
  });

  final bool authenticateOnRegister;
  final bool recoverCreatedAccount;

  Map<String, dynamic>? submitted;
  String? loginPhone;
  String? loginPin;

  @override
  Future<void> register(
    Map<String, dynamic> dto, {
    LocalImageFile? imageFile,
  }) async {
    submitted = Map<String, dynamic>.from(dto);
    if (authenticateOnRegister) {
      state = AuthState(
        token: 'registered-session-token',
        user: UserModel(
          id: 901,
          fullName: '${dto['fullName']}',
          phone: '${dto['phone']}',
          role: 'user',
          block: '${dto['block']}',
          buildingNumber: '${dto['buildingNumber']}',
          apartment: '${dto['apartment']}',
          imageUrl: null,
          workTitle: null,
          workCompany: null,
          preferredLocale: 'ar',
          isSuperAdmin: false,
          phoneVerified: true,
        ),
      );
    } else if (recoverCreatedAccount) {
      state = const AuthState(
        error: 'Phone verification was already used.',
        errorCode: 'OTP_PROOF_USED_OR_EXPIRED',
      );
    }
  }

  @override
  Future<void> login(String phone, String pin) async {
    loginPhone = phone;
    loginPin = pin;
    if (!recoverCreatedAccount) return;
    state = AuthState(
      token: 'recovered-session-token',
      user: UserModel(
        id: 902,
        fullName: '${submitted?['fullName']}',
        phone: phone,
        role: 'user',
        block: '${submitted?['block']}',
        buildingNumber: '${submitted?['buildingNumber']}',
        apartment: '${submitted?['apartment']}',
        imageUrl: null,
        workTitle: null,
        workCompany: null,
        preferredLocale: 'ar',
        isSuperAdmin: false,
        phoneVerified: true,
      ),
    );
  }
}

Finder _stringDropdowns() {
  return find.byWidgetPredicate(
    (widget) => widget is DropdownButtonFormField<String>,
  );
}

Future<void> _fillAndSubmitRegistration(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(0), 'Test User');
  await tester.enterText(find.byType(TextField).at(1), '07700000000');
  await tester.enterText(find.byType(TextField).at(2), '1234');

  await tester.tap(_stringDropdowns().at(0));
  await tester.pumpAndSettle();
  await tester.tap(find.text('A').last);
  await tester.pumpAndSettle();

  await tester.tap(_stringDropdowns().at(2));
  await tester.pumpAndSettle();
  await tester.tap(find.text('A101').last);
  await tester.pumpAndSettle();

  await tester.tap(_stringDropdowns().at(3));
  await tester.pumpAndSettle();
  await tester.tap(find.text('G01').last);
  await tester.pumpAndSettle();

  await tester.tap(find.byType(Checkbox).first);
  await tester.pumpAndSettle();

  await tester.ensureVisible(find.text('Create Account').last);
  await tester.tap(find.text('Create Account').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'register submits without requesting or inventing location coordinates',
    (tester) async {
      late _RecordingAuthController controller;
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => controller = _RecordingAuthController(ref),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: RegisterScreen(
              otpProofRequester: (_) async => 'verified-test-proof',
            ),
          ),
        ),
      );

      await _fillAndSubmitRegistration(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(RegisterScreen), findsOneWidget);
      expect(controller.submitted, isNotNull);
      expect(controller.submitted, isNot(contains('latitude')));
      expect(controller.submitted, isNot(contains('longitude')));
      expect(controller.submitted?['otpProof'], 'verified-test-proof');
    },
  );

  testWidgets('successful OTP registration closes registration route', (
    tester,
  ) async {
    late _RecordingAuthController controller;
    tester.view.physicalSize = const Size(1400, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            (ref) => controller = _RecordingAuthController(
              ref,
              authenticateOnRegister: true,
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RegisterScreen(
                    otpProofRequester: (_) async => 'verified-test-proof',
                  ),
                ),
              ),
              child: const Text('Open registration'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open registration'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);

    await _fillAndSubmitRegistration(tester);

    expect(controller.submitted?['otpProof'], 'verified-test-proof');
    expect(controller.state.isAuthed, isTrue);
    expect(find.byType(RegisterScreen), findsNothing);
    expect(find.text('Open registration'), findsOneWidget);
  });

  testWidgets(
    'duplicate submit after successful registration recovers session and closes route',
    (tester) async {
      late _RecordingAuthController controller;
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => controller = _RecordingAuthController(
                ref,
                recoverCreatedAccount: true,
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RegisterScreen(
                      otpProofRequester: (_) async => 'verified-test-proof',
                    ),
                  ),
                ),
                child: const Text('Open registration'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open registration'));
      await tester.pumpAndSettle();
      await _fillAndSubmitRegistration(tester);

      expect(controller.loginPhone, '07700000000');
      expect(controller.loginPin, '1234');
      expect(controller.state.isAuthed, isTrue);
      expect(find.byType(RegisterScreen), findsNothing);
    },
  );
}
