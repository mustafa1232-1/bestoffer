import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/notifications/local_notification_service.dart';
import 'package:maslaki/core/notifications/notification_navigation.dart';
import 'package:maslaki/core/platform/ios_store_policy.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';

AuthState _customer() => AuthState(
  user: UserModel(
    id: 1,
    fullName: 'Customer',
    phone: '07700000001',
    role: 'user',
    block: 'A',
    buildingNumber: '1',
    apartment: '1',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'ar',
    isSuperAdmin: false,
  ),
  token: 'token',
);

void main() {
  // Social and jobs are switched off in the app; check their routes as on.
  setUp(() => debugSwitchedOffFeaturesOverride = true);
  tearDown(() => debugSwitchedOffFeaturesOverride = null);

  test('marketing targets open their exact customer page', () {
    const expectations = <String, NotificationScreen>{
      'customer_home': NotificationScreen.customerHome,
      'phone_verification': NotificationScreen.phoneVerification,
      'customer_shopping': NotificationScreen.customerShopping,
      'customer_offers': NotificationScreen.customerShopping,
      'customer_orders': NotificationScreen.customerOrders,
      'social_home': NotificationScreen.socialHome,
      'social_reels': NotificationScreen.socialReels,
      'taxi_map': NotificationScreen.taxiMap,
      'services_marketplace': NotificationScreen.servicesMarketplace,
      'jobs_my_applications': NotificationScreen.jobsMyApplications,
    };

    for (final entry in expectations.entries) {
      final destination = NotificationNavigation.resolveDestination(
        auth: _customer(),
        payload: NotificationTapPayload(
          type: 'marketing.campaign',
          target: entry.key,
          appSurface: 'user',
          roleScope: 'customer',
          targetModule: 'customer',
        ),
      );
      expect(destination?.screen, entry.value, reason: entry.key);
    }
  });

  test('merchant marketing notification opens the selected store', () {
    final destination = NotificationNavigation.resolveDestination(
      auth: _customer(),
      payload: const NotificationTapPayload(
        type: 'marketing.campaign',
        target: 'customer_merchant',
        targetEntity: 'merchant',
        entityId: 42,
        appSurface: 'user',
        roleScope: 'customer',
        targetModule: 'customer',
      ),
    );

    expect(destination?.screen, NotificationScreen.customerMerchant);
    expect(destination?.id, 42);
  });

  test('product marketing notification keeps merchant and product ids', () {
    final destination = NotificationNavigation.resolveDestination(
      auth: _customer(),
      payload: const NotificationTapPayload(
        type: 'marketing.campaign',
        target: 'customer_product',
        targetEntity: 'product',
        entityId: 99,
        scopeType: 'merchant',
        scopeCode: '42',
        appSurface: 'user',
        roleScope: 'customer',
        targetModule: 'customer',
      ),
    );

    expect(destination?.screen, NotificationScreen.customerProduct);
    expect(destination?.id, 42);
    expect(destination?.extra, 99);
  });

  test('notice-only marketing notification opens notification inbox', () {
    final destination = NotificationNavigation.resolveDestination(
      auth: _customer(),
      payload: const NotificationTapPayload(
        type: 'marketing.campaign',
        target: 'notice_only',
        appSurface: 'user',
        roleScope: 'customer',
        targetModule: 'customer',
      ),
    );

    expect(destination?.screen, NotificationScreen.notifications);
  });
}
