import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/games/data/chathab_api.dart';
import 'package:maslaki/features/games/data/games_api.dart';
import 'package:maslaki/features/games/ui/admin_chathab_events_screen.dart';
import 'package:maslaki/features/games/ui/admin_games_monitor_screen.dart';
import 'package:maslaki/features/games/ui/admin_games_monitor_table.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_cards.dart';

/// The monitor and admin event endpoints, answered from memory.
class _Server implements HttpClientAdapter {
  final calls = <String>[];
  final bodies = <String, dynamic>{};
  final replies = <String, Object>{};
  final errors = <String, (int, String)>{};

  static Map<String, dynamic> chathabRoom = {
    'room': {
      'id': 5,
      'visibility': 'cup',
      'status': 'active',
      'stateVersion': 3,
      'eventId': 2,
    },
    'mySeat': null,
    'watching': true,
    'watchers': 4,
    'seats': [
      for (final (i, name) in const ['علي', 'زينب', 'حسين'].indexed)
        {
          'seat': i,
          'userId': 11 + i,
          'isBot': false,
          'name': name,
          'look': {'person': 'shab', 'frame': i == 0 ? 'maslaki' : 'none'},
          'drunk': i,
          'out': false,
        },
    ],
    'game': {
      'phase': 'playing',
      'round': 2,
      'symbol': 'ace',
      'turn': 1,
      'drunk': [0, 1, 2],
      'glasses': 6,
      'counts': [4, 3, 5],
      'pile': 2,
      'lastPlay': {'seat': 0, 'count': 2},
      'hand': <dynamic>[],
      'events': [
        {'type': 'deal', 'round': 1},
        {'type': 'play', 'seat': 1, 'count': 2},
        {
          'type': 'call',
          'seat': 2,
          'target': 1,
          'cards': ['king', 'joker'],
          'lie': true,
          'drinker': 1,
        },
        {'type': 'drink', 'seat': 1, 'drunk': 1, 'sour': false},
        {'type': 'deal', 'round': 2},
        {'type': 'play', 'seat': 0, 'count': 2},
      ],
      'lastRound': false,
    },
    'messages': <dynamic>[],
    'monitored': true,
    'chat': [
      {
        'id': 70,
        'userId': 11,
        'name': 'علي',
        'seat': 0,
        'body': 'صدگني 😇',
        'kind': 'phrase',
        'flagged': false,
        'at': '2026-11-26T18:00:00Z',
      },
      {
        'id': 71,
        'userId': 12,
        'name': 'زينب',
        'seat': 1,
        'body': '*** يا ***',
        'original': 'كلمة مو حلوة',
        'kind': 'text',
        'flagged': true,
        'at': '2026-11-26T18:01:00Z',
      },
    ],
    'reports': [
      {
        'id': 9,
        'messageId': 71,
        'messageBody': '*** يا ***',
        'reporterId': 13,
        'reporterName': 'حسين',
        'reportedUserId': 12,
        'reportedName': 'زينب',
        'reason': 'كلام غير لائق',
        'createdAt': '2026-11-26T18:02:00Z',
        'resolvedAt': null,
      },
    ],
    'muted': <dynamic>[],
  };

