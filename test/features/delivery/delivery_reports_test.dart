import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/theme/app_theme.dart';
import 'package:maslaki/features/delivery/data/delivery_api.dart';
import 'package:maslaki/features/delivery/state/delivery_controller.dart';
import 'package:maslaki/features/delivery/ui/delivery_reports_screens.dart';
import 'package:maslaki/l10n/app_localizations.dart';

class _FakeDeliveryApi extends DeliveryApi {
  _FakeDeliveryApi({required this.earnings, required this.ratings})
    : super(Dio());

  final Map<String, dynamic> earnings;
  final Map<String, dynamic> ratings;

  @override
  Future<Map<String, dynamic>> deliveryEarnings() async => earnings;

  final periods = <String>[];

  @override
  Future<Map<String, dynamic>> earningsBreakdown({
    String period = 'day',
  }) async {
    periods.add(period);
    return {
      'ordersCount': 3,
      'unrecordedCount': 0,
      'priceDifferenceTotal': -1000,
      'priceDifferenceForApp': 1000,
      'priceDifferenceForCourier': 2000,
      'serviceFeeTotal': 1500,
      'total': 500,
      'couponTotal': 0,
      'collectionDifferenceTotal': 0,
      'netDueToApp': 500,
      'deliveryFeeTotal': 3000,
      'rows': [
        for (final (id, value, paid) in [
          (901, 10000, 9000),
          (902, 5000, 7000),
          (903, 3000, 3000),
        ])
          {
            'orderId': id,
            'merchantName': 'Store $id',
            'customerName': 'Cust',
            'completedAt': '2026-06-15T10:00:00Z',
            'productValue': value,
            'paidToStore': paid,
            'invoiceTotal': value + 1500,
            'priceDifference': value - paid,
            'serviceFee': 500,
            'total': value - paid + 500,
          },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> deliveryRatings() async => ratings;
}

Widget _wrap(Widget child, DeliveryApi api) => ProviderScope(
  overrides: [deliveryApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.dark(),
    home: child,
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('earnings screen shows totals and per-order rows', (
    tester,
  ) async {
    final api = _FakeDeliveryApi(
      earnings: {
        'todayEarnings': 3000,
        'monthEarnings': 5000,
        'completedTodayCount': 1,
        'completedMonthCount': 2,
        'deliveryFeeSum': 5000,
        'serviceFeeSum': 750,
        'appDueFromDeliverySum': 1000,
        'differenceAmountSum': 25,
        'storeNetReceivedAmountSum': 8750,
        'rows': [
          {
            'orderId': 101,
            'orderNumber': 101,
            'customerName': 'Cust',
            'merchantName': 'Merch',
            'deliveredAt': '2026-06-15',
            'deliveryFee': 3000,
            'serviceFee': 500,
            'appDueFromDelivery': 1000,
            'differenceAmount': 25,
            'totalInvoice': 14000,
            'paymentMethod': 'cash',
            'status': 'delivered',
          },
        ],
      },
      ratings: const {'averageRating': 0, 'ratingCount': 0, 'rows': []},
    );

    await tester.pumpWidget(_wrap(const DeliveryEarningsScreen(), api));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.textContaining('#101'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('#101'), findsOneWidget);
    expect(find.textContaining('Merch'), findsOneWidget);
    expect(find.textContaining('Service fee'), findsWidgets);
    expect(find.textContaining('App due'), findsWidgets);
  });

  testWidgets('earnings screen shows an empty state (not a fake zero list)', (
    tester,
  ) async {
    final api = _FakeDeliveryApi(
      earnings: const {
        'todayEarnings': 0,
        'monthEarnings': 0,
        'completedTodayCount': 0,
        'completedMonthCount': 0,
        'rows': <dynamic>[],
      },
      ratings: const {'rows': <dynamic>[]},
    );

    await tester.pumpWidget(_wrap(const DeliveryEarningsScreen(), api));
    await _settle(tester);

    await tester.scrollUntilVisible(
      find.text('No completed orders yet.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No completed orders yet.'), findsOneWidget);
  });

  testWidgets('each money card opens the orders behind its figure', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeDeliveryApi(
      earnings: const {'rows': <dynamic>[]},
      ratings: const {'rows': <dynamic>[]},
    );
    await tester.pumpWidget(_wrap(const DeliveryEarningsScreen(), api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delivery-money-period-month')));
    await tester.pumpAndSettle();
    expect(api.periods, ['day', 'month']);

    await tester.tap(
      find.byKey(const ValueKey('delivery-money-priceDifference')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Item price differences • Month'), findsOneWidget);
    expect(find.textContaining('#901'), findsOneWidget);
    expect(find.textContaining('#902'), findsOneWidget);
    // No difference on this one, so it is not listed here.
    expect(find.textContaining('#903'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('delivery-money-total')));
    await tester.pumpAndSettle();
    expect(find.text('You owe the app'), findsOneWidget);
    expect(find.textContaining('#903'), findsOneWidget);
  });

  testWidgets('ratings screen shows rows linked to their orders', (
    tester,
  ) async {
    final api = _FakeDeliveryApi(
      earnings: const {'rows': <dynamic>[]},
      ratings: {
        'averageRating': 4.5,
        'ratingCount': 2,
        'rows': [
          {
            'ratingId': 201,
            'orderId': 201,
            'orderNumber': 201,
            'stars': 5,
            'comment': 'Great',
            'customerName': 'Cust',
            'merchantName': 'Merch',
            'createdAt': '2026-06-10',
          },
        ],
      },
    );

    await tester.pumpWidget(_wrap(const DeliveryRatingsScreen(), api));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('#201'), findsOneWidget);
    expect(find.text('Great'), findsOneWidget);
  });
}
