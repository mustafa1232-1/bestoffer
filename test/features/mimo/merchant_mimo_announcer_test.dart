import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/mimo/merchant/merchant_mimo_announcer.dart';
import 'package:maslaki/features/notifications/models/app_notification_model.dart';

AppNotificationModel notification(String type, DateTime createdAt) =>
    AppNotificationModel(
      id: 1,
      orderId: 9,
      rideId: null,
      storyId: null,
      reelId: null,
      merchantId: 2,
      target: 'merchant_order_details',
      type: type,
      title: 'طلب جديد',
      body: null,
      payload: const {'requiresAction': true},
      isRead: false,
      createdAt: createdAt,
      readAt: null,
    );

void main() {
  test('merchant Mimo speaks only for a fresh new-order notification', () {
    final now = DateTime.utc(2026, 10, 22, 12);
    expect(
      isFreshMerchantMimoOrder(
        notification(
          'owner_new_order',
          now.subtract(const Duration(seconds: 20)),
        ),
        now: now,
      ),
      isTrue,
    );
    expect(
      isFreshMerchantMimoOrder(
        notification(
          'owner_new_order',
          now.subtract(const Duration(minutes: 3)),
        ),
        now: now,
      ),
      isFalse,
    );
    expect(
      isFreshMerchantMimoOrder(notification('order_status', now), now: now),
      isFalse,
    );
  });
}
