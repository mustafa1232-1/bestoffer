import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/realtime/maslaki_realtime_service.dart';
import 'package:maslaki/features/games/data/domino_api.dart';
import 'package:maslaki/features/games/ui/domino/domino_home_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_room_screen.dart';
import 'package:maslaki/features/games/ui/domino/domino_scene_view.dart';

class _Server implements HttpClientAdapter {
  final calls = <String>[];
  final bodies = <String, dynamic>{};
  int version = 1;
  String status = 'active';
  int activeRoomId = 0;
  bool giftReady = true;
  (int, String)? refuse;
  int dropped = 0;

  Map<String, dynamic> state([int id = 7]) => {
    'room': {
      'id': id,
      'mode': 'duel',
      'visibility': 'solo',
      'status': status,
      'target': 101,
      'stateVersion': version,
    },
    'mySeat': 0,
    'seats': <dynamic>[],
    'game': {'phase': 'playing', 'turn': 0},
  };

  Map<String, dynamic> get profile => {
    'xp': 120,
    'level': 2,
    'levelXp': 100,
    'nextLevelXp': 250,
    'games': 3,
    'wins': 1,
    'look': {'tiles': 'ivory', 'table': 'walnut', 'hand': 'bare'},
    'items': {
      'tiles': [
        {'id': 'gold', 'name': 'ذهب', 'level': 12, 'unlocked': false},
      ],
      'table': <dynamic>[],
      'hand': <dynamic>[],
      'reaction': <dynamic>[],
    },
    'streak': 3,
    'gift': {
      'ready': giftReady,
      'day': 3,
      'xp': 30,
      'streak': 2,
      'days': [20, 25, 30, 35, 40, 50, 80],
    },
    'tasks': [
      {'id': 'g2', 'name': 'العب لعبتين', 'xp': 30, 'goal': 2, 'progress': 2},
      {'id': 'w1', 'name': 'اربح لعبة', 'xp': 30, 'goal': 1, 'progress': 0},
    ],
    'badges': [
      {
        'id': 'wins10',
        'name': 'عشر انتصارات',
        'goal': 10,
        'progress': 1,
        'done': false,
        'gift': 'فيروز',
      },
    ],
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/games/domino', '');
    calls.add('${options.method} $path');
    bodies['${options.method} $path'] = options.data;
    if (dropped > 0 && options.method == 'POST') {
      dropped--;
      throw const SocketException('lost');
    }
    final no = refuse;
    if (no != null && path.endsWith('/play')) {
      return _json({'message': no.$2}, no.$1);
    }
    if (path == '/home') {
      return _json({
        'profile': profile,
        'activeRoomId': activeRoomId == 0 ? null : activeRoomId,
        'leaderboard': [
          {'name': 'سارة', 'level': 9, 'wins': 40, 'xp': 2000},
        ],
      });
    }
    if (path == '/look') return _json(profile);
    if (path == '/gift' || path.endsWith('/claim')) {
      giftReady = path != '/gift' && giftReady;
      return _json({
        'profile': profile,
        'reward': {'gained': 30, 'leveledUp': false, 'unlocked': <dynamic>[]},
      });
    }
    if (path.endsWith('/leave') || path.endsWith('/react')) {
      return _json({'ok': true});
    }
    if (options.method == 'POST') version++;
    return _json(state());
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

  Widget? buildScene(DominoSceneController controller) {
    scene = controller;
    controller.sender = toPage.add;
    return const Text('SCENE');
  }

  setUp(() {
    server = _Server();
    toPage = [];
  });

  Widget app(Widget child) => ProviderScope(
    overrides: [
      dominoApiProvider.overrideWithValue(
        DominoApi(
          Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = server,
        ),
      ),
      maslakiRealtimeServiceProvider.overrideWithValue(_Realtime()),
    ],
    child: MaterialApp(
      builder: (_, c) =>
          Directionality(textDirection: TextDirection.rtl, child: c!),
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

  Future<void> openRoom(WidgetTester tester) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DominoRoomScreen(
                  initial: server.state(),
                  profile: server.profile,
                  sceneBuilder: buildScene,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    scene.deliver({'type': 'ready'});
    await settle(tester);
  }

  List<Map<String, dynamic>> sent(String type) =>
      toPage.where((m) => m['type'] == type).toList();

  for (final size in const [Size(320, 640), Size(390, 844), Size(1024, 700)]) {
    testWidgets('home fits ${size.width} wide', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
      await settle(tester);
      expect(find.text('مستوى 2'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('العب مع الناس'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.scrollUntilVisible(
        find.text('سارة'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      expect(find.text('سارة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a solo game is opened with the chosen options', (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    await tester.tap(find.text('فريقين 2×2'));
    await tester.tap(find.text('151'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('domino-solo')));
    await settle(tester);
    expect(server.bodies['POST /rooms'], {
      'mode': 'pairs',
      'visibility': 'solo',
      'target': 151,
      'botLevel': 2,
    });
    expect(find.text('SCENE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the daily gift and a finished task are claimed once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    expect(find.byKey(const ValueKey('domino-task-w1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('domino-gift')));
    await settle(tester);
    expect(find.text('+30 خبرة'), findsWidgets);
    expect(find.byKey(const ValueKey('domino-gift')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('domino-task-g2')));
    await settle(tester);
    expect(server.calls.where((c) => c == 'POST /gift'), hasLength(1));
    expect(server.calls, contains('POST /tasks/g2/claim'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running game is offered instead of a new one', (tester) async {
    server.activeRoomId = 7;
    await tester.pumpWidget(app(DominoHomeScreen(sceneBuilder: buildScene)));
    await settle(tester);
    expect(find.byKey(const ValueKey('domino-quick')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('domino-resume')));
    await settle(tester);
    expect(server.calls, contains('GET /rooms/7'));
    expect(find.text('SCENE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap in the scene becomes one move and the answer is drawn', (
    tester,
  ) async {
    await openRoom(tester);
    expect(sent('profile'), hasLength(1));
    expect(sent('state'), isNotEmpty);
    scene.deliver({
      'type': 'play',
      'tile': [6, 4],
      'end': 'left',
    });
    scene.deliver({
      'type': 'play',
      'tile': [6, 4],
      'end': 'left',
    });
    await settle(tester);
    expect(
      server.calls.where((c) => c == 'POST /rooms/7/play'),
      hasLength(1),
      reason: 'one move at a time',
    );
    final body = server.bodies['POST /rooms/7/play'] as Map;
    expect(body['tile'], [6, 4]);
    expect('${body['commandId']}', matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
    expect((sent('state').last['state'] as Map)['room']['stateVersion'], 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a lost reply is asked again with the same command', (
    tester,
  ) async {
    await openRoom(tester);
    server.dropped = 1;
    scene.deliver({'type': 'draw'});
    await settle(tester);
    expect(server.calls.where((c) => c == 'POST /rooms/7/draw'), hasLength(2));
    expect(sent('reject'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused move restores the table and says why', (tester) async {
    await openRoom(tester);
    server.refuse = (409, 'DOMINO_NOT_YOUR_TURN');
    scene.deliver({
      'type': 'play',
      'tile': [1, 2],
      'end': 'right',
    });
    await settle(tester);
    final reject = sent('reject').single;
    expect(reject['text'], 'ليس دورك الآن.');
    expect(reject['state'], isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('back asks inside the page; leaving frees the seat', (
    tester,
  ) async {
    await openRoom(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(sent('back'), hasLength(1));
    expect(find.text('SCENE'), findsOneWidget);
    scene.deliver({'type': 'leave'});
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(server.calls, contains('POST /rooms/7/leave'));
    expect(find.text('SCENE'), findsNothing);
  });

  testWidgets('a closed table returns to the previous screen', (tester) async {
    await openRoom(tester);
    server
      ..version = 5
      ..status = 'cancelled';
    scene.deliver({'type': 'resync'});
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('SCENE'), findsNothing);
  });

  testWidgets('an unsupported device can still go back', (tester) async {
    await openRoom(tester);
    scene.deliver({'type': 'unsupported'});
    await settle(tester);
    await tester.tap(find.text('رجوع'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('open'), findsOneWidget);
  });

  test('the bundled page is built from its sources', () {
    final page = File('assets/games/domino/index.html').readAsStringSync();
    for (final name in ['gl.js', 'hand.js', 'scene.js']) {
      final source = File('tool/domino/$name').readAsStringSync();
      expect(
        page.replaceAll('\r\n', '\n').contains(source.replaceAll('\r\n', '\n')),
        isTrue,
        reason: 'run node tool/domino/build.mjs',
      );
    }
    expect(page.contains('<script src='), isFalse);
    expect(page.contains('http'), isFalse, reason: 'works offline');
  });
}
