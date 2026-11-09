import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:maslaki/app_user_bootstrap.dart';
import 'package:maslaki/core/network/dio_client.dart';
import 'package:maslaki/core/notifications/local_notification_service.dart';
import 'package:maslaki/core/notifications/push_notification_service.dart';
import 'package:maslaki/core/realtime/maslaki_realtime_service.dart';
import 'package:maslaki/core/sections/section_availability_controller.dart';
import 'package:maslaki/core/settings/app_settings_controller.dart';
import 'package:maslaki/core/storage/secure_storage.dart';
import 'package:maslaki/core/theme/theme_preset.dart';
import 'package:maslaki/features/admin/ui/admin_dashboard_screen.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/presentation/login_screen.dart';
import 'package:maslaki/features/auth/presentation/mandatory_phone_verification_screen.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/features/customer/ui/customer_home_selector_screen.dart';
import 'package:maslaki/features/customer/ui/maslaki_user_shell.dart';
import 'package:maslaki/features/startup/ui/app_first_launch_screen.dart';
import 'package:maslaki/features/notifications/data/notifications_api.dart';
import 'package:maslaki/features/services/ui/maslaki_services_operations_screen.dart';
import 'package:maslaki/features/services/ui/service_provider_workspace_screen.dart';
import 'package:maslaki/features/startup/state/app_startup_controller.dart';

class _FakeAuthController extends AuthController {
  int logoutCalls = 0;

  _FakeAuthController(super.ref, AuthState initialState) {
    state = initialState;
  }

  @override
  Future<void> bootstrap() async {}

  @override
  Future<void> logout() async {
    logoutCalls += 1;
  }
}

class _MemorySecureStore extends SecureStore {
  final Map<String, String> _values = <String, String>{
    'device_id': 'test-device-id',
  };

  @override
  Future<String?> readString(String key) async => _values[key];

  @override
  Future<void> writeString(String key, String value) async {
    _values[key] = value;
  }
}

class _FakeStartupController extends AppStartupController {
  _FakeStartupController()
    : super(store: SecureStore(), dio: Dio(), initialFirstLaunchDone: true) {
    state = const AppStartupState(
      phase: AppStartupPhase.ready,
      initialized: true,
      error: null,
      attempts: 0,
    );
  }

  @override
  Future<void> bootstrap() async {}
}

class _FakeSettingsController extends AppSettingsController {
  _FakeSettingsController() : super(SecureStore(), storageScope: 'test') {
    state = AppSettingsState.initial().copyWith(
      locale: const Locale('en'),
      animationsEnabled: false,
      weatherEffectsEnabled: false,
      themePreset: AppThemePreset.midnightBlue,
      loaded: true,
    );
  }

  @override
  Future<void> bootstrap() async {}
}

class _FakeSectionAvailabilityController extends SectionAvailabilityController {
  _FakeSectionAvailabilityController(super.ref) {
    state = const SectionAvailabilityState(initialized: true);
  }

  @override
  Future<void> bootstrap() async {}

  @override
  Future<void> refresh({bool silent = false}) async {}
}

class _FakeLocalNotificationService extends LocalNotificationService {
  @override
  Stream<NotificationTapPayload> get tapStream =>
      const Stream<NotificationTapPayload>.empty();

  @override
  Future<void> initialize() async {}

  @override
  void dispose() {}
}

class _FakePushNotificationService extends PushNotificationService {
  _FakePushNotificationService()
    : super(
        api: NotificationsApi(Dio()),
        local: _FakeLocalNotificationService(),
        store: SecureStore(),
      );

  @override
  Stream<NotificationTapPayload> get tapStream =>
      const Stream<NotificationTapPayload>.empty();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> syncToken({required int userId}) async => true;

  @override
  Future<void> unregisterCurrentToken() async {}

  @override
  void dispose() {}
}

class _FakeMaslakiRealtimeService extends MaslakiRealtimeService {
  _FakeMaslakiRealtimeService() : super(Dio());

  @override
  Future<bool> bindAuthenticatedSession({bool force = false}) async => true;

  @override
  Future<void> clearSession() async {}

