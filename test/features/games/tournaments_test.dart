import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/games/data/tournaments_api.dart';
import 'package:maslaki/features/games/ui/domino/domino_talk_bar.dart';
import 'package:maslaki/features/games/ui/tournaments/tournament_chat_screen.dart';
import 'package:maslaki/features/games/ui/tournaments/tournament_manage_screen.dart';
import 'package:maslaki/features/games/ui/tournaments/tournament_screens.dart';

/// Answers the tournaments API from [replies]; records every call and body.
class _Server implements HttpClientAdapter {
  final calls = <String>[];
  final bodies = <String, dynamic>{};
  final replies = <String, Object>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/games/tournaments', '');
    final call = '${options.method} $path';
    calls.add(call);
    bodies[call] = options.data;
    final reply = replies[call] ?? {'ok': true};
    return ResponseBody.fromString(
      jsonEncode(reply),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _hostView({
  List<Map<String, dynamic>> players = const [],
  String status = 'open',
}) => {
  'game': 'domino',
  'event': {
    'id': 5,
    'title': 'بطولة الـ40',
    'status': status,
    'teamSize': 2,
    'registered': players.length,
    'checkedIn': 0,
    'maxPlayers': 40,
    'inviteOnly': true,
    'startsAt': '2026-11-30T17:00:00.000Z',
  },
  'players': players,
  'rounds': <dynamic>[],
  'invites': <dynamic>[],
};

void main() {
  late _Server server;

  setUp(() => server = _Server());

  Widget app(Widget home) => ProviderScope(
    overrides: [
      tournamentsApiProvider.overrideWithValue(
        TournamentsApi(
          Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = server,
        ),
      ),
    ],
    child: MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: home),
    ),
  );

