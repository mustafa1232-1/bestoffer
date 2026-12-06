import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:maslaki/core/files/local_image_file.dart';
import 'package:maslaki/core/platform/app_flavor.dart';
import 'package:maslaki/core/storage/secure_storage.dart';
import 'package:maslaki/core/theme/app_theme.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/features/delivery/ui/delivery_reconciliation_sheets.dart';
import 'package:maslaki/features/orders/data/orders_api.dart';
import 'package:maslaki/features/orders/models/delivery_address_model.dart';
import 'package:maslaki/features/orders/models/order_model.dart';
import 'package:maslaki/features/orders/state/cart_controller.dart';
import 'package:maslaki/features/orders/state/delivery_address_controller.dart';
import 'package:maslaki/features/orders/state/orders_controller.dart';
import 'package:maslaki/features/orders/ui/cart_screen.dart';
import 'package:maslaki/features/payments/data/payments_api.dart';
import 'package:maslaki/features/payments/payment_labels.dart';
import 'package:maslaki/features/payments/ui/fib_payment_screen.dart';
import 'package:maslaki/features/products/models/product_model.dart';
import 'package:maslaki/l10n/app_localizations.dart';

class _FakeSecureStore extends SecureStore {
  _FakeSecureStore() : super(flavor: AppFlavor.user);

  final Map<String, String> _values = <String, String>{};

  @override
  Future<void> clear() async {
    _values.clear();
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }

  @override
  Future<bool?> readBool(String key) async {
    final raw = await readString(key);
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    if (normalized == '1' || normalized == 'true') return true;
    if (normalized == '0' || normalized == 'false') return false;
    return null;
  }

  @override
  Future<String?> readString(String key) async => _values[key];

  @override
  Future<String?> readToken() async => _values['access_token'];

  @override
  Future<void> saveAuthTokens({
    required String accessToken,
    String? refreshToken,
    String? sessionId,
    String? deviceSessionId,
    String? deviceRecoverySecret,
  }) async {
    await saveToken(accessToken);
    if (refreshToken != null && refreshToken.trim().isNotEmpty) {
      _values['refresh_token'] = refreshToken.trim();
    }
    if (sessionId != null && sessionId.trim().isNotEmpty) {
      _values['session_id'] = sessionId.trim();
    }
    if (deviceSessionId != null && deviceSessionId.trim().isNotEmpty) {
      _values['device_session_id'] = deviceSessionId.trim();
    }
    if (deviceRecoverySecret != null &&
        deviceRecoverySecret.trim().isNotEmpty) {
      _values['device_recovery_secret'] = deviceRecoverySecret.trim();
    }
  }

  @override
  Future<void> saveGuestMode(bool enabled) async {
    if (enabled) {
      _values['guest_mode_active'] = '1';
    } else {
      _values.remove('guest_mode_active');
    }
  }

  @override
  Future<void> saveToken(String token) async {
    _values['access_token'] = token;
  }

  @override
  Future<void> writeBool(String key, bool value) async {
    _values[key] = value ? '1' : '0';
  }

  @override
  Future<void> writeString(String key, String value) async {
    _values[key] = value;
  }
}

class _FakeAuthController extends AuthController {
  _FakeAuthController(super.ref, AuthState initialState) {
    state = initialState;
  }

  @override
  Future<void> bootstrap() async {}
}

class _FakeDeliveryAddressController extends DeliveryAddressController {
  _FakeDeliveryAddressController(super.ref, DeliveryAddressState initialState) {
    state = initialState;
  }

  @override
  Future<void> bootstrap({bool silent = false}) async {}
}

class _FakeOrdersApi extends OrdersApi {
  _FakeOrdersApi({required this.previewServiceFee}) : super(Dio());