  @override
  Future<void> setAppActive(bool active) async {}
}

UserModel _customerUser({bool phoneVerified = true}) {
  return UserModel(
    id: 77,
    fullName: 'Customer User',
    phone: '07700000000',
    role: 'user',
    block: 'A1',
    buildingNumber: '11',
    apartment: '5',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: false,
    phoneVerified: phoneVerified,
    phoneVerificationRequired: false,
  );
}

UserModel _superAdminUser() {
  return UserModel(
    id: 78,
    fullName: 'Super Admin',
    phone: '07700000001',
    role: 'admin',
    block: 'A1',
    buildingNumber: '1',
    apartment: '1',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: true,
  );
}

UserModel _backofficeUserWithoutExplicitSuperFlag() {
  return UserModel(
    id: 79,
    fullName: 'Backoffice Admin',
    phone: '07700000001',
    role: 'admin',
    block: 'A1',
    buildingNumber: '1',
    apartment: '1',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: false,
  );
}

UserModel _serviceProviderUser() {
  return UserModel(
    id: 80,
    fullName: 'Service Provider',
    phone: '07770000000',
    role: 'service_provider',
    block: 'A1',
    buildingNumber: '2',
    apartment: '8',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: false,
  );
}

UserModel _maslakiServicesOperatorUser() {
  return UserModel(
    id: 82,
    fullName: 'Maslaki Services Operations',
    phone: '07800000002',
    role: 'service_provider',
    block: 'A1',
    buildingNumber: '1',
    apartment: '1',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: false,
    isServicesOperator: true,
  );
}

UserModel _staffUser() {
  return UserModel(
    id: 81,
    fullName: 'Ads Manager',
    phone: '07790000000',
    role: 'staff',
    block: 'A1',
    buildingNumber: '3',
    apartment: '9',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: false,
  );
}