  static Map<String, dynamic> dominoRoom = {
    'room': {'id': 8, 'mode': 'duel', 'visibility': 'cup', 'status': 'active'},
    'mySeat': null,
    'watchers': 1,
    'seats': [
      {'seat': 0, 'side': 0, 'userId': 21, 'name': 'سجاد', 'isBot': false},
      {'seat': 1, 'side': 1, 'userId': 22, 'name': 'مريم', 'isBot': false},
    ],
    'game': {
      'phase': 'playing',
      'round': 1,
      'turn': 0,
      'scores': [20, 35],
      'chain': [
        {'t': 1},
      ],
      'boneyard': 6,
      'counts': [5, 6],
    },
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final call =
        '${options.method} ${options.path.replaceFirst('/api/games/admin/monitor', '').replaceFirst('/api/games/admin/chathab/events', '/admin-events')}';
    calls.add(call);
    bodies[call] = options.data;
    final error = errors[call];
    if (error != null) return _json({'message': error.$2}, error.$1);
    if (replies[call] case final reply?) return _json(reply);
    return _json(switch (call) {
      'GET /games' => {
        'games': [
          {
            'game': 'domino',
            'title': 'دومينو',
            'liveTables': 1,
            'activeEvents': 1,
            'upcomingEvents': 0,
          },
          {
            'game': 'chathab',
            'title': 'چاي وچذب',
            'liveTables': 2,
            'activeEvents': 1,
            'upcomingEvents': 3,
          },
        ],
      },
      'GET /chathab/events' || 'GET /domino/events' => {
        'events': [
          {
            'id': 2,
            'title': 'كأس العائلة',
            'status': 'active',
            'startsAt': '2026-11-26T17:00:00Z',
            'registered': 9,
            'checkedIn': 9,
            'maxPlayers': 16,
          },
        ],
      },
      'GET /chathab/live' => {
        'tables': [
          {
            'roomId': 6,
            'visibility': 'public',
            'players': [
              {'name': 'نور', 'isBot': false, 'person': 'khala'},
              {'name': 'أبو سيف', 'isBot': true, 'person': 'haji'},
            ],
          },
        ],
      },
      'GET /domino/live' => {'tables': <dynamic>[]},
      'GET /chathab/events/2' => {
        'event': {'id': 2, 'title': 'كأس العائلة', 'status': 'active'},
        'currentRound': 'الدور الأول',
        'players': [
          for (var s = 0; s < 3; s++)
            {'slot': s, 'name': 'لاعب $s', 'person': 'shab'},
        ],
        'rounds': [
          {
            'round': 1,
            'label': 'الدور الأول',
            'tables': [
              {
                'idx': 0,
                'roomId': 5,
                'live': true,
                'players': [
                  {
                    'slot': 0,
                    'name': 'علي',
                    'drunk': 0,
                    'out': false,
                    'winner': false,
                  },
                  {
                    'slot': 1,
                    'name': 'زينب',
                    'drunk': 1,
                    'out': false,
                    'winner': false,
                  },
                  {
                    'slot': 2,
                    'name': 'حسين',
                    'drunk': 2,
                    'out': false,
                    'winner': false,
                  },
                ],
                'winnerSlot': null,
              },
            ],
          },
          {'round': 2, 'label': 'النهائي', 'tables': <dynamic>[]},
        ],
      },
      'GET /domino/events/2' => {
        'event': {'id': 2, 'title': 'كأس الدومينو', 'status': 'active'},
        'players': [
          {'slot': 0, 'name': 'سجاد'},
          {'slot': 1, 'name': 'مريم'},
        ],
        'rounds': [
          {
            'round': 1,
            'label': 'النهائي',
            'matches': [
              {
                'idx': 0,
                'a': {'slot': 0, 'name': 'سجاد'},
                'b': {'slot': 1, 'name': 'مريم'},
                'scoreA': 20,
                'scoreB': 35,
                'roomId': 8,
                'live': true,
                'winnerSlot': null,
              },
            ],
          },
        ],
      },
      'GET /chathab/rooms/5' => chathabRoom,
      'GET /domino/rooms/8' => dominoRoom,
      'GET /admin-events' => {
        'events': [
          {
            'id': 4,
            'title': 'بطولة الجمعة',
            'status': 'open',
            'startsAt': '2026-12-01T17:00:00Z',
            'registered': 3,
            'maxPlayers': 32,
            'rules': {
              'matchMinutes': 15,
              'checkinMinutes': 15,
              'requireVerified': false,
            },
          },
        ],
      },
      _ => {'ok': true},
    });
  }

