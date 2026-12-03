import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:maslaki/features/open_market/data/open_market_api.dart';
import 'package:maslaki/features/open_market/ui/open_market_editor_screen.dart';
import 'package:maslaki/features/open_market/ui/open_market_my_listings_screen.dart';
import 'package:maslaki/features/open_market/ui/open_market_screen.dart';

class _EmptyMarketApi extends OpenMarketApi {
  _EmptyMarketApi() : super(Dio());

  @override
  Future<List<Map<String, dynamic>>> list({
    String? category,
    String? subcategory,
    String? brand,
    String? search,
    String sort = 'recommended',
    int limit = 20,
    int offset = 0,
  }) async => const [];
}

Future<void> _pumpAsGuest(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        openMarketApiProvider.overrideWithValue(_EmptyMarketApi()),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        home: OpenMarketScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('guest is asked to sign in before the listing form opens', (
    tester,
  ) async {
    await _pumpAsGuest(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byType(OpenMarketEditorScreen), findsNothing);
  });

  testWidgets('guest is asked to sign in before opening my listings', (
    tester,
  ) async {
    await _pumpAsGuest(tester);
    await tester.tap(find.text('إعلاناتي'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byType(OpenMarketMyListingsScreen), findsNothing);
  });
}