  final int previewServiceFee;
  final bool failPreview = false;
  Map<String, dynamic>? previewErrorData;
  int previewCalls = 0;
  int createCalls = 0;
  Map<String, dynamic>? lastPreviewPayload;
  Map<String, dynamic>? lastCreatePayload;
  final List<Map<String, dynamic>> _orders = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> previewOrder(
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
  }) async {
    previewCalls += 1;
    lastPreviewPayload = Map<String, dynamic>.from(body);
    if (failPreview) {
      throw Exception('preview failed');
    }
    if (previewErrorData != null) {
      final requestOptions = RequestOptions(path: '/api/orders/preview');
      throw DioException(
        requestOptions: requestOptions,
        response: Response(
          requestOptions: requestOptions,
          statusCode: 400,
          data: previewErrorData,
        ),
      );
    }
    return _buildPreviewResponse();
  }

  @override
  Future<Map<String, dynamic>> createOrder(
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
  }) async {
    createCalls += 1;
    lastCreatePayload = Map<String, dynamic>.from(body);
    final order = _buildOrderResponse();
    _orders.add(order);
    return order;
  }

  @override
  Future<List<dynamic>> listMyOrders({int? limit, int offset = 0}) async {
    return List<dynamic>.from(_orders);
  }

  Map<String, dynamic> _buildPreviewResponse() {
    const subtotal = 10000;
    const deliveryFee = 1000;
    final totalAmount = subtotal + previewServiceFee + deliveryFee;

    return <String, dynamic>{
      'stores': <Map<String, dynamic>>[
        <String, dynamic>{
          'merchantId': 77,
          'merchantName': 'Test Merchant',
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'product_name': 'Test Product',
              'quantity': 1,
              'unit_price': subtotal,
              'line_total': subtotal,
            },
          ],
          'pricing': <String, dynamic>{'totalAmount': totalAmount},
        },
      ],
      'totals': <String, dynamic>{
        'grossSubtotal': subtotal,
        'productDiscountTotal': 0,
        'couponDiscountTotal': 0,
        'serviceFeeTotal': previewServiceFee,
        'deliveryFeeTotal': deliveryFee,
        'totalAmount': totalAmount,
      },
    };
  }

  Map<String, dynamic> _buildOrderResponse() {
    const subtotal = 10000;
    const deliveryFee = 1000;
    final totalAmount = subtotal + previewServiceFee + deliveryFee;

    return <String, dynamic>{
      'id': 9001,
      'merchant_id': 77,
      'customer_user_id': 15,
      'order_scope': 'single',
      'store_sequence': 1,
      'merchant_name': 'Test Merchant',
      'status': 'pending',
      'customer_full_name': 'Test Customer',
      'customer_phone': '0770000000',
      'customer_city': 'Basmaya',
      'customer_block': 'A1',
      'customer_building_number': '12',
      'customer_apartment': '3',
      'subtotal': subtotal,
      'gross_subtotal': subtotal,
      'product_discount_total': 0,
      'service_fee': previewServiceFee,
      'delivery_fee': deliveryFee,
      'coupon_discount_total': 0,
      'total_amount': totalAmount,
      'created_at': '2026-07-05T09:00:00.000Z',
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'order_id': 9001,
          'product_name': 'Test Product',
          'quantity': 1,
          'unit_price': subtotal,
          'line_total': subtotal,
        },
      ],
    };
  }
}

UserModel _testUser() {
  return UserModel(
    id: 15,
    fullName: 'Test Customer',
    phone: '0770000000',
    role: 'user',
    block: 'A1',
    buildingNumber: '12',
    apartment: '3',
    imageUrl: null,
    workTitle: null,
    workCompany: null,
    preferredLocale: 'en',
    isSuperAdmin: false,
    phoneVerified: true,
  );
}

DeliveryAddressState _selectedAddressState() {
  const address = DeliveryAddressModel(
    id: 1,
    label: 'Home',
    city: 'Basmaya',
    block: 'A1',
    buildingNumber: '12',
    apartment: '3',
    isDefault: true,
  );
  return const DeliveryAddressState(
    addresses: <DeliveryAddressModel>[address],
    selectedAddressId: 1,
  );
}

