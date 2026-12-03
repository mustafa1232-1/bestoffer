class NotificationRouteSpec {
  final String targetModule;
  final String targetScreen;
  final String fallbackScreen;
  final Set<String> allowedRoleScopes;
  final Set<String> expectedPayloadKeys;

  const NotificationRouteSpec({
    required this.targetModule,
    required this.targetScreen,
    required this.fallbackScreen,
    this.allowedRoleScopes = const <String>{},
    this.expectedPayloadKeys = const <String>{},
  });
}

class NotificationTypeRegistry {
  static NotificationRouteSpec resolve({
    required String type,
    required String target,
    required String targetModule,
    required String roleScope,
  }) {
    final normalizedType = type.trim().toLowerCase();
    final normalizedTarget = target.trim().toLowerCase();
    final normalizedModule = targetModule.trim().toLowerCase();
    final normalizedRole = roleScope.trim().toLowerCase();

    if (normalizedTarget == 'admin_emergency_request') {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_emergency_request',
        fallbackScreen: 'admin_emergency_request',
        allowedRoleScopes: {'admin', 'super_admin', 'deputy_admin', 'staff'},
        expectedPayloadKeys: {'requestId'},
      );
    }
    if (normalizedTarget == 'domino_event' ||
        normalizedType == 'domino_event') {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'domino_event',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'eventId'},
      );
    }
    if (normalizedType == 'game_tournament' ||
        normalizedTarget.startsWith('game_tournament')) {
      return NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: normalizedTarget.startsWith('game_tournament')
            ? normalizedTarget
            : 'game_tournament',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: const {'user', 'customer'},
        expectedPayloadKeys: const {},
      );
    }
    if (normalizedTarget == 'chathab_event' ||
        normalizedType == 'chathab_event') {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'chathab_event',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'eventId'},
      );
    }
    if (normalizedTarget == 'domino_invite' ||
        normalizedType == 'domino_invite') {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'domino_invite',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'roomId'},
      );
    }
    if (normalizedTarget == 'customer_emergency_request') {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'customer_emergency_request',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'requestId'},
      );
    }

    if (normalizedTarget == 'admin_support_ticket' ||
        normalizedType == 'admin_support_ticket_created') {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_support_ticket',
        fallbackScreen: 'admin_support',
        allowedRoleScopes: {'admin', 'super_admin', 'deputy_admin', 'staff'},
        expectedPayloadKeys: {'ticketId'},
      );
    }

    if (normalizedType == 'delivery_order_available' ||
        normalizedType == 'delivery_order_offer' ||
        normalizedType == 'courier_order_offer') {
      return const NotificationRouteSpec(
        targetModule: 'courier',
        targetScreen: 'courier_orders_current',
        fallbackScreen: 'courier_notifications',
        allowedRoleScopes: {'courier', 'delivery'},
        expectedPayloadKeys: {'orderId', 'merchantId'},
      );
    }

    if (normalizedType == 'courier_reconciliation_approved' ||
        normalizedType == 'courier_reconciliation_rejected' ||
        normalizedTarget == 'courier_reconciliation') {
      return const NotificationRouteSpec(
        targetModule: 'courier',
        targetScreen: 'courier_reconciliation',
        fallbackScreen: 'courier_notifications',
        allowedRoleScopes: {'courier', 'delivery'},
        expectedPayloadKeys: {'orderId'},
      );
    }

    if (normalizedTarget == 'admin_live_carts' ||
        normalizedType.startsWith('admin_live_cart_')) {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_live_carts',
        fallbackScreen: 'admin_live_carts',
        allowedRoleScopes: {'admin', 'deputy_admin', 'staff'},
        expectedPayloadKeys: {'liveCartId'},
      );
    }

    if (normalizedTarget == 'admin_order_details' ||
        normalizedTarget == 'admin_orders' ||
        normalizedTarget == 'admin_orders_monitoring' ||
        normalizedType == 'admin_order_created' ||
        normalizedType.startsWith('admin.order.')) {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_order_details',
        fallbackScreen: 'admin_orders_monitoring',
        allowedRoleScopes: {'admin', 'deputy_admin', 'staff'},
        expectedPayloadKeys: {'orderId'},
      );
    }

    if (normalizedTarget == 'admin_taxi_ride_details' ||
        normalizedTarget == 'admin_taxi_rides' ||
        normalizedTarget == 'admin_taxi_rides_monitoring' ||
        normalizedType == 'admin_taxi_ride_requested' ||
        normalizedType.startsWith('admin.taxi.ride.')) {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_taxi_ride_details',
        fallbackScreen: 'admin_taxi_rides',
        allowedRoleScopes: {'admin', 'deputy_admin', 'staff'},
        expectedPayloadKeys: {'rideId'},
      );
    }

    if (normalizedType.startsWith('order.revision.')) {
      if (normalizedRole == 'owner' || normalizedRole == 'merchant') {
        return const NotificationRouteSpec(
          targetModule: 'merchant',
          targetScreen: 'order_revision',
          fallbackScreen: 'merchant_notifications',
          allowedRoleScopes: {'owner', 'merchant'},
          expectedPayloadKeys: {'orderId', 'revisionId'},
        );
      }
      if (normalizedRole == 'delivery' || normalizedRole == 'courier') {
        return const NotificationRouteSpec(
          targetModule: 'courier',
          targetScreen: 'order_revision',
          fallbackScreen: 'courier_notifications',
          allowedRoleScopes: {'delivery', 'courier'},
          expectedPayloadKeys: {'orderId', 'revisionId'},
        );
      }
      if (normalizedRole == 'admin' || normalizedRole == 'agent') {
        return const NotificationRouteSpec(
          targetModule: 'admin',
          targetScreen: 'order_revision',
          fallbackScreen: 'admin_requests_inbox',
          allowedRoleScopes: {'admin', 'deputy_admin'},
          expectedPayloadKeys: {'orderId', 'revisionId', 'ticketId'},
        );
      }
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'order_revision',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'orderId', 'revisionId'},
      );
    }

    if (normalizedType == 'delivery_order_ready_for_pickup' ||
        normalizedType == 'delivery_order_assigned' ||
        normalizedType == 'delivery_order_removed' ||
        normalizedType == 'delivery_order_reassigned' ||
        normalizedType == 'delivery_assigned_by_owner' ||
        normalizedType.startsWith('courier.') ||
        normalizedType.startsWith('courier_')) {
      if (normalizedType.contains('competition')) {
        return const NotificationRouteSpec(
          targetModule: 'courier',
          targetScreen: 'courier_competitions',
          fallbackScreen: 'courier_notifications',
          allowedRoleScopes: {'courier', 'delivery'},
        );
      }
      return const NotificationRouteSpec(
        targetModule: 'courier',
        targetScreen: 'courier_orders_current',
        fallbackScreen: 'courier_notifications',
        allowedRoleScopes: {'courier', 'delivery'},
        expectedPayloadKeys: {'orderId'},
      );
    }

    if (normalizedType == 'taxi_ride_requested' ||
        normalizedType == 'taxi_trip_offer' ||
        normalizedType == 'taxi.request.new' ||
        normalizedType.startsWith('taxi.request.') ||
        normalizedType.startsWith('taxi_ride_requested') ||
        normalizedType.startsWith('taxi_trip_offer') ||
        normalizedType.startsWith('taxi.trip.offer')) {
      return const NotificationRouteSpec(
        targetModule: 'taxi',
        targetScreen: 'taxi_trips_new',
        fallbackScreen: 'taxi_notifications',
        allowedRoleScopes: {'taxi_captain', 'taxi'},
        expectedPayloadKeys: {'rideId'},
      );
    }

    if (normalizedType == 'taxi.ride.requested' ||
        normalizedType == 'taxi_ride.requested' ||
        normalizedType == 'taxi_new_request' ||
        normalizedType.startsWith('taxi.ride.requested')) {
      return const NotificationRouteSpec(
        targetModule: 'taxi',
        targetScreen: 'taxi_trips_new',
        fallbackScreen: 'taxi_notifications',
        allowedRoleScopes: {'taxi_captain', 'taxi'},
        expectedPayloadKeys: {'rideId'},
      );
    }

    if ((normalizedType.startsWith('taxi.') ||
            normalizedType.startsWith('taxi_')) &&
        (normalizedType.contains('competition') ||
            normalizedType.contains('contest') ||
            normalizedType.contains('loyalty'))) {
      return const NotificationRouteSpec(
        targetModule: 'taxi',
        targetScreen: 'taxi_competitions',
        fallbackScreen: 'taxi_notifications',
        allowedRoleScopes: {'taxi_captain', 'taxi'},
      );
    }

    if (normalizedType == 'taxi_offer_received' ||
        normalizedType == 'taxi_counter_offer_received' ||
        normalizedType == 'taxi_offer_accepted' ||
        normalizedType == 'taxi_offer_rejected' ||
        normalizedType == 'taxi_ride_assigned' ||
        normalizedType == 'taxi_ride_unavailable' ||
        normalizedType == 'taxi_captain_arrived' ||
        normalizedType == 'taxi_ride_started' ||
        normalizedType == 'taxi_ride_completed' ||
        normalizedType == 'taxi_ride_canceled' ||
        normalizedType == 'taxi_chat_message' ||
        normalizedType.startsWith('taxi.offer.') ||
        normalizedType.startsWith('taxi.ride.')) {
      return const NotificationRouteSpec(
        targetModule: 'taxi',
        targetScreen: 'taxi_live',
        fallbackScreen: 'taxi_notifications',
        allowedRoleScopes: {'user', 'customer', 'taxi_captain', 'taxi'},
        expectedPayloadKeys: {'rideId'},
      );
    }

    if (normalizedType == 'car_listing' ||
        normalizedType.startsWith('car.listing.')) {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'car_listing',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'listingId'},
      );
    }

    if (normalizedType == 'real_estate_listing' ||
        normalizedType.startsWith('real_estate_listing.')) {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'real_estate_listing',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
        expectedPayloadKeys: {'listingId'},
      );
    }

    if (normalizedType.contains('merchant_payment') ||
        normalizedType.startsWith('owner_payment_request') ||
        normalizedType.contains('merchant_settlement') ||
        normalizedType.contains('merchant_receivable')) {
      return const NotificationRouteSpec(
        targetModule: 'merchant',
        targetScreen: 'merchant_receivables',
        fallbackScreen: 'merchant_notifications',
        allowedRoleScopes: {'owner', 'merchant'},
      );
    }

    if (normalizedType.contains('admin_payment') ||
        normalizedType.startsWith('admin_merchant_payment') ||
        normalizedType.contains('admin_settlement') ||
        normalizedType.contains('admin_receivable')) {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_payment_requests',
        fallbackScreen: 'admin_requests_inbox',
        allowedRoleScopes: {'admin', 'deputy_admin'},
      );
    }

    if (normalizedType.startsWith('taxi.') ||
        normalizedType.startsWith('taxi_')) {
      return const NotificationRouteSpec(
        targetModule: 'taxi',
        targetScreen: 'taxi_trips_current',
        fallbackScreen: 'taxi_notifications',
        allowedRoleScopes: {'taxi_captain', 'taxi'},
      );
    }

    if (normalizedType.startsWith('merchant.') ||
        normalizedType.startsWith('merchant_') ||
        normalizedType.startsWith('owner.')) {
      return const NotificationRouteSpec(
        targetModule: 'merchant',
        targetScreen: 'merchant_orders_current',
        fallbackScreen: 'merchant_notifications',
        allowedRoleScopes: {'owner', 'merchant'},
      );
    }

    if (normalizedType.startsWith('admin.') ||
        normalizedType.startsWith('admin_')) {
      if (normalizedType.contains('competition')) {
        return const NotificationRouteSpec(
          targetModule: 'admin',
          targetScreen: 'admin_competitions',
          fallbackScreen: 'admin_requests_inbox',
          allowedRoleScopes: {'admin', 'deputy_admin'},
        );
      }
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_requests_inbox',
        fallbackScreen: 'admin_requests_inbox',
        allowedRoleScopes: {'admin', 'deputy_admin'},
      );
    }

    if (normalizedType == 'order_status_update' ||
        normalizedType.contains('customer_order') ||
        normalizedType.contains('delivery_arrived')) {
      return const NotificationRouteSpec(
        targetModule: 'customer',
        targetScreen: 'order_tracking',
        fallbackScreen: 'customer_notifications',
        allowedRoleScopes: {'user', 'customer'},
      );
    }

    if (normalizedModule == 'courier' ||
        normalizedTarget.startsWith('courier_') ||
        normalizedRole == 'courier' ||
        normalizedRole == 'delivery') {
      return const NotificationRouteSpec(
        targetModule: 'courier',
        targetScreen: 'courier_orders_current',
        fallbackScreen: 'courier_notifications',
        allowedRoleScopes: {'courier', 'delivery'},
      );
    }

    if (normalizedModule == 'taxi' ||
        normalizedTarget.startsWith('taxi_') ||
        normalizedRole == 'taxi' ||
        normalizedRole == 'taxi_captain') {
      return const NotificationRouteSpec(
        targetModule: 'taxi',
        targetScreen: 'taxi_trips_current',
        fallbackScreen: 'taxi_notifications',
        allowedRoleScopes: {'taxi', 'taxi_captain'},
      );
    }

    if (normalizedModule == 'merchant' ||
        normalizedTarget.startsWith('merchant_') ||
        normalizedRole == 'owner' ||
        normalizedRole == 'merchant') {
      return const NotificationRouteSpec(
        targetModule: 'merchant',
        targetScreen: 'merchant_dashboard',
        fallbackScreen: 'merchant_notifications',
        allowedRoleScopes: {'owner', 'merchant'},
      );
    }

    if (normalizedModule == 'admin' || normalizedTarget.startsWith('admin_')) {
      return const NotificationRouteSpec(
        targetModule: 'admin',
        targetScreen: 'admin_dashboard',
        fallbackScreen: 'admin_requests_inbox',
        allowedRoleScopes: {'admin', 'deputy_admin'},
      );
    }

    return const NotificationRouteSpec(
      targetModule: 'customer',
      targetScreen: 'notifications',
      fallbackScreen: 'notifications',
    );
  }
}
