import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/realtime/maslaki_realtime_service.dart';
import 'package:maslaki/features/games/data/domino_api.dart';
import 'package:maslaki/features/games/data/game_error.dart';
import 'package:maslaki/features/games/data/games_api.dart';
import 'package:maslaki/features/games/ui/domino/domino_cup_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_event_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_history_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_home_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_league_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_room_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_scene_view.dart';
import 'package:share_plus/share_plus.dart';

class _Server implements HttpClientAdapter {
  final calls = <String>[];
  final bodies = <String, dynamic>{};
  final replies = <String, Object>{};
  final errors = <String, (int, String)>{};
  final gates = <String, Completer<void>>{};
  Map<String, dynamic> home = {
    'profile': {
      'level': 2,
      'look': {'person': 'shab'},
      'items': {
        'person': [
          {'id': 'shab', 'name': 'الشاب', 'level': 1, 'unlocked': true},
          {'id': 'haji', 'name': 'الحجي', 'level': 1, 'unlocked': true},
          {
            'id': 'champ',
            'name': 'البطل',
            'badge': 'tier4',
            'unlocked': false,
            'lock': 'وصل درجة الأسطورة',
          },
        ],
      },
    },
    'activeRoomId': null,
    'leaderboard': <dynamic>[],
  };

  Map<String, dynamic> room([int id = 7, Map<String, dynamic>? more]) => {
    'room': {
      'id': id,
      'mode': 'duel',
      'visibility': 'solo',
      'status': 'active',
      'target': 101,
      'stateVersion': 1,
      ...?more,
    },
    'mySeat': 0,
    'seats': <dynamic>[],
    'game': {'phase': 'playing', 'turn': 1},
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final call =
        '${options.method} ${options.path.replaceFirst('/api/games/domino', '')}';
    calls.add(call);
    bodies[call] = options.data;
    await gates[call]?.future;
    final error = errors[call];
    if (error != null) return _json({'message': error.$2}, error.$1);
    if (replies[call] case final reply?) return _json(reply);
    if (call == 'GET /home') return _json(home);
    if (call == 'PUT /look') return _json(home['profile'] as Object);
    if (call == 'GET /rooms/7' || call == 'POST /rooms') return _json(room());
    if (call == 'POST /rooms/join') return _json(room());
    return _json({'ok': true});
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

class _Realtime extends Fake implements MaslakiRealtimeService {
  @override
  Future<Stream<MaslakiRealtimeEvent>?> subscribeDefaultUserChannel() async =>
      null;
}

void main() {
  late _Server server;
  late DominoSceneController scene;
  late List<Map<String, dynamic>> toPage;
  late List<ShareParams> shared;

  Widget? buildScene(DominoSceneController controller) {
    scene = controller;
    controller.sender = toPage.add;
    return const Text('SCENE');
  }

  setUp(() {
    server = _Server();
    toPage = [];
    shared = [];
  });

  Widget app(Widget child, {double text = 1}) => ProviderScope(
    overrides: [
      dominoApiProvider.overrideWithValue(
        DominoApi(
          Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = server,
        ),
      ),
      gamesApiProvider.overrideWithValue(GamesApi(Dio())),
      maslakiRealtimeServiceProvider.overrideWithValue(_Realtime()),
      dominoShareProvider.overrideWithValue((p) async => shared.add(p)),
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

  void sized(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// The screen on top of another, as it is in the app.
  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => screen)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  List<Map<String, dynamic>> sent(String type) =>
      toPage.where((m) => m['type'] == type).toList();
  Iterable<String> posts() => server.calls.where((c) => !c.startsWith('GET'));

  void social() {
    server.home.addAll({
      'invites': [
        {
          'roomId': 9,
          'code': 'ABCDEF',
          'fromName': 'علي',
          'mode': 'duel',
          'target': 101,
        },
      ],
      'league': {
        'tier': 2,
        'tierName': 'فضي',
        'points': 12,
        'rank': 3,
        'endsInMs': 90000000,
      },
      'cup': null,
    });
    server.replies['GET /friends'] = {
      'friends': [
        {'userId': 4, 'name': 'حسن', 'level': 3, 'online': true},
        {'userId': 5, 'name': 'زينب', 'level': 8, 'playing': true},
      ],
    };
    server.replies['GET /live'] = {
      'tables': [
        {
          'roomId': 30,
          'mode': 'duel',
          'scores': [40, 25],
          'watchers': 2,
          'players': [
            {'name': 'كرار'},
            {'name': 'نور'},
          ],
        },
      ],
    };
  }

  Map<String, dynamic> league() => {
    'tier': 2,
    'tierName': 'فضي',
    'points': 12,
    'rank': 1,
    'endsInMs': 90000000,
    'players': [
      {
        'rank': 1,
        'userId': 1,
        'name': 'اسم طويل جدًا لا يتسع له السطر الواحد',
        'person': 'haji',
        'points': 12,
        'me': true,
        'zone': 'up',
      },
      {'rank': 2, 'userId': 2, 'name': 'سارة', 'points': 9, 'zone': 'down'},
    ],
    'last': {'tier': 1, 'rank': 2, 'result': 'up', 'prizeXp': 100},
  };

  Map<String, dynamic> history() => {
    'games': [
      {
        'roomId': 3,
        'mode': 'duel',
        'endedAt': '2026-11-20T10:00:00Z',
        'won': true,
        'scores': [101, 60],
        'others': [
          {'name': 'علي'},
        ],
      },
    ],
    'rivals': [
      {'userId': 8, 'name': 'مريم', 'games': 5, 'wins': 3, 'losses': 2},
    ],
  };

  Map<String, dynamic> cup({
    String status = 'lobby',
    int? myRoomId,
    bool champion = false,
  }) => {
    'cup': {
      'id': 6,
      'status': status,
      'startsInMs': 40000,
      'winnerName': champion ? 'أنا' : null,
      'champion': champion,
    },
    'myRoomId': myRoomId,
    'players': [
      for (var i = 0; i < 8; i++)
        {
          'slot': i,
          'name': 'لاعب باسم طويل رقم $i',
          'isBot': i > 1,
          'me': i == 0,
        },
    ],
    'matches': status == 'lobby'
        ? <dynamic>[]
        : [
            {
              'idx': 0,
              'round': 'qf',
              'a': {'slot': 0, 'name': 'لاعب باسم طويل رقم 0'},
              'b': {'slot': 1, 'name': 'لاعب باسم طويل رقم 1'},
              'scoreA': 51,
              'scoreB': 20,
              'winnerSlot': 0,
              'roomId': null,
              'live': false,
            },
            {
              'idx': 0,
              'round': 'f',
              'a': {'slot': 2, 'name': 'آلي'},
              'b': <String, dynamic>{},
              'roomId': 44,
              'live': true,
            },
          ],
  };

  for (final text in [1.0, 1.6]) {
    final screens = <String, Widget Function()>{
      'home': () => DominoHomeScreen(sceneBuilder: buildScene),
      'league': () => const DominoLeagueScreen(),
      'history': () => const DominoHistoryScreen(),
      'cup': () => DominoCupScreen(cupId: 6, sceneBuilder: buildScene),
    };
    for (final entry in screens.entries) {
      testWidgets('${entry.key} fits 320 wide with text x$text', (
        tester,
      ) async {
        sized(tester, const Size(320, 640));
        social();
        server.replies['GET /league'] = league();
        server.replies['GET /history'] = history();
        server.replies['GET /cups/6'] = cup(status: 'active');
        await tester.pumpWidget(app(entry.value(), text: text));
        await settle(tester);
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 12; i++) {
          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, -320),
            warnIfMissed: false,
          );
          await tester.pump();
        }
        await settle(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('home still works when the new endpoints are missing', (
    tester,
  ) async {
    sized(tester, const Size(400, 2600));
    for (final path in ['/friends', '/live']) {
      server.errors['GET $path'] = (404, 'NOT_FOUND');
    }
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    expect(find.byKey(const ValueKey('domino-quick')), findsOneWidget);
    expect(find.byKey(const ValueKey('domino-league')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an invite is accepted by its code', (tester) async {
    sized(tester, const Size(400, 2600));
    social();
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('domino-invite-9')));
    await settle(tester);
    expect(server.bodies['POST /rooms/join'], {'code': 'ABCDEF'});
    expect(find.text('SCENE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a dismissed invite disappears', (tester) async {
    sized(tester, const Size(400, 2600));
    social();
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('domino-dismiss-9')));
    await settle(tester);
    expect(server.calls, contains('POST /invites/9/dismiss'));
    expect(find.byKey(const ValueKey('domino-invite-9')), findsNothing);
  });

  testWidgets('a tapped notification asks, then joins that table', (
    tester,
  ) async {
    social();
    await tester.pumpWidget(
      app(DominoHomeScreen(inviteRoomId: 9, sceneBuilder: buildScene)),
    );
    await settle(tester);
    expect(server.calls, isNot(contains('POST /rooms/join')));
    await tester.tap(find.byKey(const ValueKey('domino-invite-confirm')));
    await settle(tester);
    expect(server.bodies['POST /rooms/join'], {'code': 'ABCDEF'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an old notification says the invite ended', (tester) async {
    await tester.pumpWidget(
      app(DominoHomeScreen(inviteRoomId: 9, sceneBuilder: buildScene)),
    );
    await settle(tester);
    expect(find.text('انتهت هذه الدعوة.'), findsOneWidget);
    expect(posts(), isEmpty);
  });

  testWidgets('the no-draw rule goes with solo, not with a quick game', (
    tester,
  ) async {
    sized(tester, const Size(400, 2600));
    server.replies['POST /quick'] = server.room(8);
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    await tester.tap(find.text('بدون سحب'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('domino-solo')));
    await settle(tester);
    expect((server.bodies['POST /rooms'] as Map)['rules'], {'draw': false});
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    await tester.tap(find.text('بدون سحب'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('domino-quick')));
    await settle(tester);
    expect((server.bodies['POST /quick'] as Map).containsKey('rules'), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a character is picked; a locked one is not', (tester) async {
    sized(tester, const Size(400, 2600));
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    expect(find.text('وصل درجة الأسطورة'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('domino-person-champ')));
    await settle(tester);
    expect(server.calls, isNot(contains('PUT /look')));
    await tester.tap(find.byKey(const ValueKey('domino-person-haji')));
    await settle(tester);
    expect(server.bodies['PUT /look'], {'kind': 'person', 'id': 'haji'});
  });

  testWidgets('a friend is called from home to a new private table', (
    tester,
  ) async {
    sized(tester, const Size(400, 2600));
    social();
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    expect(find.byKey(const ValueKey('domino-friend-5')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('domino-friend-4')));
    await settle(tester);
    expect((server.bodies['POST /rooms'] as Map)['visibility'], 'private');
    expect(server.bodies['POST /rooms/7/invite'], {'userId': 4});
    expect(find.text('SCENE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('league and history show their rows', (tester) async {
    server.replies['GET /league'] = league();
    server.replies['GET /history'] = history();
    await tester.pumpWidget(app(const DominoLeagueScreen()));
    await settle(tester);
    expect(find.text('سارة'), findsOneWidget);
    expect(find.textContaining('جائزتك +100'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const DominoHistoryScreen()));
    await settle(tester);
    expect(find.textContaining('101 - 60'), findsOneWidget);
    await tester.tap(find.text('خصومي'));
    await settle(tester);
    expect(find.text('مريم'), findsOneWidget);
  });

  testWidgets('a failing screen offers a retry', (tester) async {
    server.errors['GET /league'] = (500, 'INTERNAL');
    await tester.pumpWidget(app(const DominoLeagueScreen()));
    await settle(tester);
    server.errors.clear();
    server.replies['GET /league'] = league();
    await tester.tap(find.text('إعادة المحاولة'));
    await settle(tester);
    expect(find.text('سارة'), findsOneWidget);
  });

  group('watching', () {
    Map<String, dynamic> watched() => {
      ...server.room(30, {'visibility': 'public'}),
      'mySeat': null,
      'watching': true,
      'game': {'phase': 'playing', 'turn': null},
    };

    testWidgets('never posts anything and leaves quietly', (tester) async {
      server.replies['GET /rooms/30/watch'] = watched();
      await open(
        tester,
        DominoRoomScreen(
          initial: watched(),
          watch: true,
          sceneBuilder: buildScene,
        ),
      );
      scene.deliver({'type': 'ready'});
      for (final message in <Map<String, dynamic>>[
        {
          'type': 'play',
          'tile': [1, 2],
          'end': 'left',
        },
        {'type': 'draw'},
        {'type': 'pass'},
        {'type': 'start'},
        {'type': 'again'},
        {'type': 'react', 'id': 'tea'},
        {'type': 'equip', 'kind': 'table', 'id': 'oak'},
        {'type': 'invite'},
        {'type': 'resync'},
      ]) {
        scene.deliver(message);
      }
      await settle(tester);
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      expect(server.calls, contains('GET /rooms/30/watch'));
      expect(server.calls, isNot(contains('GET /rooms/30')));
      expect(find.byType(BottomSheet), findsNothing);
      scene.deliver({'type': 'leave'});
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('SCENE'), findsNothing);
      expect(posts(), isEmpty);
    });

    testWidgets('ends when the server refuses it', (tester) async {
      server.errors['GET /rooms/30/watch'] = (403, 'DOMINO_ROOM_BLOCKED');
      await open(
        tester,
        DominoRoomScreen(
          initial: watched(),
          watch: true,
          sceneBuilder: buildScene,
        ),
      );
      scene.deliver({'type': 'resync'});
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('SCENE'), findsNothing);
    });

    testWidgets('opens from the live list', (tester) async {
      sized(tester, const Size(400, 2600));
      social();
      server.replies['GET /rooms/30/watch'] = watched();
      await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('domino-live-30')));
      await settle(tester);
      expect(find.text('SCENE'), findsOneWidget);
      expect(posts(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the tutorial asks nothing of the server', (tester) async {
    await open(
      tester,
      DominoRoomScreen.tutorial(
        profile: const {'level': 2},
        sceneBuilder: buildScene,
      ),
    );
    scene.deliver({'type': 'ready'});
    for (final type in ['play', 'draw', 'react', 'resync', 'again', 'start']) {
      scene.deliver({'type': type});
    }
    await settle(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(sent('profile'), hasLength(1));
    expect(sent('tutorial'), hasLength(1));
    expect(sent('state'), isEmpty);
    scene.deliver({'type': 'tutorialDone'});
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('SCENE'), findsNothing);
    expect(server.calls, isEmpty);
  });

  testWidgets('a solo table is asked often, but not on my turn', (
    tester,
  ) async {
    Future<int> asked(Map<String, dynamic> state) async {
      server.calls.clear();
      server.replies['GET /rooms/7'] = state;
      await tester.pumpWidget(
        app(
          DominoRoomScreen(
            key: UniqueKey(),
            initial: state,
            sceneBuilder: buildScene,
          ),
        ),
      );
      for (var i = 0; i < 24; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      return server.calls.where((c) => c == 'GET /rooms/7').length;
    }

    expect(await asked(server.room()), inInclusiveRange(2, 4));
    expect(
      await asked({
        ...server.room(),
        'game': {'phase': 'playing', 'turn': 0},
      }),
      0,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('haptics and a checked picture come from the page', (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(
      tester,
      DominoRoomScreen(initial: server.room(), sceneBuilder: buildScene),
    );
    for (final kind in ['light', 'medium', 'heavy', 'success']) {
      scene.deliver({'type': 'haptic', 'kind': kind});
    }
    scene.deliver({
      'type': 'shareImage',
      'data': 'data:image/jpeg;base64,${base64Encode([1, 2, 3])}',
      'text': 'ربحت!',
    });
    scene.deliver({'type': 'shareImage', 'data': 'https://x/y.jpg'});
    scene.deliver({'type': 'shareImage', 'data': 'data:image/jpeg;base64,@@'});
    await settle(tester);
    expect(haptics, hasLength(4));
    expect(shared, hasLength(1));
    expect(shared.single.text, 'ربحت!');
    expect(
      await tester.runAsync(() => shared.single.files!.single.readAsBytes()),
      [1, 2, 3],
    );
    expect(sent('toast'), hasLength(2));
    expect(
      dominoPicture('data:image/jpeg;base64,${'A' * (5 * 1024 * 1024)}'),
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('friends are invited from inside the table', (tester) async {
    sized(tester, const Size(320, 640));
    social();
    await open(
      tester,
      DominoRoomScreen(
        initial: server.room(7, {'visibility': 'private', 'status': 'lobby'}),
        sceneBuilder: buildScene,
      ),
    );
    scene.deliver({'type': 'invite'});
    await settle(tester);
    expect(scene.interactive.value, isFalse);
    server.errors['POST /rooms/7/invite'] = (429, 'DOMINO_INVITE_LIMIT');
    await tester.tap(find.byKey(const ValueKey('domino-invite-friend-5')));
    await settle(tester);
    expect(find.textContaining('دعوات كثيرة'), findsOneWidget);
    server.errors.clear();
    await tester.tap(find.byKey(const ValueKey('domino-invite-friend-4')));
    await settle(tester);
    expect(find.text('دُعي'), findsOneWidget);
    expect(server.bodies['POST /rooms/7/invite'], {'userId': 4});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('voice is offered to friends and starts only by a tap', (
    tester,
  ) async {
    sized(tester, const Size(320, 640));
    server.errors['POST /rooms/7/voice'] = (503, 'DOMINO_VOICE_UNAVAILABLE');
    final state = {
      ...server.room(7, {'visibility': 'private'}),
      'voiceAvailable': true,
    };
    server.replies['GET /rooms/7'] = state;
    await open(
      tester,
      DominoRoomScreen(initial: state, sceneBuilder: buildScene),
    );
    expect(server.calls, isNot(contains('POST /rooms/7/voice')));
    await tester.tap(find.byKey(const ValueKey('domino-voice')));
    await settle(tester);
    expect(server.calls.where((c) => c == 'POST /rooms/7/voice'), hasLength(1));
    expect(find.text('الصوت غير متاح الآن.'), findsOneWidget);
    // The server stops offering it: the bar goes, the table stays.
    server.replies['GET /rooms/7'] = {...state, 'voiceAvailable': false};
    scene.deliver({'type': 'resync'});
    await settle(tester);
    expect(find.byKey(const ValueKey('domino-voice')), findsNothing);
    expect(find.text('SCENE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('a table covered by another screen', () {
    Future<void> cover(WidgetTester tester) async {
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('CHAT')),
              ),
            ),
      );
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
    }

    Future<void> back(WidgetTester tester) async {
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
    }

    for (final refused in [true, false]) {
      testWidgets(refused ? 'is refused' : 'is cancelled while watched', (
        tester,
      ) async {
        final state = server.room(30, {'visibility': 'public'});
        server.replies['GET /rooms/30/watch'] = state;
        await open(
          tester,
          DominoRoomScreen(
            initial: state,
            watch: true,
            sceneBuilder: buildScene,
          ),
        );
        await cover(tester);
        if (refused) {
          server.errors['GET /rooms/30/watch'] = (403, 'DOMINO_ROOM_FORBIDDEN');
        } else {
          server.replies['GET /rooms/30/watch'] = server.room(30, {
            'visibility': 'public',
            'status': 'cancelled',
            'stateVersion': 9,
          });
        }
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);
        expect(find.text('CHAT'), findsOneWidget);
        await back(tester);
        expect(find.text('open'), findsOneWidget);
        expect(find.text('SCENE'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('leaves only itself when its answer comes late', (
      tester,
    ) async {
      await open(
        tester,
        DominoRoomScreen(initial: server.room(), sceneBuilder: buildScene),
      );
      final gate = Completer<void>();
      server.gates['POST /rooms/7/leave'] = gate;
      scene.deliver({'type': 'leave'});
      await settle(tester);
      await cover(tester);
      gate.complete();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('CHAT'), findsOneWidget);
      await back(tester);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('its own sheet closes with it', (tester) async {
      social();
      final state = server.room(7, {
        'visibility': 'private',
        'status': 'lobby',
      });
      server.replies['GET /rooms/7'] = state;
      await open(
        tester,
        DominoRoomScreen(initial: state, sceneBuilder: buildScene),
      );
      scene.deliver({'type': 'invite'});
      await settle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      server.errors['GET /rooms/7'] = (403, 'DOMINO_ROOM_FORBIDDEN');
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('SCENE'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('leaving while a new game is asked for frees the new seat', (
    tester,
  ) async {
    final over = server.room(7, {
      'visibility': 'public',
      'status': 'completed',
    });
    await open(
      tester,
      DominoRoomScreen(initial: over, sceneBuilder: buildScene),
    );
    final gate = Completer<void>();
    server.gates['POST /rooms/7/again'] = gate;
    server.replies['POST /rooms/7/again'] = server.room(8, {
      'visibility': 'public',
      'status': 'lobby',
    });
    scene.deliver({'type': 'again'});
    await settle(tester);
    scene.deliver({'type': 'leave'});
    await settle(tester);
    gate.complete();
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(posts(), ['POST /rooms/7/again', 'POST /rooms/8/leave']);
    expect(find.text('SCENE'), findsNothing);
  });

  group('cup', () {
    for (final watch in [false, true]) {
      testWidgets(
        'the next match is opened from ${watch ? 'a watched' : 'my last'} table',
        (tester) async {
          final last = server.room(43, {
            'visibility': 'cup',
            'cupId': 6,
            'status': watch ? 'active' : 'completed',
          });
          server.replies['GET /rooms/43/watch'] = last;
          server.replies['GET /rooms/44'] = server.room(44, {
            'visibility': 'cup',
            'cupId': 6,
          });
          final waiting = cup(status: 'active');
          waiting['cup'] = {...waiting['cup'] as Map, 'startsInMs': 8000};
          server.replies['GET /cups/6'] = waiting;
          await open(
            tester,
            DominoRoomScreen(
              initial: last,
              watch: watch,
              sceneBuilder: buildScene,
            ),
          );
          await tester.pump(const Duration(milliseconds: 2600));
          await settle(tester);
          expect(
            sent('toast').map((m) => m['text']),
            contains('مباراتك القادمة بعد 8 ثانية'),
          );
          server.replies['GET /cups/6'] = cup(status: 'active', myRoomId: 44);
          await tester.pump(const Duration(milliseconds: 2600));
          await settle(tester);
          await tester.pump(const Duration(seconds: 1));
          await settle(tester);
          expect(server.calls, contains('GET /rooms/44'));
          expect(find.text('SCENE'), findsOneWidget);
          expect(posts(), isEmpty);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }

    testWidgets('joins, waits, then opens my table by itself', (tester) async {
      server.replies['POST /cups/join'] = cup();
      server.replies['GET /cups/6'] = cup();
      server.replies['GET /rooms/44'] = server.room(44, {
        'visibility': 'cup',
        'cupId': 6,
      });
      await tester.pumpWidget(app(DominoCupScreen(sceneBuilder: buildScene)));
      await settle(tester);
      expect(find.textContaining('تبدأ البطولة بعد'), findsOneWidget);
      expect(find.text('SCENE'), findsNothing);
      server.replies['GET /cups/6'] = cup(status: 'active', myRoomId: 44);
      await tester.pump(const Duration(milliseconds: 2600));
      await settle(tester);
      expect(find.text('SCENE'), findsOneWidget);
      expect(server.calls.where((c) => c == 'POST /cups/join'), hasLength(1));
      // The game ends and the page goes back to the bracket.
      server.replies['GET /rooms/44'] = server.room(44, {
        'visibility': 'cup',
        'cupId': 6,
        'status': 'completed',
        'stateVersion': 9,
      });
      scene.deliver({'type': 'resync'});
      await settle(tester);
      scene.deliver({'type': 'cup'});
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('SCENE'), findsNothing);
      expect(find.byKey(const ValueKey('domino-cup-room')), findsOneWidget);
      expect(server.calls, isNot(contains('POST /rooms/44/again')));
      expect(server.calls, isNot(contains('POST /rooms/44/leave')));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a cup table resumed from home ends in its bracket', (
      tester,
    ) async {
      server.replies['GET /cups/6'] = cup(status: 'completed', champion: true);
      await open(
        tester,
        DominoRoomScreen(
          initial: server.room(44, {
            'visibility': 'cup',
            'cupId': 6,
            'status': 'completed',
          }),
          sceneBuilder: buildScene,
        ),
      );
      scene.deliver({'type': 'cup'});
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.textContaining('أنت بطل الكأس'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a running cup game cannot be left through the cup button', (
      tester,
    ) async {
      await open(
        tester,
        DominoRoomScreen(
          initial: server.room(44, {'visibility': 'cup', 'cupId': 6}),
          sceneBuilder: buildScene,
        ),
      );
      scene.deliver({'type': 'cup'});
      await settle(tester);
      expect(find.text('SCENE'), findsOneWidget);
      expect(posts(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the lobby can be left; the final can be watched', (
      tester,
    ) async {
      server.replies['GET /cups/6'] = cup();
      await open(tester, DominoCupScreen(cupId: 6, sceneBuilder: buildScene));
      await tester.tap(find.byKey(const ValueKey('domino-cup-leave')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(server.calls, contains('POST /cups/6/leave'));
      expect(find.text('open'), findsOneWidget);

      server.replies['GET /cups/6'] = cup(status: 'active');
      server.replies['GET /rooms/44/watch'] = server.room(44);
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('domino-match-f-0')));
      await settle(tester);
      expect(server.calls, contains('GET /rooms/44/watch'));
      expect(find.text('SCENE'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('event', () {
    Map<String, dynamic> event({
      String status = 'open',
      bool registered = false,
      bool checkedIn = false,
      int? slot,
      bool out = false,
      bool champion = false,
      int? myRoomId,
      int? finalRoomId,
      Map<String, dynamic>? myNext,
    }) => {
      'event': {
        'id': 5,
        'title': 'بطولة البسماية',
        'prize': 'وجبة عائلية',
        'status': status,
        'startsAt': '2026-11-30T17:00:00.000Z',
        'startsInMs': 3600000,
        'checkinOpensInMs': status == 'open' ? 2700000 : null,
        'registered': 12,
        'checkedIn': 3,
        'maxPlayers': 64,
        'rules': {
          'target': 51,
          'finalTarget': 101,
          'matchMinutes': 20,
          'checkinMinutes': 15,
        },
        'champion': status == 'completed'
            ? {'name': 'علي', 'person': 'haji'}
            : null,
        'me': {
          'registered': registered,
          'checkedIn': checkedIn,
          'slot': slot,
          'out': out,
          'champion': champion,
        },
      },
      'myRoomId': myRoomId,
      'myNext': myNext,
      'finalRoomId': finalRoomId,
      'currentRound': status == 'active' ? 'النهائي' : null,
      'players': [
        {'slot': 0, 'name': 'أنا', 'person': 'shab', 'me': true},
        {'slot': 1, 'name': 'علي', 'person': 'haji', 'me': false},
      ],
      'rounds': status == 'active' || status == 'completed'
          ? [
              {
                'round': 1,
                'label': 'النهائي',
                'matches': [
                  {
                    'idx': 0,
                    'a': {'slot': 0, 'name': 'أنا'},
                    'b': {'slot': 1, 'name': 'علي'},
                    'scoreA': 20,
                    'scoreB': 31,
                    'winnerSlot': status == 'completed' ? 1 : null,
                    'roomId': finalRoomId ?? myRoomId,
                    'live':
                        status == 'active' && (finalRoomId ?? myRoomId) != null,
                  },
                ],
              },
            ]
          : <dynamic>[],
    };

    testWidgets('home shows the tournament; register, then check in', (
      tester,
    ) async {
      server.home['event'] = event()['event'];
      server.replies['GET /events/5'] = event();
      server.replies['POST /events/5/register'] = event(registered: true);
      await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
      await settle(tester);
      expect(find.byKey(const ValueKey('domino-event-card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('domino-event-card')));
      await settle(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('domino-event-hero')),
          matching: find.textContaining('الجائزة: وجبة عائلية'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('يوم الاثنين 30/11 الساعة 8:00 مساءً'),
        findsWidgets,
      );
      await tester.tap(find.byKey(const ValueKey('domino-event-register')));
      await settle(tester);
      expect(server.calls, contains('POST /events/5/register'));
      expect(
        find.byKey(const ValueKey('domino-event-unregister')),
        findsOneWidget,
      );
      server.replies['GET /events/5'] = event(
        status: 'checkin',
        registered: true,
      );
      server.replies['POST /events/5/checkin'] = event(
        status: 'checkin',
        registered: true,
        checkedIn: true,
      );
      await tester.pump(const Duration(seconds: 21));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('domino-event-checkin')));
      await settle(tester);
      expect(server.calls, contains('POST /events/5/checkin'));
      expect(find.textContaining('حضورك مؤكد'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('domino-event-share')));
      await settle(tester);
      expect(shared.single.text, contains('بطولة البسماية'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('my match opens by itself; at its end back to the bracket', (
      tester,
    ) async {
      server.replies['GET /events/5'] = event(
        status: 'active',
        registered: true,
        checkedIn: true,
        slot: 0,
        myRoomId: 44,
      );
      server.replies['GET /rooms/44'] = server.room(44, {
        'visibility': 'cup',
        'eventId': 5,
      });
      await open(
        tester,
        DominoEventScreen(eventId: 5, sceneBuilder: buildScene),
      );
      await settle(tester);
      expect(find.text('SCENE'), findsOneWidget);
      // Time is up: the table says so once.
      server.replies['GET /rooms/44'] = {
        ...server.room(44, {
          'visibility': 'cup',
          'eventId': 5,
          'stateVersion': 2,
        }),
        'game': {'phase': 'playing', 'turn': 1, 'lastRound': true},
      };
      scene.deliver({'type': 'ready'});
      scene.deliver({'type': 'resync'});
      await settle(tester);
      expect(
        sent('toast').map((m) => m['text']),
        contains('خلص الوقت: هاي آخر جولة، والمتقدم بعدها يفوز'),
      );
      server.replies['GET /rooms/44'] = server.room(44, {
        'visibility': 'cup',
        'eventId': 5,
        'status': 'completed',
        'stateVersion': 9,
      });
      server.replies['GET /events/5'] = event(
        status: 'active',
        registered: true,
        checkedIn: true,
        slot: 0,
        myNext: {'startsInMs': 90000, 'round': 'النهائي', 'opponent': 'علي'},
      );
      scene.deliver({'type': 'resync'});
      await settle(tester);
      scene.deliver({'type': 'cup'});
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('SCENE'), findsNothing);
      expect(find.byKey(const ValueKey('domino-event-next')), findsOneWidget);
      expect(find.textContaining('ضد علي'), findsOneWidget);
      expect(posts(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a finished tournament table from home ends in its page', (
      tester,
    ) async {
      server.replies['GET /events/5'] = event(
        status: 'completed',
        registered: true,
        slot: 0,
        out: true,
      );
      await open(
        tester,
        DominoRoomScreen(
          initial: server.room(44, {
            'visibility': 'cup',
            'eventId': 5,
            'status': 'completed',
          }),
          sceneBuilder: buildScene,
        ),
      );
      scene.deliver({'type': 'cup'});
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('بطل البطولة 🏆'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('someone out watches the final live', (tester) async {
      server.replies['GET /events/5'] = event(
        status: 'active',
        registered: true,
        slot: 3,
        out: true,
        finalRoomId: 50,
      );
      server.replies['GET /rooms/50/watch'] = server.room(50, {
        'visibility': 'cup',
        'eventId': 5,
      });
      await open(
        tester,
        DominoEventScreen(eventId: 5, sceneBuilder: buildScene),
      );
      expect(find.textContaining('خرجت من البطولة'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('domino-event-final')));
      await settle(tester);
      expect(server.calls, contains('GET /rooms/50/watch'));
      expect(find.text('SCENE'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('back while the table loads does not concede the match', (
      tester,
    ) async {
      await open(
        tester,
        DominoRoomScreen(
          initial: server.room(44, {'visibility': 'cup', 'eventId': 5}),
          sceneBuilder: buildScene,
        ),
      );
      expect(find.text('SCENE'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('SCENE'), findsNothing);
      expect(server.calls, isNot(contains('POST /rooms/44/leave')));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a second page of the same event gives way to the first', (
      tester,
    ) async {
      server.replies['GET /events/5'] = event(registered: true);
      await open(
        tester,
        DominoEventScreen(eventId: 5, sceneBuilder: buildScene),
      );
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                DominoEventScreen(eventId: 5, sceneBuilder: buildScene),
          ),
        ),
      );
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(DominoEventScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('every new refusal has its own words', () {
    final seen = <String>{};
    for (final code in [
      'DOMINO_IN_CUP',
      'DOMINO_CUP_NOT_FOUND',
      'DOMINO_CUP_STARTED',
      'DOMINO_INVITE_LIMIT',
      'DOMINO_FRIEND_REQUIRED',
      'DOMINO_VOICE_UNAVAILABLE',
      'DOMINO_IN_EVENT',
      'DOMINO_EVENT_FULL',
      'DOMINO_EVENT_CLOSED',
      'DOMINO_EVENT_NOT_CHECKIN',
      'DOMINO_EVENT_PHONE_REQUIRED',
    ]) {
      final error = StateError(code);
      expect(gameErrorCode(error), code);
      final text = dominoErrorText(error);
      expect(text, isNot('تعذر تنفيذ الحركة.'));
      expect(seen.add(text), isTrue);
    }
  });
}