ProductModel _testProduct() {
  return ProductModel.fromJson(<String, dynamic>{
    'id': 100,
    'merchant_id': 77,
    'name': 'Test Product',
    'price': 10000,
    'free_delivery': false,
    'is_available': true,
    'sort_order': 1,
  });
}

/// Fake FIB backend: start → awaiting, then whatever [next] says on polls.
class _FakePaymentsApi extends PaymentsApi {
  _FakePaymentsApi({
    this.fibAvailable = true,
    this.cardAvailable = true,
    this.zaincashAvailable = true,
  }) : super(Dio());

  final bool fibAvailable;
  final bool cardAvailable;
  final bool zaincashAvailable;
  final List<CheckoutPaymentMethod> methodsUsed = [];
  final List<Map<String, dynamic>> started = [];
  final List<String> idempotencyKeys = [];
  int cancelCalls = 0;
  String nextStatus = 'awaiting_payment';
  DioException? startError;

  PaymentCheckout _make(String status) => PaymentCheckout.fromJson({
    'id': 'pay-1',
    'status': status,
    'amount': 11500,
    'readableCode': 'ABCD-EFGH-IJKL',
    'qrCode': 'data:image/png;base64,$_png1x1',
    'appLinks': {'personal': 'https://p-stage.fib.iq/x/onlinePayment'},
    'validUntil': DateTime.now()
        .add(const Duration(minutes: 15))
        .toIso8601String(),
    'orderIds': status == 'order_created' ? [9001] : [],
    'refundReason': status == 'refunded' ? 'PRICE_CHANGED' : null,
    if (methodsUsed.isNotEmpty &&
        methodsUsed.last == CheckoutPaymentMethod.card) ...{
      'method': 'card',
      'qrCode': null,
      'readableCode': null,
      'redirectUrl': 'https://uatswitch.fib.iq/pay/x',
    },
    if (methodsUsed.isNotEmpty &&
        methodsUsed.last == CheckoutPaymentMethod.zaincash) ...{
      'method': 'zaincash',
      'qrCode': null,
      'readableCode': null,
      'redirectUrl': 'https://pg-uat.zaincash.iq/transaction/pay?id=x',
    },
  });

  @override
  Future<PaymentMethodsInfo> methods() async => PaymentMethodsInfo(
    fibAvailable: fibAvailable,
    cardAvailable: cardAvailable,
    zaincashAvailable: zaincashAvailable,
  );

  @override
  Future<PaymentCheckout> startCheckout({
    required CheckoutPaymentMethod method,
    required String idempotencyKey,
    required Map<String, dynamic> order,
  }) async {
    if (startError != null) throw startError!;
    started.add(order);
    idempotencyKeys.add(idempotencyKey);
    methodsUsed.add(method);
    return _make('awaiting_payment');
  }

  @override
  Future<PaymentCheckout> getCheckout(String id) async => _make(nextStatus);

  @override
  Future<PaymentCheckout> cancelCheckout(String id) async {
    cancelCalls += 1;
    return _make('cancelled');
  }
}

// A valid 1×1 PNG.
const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

