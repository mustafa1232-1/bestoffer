import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/widgets/full_image_viewer.dart';
import 'package:maslaki/features/auth/presentation/role_login_screen.dart';
import 'package:maslaki/features/auth/presentation/taxi_captain_register_screen.dart';
import 'package:maslaki/features/delivery/data/delivery_api.dart';
import 'package:maslaki/features/delivery/state/delivery_controller.dart';
import 'package:maslaki/features/delivery/ui/delivery_offer_overlay_screen.dart';
import 'package:maslaki/features/delivery/ui/delivery_reports_screens.dart';
import 'package:maslaki/features/owner/data/owner_api.dart';
import 'package:maslaki/features/owner/state/owner_controller.dart';
import 'package:maslaki/features/owner/ui/store_sales_insights_screen.dart';
import 'package:maslaki/l10n/app_localizations.dart';

import '../../support/theme_legibility.dart';

class _OfferController extends DeliveryController {
  _OfferController(super.ref) {
    state = const DeliveryState(
      pendingRequests: [
        {
          'orderId': 77,
          'merchant_name': 'مطعم بغداد',
          'customer_name': 'أحمد',
          'total_amount': 14500,
          'delivery_fee': 1500,
          'distance_label': '2.1 كم',
          'pickup_address': 'بلوك B1',
          'dropoff_address': 'بلوك A4',
        },
      ],
    );
  }

  @override
  Future<void> bootstrap({
    String? historyDate,
    bool includeExtended = true,
    bool forcePresenceSync = false,
  }) async {}

  @override
  void startLiveOrders({Duration interval = const Duration(seconds: 5)}) {}

  @override
  void stopLiveOrders({bool force = false}) {}
}

class _DeliveryApi extends DeliveryApi {
  _DeliveryApi() : super(Dio());

  @override
  Future<Map<String, dynamic>> deliveryEarnings() async => const {
    'todayEarnings': 3000,
    'monthEarnings': 5000,
    'rows': <dynamic>[],
  };

  @override
  Future<Map<String, dynamic>> earningsBreakdown({
    String period = 'day',
  }) async => const {
    'ordersCount': 3,
    'priceDifferenceTotal': -1000,
    'priceDifferenceForApp': 1000,
    'priceDifferenceForCourier': 2000,
    'serviceFeeTotal': 1500,
    'total': 500,
    'netDueToApp': 500,
    'deliveryFeeTotal': 3000,
    'rows': <dynamic>[],
  };
}

class _OwnerApi extends OwnerApi {
  _OwnerApi() : super(Dio());

  final periods = <String>[];

  Map<String, dynamic> _product(int id, String name, int quantity) => {
    'productId': id,
    'name': name,
    'quantity': quantity,
    'ordersCount': quantity,
    'revenue': quantity * 2500,
    'inCatalog': true,
    'isAvailable': true,
  };

  @override
  Future<Map<String, dynamic>> salesInsights({String period = 'month'}) async {
    periods.add(period);
    return {
      'period': period,
      'summary': {
        'orders': 22,
        'completed': 20,
        'cancelled': 2,
        'sales': 250000,
        'averageOrder': 12500,
        'itemsSold': 41,
      },
      'previous': {'orders': 10, 'completed': 10, 'sales': 125000},
      'bestSellers': [_product(1, 'برغر لحم', 30), _product(2, 'بيتزا', 10)],
      'leastSellers': [_product(3, 'سلطة', 1)],
      'catalog': {
        'products': 12,
        'unsold': 4,
        'unavailable': 1,
        'unsoldProducts': <dynamic>[],
      },
      'customers': {'total': 9, 'returning': 4},
      'hours': [
        {'hour': 20, 'orders': 12},
        {'hour': 13, 'orders': 5},
      ],
      'weekdays': [
        {'weekday': 5, 'orders': 11},
      ],
    };
  }
}

Widget _app(
  ThemeData theme,
  Widget child, {
  List<Override> overrides = const [],
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    builder: themeBackdrop,
    theme: theme,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: child,
  ),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i += 1) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(loadAppFonts);

  for (final MapEntry(key: look, value: theme) in themeLooks.entries) {
    testWidgets('captain sign-in shows a clear create account button ($look)', (
      tester,
    ) async {
      usePhoneSize(tester);
      await tester.pumpWidget(
        _app(theme, const RoleLoginScreen(scope: RoleLoginScope.taxiCaptain)),
      );
      await _settle(tester);
      final button = find.byKey(const Key('role-login-create-account'));
      expect(button.hitTestable(), findsOneWidget);
      expect(find.text('إنشاء حساب كابتن'), findsOneWidget);
      await expectLegible(tester, 'captain_login_$look');

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(TaxiCaptainRegisterScreen), findsOneWidget);
      await expectLegible(tester, 'captain_register_$look');
    });

    testWidgets('new delivery request is readable ($look)', (tester) async {
      usePhoneSize(tester);
      await tester.pumpWidget(
        _app(
          theme,
          const DeliveryOfferOverlayScreen(orderId: 77),
          overrides: [
            deliveryControllerProvider.overrideWith(
              (ref) => _OfferController(ref),
            ),
          ],
        ),
      );
      await _settle(tester);
      expect(find.text('مطعم بغداد'), findsOneWidget);
      await expectLegible(tester, 'delivery_offer_$look');
    });

    testWidgets('courier money panel is readable ($look)', (tester) async {
      usePhoneSize(tester);
      await tester.pumpWidget(
        _app(
          theme,
          const DeliveryEarningsScreen(),
          overrides: [deliveryApiProvider.overrideWithValue(_DeliveryApi())],
        ),
      );
      await _settle(tester);
      await expectLegible(tester, 'delivery_money_$look');
    });

    testWidgets('store statistics show best and least sellers ($look)', (
      tester,
    ) async {
      usePhoneSize(tester);
      tester.view.physicalSize = const Size(390, 2400);
      final api = _OwnerApi();
      await tester.pumpWidget(
        _app(
          theme,
          const StoreSalesInsightsScreen(),
          overrides: [ownerApiProvider.overrideWithValue(api)],
        ),
      );
      await _settle(tester);
      expect(find.textContaining('برغر لحم'), findsWidgets);
      expect(find.textContaining('سلطة'), findsWidgets);
      await expectLegible(tester, 'store_stats_$look');

      await tester.tap(
        find.byKey(const ValueKey('store-insights-period-week')),
      );
      await _settle(tester);
      expect(api.periods, ['month', 'week']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tapping a product image opens it full screen', (tester) async {
    await tester.pumpWidget(
      _app(
        themeLooks['dark']!,
        const Scaffold(
          body: Center(
            child: FullImageTap(
              imageUrl: 'https://example.test/a.jpg',
              child: SizedBox(width: 60, height: 60, child: Text('صورة')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(FullImageTap));
    await _settle(tester);
    expect(find.byType(FullImageViewerScreen), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsWidgets);
  });

  testWidgets('a product without an image does not open a viewer', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        themeLooks['light']!,
        const Scaffold(
          body: FullImageTap(
            imageUrl: null,
            child: SizedBox(width: 60, height: 60, child: Text('لا صورة')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('لا صورة'));
    await _settle(tester);
    expect(find.byType(FullImageViewerScreen), findsNothing);
  });
}
