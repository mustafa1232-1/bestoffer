import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/admin/ui/monitoring_operations_list_screen.dart';
import 'package:maslaki/features/parcels/data/parcels_api.dart';
import 'package:maslaki/features/parcels/ui/admin_parcels_screen.dart';
import 'package:maslaki/features/parcels/ui/courier_parcels_screen.dart';
import 'package:maslaki/features/parcels/ui/parcel_home_card.dart';
import 'package:maslaki/features/parcels/ui/parcels_screens.dart';

Map<String, dynamic> _parcel(int id, String status, {bool phones = true}) => {
  'id': id,
  'status': status,
  'statusText': status,
  'itemName': 'مفاتيح البيت',
  'itemNote': null,
  'imageUrl': null,
  'pickupAddress': 'بسماية A1',
  'dropoffAddress': 'بسماية C5',
  'recipientName': 'أحمد',
  if (phones) 'recipientPhone': '07701234567',
  if (phones) 'pickupPhone': '07711111111',
  'customerName': 'محمد',
  'courier': status == 'pending'
      ? null
      : {'userId': 9, 'name': 'كرار', 'phone': '07722222222'},
  'deliveryFee': 1000,
  'serviceFee': 500,
  'total': 1500,
};

class _FakeApi extends ParcelsApi {
  _FakeApi() : super(Dio());

  final steps = <String>[];
  final searches = <String>[];
  var open = [_parcel(1, 'pending', phones: false)];
  var held = <Map<String, dynamic>>[];
  var cancelled = false;
  int? adminAssignedCourier;
  var adminCancelled = false;

  @override
  Future<({List<Map<String, dynamic>> open, List<Map<String, dynamic>> mine})>
  board() async => (open: open, mine: held);

  @override
  Future<Map<String, dynamic>> step(int id, String step) async {
    steps.add('$id:$step');
    if (step == 'accept') {
      held = [_parcel(id, 'accepted')];
      open = [];
    }
    return held.first;
  }

  @override
  Future<Map<String, dynamic>> detail(int id) async =>
      _parcel(id, cancelled ? 'cancelled' : 'pending');

  @override
  Future<Map<String, dynamic>> cancel(int id) async {
    cancelled = true;
    return _parcel(id, 'cancelled');
  }

  @override
  Future<List<Map<String, dynamic>>> adminList({
    String? status,
    String? search,
  }) async {
    searches.add(search ?? '');
    final all = [_parcel(1, 'pending'), _parcel(2, 'delivered')];
    return status == null
        ? all
        : all.where((item) => item['status'] == status).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> adminCouriers() async => [
    {
      'userId': 9,
      'name': 'كرار',
      'phone': '07722222222',
      'online': true,
      'activeCount': 0,
      'available': true,
    },
  ];

  @override
  Future<Map<String, dynamic>> adminAssign(
    int parcelId,
    int courierUserId,
  ) async {
    adminAssignedCourier = courierUserId;
    return _parcel(parcelId, 'accepted');
  }

  @override
  Future<Map<String, dynamic>> adminCancel(
    int parcelId, {
    String? reason,
  }) async {
    adminCancelled = true;
    return _parcel(parcelId, 'cancelled');
  }
}

Widget _app(Widget home, _FakeApi api) => ProviderScope(
  overrides: [parcelsApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    home: Directionality(textDirection: TextDirection.rtl, child: home),
  ),
);

void main() {
  testWidgets('admin sees customer parcel delivery separately from shopping', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi();
    await tester.pumpWidget(_app(const AdminParcelsScreen(), api));
    await tester.pumpAndSettle();

    expect(find.text('توصيل الطلبات للزبائن'), findsOneWidget);
    expect(find.byKey(const ValueKey('admin-parcel-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('admin-parcel-2')), findsOneWidget);
    final completedFilter = find.byKey(
      const ValueKey('admin-parcel-filter-delivered'),
    );
    await tester.scrollUntilVisible(
      completedFilter,
      120,
      scrollable: find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(completedFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-parcel-1')), findsNothing);
    expect(find.byKey(const ValueKey('admin-parcel-2')), findsOneWidget);
  });

  testWidgets('a courier sees an open parcel without phones and accepts it', (
    tester,
  ) async {
    final api = _FakeApi();
    await tester.pumpWidget(_app(const CourierParcelsScreen(), api));
    await tester.pumpAndSettle();
    expect(find.text('مفاتيح البيت'), findsOneWidget);
    expect(find.text('1,500 د.ع'), findsOneWidget);
    expect(find.textContaining('07701234567'), findsNothing);
    await tester.tap(find.text('قبول الطلب'));
    await tester.pumpAndSettle();
    expect(api.steps, ['1:accept']);
    expect(find.text('أغراض معي'), findsOneWidget);
    expect(find.text('استلمت الغرض'), findsOneWidget);
    expect(find.textContaining('07701234567'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('admin assigns a parcel to an available courier', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi();
    await tester.pumpWidget(_app(const AdminParcelsScreen(), api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-parcel-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-parcel-assign-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-parcel-courier-9')));
    await tester.pumpAndSettle();
    expect(api.adminAssignedCourier, 9);
  });

  testWidgets('staff follow customer deliveries inside the orders panel', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi();
    await tester.pumpWidget(
      _app(
        const MonitoringOperationsListScreen(
          mode: MonitoringOperationsMode.orders,
          showParcels: true,
          canManageParcels: false,
        ),
        api,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('orders-kind-switch')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('admin-parcel-1')));
    await tester.pumpAndSettle();
    // A reader sees everything but cannot change the request.
    expect(find.textContaining('07701234567'), findsOneWidget);
    expect(find.byKey(const ValueKey('admin-parcel-assign-1')), findsNothing);
    expect(find.byKey(const ValueKey('admin-parcel-cancel-1')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('admin-parcel-search')),
      '0770',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(api.searches.last, '0770');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the customer follows a parcel and cancels it while pending', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi();
    await tester.pumpWidget(
      _app(const ParcelDetailScreen(parcelId: 4, justCreated: true), api),
    );
    await tester.pumpAndSettle();
    expect(find.text('بانتظار مندوب'), findsOneWidget);
    expect(find.text('المجموع'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('parcel-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إلغاء الطلب'));
    await tester.pumpAndSettle();
    expect(api.cancelled, isTrue);
    expect(find.text('الطلب ملغي'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the home card opens the service', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ParcelHomeCard(onTap: () => opened = true)),
      ),
    );
    expect(find.text('توصيل الأغراض'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-parcel-card')));
    expect(opened, isTrue);
  });

  test('money and steps', () {
    expect(parcelMoney(1500), '1,500 د.ع');
    expect(parcelTotal, 1500);
    expect(parcelStepIndex('picked_up'), 2);
  });
}