void main() {
  test('external reel links resolve canonical and custom-scheme formats', () {
    expect(
      userExternalReelIdFromUri(Uri.parse('https://maslaki.app/r/42')),
      42,
    );
    expect(
      userExternalReelIdFromUri(Uri.parse('https://www.maslaki.app/reels/43')),
      43,
    );
    expect(
      userExternalReelIdFromUri(
        Uri.parse('https://maslaki.app/open?reelId=44'),
      ),
      44,
    );
    expect(
      userExternalReelIdFromUri(
        Uri.parse('https://bestoffer-production.up.railway.app/r/45'),
      ),
      45,
    );
    expect(
      userExternalReelIdFromUri(Uri.parse('maslaki-user://open/reel/45')),
      45,
    );
    expect(
      userExternalReelIdFromUri(Uri.parse('https://example.com/r/42')),
      isNull,
    );
  });

  testWidgets(
    'authenticated regular user lands on CustomerHomeSelectorScreen',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => _FakeAuthController(
                ref,
                AuthState(user: _customerUser(), token: 'user-token'),
              ),
            ),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(CustomerHomeSelectorScreen), findsOneWidget);

      // Unmount so the home ad-carousel's periodic timer is cancelled in its
      // dispose() before the test ends (Flutter 3.47's test binding flags a
      // still-pending timer otherwise).
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'unverified customer is blocked by mandatory phone verification after login',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => _FakeAuthController(
                ref,
                AuthState(
                  user: _customerUser(phoneVerified: false),
                  token: 'unverified-user-token',
                ),
              ),
            ),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(MandatoryPhoneVerificationScreen), findsOneWidget);
      expect(find.byType(CustomerHomeSelectorScreen), findsNothing);
      expect(find.byType(MaslakiUserShell), findsNothing);
    },
  );

  testWidgets(
    'authenticated super admin opens the admin dashboard from the user app',
    (tester) async {
      late _FakeAuthController authController;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) {
              authController = _FakeAuthController(
                ref,
                AuthState(user: _superAdminUser(), token: 'super-admin-token'),
              );
              return authController;
            }),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(AdminDashboardScreen), findsOneWidget);
      expect(find.byType(MaslakiUserShell), findsNothing);
      expect(find.byType(CustomerHomeSelectorScreen), findsNothing);
      expect(authController.logoutCalls, 0);
    },
  );

  testWidgets(
    'stale token without verified user opens login, not startup gate',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => _FakeAuthController(
                ref,
                const AuthState(token: 'stale-token'),
              ),
            ),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(AppFirstLaunchScreen), findsNothing);
      expect(find.byType(MaslakiUserShell), findsNothing);
      expect(find.byType(CustomerHomeSelectorScreen), findsNothing);
    },
  );

  testWidgets(
    'authenticated backoffice user with missing explicit super flag opens the admin dashboard',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => _FakeAuthController(
                ref,
                AuthState(
                  user: _backofficeUserWithoutExplicitSuperFlag(),
                  token: 'backoffice-token',
                ),
              ),
            ),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(AdminDashboardScreen), findsOneWidget);
      expect(find.byType(MaslakiUserShell), findsNothing);
      expect(find.byType(CustomerHomeSelectorScreen), findsNothing);
    },
  );

  testWidgets(
    'authenticated staff user opens the admin dashboard from the user app',
    (tester) async {
      late _FakeAuthController authController;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) {
              authController = _FakeAuthController(
                ref,
                AuthState(user: _staffUser(), token: 'staff-token'),
              );
              return authController;
            }),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(AdminDashboardScreen), findsOneWidget);
      expect(find.byType(MaslakiUserShell), findsNothing);
      expect(find.byType(CustomerHomeSelectorScreen), findsNothing);
      expect(authController.logoutCalls, 0);
    },
  );

  testWidgets(
    'authenticated service provider stays signed in and reaches the user shell',
    (tester) async {
      late _FakeAuthController authController;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) {
              authController = _FakeAuthController(
                ref,
                AuthState(
                  user: _serviceProviderUser(),
                  token: 'service-provider-token',
                ),
              );
              return authController;
            }),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(CustomerHomeSelectorScreen), findsOneWidget);
      expect(find.byType(MaslakiUserShell), findsOneWidget);
      expect(authController.logoutCalls, 0);

      // Unmount so the home ad-carousel's periodic timer is cancelled in its
      // dispose() before the test ends (Flutter 3.47's test binding flags a
      // still-pending timer otherwise).
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Maslaki services operator is isolated to the operations screen',
    (tester) async {
      late _FakeAuthController authController;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) {
              authController = _FakeAuthController(
                ref,
                AuthState(
                  user: _maslakiServicesOperatorUser(),
                  token: 'services-operator-token',
                ),
              );
              return authController;
            }),
            dioClientProvider.overrideWithValue(
              DioClient(_MemorySecureStore()),
            ),
            appStartupControllerProvider.overrideWith(
              (ref) => _FakeStartupController(),
            ),
            appSettingsControllerProvider.overrideWith(
              (ref) => _FakeSettingsController(),
            ),
            sectionAvailabilityControllerProvider.overrideWith(
              (ref) => _FakeSectionAvailabilityController(ref),
            ),
            maslakiRealtimeServiceProvider.overrideWithValue(
              _FakeMaslakiRealtimeService(),
            ),
            localNotificationsProvider.overrideWithValue(
              _FakeLocalNotificationService(),
            ),
            pushNotificationsProvider.overrideWithValue(
              _FakePushNotificationService(),
            ),
          ],
          child: const MaslakiApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(MaslakiServicesOperationsScreen), findsOneWidget);
      expect(find.byType(MaslakiUserShell), findsNothing);
      expect(find.byType(CustomerHomeSelectorScreen), findsNothing);
      expect(find.byType(AdminDashboardScreen), findsNothing);
      expect(find.text('استقبال الطلبات'), findsOneWidget);
      expect(find.text('نشر وإدارة الخدمات'), findsOneWidget);

      await tester.tap(find.text('نشر وإدارة الخدمات'));
      await tester.pump();

      expect(find.byType(ServiceProviderWorkspaceScreen), findsOneWidget);
      expect(find.text('خدمة جديدة'), findsOneWidget);
      expect(find.byType(MaslakiUserShell), findsNothing);
      expect(find.byType(AdminDashboardScreen), findsNothing);
      expect(authController.logoutCalls, 0);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