  testWidgets(
    'the games page shows invitations and, for a host, their tournaments',
    (tester) async {
      server.replies['GET /me'] = {'isHost': true, 'pendingInvites': 2};
      await tester.pumpWidget(app(const Scaffold(body: TournamentsEntry())));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('tournament-invites-tile')),
        findsOneWidget,
      );
      expect(find.text('عندك 2 دعوات تنتظر ردك'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('tournament-host-tile')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'nothing at all for someone with no invitations who is not a host',
    (tester) async {
      server.replies['GET /me'] = {'isHost': false, 'pendingInvites': 0};
      await tester.pumpWidget(app(const Scaffold(body: TournamentsEntry())));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tournaments-entry')), findsNothing);
    },
  );

  testWidgets('an invitation is declined from the invitations page', (
    tester,
  ) async {
    server.replies['GET /invites'] = {
      'invites': [
        {
          'id': 9,
          'game': 'domino',
          'gameTitle': 'الدومينو',
          'eventId': 5,
          'title': 'بطولة الـ40',
          'teamSize': 2,
          'hostName': 'أبو علي',
          'startsAt': '2026-11-30T17:00:00.000Z',
        },
      ],
    };
    server.replies['POST /invites/9/respond'] = {
      'ok': true,
      'status': 'declined',
      'game': 'domino',
      'eventId': 5,
    };
    await tester.pumpWidget(app(const TournamentInvitesScreen()));
    await tester.pumpAndSettle();
    expect(find.text('بطولة الـ40'), findsOneWidget);
    expect(find.textContaining('فرق 2 ضد 2'), findsOneWidget);
    expect(find.text('المنظّم: أبو علي'), findsOneWidget);
    server.replies['GET /invites'] = {'invites': <dynamic>[]};
    await tester.tap(find.byKey(const ValueKey('invite-decline-9')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /invites/9/respond'], {'accept': false});
    expect(find.text('ما عندك دعوات هسة.'), findsOneWidget);
  });

  testWidgets('a host creates a 2 v 2 domino tournament for 40', (
    tester,
  ) async {
    server.replies['GET /hosted'] = {'events': <dynamic>[]};
    server.replies['POST /domino/events'] = {
      'game': 'domino',
      'event': {'id': 5},
    };
    server.replies['GET /domino/events/5'] = _hostView();
    await tester.pumpWidget(app(const TournamentHostScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tournament-create')));
    await tester.pumpAndSettle();
    expect(find.text('40'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('tournament-title')),
      'بطولة الـ40',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('tournament-create-submit')),
    );
    await tester.tap(find.byKey(const ValueKey('tournament-create-submit')));
    await tester.pumpAndSettle();
    final body = server.bodies['POST /domino/events'] as Map;
    expect(body['title'], 'بطولة الـ40');
    expect(body['teamSize'], 2);
    expect(body['maxPlayers'], 40);
    expect(body['inviteOnly'], true);
    // On to its page.
    expect(find.byType(TournamentManageScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the host adds by account number and pairs partners', (
    tester,
  ) async {
    server.replies['GET /domino/events/5'] = _hostView(
      players: [
        {
          'userId': 11,
          'name': 'علي',
          'checkedIn': false,
          'partnerUserId': null,
        },
        {
          'userId': 12,
          'name': 'حيدر',
          'checkedIn': false,
          'partnerUserId': null,
        },
      ],
    );
    server.replies['POST /domino/events/5/players'] = _hostView(
      players: [
        {
          'userId': 11,
          'name': 'علي',
          'checkedIn': false,
          'partnerUserId': null,
        },
        {
          'userId': 12,
          'name': 'حيدر',
          'checkedIn': false,
          'partnerUserId': null,
        },
        {
          'userId': 13,
          'name': 'زينب',
          'checkedIn': false,
          'partnerUserId': null,
        },
      ],
    );
    server.replies['POST /domino/events/5/pairs'] = _hostView(
      players: [
        {'userId': 11, 'name': 'علي', 'checkedIn': false, 'partnerUserId': 12},
        {'userId': 12, 'name': 'حيدر', 'checkedIn': false, 'partnerUserId': 11},
        {
          'userId': 13,
          'name': 'زينب',
          'checkedIn': false,
          'partnerUserId': null,
        },
      ],
    );
    await tester.pumpWidget(
      app(const TournamentManageScreen(game: 'domino', eventId: 5)),
    );
    await tester.pumpAndSettle();
    expect(find.text('اللاعبون (2)'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('tournament-add-id')),
      '13',
    );
    await tester.tap(find.byKey(const ValueKey('tournament-add-id-submit')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /domino/events/5/players'], {'userId': 13});
    expect(find.text('اللاعبون (3)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('player-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حيدر').last);
    await tester.pumpAndSettle();
    expect(server.bodies['POST /domino/events/5/pairs'], {
      'userId': 11,
      'partnerUserId': 12,
    });
    expect(find.textContaining('الشريك: حيدر'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the talk bar: a minute to talk, ready, and always ready', (
    tester,
  ) async {
    var readied = 0;
    bool? always;
    Future<void> pump(Map<String, dynamic> talk) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DominoTalkBar(
            talk: talk,
            people: 4,
            onReady: () async => readied++,
            onAlwaysReady: (on) async => always = on,
          ),
        ),
      ),
    );
    await pump({
      'open': true,
      'endsInMs': 45000,
      'ready': [1],
      'meReady': false,
      'alwaysReady': false,
    });
    expect(find.textContaining('وقت السوالف'), findsOneWidget);
    expect(find.textContaining('مستعدين 1/4'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('domino-talk-ready')));
    await tester.pump();
    expect(readied, 1);
    await tester.tap(find.byKey(const ValueKey('domino-talk-always')));
    await tester.pump();
    expect(always, true);
    await pump({
      'open': false,
      'ready': <int>[],
      'meReady': false,
      'alwaysReady': true,
    });
    expect(find.text('اللعب شغّال'), findsOneWidget);
    expect(find.text('الكلام بين الجولات'), findsOneWidget);
    expect(find.byKey(const ValueKey('domino-talk-ready')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the prize: a host only sees it, the admin sets it', (
    tester,
  ) async {
    server.replies['GET /domino/events/5'] = _hostView();
    await tester.pumpWidget(
      app(const TournamentManageScreen(game: 'domino', eventId: 5)),
    );
    await tester.pumpAndSettle();
    expect(find.text('الجائزة: يحددها الأدمن'), findsOneWidget);
    expect(find.byKey(const ValueKey('tournament-prize-edit')), findsNothing);
    await tester.pumpWidget(const SizedBox());

    const admin = '/api/games/admin/tournaments';
    server.replies['GET $admin/domino/events/5'] = _hostView();
    server.replies['POST $admin/domino/events/5/prize'] = {
      ..._hostView(),
      'event': {...(_hostView()['event'] as Map), 'prize': 'كأس وميداليات'},
    };
    await tester.pumpWidget(
      app(
        const TournamentManageScreen(game: 'domino', eventId: 5, admin: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('الجائزة: لم تُحدَّد بعد'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tournament-prize-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tournament-prize-field')),
      'كأس وميداليات',
    );
    await tester.tap(find.byKey(const ValueKey('tournament-prize-save')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST $admin/domino/events/5/prize'], {
      'prize': 'كأس وميداليات',
    });
    expect(find.text('الجائزة: كأس وميداليات'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'the tournament chat shows messages, sends, and is read-only for others',
    (tester) async {
      server.replies['GET /chathab/events/9/chat'] = {
        'canPost': true,
        'maxLength': 300,
        'messages': [
          {'id': 1, 'name': 'المنظّم', 'body': 'أهلاً بالكل', 'host': true},
        ],
      };
      server.replies['POST /chathab/events/9/chat'] = {
        'canPost': true,
        'messages': [
          {'id': 2, 'name': 'أنا', 'body': 'جاهزين', 'mine': true},
        ],
      };
      await tester.pumpWidget(
        app(
          const TournamentChatScreen(
            game: 'chathab',
            eventId: 9,
            title: 'چذّاب',
            pollEvery: Duration(hours: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('أهلاً بالكل'), findsOneWidget);
      expect(find.textContaining('المنظّم'), findsWidgets);
      await tester.enterText(
        find.byKey(const ValueKey('tournament-chat-input')),
        'جاهزين',
      );
      await tester.tap(find.byKey(const ValueKey('tournament-chat-send')));
      await tester.pumpAndSettle();
      expect(server.bodies['POST /chathab/events/9/chat'], {'text': 'جاهزين'});
      expect(find.text('جاهزين'), findsOneWidget);

      server.replies['GET /chathab/events/9/chat'] = {
        'canPost': false,
        'messages': <dynamic>[],
      };
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        app(
          const TournamentChatScreen(
            game: 'chathab',
            eventId: 9,
            pollEvery: Duration(hours: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tournament-chat-input')), findsNothing);
      expect(
        find.byKey(const ValueKey('tournament-chat-readonly')),
        findsOneWidget,
      );
    },
  );
}
