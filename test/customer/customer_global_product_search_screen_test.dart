import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:maslaki/core/network/dio_client.dart';
import 'package:maslaki/core/storage/secure_storage.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/features/behavior/data/behavior_api.dart';
import 'package:maslaki/features/customer/ui/customer_global_product_search_screen.dart';
import 'package:maslaki/features/orders/state/cart_controller.dart';
import 'package:maslaki/features/search/data/catalog_search_api.dart';
import 'package:maslaki/features/search/logic/arabic_normalize.dart';
import 'package:maslaki/l10n/app_localizations.dart';

class _FakeAuthController extends AuthController {
  _FakeAuthController(super.ref, AuthState initialState) {
    state = initialState;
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

Map<String, dynamic> _merchant({
  required int id,
  required String name,
  bool isOpen = true,
}) => {
  'id': id,
  'name': name,
  'type': 'market',
  'activityType': 'supermarket',
  'isOpen': isOpen,
  'supportsPharmacyWorkflow': false,
};

Map<String, dynamic> _item({
  required int productId,
  required String name,
  required Map<String, dynamic> merchant,
  num price = 5000,
  num? discountedPrice,
  Map<String, dynamic> extra = const {},
}) => {
  'productId': productId,
  'categoryId': 3,
  'categoryName': 'ألبان',
  'name': name,
  'price': price,
  'discountedPrice': discountedPrice,
  'finalPrice': discountedPrice ?? price,
  'isAvailable': true,
  'hasVariants': false,
  'merchant': merchant,
  'merchantId': merchant['id'],
  'merchantName': merchant['name'],
  'activityType': merchant['activityType'],
  'isOpen': merchant['isOpen'],
  'requiresPrescription': false,
  'requiresReview': false,
  'supportsPharmacyWorkflow': false,
  ...extra,
};

final _openMarket = _merchant(id: 5, name: 'أسواق مسلكي');
final _closedMarket = _merchant(id: 6, name: 'سوق الليل', isOpen: false);

class _FakeCatalogSearchApi extends CatalogSearchApi {
  _FakeCatalogSearchApi() : super(Dio());

  final List<String> suggestCalls = [];
  final List<String> searchCalls = [];

  @override
  Future<List<CatalogSuggestion>> suggest(
    String q, {
    int? limit,
    String? exclude,
    CancelToken? cancelToken,
  }) async {
    suggestCalls.add(q);
    if (q.trim().isEmpty) {
      return const [
        CatalogSuggestion(
          kind: CatalogSuggestionKind.popular,
          text: 'حليب كامل الدسم',
        ),
      ];
    }
    return const [
      CatalogSuggestion(
        kind: CatalogSuggestionKind.product,
        text: 'جبن موزريلا',
        storesCount: 3,
        minPrice: 3500,
      ),
      CatalogSuggestion(
        kind: CatalogSuggestionKind.product,
        text: 'جبن حلوم',
        storesCount: 1,
        minPrice: 4000,
        merchantName: 'أسواق مسلكي',
      ),
      CatalogSuggestion(
        kind: CatalogSuggestionKind.category,
        text: 'أجبان',
        storesCount: 4,
      ),
    ];
  }

  @override
  Future<CatalogSearchPage> searchProducts(
    String q, {
    int offset = 0,
    int? limit,
    String? exclude,
    String? merchantType,
    CancelToken? cancelToken,
  }) async {
    searchCalls.add(q);
    final normalized = normalizeArabic(q);
    if (normalized == normalizeArabic('موزرلا')) {
      return const CatalogSearchPage(
        query: 'موزرلا',
        didYouMean: 'موزريلا',
      );
    }
    return CatalogSearchPage(
      query: q,
      stores: const [CatalogSearchStore(id: 5, name: 'أسواق مسلكي')],
      items: [
        _item(
          productId: 1,
          name: 'جبن موزريلا',
          merchant: _openMarket,
          price: 5000,
          discountedPrice: 4000,
        ),
        _item(productId: 2, name: 'جبن حلوم', merchant: _closedMarket),
        _item(
          productId: 3,
          name: 'جبن شرائح',
          merchant: _openMarket,
          extra: const {
            'hasVariants': true,
            'variantGroups': [
              {
                'code': 'size',
                'labelAr': 'الحجم',
                'labelEn': 'Size',
                'displayMode': 'chips',
                'selectionMode': 'single',
                'required': true,
                'options': [
                  {
                    'code': 's',
                    'labelAr': 'صغير',
                    'labelEn': 'Small',
                    'isAvailable': true,
                  },
                  {
                    'code': 'l',
                    'labelAr': 'كبير',
                    'labelEn': 'Large',
                    'isAvailable': true,
                  },
                ],
              },
            ],
            'variants': [
              {
                'id': 301,
                'signature': 'size:s',
                'selections': [
                  {'groupCode': 'size', 'optionCode': 's'},
                ],
                'stockQuantity': 5,
                'isAvailable': true,
              },
              {
                'id': 302,
                'signature': 'size:l',
                'selections': [
                  {'groupCode': 'size', 'optionCode': 'l'},
                ],
                'stockQuantity': 5,
                'isAvailable': true,
              },
            ],
          },
        ),
      ],
      total: 3,
    );
  }
}

Future<_FakeCatalogSearchApi> _pumpSearch(
  WidgetTester tester, {
  String? initialQuery,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final api = _FakeCatalogSearchApi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(
          (ref) => _FakeAuthController(ref, const AuthState()),
        ),
        dioClientProvider.overrideWithValue(DioClient(_MemorySecureStore())),
        catalogSearchApiProvider.overrideWithValue(api),
        behaviorApiProvider.overrideWithValue(
          BehaviorApi(Dio(), hasAuthenticatedSession: () => false),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: CustomerGlobalProductSearchScreen(initialQuery: initialQuery),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return api;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump(const Duration(milliseconds: 250));
}

final _field = find.byKey(const Key('catalog_search_field'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows popular suggestions before typing', (tester) async {
    final api = await _pumpSearch(tester);
    await _settle(tester);

    expect(api.suggestCalls, contains(''));
    expect(find.text('حليب كامل الدسم'), findsOneWidget);
  });

  testWidgets('typing shows debounced live suggestions with store counts', (
    tester,
  ) async {
    final api = await _pumpSearch(tester);
    api.suggestCalls.clear();

    await tester.enterText(_field, 'ج');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(_field, 'جب');
    await _settle(tester);

    // Debounced: only the latest text was requested.
    expect(api.suggestCalls, ['جب']);
    expect(find.text('جبن موزريلا'), findsOneWidget);
    expect(find.text('جبن حلوم'), findsOneWidget);
    expect(find.textContaining('في 3 متاجر'), findsOneWidget);
    expect(find.textContaining('أسواق مسلكي'), findsOneWidget);
    expect(find.text('أجبان'), findsOneWidget);
  });

  testWidgets(
    'tapping a suggestion searches and adds to cart with a stepper',
    (tester) async {
      final api = await _pumpSearch(tester);
      await tester.enterText(_field, 'جب');
      await _settle(tester);

      await tester.tap(find.text('جبن موزريلا'));
      await _settle(tester);

      expect(api.searchCalls, ['جبن موزريلا']);
      // Product row shows its store and the discounted price.
      expect(
        find.byKey(const ValueKey('search_result_5:1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('search_store_5')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('search_add_1')));
      await _settle(tester);

      final element = tester.element(
        find.byType(CustomerGlobalProductSearchScreen),
      );
      final container = ProviderScope.containerOf(element);
      var cart = container.read(cartControllerProvider);
      expect(cart.items, hasLength(1));
      expect(cart.items.first.product.id, 1);
      expect(cart.items.first.merchantId, 5);
      expect(find.byKey(const ValueKey('search_stepper_1')), findsOneWidget);
      expect(find.byKey(const Key('catalog_search_cart_bar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('search_inc_1')));
      await _settle(tester);
      cart = container.read(cartControllerProvider);
      expect(cart.items.first.quantity, 2);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('search_qty_1')))
            .data,
        '2',
      );

      await tester.tap(find.byKey(const ValueKey('search_dec_1')));
      await _settle(tester);
      cart = container.read(cartControllerProvider);
      expect(cart.items.first.quantity, 1);

      // Recent searches are persisted.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(kRecentCatalogSearchesKey), ['جبن موزريلا']);
      await tester.pump(const Duration(milliseconds: 400));
    },
  );

  testWidgets('closed stores cannot be added to the cart', (tester) async {
    await _pumpSearch(tester, initialQuery: 'جبن');
    await _settle(tester);

    final closed = find.byKey(const ValueKey('search_closed_2'));
    expect(closed, findsOneWidget);
    expect(find.text('مغلق الآن'), findsOneWidget);
    expect(tester.widget<FilledButton>(closed).onPressed, isNull);
  });

  testWidgets('products with variants open the variant picker', (
    tester,
  ) async {
    await _pumpSearch(tester, initialQuery: 'جبن');
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('search_add_3')));
    await _settle(tester);

    expect(find.text('اختر الخيارات'), findsOneWidget);
    expect(find.text('كبير'), findsWidgets);
  });

  testWidgets('empty results offer a tappable did-you-mean', (tester) async {
    final api = await _pumpSearch(tester, initialQuery: 'موزرلا');
    await _settle(tester);

    final didYouMean = find.byKey(const Key('catalog_search_did_you_mean'));
    expect(didYouMean, findsOneWidget);

    await tester.tap(didYouMean);
    await _settle(tester);

    expect(api.searchCalls, ['موزرلا', 'موزريلا']);
    expect(find.byKey(const ValueKey('search_result_5:1')), findsOneWidget);
  });

  group('arabicMatchRanges', () {
    test('highlights the typed prefix with Arabic folding', () {
      expect(arabicMatchRanges('جبن موزريلا', 'جب'), [
        const TextMatchRange(0, 2),
      ]);
      expect(arabicMatchRanges('الجبنة البيضاء', 'جبنه'), [
        const TextMatchRange(2, 6),
      ]);
      expect(arabicMatchRanges('حليب', 'xyz'), isEmpty);
    });

    test('normalizes hamza, ta marbuta, tashkeel and digits', () {
      expect(normalizeArabic('أَحْمَد  إسلام'), 'احمد اسلام');
      expect(normalizeArabic('جبنة'), 'جبنه');
      expect(normalizeArabic('٣ لتر'), '3 لتر');
      expect(normalizeArabic('Pepsi-Cola!'), 'pepsi cola');
    });
  });
}
