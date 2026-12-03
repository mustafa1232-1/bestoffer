import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/network/dio_client.dart';
import 'package:maslaki/core/storage/secure_storage.dart';
import 'package:maslaki/features/admin/ui/admin_open_market_screen.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/features/social/models/social_models.dart';
import 'package:maslaki/features/social/state/social_controller.dart';

const _listingsPath = '/api/admin/open-market/listings';
const _interactionsPath = '/api/admin/open-market/interactions';
const _promotionsPath = '/api/admin/open-market/promotion-requests';

class _MarketAdapter implements HttpClientAdapter {
  _MarketAdapter({
    List<Map<String, dynamic>>? listings,
    List<Map<String, dynamic>>? interactions,
    List<Map<String, dynamic>>? promotions,
  }) : responses = {
         _listingsPath: {
           'listings': listings ?? [_listing()],
         },
         _interactionsPath: {
           'interactions': interactions ?? [_interaction()],
         },
         _promotionsPath: {
           'requests': promotions ?? [_promotion()],
         },
       };

  final Map<String, Object?> responses;
  final List<RequestOptions> requests = [];

  Iterable<RequestOptions> get mutations =>
      requests.where((request) => request.method != 'GET');

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final mutation = options.method == 'PATCH';
    final body = mutation ? {'ok': true} : responses[options.path];
    return ResponseBody.fromString(
      jsonEncode(body ?? {'message': 'Unexpected mocked request'}),
      body == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

Map<String, dynamic> _listing({Object? id = '101', Object? sellerId = '201'}) =>
    {
      'id': id,
      'sellerUserId': sellerId,
      'title': 'إعلان الهاتف',
      'sellerName': 'البائع',
      'sellerPhone': '07700000001',
      'priceIqd': '200000',
      'inquiryCount': 2,
      'status': 'active',
    };

Map<String, dynamic> _interaction({Object? buyerId = '202'}) => {
  'id': '301',
  'buyerUserId': buyerId,
  'buyerName': 'المشتري',
  'title': 'استفسار عن الهاتف',
  'channel': 'message_app',
  'createdAt': '2026-11-24T10:00:00.000Z',
};

Map<String, dynamic> _promotion({
  Object? id = '401',
  Object? requesterId = '203',
}) => {
  'id': id,
  'requesterUserId': requesterId,
  'listingId': '101',
  'title': 'ترقية إعلان الهاتف',
  'sellerName': 'صاحب الترقية',
  'status': 'pending',
};

class _CapturingSocialController extends SocialController {
  _CapturingSocialController(super.ref, this.recipients);
  final List<int> recipients;

  @override
  Future<SocialChatThread?> createThreadWithUser(int userId) async {
    recipients.add(userId);
    return null;
  }
}

Future<void> _pumpScreen(
  WidgetTester tester,
  _MarketAdapter adapter, {
  List<int>? recipients,
}) async {
  final client = DioClient(SecureStore());
  // All networking is intercepted locally; no credentials or production calls.
  client.dio.interceptors.clear();
  client.dio.httpClientAdapter = adapter;
  client.dio.options.baseUrl = 'http://127.0.0.1';
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioClientProvider.overrideWithValue(client),
        socialControllerProvider.overrideWith(
          (ref) => _CapturingSocialController(ref, recipients ?? []),
        ),
      ],
      child: const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: AdminOpenMarketScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String text) async {
  await tester.tap(find.widgetWithText(Tab, text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('all admin tabs render PostgreSQL string identifiers', (
    tester,
  ) async {
    final adapter = _MarketAdapter();
    await _pumpScreen(tester, adapter);
    expect(tester.takeException(), isNull);
    expect(find.text('إعلان الهاتف'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);

    await _tab(tester, 'التفاعلات');
    expect(tester.takeException(), isNull);
    expect(find.text('استفسار عن الهاتف'), findsOneWidget);

    await _tab(tester, 'الترقيات');
    expect(tester.takeException(), isNull);
    expect(find.text('ترقية إعلان الهاتف'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(adapter.mutations, isEmpty);
  });

  for (final status in {
    'active': 'إظهار الإعلان',
    'paused': 'إيقاف مؤقت',
    'sold': 'تم البيع',
    'removed': 'إزالة',
  }.entries) {
    testWidgets('listing ${status.key} uses its parsed identifier', (
      tester,
    ) async {
      final adapter = _MarketAdapter();
      await _pumpScreen(tester, adapter);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(status.value));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final request = adapter.mutations.single;
      expect(request.method, 'PATCH');
      expect(request.path, '$_listingsPath/101/status');
      expect(request.data, {'status': status.key});
      expect(find.text('إعلان الهاتف'), findsOneWidget);
    });
  }

  for (final action in {'approve': 'ترقية 7 أيام', 'reject': 'رفض'}.entries) {
    testWidgets('promotion ${action.key} uses its parsed request identifier', (
      tester,
    ) async {
      final adapter = _MarketAdapter();
      await _pumpScreen(tester, adapter);
      await _tab(tester, 'الترقيات');
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(action.value));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final request = adapter.mutations.single;
      expect(request.method, 'PATCH');
      expect(request.path, '$_promotionsPath/401');
      expect(request.data, {'action': action.key, 'days': 7});
      expect(find.text('ترقية إعلان الهاتف'), findsOneWidget);
    });
  }

  testWidgets('messages parse seller buyer and requester string identifiers', (
    tester,
  ) async {
    final adapter = _MarketAdapter();
    final recipients = <int>[];
    await _pumpScreen(tester, adapter, recipients: recipients);

    await tester.tap(find.text('إعلان الهاتف'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(recipients, [201]);

    await _tab(tester, 'التفاعلات');
    await tester.tap(find.text('استفسار عن الهاتف'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(recipients, [201, 202]);

    await _tab(tester, 'الترقيات');
    await tester.tap(find.text('مراسلة'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(recipients, [201, 202, 203]);
    expect(adapter.mutations, isEmpty);
  });

  testWidgets('native numeric identifiers remain supported', (tester) async {
    final adapter = _MarketAdapter(
      listings: [_listing(id: 101, sellerId: 201)],
      interactions: [_interaction(buyerId: 202)],
      promotions: [_promotion(id: 401, requesterId: 203)],
    );
    final recipients = <int>[];
    await _pumpScreen(tester, adapter, recipients: recipients);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('إعلان الهاتف'));
    await _tab(tester, 'التفاعلات');
    await tester.tap(find.text('استفسار عن الهاتف'));
    await _tab(tester, 'الترقيات');
    await tester.tap(find.text('مراسلة'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(recipients, [201, 202, 203]);
    expect(find.byType(ErrorWidget), findsNothing);
  });

  for (final invalidId in [null, 'invalid', '0', '-3', 0]) {
    testWidgets('invalid identifier $invalidId never reaches an action', (
      tester,
    ) async {
      final adapter = _MarketAdapter(
        listings: [_listing(id: invalidId, sellerId: invalidId)],
        interactions: [
          {
            ..._interaction(buyerId: invalidId),
            // A buyer interaction must never fall back to another user's ID.
            'requesterUserId': '999',
          },
        ],
        promotions: [_promotion(id: invalidId, requesterId: invalidId)],
      );
      final recipients = <int>[];
      await _pumpScreen(tester, adapter, recipients: recipients);
      expect(tester.takeException(), isNull);
      expect(find.text('إعلان الهاتف'), findsOneWidget);
      await tester.tap(find.text('إعلان الهاتف'));
      await tester.pumpAndSettle();

      final menu = find.byType(PopupMenuButton<String>);
      if (menu.evaluate().isNotEmpty) {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        if (find.text('إظهار الإعلان').evaluate().isNotEmpty) {
          await tester.tap(find.text('إظهار الإعلان'));
          await tester.pumpAndSettle();
        }
      }
      expect(tester.takeException(), isNull);

      await _tab(tester, 'التفاعلات');
      await tester.tap(find.text('استفسار عن الهاتف'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await _tab(tester, 'الترقيات');
      expect(find.text('ترقية إعلان الهاتف'), findsOneWidget);
      await tester.tap(find.text('مراسلة'));
      await tester.tap(find.text('ترقية 7 أيام'));
      await tester.tap(find.text('رفض'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(recipients, isEmpty);
      expect(adapter.mutations, isEmpty);
      expect(
        adapter.requests.every(
          (request) => const [
            _listingsPath,
            _interactionsPath,
            _promotionsPath,
          ].contains(request.path),
        ),
        isTrue,
      );
    });
  }
}
