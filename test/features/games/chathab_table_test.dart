import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/realtime/maslaki_realtime_service.dart';
import 'package:maslaki/features/games/data/chathab_api.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_sounds.dart';
import 'package:maslaki/features/games/data/games_api.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_3d_scene_view.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_cards.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_scene.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_table_fx.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_table_screen.dart';

class _Server implements HttpClientAdapter {
  final calls = <String>[];
  final bodies = <String, dynamic>{};
  final replies = <String, Object>{};

  /// Calls answered with a server error.
  final failing = <String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final call =
        '${options.method} ${options.path.replaceFirst('/api/games/chathab', '')}';
    calls.add(call);
    bodies[call] = options.data;
    if (failing.contains(call)) {
      return _json({
        'error': {'code': 'BOOM'},
      }, 500);
    }
    if (replies[call] case final reply?) return _json(reply);
    if (call == 'GET /rooms/7') return _json(table());
    if (call == 'GET /rooms/7/watch') return _json(table(mySeat: null));
    if (call == 'POST /rooms/7/chat') {
      return _json({'ok': true, 'messageId': 50, 'flagged': false});
    }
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
  _Realtime([this.stream]);
  final Stream<MaslakiRealtimeEvent>? stream;

  @override
  Future<Stream<MaslakiRealtimeEvent>?> subscribeDefaultUserChannel() async =>
      stream;
}

const _people = [
  (1, 'علي', {'person': 'shab', 'frame': 'maslaki', 'hat': 'maslaki'}),
  (2, 'سعاد', {'person': 'khala', 'scarf': 'maslaki', 'crown': 'champ'}),
  (null, 'أبو جاسم', {'person': 'haji'}),
  (4, 'زهراء', {'person': 'bint'}),
];

/// A table of [players] chairs (v2 data: drunk glasses, not lives): me
/// (user 1), سعاد (user 2), a bot «أبو جاسم», and زهراء.
Map<String, dynamic> table({
  int? mySeat = 0,
  int players = 3,
  int version = 1,
  int turn = 0,
  bool canCall = false,
  bool mustCall = false,
  String visibility = 'public',
  int? eventId,
  String status = 'active',
  String phase = 'playing',
  List<Map<String, dynamic>>? hand,
  List<Map<String, dynamic>> events = const [],
  List<Map<String, dynamic>> messages = const [],
  List<int> drunk = const [0, 2, 1, 4],
  Set<int> out = const {},
  int seq = 3,
  int watchers = 2,
}) => {
  'room': {
    'id': 7,
    'hostUserId': 1,
    'visibility': visibility,
    'status': status,
    'stateVersion': version,
    'winnerSeat': null,
    'eventId': eventId,
  },
  'mySeat': mySeat,
  'watching': mySeat == null,
  'watchers': watchers,
  'seats': [
    for (var i = 0; i < players; i++)
      {
        'seat': i,
        'userId': _people[i].$1,
        'isBot': _people[i].$1 == null,
        'name': _people[i].$2,
        'look': _people[i].$3,
        'drunk': drunk[i],
        'out': out.contains(i),
      },
  ],
  'game': {
    'phase': phase,
    'round': 2,
    'symbol': 'king',
    'turn': turn,
    'drunk': drunk.take(players).toList(),
    'glasses': 6,
    'counts': [3, 4, 2, 5].take(players).toList(),
    'pile': 2,
    'lastPlay': canCall ? {'seat': players - 1, 'count': 2} : null,
    'canCall': canCall,
    'mustCall': mustCall,
    'hand': mySeat == null
        ? <dynamic>[]
        : hand ??
              [
                {'id': 'c0', 'kind': 'king'},
                {'id': 'c7', 'kind': 'ace'},
                {'id': 'c13', 'kind': 'queen'},
                {'id': 'c19', 'kind': 'joker'},
              ],
    'seq': seq,
    'events': events,
    'lastRound': false,
    'winner': null,
  },
  'messages': messages,
  'turnEndsInMs': phase == 'playing' ? 20000 : null,
  'nextDealInMs': null,
  'startsInMs': null,
  'turnSeconds': 30,
  'voiceAvailable': false,
  'monitored': visibility == 'cup' || visibility == 'public',
  'reward': null,
};

/// Records which effects the table asked for, instead of playing them.
class _Recorder extends ChathabSounds {
  _Recorder() : super.silent();

  final played = <ChathabSound>[];

  @override
  void play(ChathabSound sound, {Duration delay = Duration.zero}) =>
      played.add(sound);
}

