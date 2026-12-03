import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/moderation/user_moderation_actions.dart';
import 'package:maslaki/features/social/data/social_api.dart';
import 'package:maslaki/features/social/state/social_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSocialApi extends SocialApi {
  _FakeSocialApi() : super(Dio());

  final reports = <Map<String, Object?>>[];
  final blocked = <int>[];

  @override
  Future<Map<String, dynamic>> reportUser({
    required int userId,
    required String reason,
    String? details,
  }) async {
    reports.add({'userId': userId, 'reason': reason, 'details': details});
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> blockRelation(int userId) async {
    blocked.add(userId);
    return {'ok': true};
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(_FakeSocialApi, ProviderContainer)> pump(
    WidgetTester tester, {
    VoidCallback? onBlocked,
  }) async {
    final api = _FakeSocialApi();
    final container = ProviderContainer(
      overrides: [socialApiProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [
                UserModerationMenuButton(
                  userId: 42,
                  userName: 'Seller',
                  reportTitle: 'Report listing',
                  contextNote: 'listing 7',
                  onBlocked: onBlocked,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return (api, container);
  }

  testWidgets('report sends the reason and the listing note', (tester) async {
    final (api, _) = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('moderation-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('moderation-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('report-reason-${reportReasons[1]}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report-submit')));
    await tester.pumpAndSettle();

    expect(api.reports, hasLength(1));
    expect(api.reports.single['userId'], 42);
    expect(api.reports.single['reason'], reportReasons[1]);
    expect(api.reports.single['details'], 'listing 7');
  });

  testWidgets('block confirms, blocks and remembers the user', (tester) async {
    var blockedCalls = 0;
    final (api, container) = await pump(
      tester,
      onBlocked: () => blockedCalls++,
    );
    await tester.tap(find.byKey(const ValueKey('moderation-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('moderation-block')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('block-confirm')));
    await tester.pumpAndSettle();

    expect(api.blocked, [42]);
    expect(blockedCalls, 1);
    expect(container.read(blockedUsersProvider), {42});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('moderation.blocked_user_ids.v1'), ['42']);
  });
}
