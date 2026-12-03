import 'package:maslaki/core/notifications/local_notification_service.dart';
import 'package:maslaki/core/notifications/notification_navigation.dart';
import 'package:maslaki/features/admin/data/admin_api.dart';
import 'package:maslaki/features/admin/state/admin_controller.dart';
import 'package:maslaki/features/admin/ui/admin_live_carts_screen.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends AdminApi {
  _Api() : super(Dio());

  List<Map<String, dynamic>> carts = [];
  Object? error;
  int calls = 0;
  bool couriers = false;
  bool superAdmin = false;
  Object? handlingError;
  final handling = <(int, bool)>[];

  @override
  Future<Map<String, dynamic>> liveCarts({
    String scope = 'active',
    String? stage,
    int limit = 50,
  }) async {
    calls += 1;
    if (error != null) throw error!;
    return {
      'enabled': true,
      'counters': {'activeCarts': 1, 'seriousCarts': 0, 'cartsAtCheckout': 1},
      'carts': carts,
      'serverTime': DateTime.now().toUtc().toIso8601String(),
    };
  }

  @override
  Future<Map<String, dynamic>> myPermissions() async => {
    'wildcard': false,
    'isSuperAdmin': superAdmin,
    'permissions': [
      if (couriers) {'key': 'delivery.couriers.read', 'scope': 'all'},
    ],
  };

  @override
  Future<Map<String, dynamic>> setLiveCartHandling(
    int cartId, {
    required bool handled,
  }) async {
    if (handlingError != null) throw handlingError!;
    handling.add((cartId, handled));
    carts = [_cart(handledBy: handled ? 'سارة' : null, mine: handled)];
    return carts.first;
  }

  @override
  Future<Map<String, dynamic>> liveCart(int cartId) async => carts.first;

  @override
  Future<Map<String, dynamic>> liveCartStats({int days = 14}) async => {
    'days': days,
    'stages': [
      {'stage': 'browsing', 'total': 0, 'converted': 0, 'conversionRate': null},
      {
        'stage': 'checkout',
        'total': 10,
        'converted': 8,
        'conversionRate': 80,
        'medianSecondsToOrder': 90,
      },
    ],
  };
}

Map<String, dynamic> _cart({
  String? handledBy,
  bool mine = false,
  String stage = 'checkout',
  bool opened = true,
}) => {
  'handledByName': handledBy,
  'handledByMe': mine,
  'openedAt': opened ? DateTime.now().toUtc().toIso8601String() : null,
  'id': 3,
  'status': 'active',
  'stage': stage,
  'customerName': 'علي',
  'customerBlock': 'A1',
  'customerBuilding': '12',
  'deliveredOrders': 2,
  'cancelledOrders': 0,
  'itemsCount': 3,
  'estimatedSubtotal': 15000,
  'lastActivityAt': DateTime.now().toUtc().toIso8601String(),
  'orderIds': const [],
  'stores': [
    {
      'merchantId': 9,
      'merchantName': 'روزا',
      'items': [
        {'productId': 5, 'productName': 'برجر', 'quantity': 3},
      ],
    },
  ],
  'events': [
    {
      'action': 'restored',
      'productName': 'كولا',
      'quantityBefore': 0,
      'quantityAfter': 1,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    },
  ],
};