Future<ProviderContainer> _pumpCart(
  WidgetTester tester, {
  required _FakeOrdersApi orders,
  required _FakePaymentsApi payments,
}) async {
  await tester.binding.setSurfaceSize(const Size(1280, 5200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        secureStoreProvider.overrideWithValue(_FakeSecureStore()),
        authControllerProvider.overrideWith(
          (ref) => _FakeAuthController(
            ref,
            AuthState(user: _testUser(), token: 'test-token'),
          ),
        ),
        deliveryAddressControllerProvider.overrideWith(
          (ref) => _FakeDeliveryAddressController(ref, _selectedAddressState()),
        ),
        ordersApiProvider.overrideWithValue(orders),
        paymentsApiProvider.overrideWithValue(payments),
        cartControllerProvider.overrideWith((ref) {
          return CartController()..addItem(
            product: _testProduct(),
            merchantId: 77,
            merchantName: 'Test Merchant',
          );
        }),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const CartScreen())),
                child: const Text('open cart'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open cart'));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(CartScreen)));
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  final end = d.inMilliseconds;
  for (var t = 0; t < end; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _openReviewAndConfirm(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('cart-confirm-order')));
  await _pumpFor(tester, const Duration(milliseconds: 800));
  await tester.tap(find.byKey(const ValueKey('review-confirm')));
  await _pumpFor(tester, const Duration(milliseconds: 800));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String? previousLocale;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    previousLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'ar'; // error messages follow the app language
  });
  tearDown(() => Intl.defaultLocale = previousLocale);

  testWidgets('cash stays the default and still places the order directly', (
    tester,
  ) async {
    final orders = _FakeOrdersApi(previewServiceFee: 500);
    final payments = _FakePaymentsApi();
    await _pumpCart(tester, orders: orders, payments: payments);

    expect(find.text('طريقة الدفع'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cart-confirm-order')));
    await _pumpFor(tester, const Duration(milliseconds: 800));
    expect(find.textContaining('نقداً عند الاستلام'), findsWidgets);
    expect(find.text('تأكيد نهائي'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-confirm')));
    await _pumpFor(tester, const Duration(seconds: 1));

    expect(orders.createCalls, 1);
    expect(payments.started, isEmpty);
  });

  testWidgets(
    'FIB: chosen before review → pay screen (QR, app, code) → paid → order placed, cart cleared',
    (tester) async {
      final orders = _FakeOrdersApi(previewServiceFee: 500);
      final payments = _FakePaymentsApi();
      final container = await _pumpCart(
        tester,
        orders: orders,
        payments: payments,
      );

      await tester.tap(find.byKey(const ValueKey('pay-fib')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cart-confirm-order')));
      await _pumpFor(tester, const Duration(milliseconds: 800));
      expect(
        find.textContaining('دفع إلكتروني عبر FIB'),
        findsWidgets,
        reason: 'review shows the chosen method',
      );
      expect(find.textContaining('ادفع'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('review-confirm')));
      await _pumpFor(tester, const Duration(milliseconds: 800));

      // Paid first: no order yet, and the app never sends a price.
      expect(orders.createCalls, 0);
      expect(payments.started, hasLength(1));
      expect(payments.started.single.containsKey('totalAmount'), isFalse);
      expect(payments.started.single['addressId'], 1);
      expect(payments.idempotencyKeys.single.length, greaterThanOrEqualTo(16));

      expect(find.byKey(const ValueKey('fib-qr')), findsOneWidget);
      expect(find.byKey(const ValueKey('fib-open-app')), findsOneWidget);
      expect(find.textContaining('ABCD-EFGH-IJKL'), findsOneWidget);
      expect(find.byKey(const ValueKey('fib-countdown')), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pending_payment_checkout_v1'), 'pay-1');

      // FIB confirms → the server places the order.
      payments.nextStatus = 'order_created';
      await _pumpFor(tester, const Duration(milliseconds: 3200));
      expect(find.byKey(const ValueKey('fib-success')), findsOneWidget);
      expect(prefs.getString('pending_payment_checkout_v1'), isNull);

      await _pumpFor(tester, const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('fib-success')), findsNothing);
      expect(container.read(cartControllerProvider).items, isEmpty);
      expect(orders.createCalls, 0, reason: 'never a second (cash) order');
    },
  );

  testWidgets('FIB unavailable on the server → option disabled, cash used', (
    tester,
  ) async {
    final orders = _FakeOrdersApi(previewServiceFee: 500);
    final payments = _FakePaymentsApi(fibAvailable: false);
    await _pumpCart(tester, orders: orders, payments: payments);

    await tester.tap(find.byKey(const ValueKey('pay-fib')));
    await tester.pump();
    await _openReviewAndConfirm(tester);
    expect(payments.started, isEmpty);
    expect(orders.createCalls, 1);
  });

  testWidgets('a fractional total is refused with a clear message', (
    tester,
  ) async {
    final orders = _FakeOrdersApi(previewServiceFee: 500);
    final payments = _FakePaymentsApi();
    final req = RequestOptions(path: '/api/payments/checkout');
    payments.startError = DioException(
      requestOptions: req,
      response: Response(
        requestOptions: req,
        statusCode: 409,
        data: {'message': 'PAYMENT_AMOUNT_NOT_WHOLE_IQD'},
      ),
    );
    await _pumpCart(tester, orders: orders, payments: payments);
    await tester.tap(find.byKey(const ValueKey('pay-fib')));
    await tester.pump();
    await _openReviewAndConfirm(tester);

    expect(find.byKey(const ValueKey('fib-qr')), findsNothing);
    expect(find.textContaining('بدون كسور'), findsOneWidget);
    expect(orders.createCalls, 0);
  });

  testWidgets(
    'leaving the pay screen asks to cancel; cancel tells the server',
    (tester) async {
      final orders = _FakeOrdersApi(previewServiceFee: 500);
      final payments = _FakePaymentsApi();
      final container = await _pumpCart(
        tester,
        orders: orders,
        payments: payments,
      );
      await tester.tap(find.byKey(const ValueKey('pay-fib')));
      await tester.pump();
      await _openReviewAndConfirm(tester);

      await tester.tap(find.byKey(const ValueKey('fib-cancel')));
      await _pumpFor(tester, const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('fib-confirm-cancel')));
      await _pumpFor(tester, const Duration(seconds: 1));

      expect(payments.cancelCalls, 1);
      expect(find.byKey(const ValueKey('fib-qr')), findsNothing);
      expect(
        container.read(cartControllerProvider).items,
        isNotEmpty,
        reason: 'cart kept after a cancelled payment',
      );
      expect(orders.createCalls, 0);
    },
  );

  testWidgets('refund result explains why and keeps the cart', (tester) async {
    final payments = _FakePaymentsApi()..nextStatus = 'refunded';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [paymentsApiProvider.overrideWithValue(payments)],
        child: MaterialApp(
          home: FibPaymentScreen(
            initial: PaymentCheckout.fromJson(const {
              'id': 'pay-1',
              'status': 'refund_pending',
              'amount': 11500,
              'refundReason': 'PRICE_CHANGED',
            }),
            pollInterval: const Duration(seconds: 1),
          ),
        ),
      ),
    );
    await _pumpFor(tester, const Duration(seconds: 2));
    expect(find.text('رجّعنالك المبلغ كامل'), findsOneWidget);
    expect(find.textContaining('تغيّر سعر الطلب'), findsOneWidget);
  });

  testWidgets(
    'card: chosen before review → FIB card page screen → paid → order placed',
    (tester) async {
      final orders = _FakeOrdersApi(previewServiceFee: 500);
      final payments = _FakePaymentsApi();
      final container = await _pumpCart(
        tester,
        orders: orders,
        payments: payments,
      );

      await tester.tap(find.byKey(const ValueKey('pay-card')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cart-confirm-order')));
      await _pumpFor(tester, const Duration(milliseconds: 800));
      expect(find.textContaining('بطاقة بنكية'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('review-confirm')));
      await _pumpFor(tester, const Duration(seconds: 1));

      expect(payments.methodsUsed, [CheckoutPaymentMethod.card]);
      expect(payments.started.single.containsKey('totalAmount'), isFalse);
      expect(orders.createCalls, 0);
      expect(find.text('الدفع بالبطاقة'), findsOneWidget);
      expect(find.byKey(const ValueKey('card-open-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('fib-qr')), findsNothing);

      payments.nextStatus = 'order_created';
      await _pumpFor(tester, const Duration(milliseconds: 3200));
      expect(find.byKey(const ValueKey('fib-success')), findsOneWidget);
      await _pumpFor(tester, const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('fib-success')), findsNothing);
      expect(container.read(cartControllerProvider).items, isEmpty);
    },
  );

  testWidgets(
    'zaincash: chosen before review → ZainCash page screen → paid → order placed',
    (tester) async {
      final orders = _FakeOrdersApi(previewServiceFee: 500);
      final payments = _FakePaymentsApi();
      final container = await _pumpCart(
        tester,
        orders: orders,
        payments: payments,
      );

      await tester.tap(find.byKey(const ValueKey('pay-zaincash')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cart-confirm-order')));
      await _pumpFor(tester, const Duration(milliseconds: 800));
      expect(find.textContaining('زين كاش'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('review-confirm')));
      await _pumpFor(tester, const Duration(seconds: 1));

      expect(payments.methodsUsed, [CheckoutPaymentMethod.zaincash]);
      expect(payments.started.single.containsKey('totalAmount'), isFalse);
      expect(orders.createCalls, 0);
      expect(find.text('الدفع عبر زين كاش'), findsOneWidget);
      expect(find.text('افتح صفحة زين كاش'), findsOneWidget);
      expect(find.byKey(const ValueKey('fib-qr')), findsNothing);

      payments.nextStatus = 'order_created';
      await _pumpFor(tester, const Duration(milliseconds: 3200));
      expect(find.byKey(const ValueKey('fib-success')), findsOneWidget);
      await _pumpFor(tester, const Duration(seconds: 1));
      expect(container.read(cartControllerProvider).items, isEmpty);
    },
  );

  testWidgets('zaincash unavailable on the server → option disabled', (
    tester,
  ) async {
    final orders = _FakeOrdersApi(previewServiceFee: 500);
    final payments = _FakePaymentsApi(zaincashAvailable: false);
    await _pumpCart(tester, orders: orders, payments: payments);
    await tester.tap(find.byKey(const ValueKey('pay-zaincash')));
    await tester.pump();
    await _openReviewAndConfirm(tester);
    expect(payments.methodsUsed, isEmpty);
    expect(orders.createCalls, 1, reason: 'stayed on cash');
  });

  testWidgets('card unavailable on the server → option disabled', (
    tester,
  ) async {
    final orders = _FakeOrdersApi(previewServiceFee: 500);
    final payments = _FakePaymentsApi(cardAvailable: false);
    await _pumpCart(tester, orders: orders, payments: payments);
    await tester.tap(find.byKey(const ValueKey('pay-card')));
    await tester.pump();
    await _openReviewAndConfirm(tester);
    expect(payments.methodsUsed, isEmpty);
    expect(orders.createCalls, 1, reason: 'stayed on cash');
  });

  test('payment model + labels', () {
    final c = PaymentCheckout.fromJson({
      'id': 'p',
      'status': 'awaiting_payment',
      'amount': 25000,
      'qrCode': 'data:image/png;base64,$_png1x1',
    });
    expect(c.isAwaiting, isTrue);
    expect(c.isLive, isTrue);
    expect(c.qrBytes, isNotNull);
    expect(paymentMethodLabel('fib'), 'مدفوع إلكترونياً (FIB)');
    expect(paymentMethodLabel('cash_on_delivery'), 'نقداً عند الاستلام');
    expect(isPrepaidPaymentMethod('fib'), isTrue);
    expect(isPrepaidPaymentMethod('zaincash'), isTrue);
    expect(paymentMethodLabel('zaincash'), 'مدفوع إلكترونياً (زين كاش)');
    expect(isPrepaidPaymentMethod('cash_on_delivery'), isFalse);
    expect(isPrepaidPaymentMethod(null, prepaidFlag: true), isTrue);
    expect(
      OrderModel.fromJson({
        'id': 1,
        'status': 'arrived',
        'group_payment_method': 'fib',
        'group_payment_status': 'paid',
        'items': const [],
      }).isPrepaid,
      isTrue,
    );
  });

  testWidgets('courier: prepaid delivery is confirmed without any amount', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await confirmPrepaidDelivery(context),
            child: const Text('deliver'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('deliver'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا تستلم منه أي مبلغ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('prepaid-delivered-confirm')));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