  ResponseBody _json(Object body, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;

  setUp(() => server = _Server());

  Widget app(Widget child, {double text = 1.3}) => ProviderScope(
    overrides: [
      chathabApiProvider.overrideWithValue(
        ChathabApi(
          Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = server,
        ),
      ),
      gamesApiProvider.overrideWithValue(GamesApi(Dio())),
    ],
    child: MaterialApp(
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: Directionality(textDirection: TextDirection.rtl, child: c!),
      ),
      home: child,
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Scrolls the page (built lazily) until [finder] is on screen.
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pump();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await reveal(tester, finder);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('game card → tournament → bracket → table, at 360 px and 1.3', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(const AdminGamesMonitorScreen()));
    await settle(tester);
    expect(find.text('مراقبة الألعاب'), findsOneWidget);
    expect(find.text('2 طاولة مباشرة'), findsOneWidget);
    expect(find.text('3 قادمة'), findsOneWidget);

    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('monitor-game-chathab')),
    );
    expect(server.calls, contains('GET /chathab/events'));
    expect(server.calls, contains('GET /chathab/live'));
    expect(find.text('كأس العائلة'), findsOneWidget);
    expect(find.text('أبو سيف'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-event-2')));
    expect(server.calls, contains('GET /chathab/events/2'));
    expect(find.text('النهائي'), findsOneWidget);
    expect(find.text('مباشر · اضغط للمراقبة'), findsOneWidget);
    expect(find.text('زينب'), findsOneWidget);
    expect(find.byType(ChathabGlassTray), findsWidgets);

    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-table-0')));
    expect(server.calls, contains('GET /chathab/rooms/5'));
    expect(find.text('ورقة الطاولة: ميمو'), findsOneWidget);
    // v2: glass trays per seat, the last call's cards face up, the drink.
    expect(
      find.descendant(
        of: find.byType(AdminMonitorTableScreen),
        matching: find.byType(ChathabGlassTray),
      ),
      findsNWidgets(3),
    );
    final revealed = find.byKey(const ValueKey('monitor-revealed'));
    expect(
      find.descendant(of: revealed, matching: find.byType(ChathabCard)),
      findsNWidgets(2),
    );
    expect(find.textContaining('طلع يچذب'), findsWidgets);
    expect(find.textContaining('شرب استكان حلو (1/6)'), findsOneWidget);
    expect(find.text('طاولة بطولة'), findsOneWidget);
    expect(find.text('4 يتفرجون'), findsOneWidget);
    // The flagged message: masked body, and the original for moderators.
    await reveal(tester, find.byKey(const ValueKey('monitor-msg-71')));
    expect(find.text('*** يا ***'), findsOneWidget);
    expect(find.text('الأصل (للمشرفين فقط): كلمة مو حلوة'), findsOneWidget);
    await reveal(tester, find.byKey(const ValueKey('monitor-report-9')));
    expect(find.textContaining('حسين بلّغ على زينب'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Refreshed every 2 s while on screen.
    final before = server.calls.where((c) => c == 'GET /chathab/rooms/5');
    final count = before.length;
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(
      server.calls.where((c) => c == 'GET /chathab/rooms/5').length,
      greaterThan(count),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('domino: duels in the bracket, the table with its scores', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(const AdminGamesMonitorScreen()));
    await settle(tester);
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('monitor-game-domino')),
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-event-2')));
    expect(server.calls, contains('GET /domino/events/2'));
    expect(find.text('سجاد'), findsOneWidget);
    expect(find.text(' 35'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-table-0')));
    expect(server.calls, contains('GET /domino/rooms/8'));
    expect(find.text('النتيجة 20 - 35'), findsOneWidget);
    // Domino has neither chat nor voice.
    expect(find.byKey(const ValueKey('monitor-listen')), findsNothing);
    expect(server.calls.where((c) => c.startsWith('POST')), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('listen is asked only by a tap, and a refusal is shown', (
    tester,
  ) async {
    phone(tester);
    server.errors['POST /chathab/rooms/5/listen'] = (
      503,
      'CHATHAB_VOICE_UNAVAILABLE',
    );
    await tester.pumpWidget(
      app(const AdminMonitorTableScreen(game: 'chathab', roomId: 5)),
    );
    await settle(tester);
    expect(server.calls, isNot(contains('POST /chathab/rooms/5/listen')));
    await reveal(tester, find.byKey(const ValueKey('monitor-listen')));
    expect(find.text('استمع للمكالمة'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-listen')));
    expect(
      server.calls.where((c) => c == 'POST /chathab/rooms/5/listen'),
      hasLength(1),
    );
    expect(find.text('الصوت غير متاح هسة.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a reported friends table shows its reports only: no table, no listen',
    (tester) async {
      phone(tester);
      server.replies['GET /chathab/rooms/6'] = {
        'room': {'id': 6, 'visibility': 'private', 'status': 'active'},
        'watching': true,
        'watchers': 0,
        'reportOnly': true,
        'game': <String, dynamic>{},
        'messages': <dynamic>[],
        'seats': [
          {'seat': 0, 'userId': 11, 'isBot': false, 'name': 'علي'},
          {'seat': 1, 'userId': 12, 'isBot': false, 'name': 'زينب'},
        ],
        'chat': [(_Server.chathabRoom['chat'] as List)[1]],
        'reports': _Server.chathabRoom['reports'],
        'muted': <dynamic>[],
      };
      await tester.pumpWidget(
        app(const AdminMonitorTableScreen(game: 'chathab', roomId: 6)),
      );
      await settle(tester);
      expect(find.byKey(const ValueKey('monitor-report-only')), findsOneWidget);
      expect(find.byKey(const ValueKey('monitor-watch')), findsNothing);
      expect(find.byKey(const ValueKey('monitor-listen')), findsNothing);
      expect(find.text('طاولة أصدقاء (مُبلّغ عنها)'), findsOneWidget);
      await reveal(tester, find.byKey(const ValueKey('monitor-msg-71')));
      expect(find.byKey(const ValueKey('monitor-msg-71')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('mute from the chat with a picked time; resolve a report', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(const AdminMonitorTableScreen(game: 'chathab', roomId: 5)),
    );
    await settle(tester);
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('monitor-mute-msg-71')),
    );
    expect(find.text('كتم دردشة زينب'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-mute-30')));
    expect(server.bodies['POST /chathab/rooms/5/mute'], {
      'userId': 12,
      'minutes': 30,
    });
    expect(find.text('انكتمت دردشة زينب'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-resolve-9')));
    expect(server.calls, contains('POST /chathab/reports/9/resolve'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«شاهد الطاولة» opens the guest screen with the snapshot', (
    tester,
  ) async {
    phone(tester);
    Map<String, dynamic>? shown;
    await tester.pumpWidget(
      app(
        AdminMonitorTableScreen(
          game: 'chathab',
          roomId: 5,
          watchBuilder: (snap) {
            shown = snap;
            return const Scaffold(body: Text('GUEST'));
          },
        ),
      ),
    );
    await settle(tester);
    await tapAndSettle(tester, find.byKey(const ValueKey('monitor-watch')));
    expect(find.text('GUEST'), findsOneWidget);
    expect((shown?['room'] as Map?)?['id'], 5);
    // Covered by the guest screen: no more polling of the monitor view.
    final count = server.calls.length;
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(server.calls.length, count);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chathab tournaments: list, create in Baghdad time', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(const AdminChathabEventsScreen()));
    await settle(tester);
    expect(find.text('بطولة الجمعة'), findsOneWidget);
    expect(
      find.textContaining('2026/12/01 20:00 بتوقيت بغداد'),
      findsOneWidget,
    );
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('admin-chathab-event-new')),
    );
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('admin-chathab-event-save')),
    );
    final body = server.bodies['POST /admin-events'] as Map;
    expect(body['title'], 'بطولة چاي وچذب العائلية');
    expect(body['maxPlayers'], 32);
    expect(body['matchMinutes'], 15);
    expect(body.containsKey('target'), isFalse);
    expect(DateTime.parse('${body['startsAt']}').toUtc().hour, 17);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