Future<void> _pump(WidgetTester t, _Api api) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [adminApiProvider.overrideWithValue(api)],
      child: const MaterialApp(
        locale: Locale('ar'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: AdminLiveCartsScreen(),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump();
}

Future<void> _close(WidgetTester t) async =>
    t.pumpWidget(const SizedBox.shrink());

void main() {
  for (final size in const [Size(360, 800), Size(1280, 800)]) {
    testWidgets('shows a cart and refreshes itself at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = _Api()..carts = [_cart()];
      await _pump(t, api);
      expect(t.takeException(), isNull);
      expect(find.text('علي'), findsOneWidget);
      expect(find.text('3× برجر'), findsOneWidget);
      expect(find.textContaining('كولا'), findsOneWidget);
      final before = api.calls;
      await t.pump(const Duration(seconds: 6));
      expect(api.calls, greaterThan(before));
      await _close(t);
    });
  }

  testWidgets('following a cart and releasing it', (t) async {
    final api = _Api()..carts = [_cart()];
    await _pump(t, api);
    await t.tap(find.byKey(const ValueKey('handle-3')));
    await t.pump();
    await t.pump();
    expect(api.handling, [(3, true)]);
    expect(find.byKey(const ValueKey('handle-3')), findsNothing);
    await t.tap(find.byKey(const ValueKey('release-3')));
    await t.pump();
    await t.pump();
    expect(api.handling.last, (3, false));
    expect(find.byKey(const ValueKey('handle-3')), findsOneWidget);
    await _close(t);
  });

  testWidgets("a colleague's cart shows the name; only super admin releases", (
    t,
  ) async {
    for (final superAdmin in [false, true]) {
      await _pump(
        t,
        _Api()
          ..superAdmin = superAdmin
          ..carts = [_cart(handledBy: 'سارة')],
      );
      expect(find.textContaining('سارة'), findsOneWidget);
      expect(find.byKey(const ValueKey('handle-3')), findsNothing);
      expect(
        find.byKey(const ValueKey('release-3')),
        superAdmin ? findsOneWidget : findsNothing,
      );
      await _close(t);
    }
  });

  testWidgets('losing the race names the colleague', (t) async {
    final request = RequestOptions();
    final api = _Api()
      ..carts = [_cart()]
      ..handlingError = DioException.badResponse(
        statusCode: 409,
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 409,
          data: {
            'message': 'LIVE_CART_HANDLED_BY_OTHER',
            'details': {'handledByName': 'سارة'},
          },
        ),
      );
    await _pump(t, api);
    await t.tap(find.byKey(const ValueKey('handle-3')));
    await t.pump();
    await t.pump();
    expect(find.textContaining('سارة'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await _close(t);
  });

  testWidgets('serious carts say why', (t) async {
    for (final opened in [true, false]) {
      await _pump(t, _Api()..carts = [_cart(stage: 'serious', opened: opened)]);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (opened
                      ? ['🟠 فتح السلة', '🟠 Opened the cart']
                      : ['🟠 بقى دقيقة', '🟠 Stayed a minute'])
                  .contains(w.data),
        ),
        findsOneWidget,
      );
      await _close(t);
    }
  });

  testWidgets('a lost connection keeps the list and says it may be old', (
    t,
  ) async {
    final api = _Api()..carts = [_cart()];
    await _pump(t, api);
    api.error = Exception('offline');
    await t.pump(const Duration(seconds: 6));
    await t.pump();
    expect(find.text('علي'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            ((w.data ?? '').contains('انقطع') ||
                (w.data ?? '').contains('Updates stopped')),
      ),
      findsOneWidget,
    );
    await _close(t);
  });

  testWidgets('couriers shortcut needs the courier permission', (t) async {
    for (final allowed in [false, true]) {
      await _pump(t, _Api()..couriers = allowed);
      expect(
        find.byIcon(Icons.delivery_dining_rounded),
        allowed ? findsOneWidget : findsNothing,
      );
      await _close(t);
    }
  });

  testWidgets('statistics tab renders', (t) async {
    final api = _Api();
    await _pump(t, api);
    await t.tap(
      find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'إحصائيات' || w.data == 'Statistics'),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    await _close(t);
  });

  test('a live cart notification opens that cart for staff only', () {
    const payload = NotificationTapPayload(
      type: 'admin_live_cart_checkout',
      target: 'admin_live_carts',
      entityId: 3,
    );
    AuthState auth(String role) => AuthState(
      token: 't',
      user: UserModel.fromJson({
        'id': 1,
        'fullName': 'x',
        'phone': '0',
        'role': role,
      }),
    );
    for (final role in ['staff', 'admin']) {
      final d = NotificationNavigation.resolveDestination(
        auth: auth(role),
        payload: payload,
      );
      expect(d?.screen, NotificationScreen.adminLiveCarts, reason: role);
      expect(d?.id, 3);
    }
    for (final role in ['user', 'owner', 'delivery']) {
      final d = NotificationNavigation.resolveDestination(
        auth: auth(role),
        payload: payload,
      );
      expect(d?.screen, isNot(NotificationScreen.adminLiveCarts), reason: role);
    }
  });
}
