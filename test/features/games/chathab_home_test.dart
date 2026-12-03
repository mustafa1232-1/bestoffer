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
import 'package:maslaki/features/games/ui/chathab/chathab_cards.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_avatar.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_event_screen.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_home_screen.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_table_fx.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_table_screen.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_tutorial.dart';
import 'package:maslaki/features/games/ui/domino/domino_room_screen.dart';
import 'package:share_plus/share_plus.dart';

/// The «چاي وچذب» server, answering from tables the test fills.
class _Server implements HttpClientAdapter {
  final calls = <String>[];
  final bodies = <String, dynamic>{};
  final replies = <String, Object>{};
  final errors = <String, (int, String)>{};

  Map<String, dynamic> home = {
    'profile': {
      'level': 3,
      'xp': 150,
      'levelXp': 100,
      'nextLevelXp': 250,
      'games': 12,
      'wins': 4,
      'stats': {'caught': 6},
      'look': {
        'person': 'shab',
        'frame': 'maslaki',
        'hat': 'none',
        'scarf': 'none',
        'crown': 'none',
      },
      'badges': [
        {
          'id': 'first_win',
          'name': 'أول فوز',
          'goal': 1,
          'progress': 1,
          'done': true,
        },
        {
          'id': 'wins10',
          'name': 'عشر انتصارات',
          'goal': 10,
          'progress': 4,
          'done': false,
        },
      ],
      'items': {
        'person': [
          {'id': 'shab', 'name': 'الشاب', 'unlocked': true, 'lock': 'مستوى 1'},
          {'id': 'haji', 'name': 'الحجي', 'unlocked': true, 'lock': 'مستوى 1'},
          {
            'id': 'champ',
            'name': 'البطل',
            'unlocked': false,
            'lock': 'يفتح بالفوز ببطولة',
          },
        ],
        'frame': [
          {
            'id': 'none',
            'name': 'بلا إطار',
            'unlocked': true,
            'lock': 'مستوى 1',
          },
          {
            'id': 'maslaki',
            'name': 'إطار مسلكي',
            'unlocked': true,
            'lock': 'مستوى 3',
          },
        ],
        'hat': [
          {
            'id': 'none',
            'name': 'بلا طاقية',
            'unlocked': true,
            'lock': 'مستوى 1',
          },
          {
            'id': 'maslaki',
            'name': 'طاقية مسلكي',
            'unlocked': false,
            'lock': 'مستوى 5',
          },
        ],
        'scarf': [
          {
            'id': 'none',
            'name': 'بلا چفية',
            'unlocked': true,
            'lock': 'مستوى 1',
          },
          {
            'id': 'maslaki',
            'name': 'چفية مسلكي',
            'unlocked': false,
            'lock': 'يفتح بعد 10 فوز',
          },
        ],
        'crown': [
          {
            'id': 'none',
            'name': 'بلا تاج',
            'unlocked': true,
            'lock': 'مستوى 1',
          },
          {
            'id': 'champ',
            'name': 'تاج البطل',
            'unlocked': false,
            'lock': 'يفتح بالفوز ببطولة',
          },
        ],
      },
    },
    'activeRoomId': null,
    'live': [
      {
        'roomId': 55,
        'visibility': 'public',
        'eventId': null,
        'round': 2,
        'watchers': 3,
        'players': [
          {
            'name': 'كرار',
            'isBot': false,
            'person': 'haji',
            'drunk': 1,
            'out': false,
          },
          {
            'name': 'نور',
            'isBot': false,
            'person': 'khala',
            'drunk': 3,
            'out': true,
          },
        ],
      },
    ],
    'event': null,
    'items': {'reactions': <dynamic>[], 'phrases': <dynamic>[]},
  };