void main() {
  late _Server server;
  late ChathabSounds sounds;
  StreamController<MaslakiRealtimeEvent>? realtime;

  setUp(() {
    server = _Server();
    sounds = ChathabSounds.silent();
    realtime = null;
  });

  Widget app({double text = 1, bool still = true}) => ProviderScope(
    overrides: [
      chathabSoundsProvider.overrideWithValue(sounds),
      chathabApiProvider.overrideWithValue(
        ChathabApi(
          Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = server,
        ),
      ),
      gamesApiProvider.overrideWithValue(GamesApi(Dio())),
      maslakiRealtimeServiceProvider.overrideWithValue(
        _Realtime(realtime?.stream),
      ),
    ],
    child: MaterialApp(
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(text),
          disableAnimations: still,
        ),
        child: Directionality(textDirection: TextDirection.rtl, child: c!),
      ),
      home: const Scaffold(body: Text('HOME')),
    ),
  );

  /// Opens [screen] above a home page, so leaving has somewhere to go.
  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    double text = 1,
    bool still = true,
  }) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(text: text, still: still));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await tester.pump();
    // The turn bar runs while motion is on: never settles.
    still
        ? await tester.pumpAndSettle()
        : await tester.pump(const Duration(milliseconds: 600));
  }

  /// Lets the fake server answer: Dio needs real time to pass.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Finder inScene(Finder f) =>
      find.descendant(of: find.byType(ChathabScene), matching: f);

  testWidgets('fits 360 wide with text x1.3: plates, tray, table card', (
    tester,
  ) async {
    await open(
      tester,
      ChathabTableScreen(initial: table(canCall: true)),
      text: 1.3,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('سعاد'), findsOneWidget);
    expect(find.text('أبو جاسم'), findsOneWidget);
    expect(find.text('أنت'), findsOneWidget);
    expect(find.text('چاي وچذب'), findsOneWidget);
    expect(find.text('الجولة 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-symbol')), findsOneWidget);
    expect(find.text('الباشا'), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-call')), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-play')), findsOneWidget);
    expect(find.text('👀 2'), findsOneWidget);
    // Real cards in the hand, with their rank letters; my tray of six.
    expect(find.byType(ChathabCard), findsWidgets);
    expect(find.text('★'), findsWidgets);
    expect(
      tester
          .widgetList<ChathabGlassTray>(find.byType(ChathabGlassTray))
          .map((t) => t.drunk),
      containsAll([0, 2, 1]),
    );
    await close(tester);
  });

  testWidgets('3 players: two opponents left and right, the middle is empty', (
    tester,
  ) async {
    await open(tester, ChathabTableScreen(initial: table()));
    expect(inScene(find.byKey(const ValueKey('chathab-seat-1'))), findsOne);
    expect(inScene(find.byKey(const ValueKey('chathab-seat-2'))), findsOne);
    expect(inScene(find.byKey(const ValueKey('chathab-seat-0'))), findsNothing);
    expect(find.byKey(const ValueKey('chathab-empty-center')), findsOneWidget);
    expect(find.text('فارغ'), findsOneWidget);
    // Turn order after me: seat 1 on the left, seat 2 on the right.
    final left = tester.getCenter(find.byKey(const ValueKey('chathab-seat-1')));
    final right = tester.getCenter(
      find.byKey(const ValueKey('chathab-seat-2')),
    );
    expect(left.dx, lessThan(right.dx));
    await close(tester);
  });

  testWidgets('2 players: the one opponent sits in the middle', (tester) async {
    await open(tester, ChathabTableScreen(initial: table(players: 2)));
    expect(tester.takeException(), isNull);
    expect(inScene(find.byKey(const ValueKey('chathab-seat-1'))), findsOne);
    expect(find.byKey(const ValueKey('chathab-empty-left')), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-empty-right')), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-empty-center')), findsNothing);
    await close(tester);
  });

  testWidgets('4 players: every chair is taken, in turn order after me', (
    tester,
  ) async {
    await open(
      tester,
      ChathabTableScreen(initial: table(players: 4, mySeat: 2, turn: 3)),
      text: 1.3,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('فارغ'), findsNothing);
    // After seat 2 come 3, 0, 1: left, center, right.
    double x(int seat) =>
        tester.getCenter(find.byKey(ValueKey('chathab-seat-$seat'))).dx;
    expect(x(3), lessThan(x(0)));
    expect(x(0), lessThan(x(1)));
    expect(inScene(find.byKey(const ValueKey('chathab-seat-2'))), findsNothing);
    expect(find.text('زهراء'), findsOneWidget);
    await close(tester);
  });

  testWidgets('picks up to three cards and plays them', (tester) async {
    await open(
      tester,
      ChathabTableScreen(
        initial: table(
          hand: [
            for (final id in ['c0', 'c1', 'c7', 'c18'])
              {'id': id, 'kind': 'king'},
          ],
        ),
      ),
    );
    final play = find.byKey(const ValueKey('chathab-play'));
    expect(tester.widget<ChathabPillButton>(play).onPressed, isNull);

    for (final id in ['c0', 'c7', 'c18', 'c1']) {
      await tester.tap(find.byKey(ValueKey('chathab-card-$id')));
      await tester.pump();
    }
    expect(find.text('تگدر تنزّل ثلاث ورقات بالكثير'), findsOneWidget);
    expect(find.text('العب (3)'), findsOneWidget);
    // A picked card rises out of the fan.
    final picked = tester.getTopLeft(
      find.descendant(
        of: find.byKey(const ValueKey('chathab-card-c0')),
        matching: find.byType(ChathabCard),
      ),
    );
    final resting = tester.getTopLeft(
      find.descendant(
        of: find.byKey(const ValueKey('chathab-card-c1')),
        matching: find.byType(ChathabCard),
      ),
    );
    expect(picked.dy, lessThan(resting.dy));
    // Tapping again puts a card back.
    await tester.tap(find.byKey(const ValueKey('chathab-card-c18')));
    await tester.pump();
    expect(find.text('العب (2)'), findsOneWidget);

    server.replies['POST /rooms/7/play'] = table(
      version: 2,
      turn: 1,
      seq: 4,
      hand: [
        {'id': 'c1', 'kind': 'king'},
        {'id': 'c18', 'kind': 'king'},
      ],
      events: [
        {'seq': 4, 'type': 'play', 'seat': 0, 'count': 2},
      ],
    );
    await tester.tap(play);
    await settle(tester);
    final body = server.bodies['POST /rooms/7/play'] as Map;
    expect(body['cardIds'], ['c0', 'c7']);
    expect('${body['commandId']}', isNotEmpty);
    expect(find.byKey(const ValueKey('chathab-card-c0')), findsNothing);
    expect(find.textContaining('أنت نزّل 2 ويگول كلها الباشا'), findsOneWidget);
    // Not my turn any more: the cards cannot be picked.
    await tester.tap(find.byKey(const ValueKey('chathab-card-c1')));
    await tester.pump();
    expect(find.text('العب (1)'), findsNothing);
    await close(tester);
  });

  testWidgets(
    'sounds: a slap per card, the call and the caught lie, the sour glass',
    (tester) async {
      final recorder = _Recorder();
      sounds = recorder;
      await open(tester, ChathabTableScreen(initial: table(canCall: true)));
      server.replies['POST /rooms/7/call'] = table(
        version: 2,
        phase: 'round_over',
        seq: 6,
        drunk: [0, 2, 2, 0],
        out: {2},
        events: [
          {
            'seq': 4,
            'type': 'call',
            'seat': 0,
            'target': 2,
            'cards': ['queen', 'king'],
            'lie': true,
            'drinker': 2,
            'symbol': 'queen',
          },
          {'seq': 5, 'type': 'drink', 'seat': 2, 'drunk': 2, 'sour': true},
          {'seq': 6, 'type': 'out', 'seat': 2},
        ],
      );
      await tester.tap(find.byKey(const ValueKey('chathab-call')));
      await settle(tester);
      expect(
        recorder.played,
        containsAllInOrder([ChathabSound.call, ChathabSound.reveal]),
      );
      // The glass is drunk once the reveal has gone.
      expect(recorder.played, isNot(contains(ChathabSound.sip)));
      await tester.pump(const Duration(milliseconds: 2500));
      expect(recorder.played, contains(ChathabSound.sip));
      // The mute button is on the table.
      expect(find.byKey(const ValueKey('chathab-sound')), findsOneWidget);
      await close(tester);
    },
  );

  testWidgets('«چذّاب!» turns the play over; the liar drinks the sour glass', (
    tester,
  ) async {
    await open(tester, ChathabTableScreen(initial: table(canCall: true)));
    server.replies['POST /rooms/7/call'] = table(
      version: 2,
      phase: 'round_over',
      seq: 6,
      drunk: [0, 2, 2, 0],
      out: {2},
      events: [
        {
          'seq': 4,
          'type': 'call',
          'seat': 0,
          'target': 2,
          'cards': ['queen', 'king'],
          'lie': true,
          'drinker': 2,
          'symbol': 'queen',
        },
        {'seq': 5, 'type': 'drink', 'seat': 2, 'drunk': 2, 'sour': true},
        {'seq': 6, 'type': 'out', 'seat': 2},
      ],
    );
    await tester.tap(find.byKey(const ValueKey('chathab-call')));
    await settle(tester);
    expect(server.calls, contains('POST /rooms/7/call'));
    expect(find.byKey(const ValueKey('chathab-reveal')), findsOneWidget);
    expect(find.text('طلع چذّاب! 🤥'), findsOneWidget);
    expect(find.text('أبو جاسم يشرب استكان من صينيته 🫖'), findsOneWidget);
    // The call's own table card, not the (maybe newer) game symbol.
    expect(find.textContaining('چانت الست'), findsOneWidget);
    expect(find.text('طلع'), findsOneWidget);
    // The glass waits for the reveal to go: the panel covers the heads.
    expect(find.text('حامض! 😖'), findsNothing);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.byKey(const ValueKey('chathab-reveal')), findsNothing);
    expect(find.text('حامض! 😖'), findsOneWidget);
    expect(find.text('حلو 😮‍💨'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('حامض! 😖'), findsNothing);
    // The stamp stays while the player is out.
    expect(find.text('طلع'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a wrong call: the caller drinks a sweet glass and stays', (
    tester,
  ) async {
    await open(tester, ChathabTableScreen(initial: table(canCall: true)));
    server.replies['POST /rooms/7/call'] = table(
      version: 2,
      phase: 'round_over',
      seq: 5,
      drunk: [1, 2, 1, 0],
      events: [
        {
          'seq': 4,
          'type': 'call',
          'seat': 0,
          'target': 2,
          'cards': ['king', 'joker'],
          'lie': false,
          'drinker': 0,
        },
        {'seq': 5, 'type': 'drink', 'seat': 0, 'drunk': 1, 'sour': false},
      ],
    );
    await tester.tap(find.byKey(const ValueKey('chathab-call')));
    await settle(tester);
    expect(find.text('طلع صادق! 😇'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('حلو 😮‍💨'), findsOneWidget);
    expect(find.text('حامض! 😖'), findsNothing);
    expect(find.text('طلع'), findsNothing);
    await close(tester);
  });

  testWidgets('a watcher sees no hand, seat 0 at the bottom, phrases only', (
    tester,
  ) async {
    await open(
      tester,
      ChathabTableScreen(initial: table(mySeat: null), watch: true),
    );
    expect(find.byKey(const ValueKey('chathab-watching')), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-play')), findsNothing);
    expect(find.byKey(const ValueKey('chathab-call')), findsNothing);
    expect(find.byKey(const ValueKey('chathab-card-c0')), findsNothing);
    expect(find.byKey(const ValueKey('chathab-react-laugh')), findsNothing);
    expect(find.text('أنت'), findsNothing);
    // Seat 0 in the bottom strip, the others on the chairs.
    expect(find.byKey(const ValueKey('chathab-seat-0')), findsOneWidget);
    expect(inScene(find.byKey(const ValueKey('chathab-seat-0'))), findsNothing);
    expect(inScene(find.byKey(const ValueKey('chathab-seat-1'))), findsOne);
    expect(find.text('علي'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chathab-phrases')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chathab-chat-text')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chathab-phrase-trust_me')));
    await settle(tester);
    expect(server.bodies['POST /rooms/7/chat'], {'phrase': 'trust_me'});

    await tester.pump(const Duration(seconds: 3));
    expect(server.calls, contains('GET /rooms/7/watch'));
    expect(server.calls, isNot(contains('GET /rooms/7')));
    await close(tester);
  });

  testWidgets('a watcher\'s own message is theirs: no unread, no report', (
    tester,
  ) async {
    final mine = {
      'id': 60,
      'userId': 9,
      'name': 'أنا',
      'seat': null,
      'body': 'حظ أوفر',
      'kind': 'phrase',
    };
    server.replies['GET /rooms/7/watch'] = {
      ...table(mySeat: null, messages: [mine]),
      'viewerId': 9,
    };
    await open(
      tester,
      ChathabTableScreen(
        initial: {...table(mySeat: null), 'viewerId': 9},
        watch: true,
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    final badge = tester.widget<Badge>(
      find.descendant(
        of: find.byKey(const ValueKey('chathab-chat')),
        matching: find.byType(Badge),
      ),
    );
    expect(badge.isLabelVisible, isFalse);
    await close(tester);
  });

  testWidgets('a moderator watches through the monitor: nothing to send', (
    tester,
  ) async {
    var fetched = 0;
    await open(
      tester,
      ChathabTableScreen(
        initial: table(mySeat: null),
        watch: true,
        moderatorFetch: () async {
          fetched++;
          return table(mySeat: null);
        },
      ),
    );
    expect(find.byKey(const ValueKey('chathab-moderating')), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-watching')), findsNothing);
    expect(find.byKey(const ValueKey('chathab-phrases')), findsNothing);
    expect(find.byKey(const ValueKey('chathab-chat')), findsNothing);
    expect(find.byKey(const ValueKey('chathab-react-laugh')), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(fetched, greaterThan(0));
    expect(server.calls, isNot(contains('GET /rooms/7/watch')));
    await close(tester);
  });

  testWidgets('chat: sends text, reports a message, hides a writer', (
    tester,
  ) async {
    final initial = table(
      messages: [
        {
          'id': 9,
          'userId': 2,
          'name': 'سعاد',
          'seat': 1,
          'body': 'هلا بيكم',
          'kind': 'text',
        },
      ],
    );
    server.replies['GET /rooms/7'] = initial;
    await open(tester, ChathabTableScreen(initial: initial));
    await tester.tap(find.byKey(const ValueKey('chathab-chat')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('chathab-chat-text')),
      'هلا خالة',
    );
    await tester.tap(find.byKey(const ValueKey('chathab-chat-send')));
    await settle(tester);
    expect(server.bodies['POST /rooms/7/chat'], {'text': 'هلا خالة'});

    await tester.longPress(find.text('هلا بيكم'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chathab-report-message')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('كلام غير لائق'));
    await settle(tester);
    expect(server.bodies['POST /rooms/7/report'], {
      'messageId': 9,
      'reason': 'كلام غير لائق',
    });
    expect(find.textContaining('وصل بلاغك'), findsOneWidget);

    await tester.longPress(find.text('هلا بيكم'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chathab-mute-user')));
    await tester.pumpAndSettle();
    expect(find.text('هلا بيكم'), findsNothing);
    await close(tester);
  });

  testWidgets('a long press on a chair offers to hide or report', (
    tester,
  ) async {
    await open(tester, ChathabTableScreen(initial: table()));
    await tester.longPress(find.byKey(const ValueKey('chathab-seat-1')));
    await tester.pumpAndSettle();
    expect(find.text('بلّغ عن سعاد'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('a tournament table says it is monitored', (tester) async {
    await open(
      tester,
      ChathabTableScreen(initial: table(visibility: 'cup', eventId: 3)),
    );
    expect(find.byKey(const ValueKey('chathab-monitored')), findsOneWidget);
    expect(
      find.text('هاي الطاولة يراقبها المشرفون (الدردشة والصوت)'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('a friends table has no monitoring banner', (tester) async {
    await open(
      tester,
      ChathabTableScreen(initial: table(visibility: 'private')),
    );
    expect(find.byKey(const ValueKey('chathab-monitored')), findsNothing);
    await close(tester);
  });

  testWidgets('leaving a running game asks first', (tester) async {
    await open(tester, ChathabTableScreen(initial: table()));
    await tester.tap(find.byKey(const ValueKey('chathab-leave')));
    await tester.pumpAndSettle();
    expect(find.textContaining('لاعب آلي ياخذ مكانك'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chathab-stay')));
    await tester.pumpAndSettle();
    expect(server.calls, isNot(contains('POST /rooms/7/leave')));
    expect(find.byKey(const ValueKey('chathab-play')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chathab-leave')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chathab-leave-sure')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /rooms/7/leave'));
    expect(find.text('HOME'), findsOneWidget);
    await close(tester);
  });

  testWidgets('leaving a tournament table warns it is the way out', (
    tester,
  ) async {
    var opened = 0;
    await open(
      tester,
      ChathabTableScreen(
        initial: table(visibility: 'cup', eventId: 3),
        eventScreen: (id) {
          opened = id;
          return const Scaffold(body: Text('BRACKET'));
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('chathab-leave')));
    await tester.pumpAndSettle();
    expect(find.textContaining('تطلع من البطولة'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chathab-leave-sure')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /rooms/7/leave'));
    expect(opened, 3);
    expect(find.text('BRACKET'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a finished table leaves without asking', (tester) async {
    await open(
      tester,
      ChathabTableScreen(
        initial: table(status: 'completed', phase: 'game_over'),
      ),
    );
    expect(find.byKey(const ValueKey('chathab-again')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chathab-leave')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(server.calls, isNot(contains('POST /rooms/7/leave')));
    expect(find.text('HOME'), findsOneWidget);
    await close(tester);
  });

  final layouts = <String, ChathabTableScreen Function()>{
    'lobby': () => ChathabTableScreen(
      initial:
          {
              ...table(
                status: 'lobby',
                phase: 'waiting',
                visibility: 'private',
              ),
              'startsInMs': 15000,
            }
            ..['room'] = {
              ...table()['room'] as Map,
              'status': 'lobby',
              'visibility': 'private',
              'inviteCode': 'MOON42',
            },
    ),
    'game over': () => ChathabTableScreen(
      initial:
          {
              ...table(status: 'completed', phase: 'game_over'),
              'reward': {'gained': 40, 'level': 3, 'leveledUp': true},
            }
            ..['game'] = {
              ...table()['game'] as Map,
              'phase': 'game_over',
              'winner': 0,
            },
    ),
    'watching': () =>
        ChathabTableScreen(initial: table(mySeat: null), watch: true),
    'watching 4': () => ChathabTableScreen(
      initial: table(mySeat: null, players: 4),
      watch: true,
    ),
    'must call': () => ChathabTableScreen(
      initial: table(canCall: true, mustCall: true, hand: const []),
    ),
    'five cards, last round, out seat': () => ChathabTableScreen(
      initial: {
        ...table(
          players: 4,
          canCall: true,
          out: {2},
          drunk: [5, 3, 6, 1],
          hand: [
            for (final (i, k) in [
              'ace',
              'king',
              'queen',
              'joker',
              'ace',
            ].indexed)
              {'id': 'c$i', 'kind': k},
          ],
        ),
      }..['game'] = {...table()['game'] as Map, 'lastRound': true},
    ),
  };
  for (final entry in layouts.entries) {
    testWidgets('${entry.key} fits 360 wide with text x1.3', (tester) async {
      await open(tester, entry.value(), text: 1.3);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('the lobby shows the code and lets the host start', (
    tester,
  ) async {
    await open(tester, layouts['lobby']!());
    expect(find.textContaining('MOON42'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chathab-start-fill')));
    await settle(tester);
    expect(server.bodies['POST /rooms/7/start'], {'fill': true});
    await close(tester);
  });

  testWidgets('with motion on: flip, glass, camera and confetti run', (
    tester,
  ) async {
    await open(
      tester,
      ChathabTableScreen(initial: table(canCall: true)),
      still: false,
    );
    server.replies['POST /rooms/7/call'] =
        {...table(version: 2, status: 'completed', phase: 'game_over', seq: 7)}
          ..['game'] = {
            ...table()['game'] as Map,
            'phase': 'game_over',
            'winner': 0,
            'seq': 7,
            'events': [
              {
                'seq': 4,
                'type': 'call',
                'seat': 0,
                'target': 1,
                'cards': ['queen'],
                'lie': true,
                'drinker': 1,
              },
              {'seq': 5, 'type': 'drink', 'seat': 1, 'drunk': 3, 'sour': true},
              {'seq': 6, 'type': 'out', 'seat': 1},
              {'seq': 7, 'type': 'game_over', 'winner': 0},
            ],
          };
    await tester.tap(find.byKey(const ValueKey('chathab-call')));
    await settle(tester);
    // The paper flies for three seconds; the glass flies after the reveal
    // (2.4) and lands 1.6 later.
    expect(find.byType(ChathabConfetti), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('حامض! 😖'), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-winner')), findsOneWidget);
    expect(find.byKey(const ValueKey('chathab-again')), findsOneWidget);
    expect(find.textContaining('فزت'), findsWidgets);
    await close(tester);
  });

  group('v4 HUD and 3D bridge', () {
    test('safety odds follow round(100·(1 − 1/(6 − drunk)))', () {
      expect(
        [for (var d = 0; d <= 5; d++) chathabSafetyOdds(d)],
        [83, 80, 75, 67, 50, 0],
      );
    });

    for (final (drunk, odds) in [
      (0, 83),
      (1, 80),
      (2, 75),
      (3, 67),
      (4, 50),
      (5, 0),
    ]) {
      testWidgets(
        'the HUD shows my tray $drunk/6 and «احتمال السلامة $odds%»',
        (tester) async {
          await open(
            tester,
            ChathabTableScreen(initial: table(drunk: [drunk, 2, 1, 4])),
            text: 1.3,
          );
          expect(tester.takeException(), isNull);
          final tray = find.byKey(const ValueKey('chathab-my-tray'));
          expect(
            find.descendant(of: tray, matching: find.text('$drunk/6')),
            findsOne,
          );
          expect(find.text('احتمال السلامة $odds%'), findsOneWidget);
          // My turn: «دورك» lit at the top right, «الدور عليك» in the middle.
          expect(
            find.descendant(of: tray, matching: find.text('دورك')),
            findsOne,
          );
          expect(find.text('الدور عليك'), findsOneWidget);
          // The HUD sits left to right: last action, turn, my tray.
          final host = tester.getCenter(
            find.byKey(const ValueKey('chathab-host')),
          );
          final turn = tester.getCenter(
            find.byKey(const ValueKey('chathab-turn')),
          );
          expect(host.dx, lessThan(turn.dx));
          expect(turn.dx, lessThan(tester.getCenter(tray).dx));
          await close(tester);
        },
      );
    }

    testWidgets('out of the game: no odds; another turn names its player', (
      tester,
    ) async {
      await open(
        tester,
        ChathabTableScreen(
          initial: table(turn: 1, drunk: [3, 2, 1, 4], out: {0}),
        ),
      );
      expect(find.textContaining('احتمال السلامة'), findsNothing);
      expect(find.text('صينيتك'), findsOneWidget);
      expect(find.text('دور سعاد'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the hand is held over the scene with the wrists behind it', (
      tester,
    ) async {
      await open(tester, ChathabTableScreen(initial: table()), text: 1.3);
      expect(inScene(find.byType(ChathabCard)), findsNothing);
      expect(find.byType(ChathabWrists), findsOneWidget);
      final wrists = tester.getRect(find.byType(ChathabWrists));
      final card = tester.getRect(
        find.byKey(const ValueKey('chathab-card-c0')),
      );
      // Big cards, fanned: overlapping neighbours, tilted outer ones.
      expect(card.width, greaterThanOrEqualTo(56));
      final next = tester.getRect(
        find.byKey(const ValueKey('chathab-card-c7')),
      );
      expect(next.left, lessThan(card.right));
      expect(card.bottom, greaterThan(wrists.top));
      await close(tester);
    });

    testWidgets('3D: sends kinds and counts, follows the page anchors', (
      tester,
    ) async {
      final controller = Completer<Chathab3dSceneController>();
      final sent = <Map<String, dynamic>>[];
      await open(
        tester,
        ChathabTableScreen(
          initial: table(players: 4),
          scene3dBuilder: (c) {
            c.sender = sent.add;
            if (!controller.isCompleted) controller.complete(c);
            return const ColoredBox(
              key: ValueKey('fake-3d'),
              color: Colors.black,
            );
          },
        ),
      );
      final scene = await controller.future;
      expect(find.byKey(const ValueKey('fake-3d')), findsOneWidget);
      // No baked plates to cover in 3D.
      expect(find.text('فارغ'), findsNothing);
      scene.deliver({'type': 'ready'});
      await tester.pump();
      await tester.pump();
      final state = sent.lastWhere((m) => m['type'] == 'state')['state'] as Map;
      final seats = [for (final s in state['seats'] as List) s as Map];
      // Seats 1, 2, 3 at left, centre, right; سعاد (khala) is saad, the bot
      // (haji) is haji, زهراء falls back to the free shab: all distinct.
      expect([for (final s in seats) s['seat']], [1, 2, 3]);
      expect([for (final s in seats) s['kind']], ['saad', 'haji', 'shab']);
      expect([for (final s in seats) s['cards']], [4, 2, 5]);
      // v5: the page holds my real cards; Flutter's fan and wrists step aside.
      expect(state['viewerHand'], 'page');
      expect(
        [for (final c in state['hand'] as List) (c as Map)['id']],
        ['c0', 'c7', 'c13', 'c19'],
      );
      expect(state['selected'], isEmpty);
      expect(state['mySeat'], 0);
      expect(state['watch'], isFalse);
      expect(find.byType(ChathabWrists), findsNothing);
      expect(find.byKey(const ValueKey('chathab-card-c0')), findsNothing);
      expect(find.byKey(const ValueKey('chathab-play')), findsOneWidget);

      Offset plate(int seat) =>
          tester.getCenter(find.byKey(ValueKey('chathab-seat-$seat')));
      final scenebox = tester.getRect(find.byType(ChathabScene));
      scene.deliver({
        'type': 'anchors',
        'seats': {
          '1': {
            'head': [0.2, 0.5],
            'hand': [0.3, 0.6],
            'scale': 1,
          },
          '3': {
            'head': [0.8, 0.5],
            'hand': [0.7, 0.6],
            'scale': 1,
          },
        },
        'pile': [0.5, 0.55],
      });
      await tester.pump();
      final before = plate(1);
      expect(before.dx, closeTo(scenebox.left + scenebox.width * 0.2, 2));
      expect(plate(3).dx, closeTo(scenebox.left + scenebox.width * 0.8, 2));
      expect(before.dy, lessThan(scenebox.top + scenebox.height * 0.5));

      scene.deliver({
        'type': 'anchors',
        'seats': {
          '1': {
            'head': [0.6, 0.45],
            'hand': [0.6, 0.6],
          },
          // Junk is ignored.
          'x': {
            'head': [0.1, 0.1],
          },
          '3': {'head': 'no'},
        },
      });
      await tester.pump();
      expect(plate(1).dx, closeTo(scenebox.left + scenebox.width * 0.6, 2));
      expect(plate(1).dy, lessThan(before.dy));

      // The page gives up: back to the 2.5D scene and its own chairs.
      scene.deliver({'type': 'unsupported'});
      await tester.pump();
      expect(find.byKey(const ValueKey('fake-3d')), findsNothing);
      // The 2.5D fallback holds the real fan again, exactly as before.
      expect(find.byType(ChathabWrists), findsOneWidget);
      expect(find.byKey(const ValueKey('chathab-card-c0')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    /// Opens [initial] with a stand-in 3D page that is ready; answers the
    /// page's controller and every message sent to it.
    Future<(Chathab3dSceneController, List<Map<String, dynamic>>)> open3d(
      WidgetTester tester,
      Map<String, dynamic> initial, {
      bool watch = false,
    }) async {
      final controller = Completer<Chathab3dSceneController>();
      final sent = <Map<String, dynamic>>[];
      await open(
        tester,
        ChathabTableScreen(
          initial: initial,
          watch: watch,
          scene3dBuilder: (c) {
            c.sender = sent.add;
            if (!controller.isCompleted) controller.complete(c);
            return const ColoredBox(color: Colors.black);
          },
        ),
      );
      final scene = await controller.future;
      scene.deliver({'type': 'ready'});
      await tester.pump();
      await tester.pump();
      return (scene, sent);
    }

    Map<dynamic, dynamic> lastState(List<Map<String, dynamic>> sent) =>
        sent.lastWhere((m) => m['type'] == 'state')['state'] as Map;

    Map<dynamic, dynamic> seatIn(Map<dynamic, dynamic> state, int seat) =>
        (state['seats'] as List).cast<Map<dynamic, dynamic>>().firstWhere(
          (s) => s['seat'] == seat,
        );

    testWidgets('3D: cards picked on the page are the ones «العب» plays', (
      tester,
    ) async {
      final (scene, sent) = await open3d(tester, table());
      // Unknown ids are dropped; at most three.
      scene.deliver({
        'type': 'select',
        'ids': ['c13', 'nope', 'c7'],
      });
      await tester.pump();
      await tester.pump();
      expect(find.text('العب (2)'), findsOneWidget);
      expect(lastState(sent)['selected'], ['c7', 'c13']);
      // Unpicking on the page empties the play button again.
      scene.deliver({'type': 'select', 'ids': <String>[]});
      await tester.pump();
      expect(find.text('العب'), findsOneWidget);
      scene.deliver({
        'type': 'select',
        'ids': ['c13', 'c7'],
      });
      await tester.pump();
      server.replies['POST /rooms/7/play'] = table(
        version: 2,
        turn: 1,
        seq: 4,
        hand: [
          {'id': 'c0', 'kind': 'king'},
          {'id': 'c19', 'kind': 'joker'},
        ],
      );
      await tester.tap(find.byKey(const ValueKey('chathab-play')));
      await settle(tester);
      final body = server.bodies['POST /rooms/7/play'] as Map;
      expect(body['cardIds'], ['c13', 'c7']);
      // The played cards leave the page's hand and its selection.
      await tester.pump();
      final state = lastState(sent);
      expect(
        [for (final c in state['hand'] as List) (c as Map)['id']],
        ['c0', 'c19'],
      );
      expect(state['selected'], isEmpty);
      await close(tester);
    });

    testWidgets('3D: my head turn goes to the server at most every 250 ms', (
      tester,
    ) async {
      final (scene, sent) = await open3d(tester, table());
      expect(lastState(sent)['sendLook'], isTrue);
      int looks() =>
          server.calls.where((c) => c == 'POST /rooms/7/look').length;
      // Lets Dio reach the fake server, moving the fake clock only 8 ms.
      Future<void> net() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 1));
        }
      }

      scene.deliver({'type': 'look', 'yaw': -0.5, 'pitch': 0.1});
      await net();
      expect(looks(), 1);
      expect(server.bodies['POST /rooms/7/look'], {'yaw': -0.5, 'pitch': 0.1});
      // Three more inside the 250 ms: only the newest goes, when it ends.
      scene
        ..deliver({'type': 'look', 'yaw': -0.4, 'pitch': 0.1})
        ..deliver({'type': 'look', 'yaw': -0.3, 'pitch': 0.1})
        ..deliver({'type': 'look', 'yaw': 0.25, 'pitch': -0.2});
      await tester.pump(const Duration(milliseconds: 100));
      await net();
      expect(looks(), 1);
      await tester.pump(const Duration(milliseconds: 160));
      await net();
      expect(looks(), 2);
      expect(server.bodies['POST /rooms/7/look'], {'yaw': 0.25, 'pitch': -0.2});
      // The same look again is not sent; a failing server is shrugged off.
      await tester.pump(const Duration(milliseconds: 300));
      scene.deliver({'type': 'look', 'yaw': 0.25, 'pitch': -0.2});
      await net();
      expect(looks(), 2);
      server.failing.add('POST /rooms/7/look');
      scene.deliver({'type': 'look', 'yaw': 0.9, 'pitch': 0});
      await net();
      expect(looks(), 3);
      expect(tester.takeException(), isNull);
      // A sheet over the table stops the looks.
      await tester.pump(const Duration(milliseconds: 300));
      server.failing.clear();
      await tester.tap(find.byKey(const ValueKey('chathab-chat')));
      await tester.pumpAndSettle();
      scene.deliver({'type': 'look', 'yaw': -0.9, 'pitch': 0});
      await net();
      expect(looks(), 3);
      expect(sent.last['type'], anyOf('pause', 'state'));
      expect(sent.any((m) => m['type'] == 'pause'), isTrue);
      await close(tester);
    });

    testWidgets('3D: watchers never send a look and see the bottom player', (
      tester,
    ) async {
      final (scene, sent) = await open3d(
        tester,
        table(mySeat: null),
        watch: true,
      );
      final state = lastState(sent);
      expect(state['sendLook'], isFalse);
      expect(state['watch'], isTrue);
      expect(state['viewerHand'], 'none');
      expect(seatIn(state, 0)['spot'], 'south');
      scene.deliver({'type': 'look', 'yaw': 0.5, 'pitch': 0});
      scene.deliver({
        'type': 'select',
        'ids': ['c0'],
      });
      await settle(tester);
      expect(server.calls, isNot(contains('POST /rooms/7/look')));
      await close(tester);
    });

    testWidgets(
      '3D: other players\' looks reach the page (realtime, snapshot)',
      (tester) async {
        realtime = StreamController<MaslakiRealtimeEvent>.broadcast();
        addTearDown(realtime!.close);
        final initial = table();
        // The snapshot's latest head turn of seat 2 (beside their Maslaki look).
        ((initial['seats'] as List)[2] as Map)['look'] = {
          'person': 'haji',
          'yaw': -0.35,
          'pitch': 0.2,
        };
        final (scene, sent) = await open3d(tester, initial);
        expect(seatIn(lastState(sent), 2)['look'], {
          'yaw': -0.35,
          'pitch': 0.2,
        });
        expect(seatIn(lastState(sent), 1)['look'], isNull);

        MaslakiRealtimeEvent look(int room, int seat, num yaw, num pitch) =>
            MaslakiRealtimeEvent(
              topic: 'user',
              event: 'chathab_look',
              data: {'roomId': room, 'seat': seat, 'yaw': yaw, 'pitch': pitch},
              envelope: const {},
            );
        realtime!
          ..add(look(7, 1, 0.5, -0.25))
          // Another table, and my own seat: ignored.
          ..add(look(8, 2, 1, 1))
          ..add(look(7, 0, 1, 1));
        await tester.pump();
        final live = sent.where((m) => m['type'] == 'look').toList();
        expect(live, [
          {'type': 'look', 'seat': 1, 'yaw': 0.5, 'pitch': -0.25},
        ]);
        // The next state carries it too, until it grows stale (10 s).
        scene.deliver({'type': 'anchors', 'seats': const {}});
        server.replies['GET /rooms/7'] = table(version: 2);
        await tester.pump(const Duration(seconds: 3));
        await settle(tester);
        expect(seatIn(lastState(sent), 1)['look'], {
          'yaw': 0.5,
          'pitch': -0.25,
        });
        await tester.pump(const Duration(seconds: 8));
        await settle(tester);
        server.replies['GET /rooms/7'] = table(version: 3, turn: 1);
        await tester.pump(const Duration(seconds: 3));
        await settle(tester);
        expect(seatIn(lastState(sent), 1)['look'], isNull);
        await close(tester);
      },
    );

    testWidgets('3D: the call is flipped on the page, then the glass drunk', (
      tester,
    ) async {
      final (_, sent) = await open3d(tester, table(players: 4));
      server.replies['GET /rooms/7'] = table(
        players: 4,
        version: 2,
        seq: 5,
        drunk: const [0, 2, 2, 4],
        events: [
          {
            'seq': 4,
            'type': 'call',
            'seat': 1,
            'target': 2,
            'cards': ['ace', 'queen'],
            'lie': true,
            'drinker': 2,
            'symbol': 'king',
          },
          {'seq': 5, 'type': 'drink', 'seat': 2, 'drunk': 2, 'sour': false},
        ],
      );
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      var state = lastState(sent);
      expect(state['reveal'], {
        'seq': 4,
        'cards': ['ace', 'queen'],
        'lie': true,
        'target': 2,
        'caller': 1,
      });
      expect(seatIn(state, 1)['action'], 'call');
      // The drinker's glass stays full until the reveal goes.
      expect(seatIn(state, 2)['drunk'], 1);
      expect(seatIn(state, 2)['action'], isNull);
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump();
      state = lastState(sent);
      expect(state['reveal'], isNull);
      expect(seatIn(state, 2)['drunk'], 2);
      expect(seatIn(state, 2)['action'], 'drink');
      expect(seatIn(state, 2)['sour'], isFalse);
      await close(tester);
    });

    test('kinds stay distinct and follow the looks when they can', () {
      expect(
        chathabSeatKinds({
          ChathabSpot.left: {'person': 'bint'},
          ChathabSpot.center: {'person': 'bint'},
          ChathabSpot.right: {'person': 'bint'},
        }),
        {
          ChathabSpot.left: 'shab',
          ChathabSpot.center: 'haji',
          ChathabSpot.right: 'saad',
        },
      );
      expect(
        chathabSeatKinds({
          ChathabSpot.left: {'person': 'sheikh'},
          ChathabSpot.right: {'person': 'pasha'},
        }),
        {ChathabSpot.left: 'haji', ChathabSpot.right: 'saad'},
      );
      expect(chathabSeatKinds({ChathabSpot.center: const {}}), {
        ChathabSpot.center: 'shab',
      });
    });
  });

  testWidgets('a walk-out tray shows no sour glass; a sour drink does', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Future<void> tray(bool left) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: Center(child: ChathabGlassTray(drunk: 2, out: true, left: left)),
      ),
    );
    await tray(true);
    expect(find.bySemanticsLabel('طلع من اللعبة، شرب 2 من 6'), findsOneWidget);
    expect(find.bySemanticsLabel('طلع بالاستكان الحامض'), findsNothing);
    await tray(false);
    expect(find.bySemanticsLabel('طلع بالاستكان الحامض'), findsOneWidget);
    handle.dispose();
  });
}