  Map<String, dynamic> room([int id = 7, Map<String, dynamic>? more]) => {
    'room': {
      'id': id,
      'inviteCode': null,
      'hostUserId': 1,
      'visibility': 'solo',
      'status': 'active',
      'stateVersion': 1,
      'winnerSeat': null,
      'eventId': null,
      ...?more,
    },
    'mySeat': 0,
    'watching': false,
    'watchers': 0,
    'seats': [
      for (final seat in [0, 1])
        {
          'seat': seat,
          'userId': seat == 0 ? 1 : null,
          'isBot': seat == 1,
          'name': seat == 0 ? 'أنا' : 'أبو جاسم',
          'imageUrl': null,
          'look': {'person': 'shab'},
          'level': 1,
          'away': false,
          'drunk': 0,
          'out': false,
          'gone': false,
        },
    ],
    'game': {
      'phase': 'playing',
      'round': 1,
      'symbol': 'ace',
      'turn': 1,
      'drunk': [0, 0],
      'glasses': 6,
      'counts': [5, 5],
      'pile': 0,
      'lastPlay': null,
      'canCall': false,
      'hand': <dynamic>[],
      'events': <dynamic>[],
      'lastRound': false,
      'winner': null,
    },
    'messages': <dynamic>[],
    'turnEndsInMs': null,
    'nextDealInMs': null,
    'startsInMs': null,
    'turnSeconds': 30,
    'voiceAvailable': false,
    'monitored': false,
    'reward': null,
    'serverTime': '2026-11-26T10:00:00Z',
  };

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
    final error = errors[call];
    if (error != null) return _json({'message': error.$2}, error.$1);
    if (replies[call] case final reply?) return _json(reply);
    if (call == 'GET /home') return _json(home);
    if (call == 'PUT /look') return _json(home['profile'] as Object);
    if (call == 'GET /events') return _json({'events': <dynamic>[]});
    if (call.startsWith('GET /rooms/') || call == 'POST /quick') {
      final parts = call.split('/');
      final id = parts.length > 2 ? int.tryParse(parts[2]) ?? 7 : 7;
      return _json(room(id));
    }
    if (call == 'POST /rooms' || call == 'POST /rooms/join') {
      return _json(room());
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
  @override
  Future<Stream<MaslakiRealtimeEvent>?> subscribeDefaultUserChannel() async =>
      null;
}

void main() {
  late _Server server;
  late List<ShareParams> shared;

  setUp(() {
    server = _Server();
    shared = [];
  });

  Widget app(Widget child, {double text = 1}) => ProviderScope(
    overrides: [
      chathabSoundsProvider.overrideWithValue(ChathabSounds.silent()),
      chathabApiProvider.overrideWithValue(
        ChathabApi(
          Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = server,
        ),
      ),
      gamesApiProvider.overrideWithValue(GamesApi(Dio())),
      maslakiRealtimeServiceProvider.overrideWithValue(_Realtime()),
      dominoShareProvider.overrideWithValue((p) async => shared.add(p)),
    ],
    child: MaterialApp(
      // Reduced motion also keeps Mimo still, so frames settle.
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(text),
          disableAnimations: true,
        ),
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

  /// A phone: 360 wide.
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> start(
    WidgetTester tester,
    Widget screen, {
    double text = 1,
  }) async {
    phone(tester);
    await tester.pumpWidget(app(screen, text: text));
    await settle(tester);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  /// Leaves the table screen behind without waiting on its timers.
  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  group('home', () {
    testWidgets('fits a phone at text scale 1.3 and shows the lobby', (
      tester,
    ) async {
      await start(tester, const ChathabHomeScreen(), text: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text('چاي وچذب'), findsWidgets);
      // The hero: the logo and the four faces of the deck, by name.
      expect(find.byKey(const ValueKey('chathab-hero')), findsOneWidget);
      final cards = find.byKey(const ValueKey('chathab-hero-cards'));
      expect(
        find.descendant(of: cards, matching: find.byType(ChathabCard)),
        findsNWidgets(4),
      );
      for (final name in const ['ميمو', 'الباشا', 'الست', 'الچذّاب']) {
        expect(
          find.descendant(of: cards, matching: find.text(name)),
          findsOneWidget,
        );
      }
      // The hero is tall now: the rest of the lobby is below it.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('chathab-level')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('المستوى 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('chathab-events')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('chathab-watch-55')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('مستوى 5'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('يفتح بعد 10 فوز'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('quick play opens a public table', (tester) async {
      await start(tester, const ChathabHomeScreen());
      // The play buttons are the table's gold (and navy) pills.
      final quick = find.byKey(const ValueKey('chathab-quick'));
      await tester.scrollUntilVisible(
        quick,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget(quick), isA<ChathabPillButton>());
      await tapKey(tester, 'chathab-quick');
      expect(server.calls, contains('POST /quick'));
      expect(find.byType(ChathabTableScreen), findsOneWidget);
      await done(tester);
    });

    testWidgets('vs bots sends the chosen number of bots', (tester) async {
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-bots-2');
      await tapKey(tester, 'chathab-solo');
      expect(server.bodies['POST /rooms'], {'visibility': 'solo', 'bots': 2});
      expect(find.byType(ChathabTableScreen), findsOneWidget);
      await done(tester);
    });

    testWidgets('a friends table offers its code to share, then opens', (
      tester,
    ) async {
      server.replies['POST /rooms'] = server.room(8, {
        'visibility': 'private',
        'status': 'lobby',
        'inviteCode': 'K7P2QX',
      });
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-private');
      expect(server.bodies['POST /rooms'], {'visibility': 'private'});
      expect(find.text('K7P2QX'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chathab-share-code')));
      await settle(tester);
      expect(shared.single.text, contains('K7P2QX'));
      await tester.tap(find.byKey(const ValueKey('chathab-enter-lobby')));
      await settle(tester);
      expect(find.byType(ChathabTableScreen), findsOneWidget);
      await done(tester);
    });

    testWidgets('joins by code; a short code never reaches the server', (
      tester,
    ) async {
      await start(tester, const ChathabHomeScreen());
      final field = find.byKey(const ValueKey('chathab-code'));
      await tester.scrollUntilVisible(
        field,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, 'abc');
      await tapKey(tester, 'chathab-join');
      expect(find.text('الرمز يتكون من 6 أحرف وأرقام.'), findsOneWidget);
      expect(server.calls, isNot(contains('POST /rooms/join')));
      await tester.enterText(field, 'abc234');
      await tapKey(tester, 'chathab-join');
      expect(server.bodies['POST /rooms/join'], {'code': 'ABC234'});
      expect(find.byType(ChathabTableScreen), findsOneWidget);
      await done(tester);
    });

    testWidgets('a wrong code says so and stays in the lobby', (tester) async {
      server.errors['POST /rooms/join'] = (404, 'CHATHAB_ROOM_NOT_FOUND');
      await start(tester, const ChathabHomeScreen());
      final field = find.byKey(const ValueKey('chathab-code'));
      await tester.scrollUntilVisible(
        field,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, 'ZZZZZZ');
      await tapKey(tester, 'chathab-join');
      expect(find.text('لا توجد طاولة بهذا الرمز.'), findsOneWidget);
      expect(find.byType(ChathabTableScreen), findsNothing);
    });

    testWidgets('a running table is resumed instead of a new one', (
      tester,
    ) async {
      server.home['activeRoomId'] = 7;
      await start(tester, const ChathabHomeScreen());
      expect(find.byKey(const ValueKey('chathab-quick')), findsNothing);
      await tapKey(tester, 'chathab-resume');
      expect(server.calls, contains('GET /rooms/7'));
      await done(tester);
    });

    testWidgets('watches a live table', (tester) async {
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-watch-55');
      expect(server.calls, contains('GET /rooms/55/watch'));
      expect(find.byType(ChathabTableScreen), findsOneWidget);
      await done(tester);
    });

    testWidgets('wears an unlocked outfit; a locked one stays locked', (
      tester,
    ) async {
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-look-hat-maslaki');
      expect(server.calls, isNot(contains('PUT /look')));
      await tapKey(tester, 'chathab-look-person-haji');
      expect(server.bodies['PUT /look'], {'kind': 'person', 'id': 'haji'});
    });

    testWidgets('no tournament on: a kind word, nothing opens', (tester) async {
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-events');
      expect(server.calls, contains('GET /events'));
      expect(find.textContaining('ماكو بطولة هسة'), findsOneWidget);
    });

    testWidgets('the featured tournament opens its page', (tester) async {
      server.home['event'] = _event(status: 'open')['event'];
      server.replies['GET /events/3'] = _event(status: 'open');
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-event-card-3');
      expect(find.byType(ChathabEventScreen), findsOneWidget);
      expect(server.calls, contains('GET /events/3'));
      await done(tester);
    });

    testWidgets('how to play: four steps with Mimo, then back', (tester) async {
      await start(tester, const ChathabHomeScreen());
      await tapKey(tester, 'chathab-tutorial');
      expect(find.byType(ChathabTutorialScreen), findsOneWidget);
      expect(find.text('1. ورقة الطاولة'), findsOneWidget);
      // The real deck: A, K, Q and the joker.
      expect(find.byType(ChathabCard), findsNWidgets(4));
      await tester.tap(find.byKey(const ValueKey('chathab-tutorial-next')));
      await settle(tester);
      expect(find.text('2. العب وگول'), findsOneWidget);
      expect(find.byType(ChathabCardBack), findsNWidgets(3));
      await tester.tap(find.byKey(const ValueKey('chathab-tutorial-next')));
      await settle(tester);
      expect(find.text('3. چذّاب!'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chathab-tutorial-next')));
      await settle(tester);
      // The tray rule: one sour glass in six, the odds rise as you drink.
      expect(find.text('4. صينية الاستكانات'), findsOneWidget);
      expect(find.textContaining('1 من 6'), findsOneWidget);
      expect(find.byType(ChathabGlassTray), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chathab-tutorial-done')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChathabTutorialScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('avatar', () {
    testWidgets('draws every Maslaki outfit without errors', (tester) async {
      await start(
        tester,
        const Scaffold(
          body: Center(
            child: ChathabAvatar(
              person: 'haji',
              look: {
                'frame': 'maslaki',
                'hat': 'maslaki',
                'scarf': 'maslaki',
                'crown': 'champ',
              },
              radius: 40,
              out: true,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });

  group('reveal', () {
    testWidgets('shrinks into a short scene with big text, never overflows', (
      tester,
    ) async {
      // A 360×640 phone with banners, voice and a full hand: ~180 px left.
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.3),
              disableAnimations: true,
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Center(
                child: SizedBox(
                  width: 360,
                  height: 180,
                  child: Stack(
                    children: [
                      Align(
                        alignment: Alignment(0, -0.2),
                        child: ChathabReveal(
                          cards: ['queen', 'king', 'joker'],
                          symbol: 'ace',
                          lie: true,
                          callerName: 'أبو جاسم الطويل',
                          liarName: 'أم علي من الكرادة',
                          drinkerName: 'أم علي من الكرادة',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      final box = tester.getSize(find.byKey(const ValueKey('chathab-reveal')));
      expect(box.height, greaterThan(0));
      expect(
        tester.getRect(find.byType(ChathabReveal)).height,
        lessThanOrEqualTo(180),
      );
    });
  });

  group('tournament', () {
    testWidgets('registers, then checks in', (tester) async {
      server.replies['GET /events/3'] = _event(status: 'open');
      server.replies['POST /events/3/register'] = _event(
        status: 'open',
        registered: true,
      );
      await start(tester, const ChathabEventScreen(eventId: 3), text: 1.3);
      expect(find.text('كن أول من يسجّل!'), findsOneWidget);
      await tapKey(tester, 'chathab-event-register');
      expect(server.calls, contains('POST /events/3/register'));
      expect(
        find.byKey(const ValueKey('chathab-event-unregister')),
        findsOneWidget,
      );
      // Check-in opens.
      server.replies['GET /events/3'] = _event(
        status: 'checkin',
        registered: true,
      );
      server.replies['POST /events/3/checkin'] = _event(
        status: 'checkin',
        registered: true,
        checkedIn: true,
      );
      await tester.pump(const Duration(seconds: 21));
      await settle(tester);
      await tapKey(tester, 'chathab-event-checkin');
      expect(server.calls, contains('POST /events/3/checkin'));
      expect(find.textContaining('حضورك مؤكد'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets('a phone number is needed: the server word is shown', (
      tester,
    ) async {
      server.replies['GET /events/3'] = _event(status: 'open');
      server.errors['POST /events/3/register'] = (
        403,
        'CHATHAB_EVENT_PHONE_REQUIRED',
      );
      await start(tester, const ChathabEventScreen(eventId: 3));
      await tapKey(tester, 'chathab-event-register');
      expect(find.textContaining('رقم هاتف موثّق'), findsOneWidget);
      await done(tester);
    });

    testWidgets('my table started: straight in, as a tournament table', (
      tester,
    ) async {
      server.replies['GET /events/3'] = _event(
        status: 'active',
        registered: true,
        checkedIn: true,
        slot: 0,
        myRoomId: 77,
      );
      server.replies['GET /rooms/77'] = server.room(77, {
        'visibility': 'cup',
        'eventId': 3,
      });
      await start(tester, const ChathabEventScreen(eventId: 3));
      expect(server.calls, contains('GET /rooms/77'));
      final table = tester.widget<ChathabTableScreen>(
        find.byType(ChathabTableScreen),
      );
      expect(table.fromEvent, isTrue);
      expect(table.watch, isFalse);
      await done(tester);
    });

    testWidgets(
      'the bracket shows tables of up to four; the final is watched',
      (tester) async {
        server.replies['GET /events/3'] = _event(
          status: 'active',
          registered: true,
          checkedIn: true,
          slot: 4,
          out: true,
          finalRoomId: 90,
        );
        await start(tester, const ChathabEventScreen(eventId: 3), text: 1.3);
        expect(find.textContaining('خرجت من البطولة'), findsOneWidget);
        expect(find.text('شجرة البطولة'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // The first round, with its four-player table.
        await tapKey(tester, 'chathab-event-round-0');
        expect(find.text('طاولة 1'), findsOneWidget);
        expect(find.text('زينب'), findsOneWidget);
        expect(find.text('سارة (أنت)'), findsOneWidget);
        await tapKey(tester, 'chathab-event-round-1');
        expect(find.text('🏆 الطاولة النهائية'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('chathab-event-final')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('chathab-event-final')));
        await settle(tester);
        expect(server.calls, contains('GET /rooms/90/watch'));
        final table = tester.widget<ChathabTableScreen>(
          find.byType(ChathabTableScreen),
        );
        expect(table.watch, isTrue);
        expect(table.fromEvent, isTrue);
        await done(tester);
      },
    );

    testWidgets('shares the tournament', (tester) async {
      server.replies['GET /events/3'] = _event(status: 'open');
      await start(tester, const ChathabEventScreen(eventId: 3));
      await tester.tap(find.byKey(const ValueKey('chathab-event-share')));
      await settle(tester);
      expect(shared.single.text, contains('بطولة الجمعة'));
      expect(shared.single.text, contains('چاي وچذب'));
      await done(tester);
    });
  });
}

Map<String, dynamic> _event({
  required String status,
  bool registered = false,
  bool checkedIn = false,
  int? slot,
  bool out = false,
  int? myRoomId,
  int? finalRoomId,
}) {
  final active = status == 'active';
  final names = ['علي', 'زينب', 'حسن', 'مريم', 'سارة', 'كرار', 'نور'];
  return {
    'event': {
      'id': 3,
      'title': 'بطولة الجمعة',
      'prize': 'كوب مسلكي',
      'status': status,
      'startsAt': '2026-11-28T17:00:00Z',
      'startsInMs': active ? 0 : 3600000,
      'checkinOpensInMs': status == 'open' ? 1800000 : null,
      'registered': registered ? 7 : 6,
      'checkedIn': checkedIn ? 7 : 0,
      'maxPlayers': 16,
      'rules': {
        'matchMinutes': 15,
        'checkinMinutes': 30,
        'requireVerified': false,
      },
      'champion': null,
      'me': {
        'registered': registered,
        'checkedIn': checkedIn,
        'slot': slot,
        'out': out,
        'champion': false,
      },
    },
    'myRoomId': myRoomId,
    'myNext': null,
    'finalRoomId': finalRoomId,
    'currentRound': active ? 'النهائي' : null,
    'players': active
        ? [
            for (final (i, name) in names.indexed)
              {
                'slot': i,
                'name': name,
                'imageUrl': null,
                'person': 'shab',
                'out': i != 0 && i != 5,
                'checkedIn': true,
                'me': i == slot,
              },
          ]
        : <dynamic>[],
    'rounds': active
        ? [
            {
              'round': 1,
              'label': 'الدور الأول',
              'tables': [
                {
                  'idx': 0,
                  'roomId': 60,
                  'live': false,
                  'players': [
                    for (final s in [0, 1, 2, 4])
                      {
                        'slot': s,
                        'name': names[s],
                        'drunk': s == 0 ? 2 : 1,
                        'out': s != 0,
                        'winner': s == 0,
                      },
                  ],
                  'winnerSlot': 0,
                  'bye': false,
                  'startsInMs': null,
                  'lastRound': false,
                },
                {
                  'idx': 1,
                  'roomId': 61,
                  'live': false,
                  'players': [
                    for (final s in [3, 5, 6])
                      {
                        'slot': s,
                        'name': names[s],
                        'drunk': s == 5 ? 1 : 2,
                        'out': s != 5,
                        'winner': s == 5,
                      },
                  ],
                  'winnerSlot': 5,
                  'bye': false,
                  'startsInMs': null,
                  'lastRound': false,
                },
              ],
            },
            {
              'round': 2,
              'label': 'النهائي',
              'tables': [
                {
                  'idx': 0,
                  'roomId': 90,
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
                      'slot': 5,
                      'name': 'كرار',
                      'drunk': 1,
                      'out': false,
                      'winner': false,
                    },
                  ],
                  'winnerSlot': null,
                  'bye': false,
                  'startsInMs': null,
                  'lastRound': false,
                },
              ],
            },
          ]
        : <dynamic>[],
  };
}
