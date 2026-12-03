import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/state/auth_controller.dart';
import 'game_error.dart';

final chathabApiProvider = Provider<ChathabApi>(
  (ref) => ChathabApi(ref.read(dioClientProvider).dio),
);

/// «چاي وچذب»: tables, chat, tournaments, and the admin monitor
/// (docs/chathab_spec.md sections 2 and 3).
class ChathabApi {
  const ChathabApi(this.dio);

  final Dio dio;
  static const _base = '/api/games/chathab';

  /// `{profile, activeRoomId, live, event, items: {reactions, phrases}}`
  Future<Map<String, dynamic>> home() => _get('/home');

  /// Equips an unlocked look item (`person|frame|hat|scarf|crown`); answers the profile.
  Future<Map<String, dynamic>> equip(String kind, String id) async => _map(
    (await dio.put<dynamic>(
      '$_base/look',
      data: {'kind': kind, 'id': id},
    )).data,
  );

  /// `solo` starts at once against [bots] (1..3); `private` opens a lobby with a code.
  Future<Map<String, dynamic>> createRoom({
    required String visibility,
    int bots = 3,
  }) => _post('/rooms', {
    'visibility': visibility,
    if (visibility == 'solo') 'bots': bots,
  });

  /// A public table: joins a waiting one or opens one bots complete after 20 s.
  Future<Map<String, dynamic>> quick() => _post('/quick', const {});

  Future<Map<String, dynamic>> join(String code) =>
      _post('/rooms/join', {'code': code.trim().toUpperCase()});

  Future<Map<String, dynamic>> snapshot(int roomId) => _get('/rooms/$roomId');

  /// The table as a guest sees it: never a hand, never a seat.
  Future<Map<String, dynamic>> watch(int roomId) =>
      _get('/rooms/$roomId/watch');

  Future<List<Map<String, dynamic>>> live() async =>
      _rows((await _get('/live'))['tables']);

  /// The host starts; [fill] puts bots in the empty chairs.
  Future<Map<String, dynamic>> start(int roomId, {bool fill = false}) =>
      _post('/rooms/$roomId/start', {'fill': fill});

  /// The same table again; friends of a private table meet in one new lobby.
  Future<Map<String, dynamic>> again(int roomId) =>
      _post('/rooms/$roomId/again', const {});

  Future<void> leave(int roomId) async {
    await _post('/rooms/$roomId/leave', const {});
  }

  /// `{url, token}` of the table's microphone-only voice channel.
  Future<Map<String, dynamic>> voice(int roomId) =>
      _post('/rooms/$roomId/voice', const {});

  /// Puts 1..3 own cards face down, claiming they are the table card (`game.symbol`).
  Future<Map<String, dynamic>> play(int roomId, List<String> cardIds) =>
      _command('/rooms/$roomId/play', {'cardIds': cardIds});

  /// «چذّاب!»: turns the last play over.
  Future<Map<String, dynamic>> call(int roomId) =>
      _command('/rooms/$roomId/call', const {});

  Future<void> react(int roomId, String reaction) async {
    await _post('/rooms/$roomId/react', {'reaction': reaction});
  }

  /// v5 head sync: where the viewer is looking, [yaw] and [pitch] in -1..1
  /// (the server clamps and rounds to 0.05). Lossy by design: a refused
  /// `CHATHAB_LOOK_TOO_FAST` (more than 4 a second) is ignored.
  Future<void> look(int roomId, double yaw, double pitch) async {
    if (!yaw.isFinite || !pitch.isFinite) return;
    double norm(double v) => (v.clamp(-1.0, 1.0) * 100).roundToDouble() / 100;
    try {
      await _post('/rooms/$roomId/look', {
        'yaw': norm(yaw),
        'pitch': norm(pitch),
      });
    } on DioException catch (error) {
      if (error.response?.statusCode == 429 ||
          gameErrorCode(error) == 'CHATHAB_LOOK_TOO_FAST') {
        return;
      }
      rethrow;
    }
  }

  /// Free [text] (players only, 120 characters) or a fixed [phrase] id.
  /// Answers `{ok, messageId, flagged, muted}`.
  Future<Map<String, dynamic>> chat(
    int roomId, {
    String? text,
    String? phrase,
  }) => _post('/rooms/$roomId/chat', {'text': ?text, 'phrase': ?phrase});

  /// Reports a message ([messageId]) or a player at the table ([userId]).
  Future<void> report(
    int roomId, {
    int? messageId,
    int? userId,
    required String reason,
  }) async {
    await _post('/rooms/$roomId/report', {
      'messageId': ?messageId,
      'userId': ?userId,
      'reason': reason,
    });
  }

  // ---- tournaments

  Future<List<Map<String, dynamic>>> events() async =>
      _rows((await _get('/events'))['events']);

  /// `{event, myRoomId, myNext, finalRoomId, currentRound, players, rounds}`
  Future<Map<String, dynamic>> event(int id) => _get('/events/$id');

  Future<Map<String, dynamic>> registerEvent(int id) =>
      _post('/events/$id/register', const {});

  Future<Map<String, dynamic>> unregisterEvent(int id) =>
      _post('/events/$id/unregister', const {});

  Future<Map<String, dynamic>> checkInEvent(int id) =>
      _post('/events/$id/checkin', const {});

  // ---- admin events (competitions.manage)

  static const _admin = '/api/games/admin/chathab/events';

  Future<List<Map<String, dynamic>>> adminEvents() async =>
      _rows(_map((await dio.get<dynamic>(_admin)).data)['events']);

  /// Body: `title, prize, startsAt, maxPlayers, matchMinutes, checkinMinutes, requireVerified`.
  Future<Map<String, dynamic>> adminCreateEvent(
    Map<String, dynamic> body,
  ) async => _map((await dio.post<dynamic>(_admin, data: body)).data);

  Future<Map<String, dynamic>> adminUpdateEvent(
    int id,
    Map<String, dynamic> body,
  ) async => _map((await dio.patch<dynamic>('$_admin/$id', data: body)).data);

  Future<Map<String, dynamic>> adminCancelEvent(int id) async => _map(
    (await dio.post<dynamic>('$_admin/$id/cancel', data: const {})).data,
  );

  /// Tells every customer about the event; at most once every 6 hours.
  Future<Map<String, dynamic>> adminAnnounceEvent(int id) async => _map(
    (await dio.post<dynamic>('$_admin/$id/announce', data: const {})).data,
  );

  // ---- admin monitor (games.monitor); [game] is `domino` or `chathab`

  static const _monitor = '/api/games/admin/monitor';

  /// `[{game, title, liveTables, activeEvents, upcomingEvents}]`
  Future<List<Map<String, dynamic>>> monitorGames() async =>
      _rows((await _monitorGet('/games'))['games']);

  Future<List<Map<String, dynamic>>> monitorEvents(String game) async =>
      _rows((await _monitorGet('/$game/events'))['events']);

  /// The bracket as a moderator sees it (nobody is "me").
  Future<Map<String, dynamic>> monitorEvent(String game, int eventId) =>
      _monitorGet('/$game/events/$eventId');

  Future<List<Map<String, dynamic>>> monitorLive(String game) async =>
      _rows((await _monitorGet('/$game/live'))['tables']);

  /// The watcher snapshot; chathab adds `chat` (flagged originals), `reports`, `muted`.
  Future<Map<String, dynamic>> monitorRoom(String game, int roomId) =>
      _monitorGet('/$game/rooms/$roomId');

  /// A hidden listen-only `{url, token}` (public and tournament tables).
  Future<Map<String, dynamic>> monitorListen(int roomId) =>
      _monitorPost('/chathab/rooms/$roomId/listen', const {});

  /// Silences [userId]'s chat for [minutes] (0 lifts it, at most a day).
  Future<Map<String, dynamic>> monitorMute(
    int roomId,
    int userId,
    int minutes,
  ) => _monitorPost('/chathab/rooms/$roomId/mute', {
    'userId': userId,
    'minutes': minutes,
  });

  Future<void> monitorResolveReport(int reportId) async {
    await _monitorPost('/chathab/reports/$reportId/resolve', const {});
  }

  /// A move whose reply was lost is repeated once with the same id, so the
  /// server plays it only once.
  Future<Map<String, dynamic>> _command(
    String path,
    Map<String, dynamic> body,
  ) async {
    final data = {...body, 'commandId': _commandId()};
    try {
      return await _post(path, data);
    } on DioException catch (error) {
      if (error.response != null) rethrow;
      return _post(path, data);
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async => _map((await dio.post<dynamic>('$_base$path', data: body)).data);

  Future<Map<String, dynamic>> _get(String path) async =>
      _map((await dio.get<dynamic>('$_base$path')).data);

  Future<Map<String, dynamic>> _monitorGet(String path) async =>
      _map((await dio.get<dynamic>('$_monitor$path')).data);

  Future<Map<String, dynamic>> _monitorPost(
    String path,
    Map<String, dynamic> body,
  ) async => _map((await dio.post<dynamic>('$_monitor$path', data: body)).data);

  static List<Map<String, dynamic>> _rows(dynamic value) => [
    if (value is List)
      for (final row in value)
        if (row is Map) Map<String, dynamic>.from(row),
  ];

  static final _random = Random.secure();
  static String _commandId() =>
      List.generate(20, (_) => _random.nextInt(36).toRadixString(36)).join();

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
}

String chathabErrorText(Object error) => switch (gameErrorCode(error)) {
  'CHATHAB_ROOM_NOT_FOUND' => 'لا توجد طاولة بهذا الرمز.',
  'VALIDATION_ERROR' => 'المدخلات غير صحيحة.',
  'CHATHAB_ROOM_FULL' => 'الطاولة مكتملة.',
  'CHATHAB_ROOM_STARTED' => 'بدأ اللعب على هذه الطاولة.',
  'CHATHAB_ROOM_FINISHED' ||
  'CHATHAB_NOT_PLAYING' ||
  'CHATHAB_GAME_OVER' => 'انتهت هذه اللعبة.',
  'CHATHAB_ROOM_FORBIDDEN' => 'لم تعد جالسًا على هذه الطاولة.',
  'CHATHAB_ROOM_BLOCKED' => 'ما تگدر تدخل: على الطاولة لاعب بينك وبينه حظر.',
  'CHATHAB_ALREADY_PLAYING' => 'عندك طاولة جارية. كمّلها أو اطلع منها أولًا.',
  'CHATHAB_HOST_REQUIRED' => 'صاحب الطاولة هو اللي يبدي.',
  'CHATHAB_NOT_ENOUGH_PLAYERS' => 'نحتاج لاعبَين على الأقل حتى نبدي.',
  'CHATHAB_CODE_UNAVAILABLE' => 'ما گدرنا نفتح طاولة هسة. حاول مرة ثانية.',
  'CHATHAB_PLAYERS_INVALID' => 'عدد اللاعبين لازم يكون من 2 إلى 4.',
  'CHATHAB_NOT_YOUR_TURN' => 'مو دورك هسة.',
  'CHATHAB_MUST_CALL' => 'ما عندك ورق: لازم تگول «چذّاب!».',
  'CHATHAB_PLAY_SIZE' => 'اختار من ورقة إلى ثلاث ورقات.',
  'CHATHAB_CARD_TWICE' => 'اخترت نفس الورقة مرتين.',
  'CHATHAB_CARD_NOT_HELD' => 'هاي الورقة مو بإيدك.',
  'CHATHAB_NOTHING_TO_CALL' => 'ماكو لعبة تكشفها هسة.',
  'CHATHAB_ROUND_RUNNING' => 'الجولة بعدها جارية.',
  'CHATHAB_ITEM_INVALID' => 'هذا الاختيار غير موجود.',
  'CHATHAB_ITEM_LOCKED' => 'هذه القطعة بعدها ما انفتحت.',
  'CHATHAB_REACTION_TOO_FAST' => 'انتظر لحظة قبل التفاعل التالي.',
  'CHATHAB_LOOK_TOO_FAST' => 'انتظر لحظة.',
  'CHATHAB_CHAT_TOO_FAST' => 'على كيفك، رسالة كل ثانيتين.',
  'CHATHAB_CHAT_MUTED' => 'الدردشة موقوفة عنك مؤقتًا بسبب كلام غير لائق.',
  'CHATHAB_CHAT_PHRASES_ONLY' => 'المتفرجين يگدرون يرسلون العبارات الجاهزة بس.',
  'CHATHAB_MESSAGE_NOT_FOUND' => 'هذه الرسالة غير موجودة.',
  'CHATHAB_REPORT_INVALID' => 'ما يصير تبلّغ على هذا.',
  'CHATHAB_REPORT_LIMIT' => 'أرسلت بلاغات كثيرة. انتظر شوية.',
  'CHATHAB_REPORT_NOT_FOUND' => 'هذا البلاغ غير موجود.',
  'CHATHAB_VOICE_UNAVAILABLE' => 'الصوت غير متاح هسة.',
  'CHATHAB_IN_EVENT' => 'أنت مأكد حضورك ببطولة جارية. العب طاولاتها أولًا.',
  'CHATHAB_EVENT_NOT_FOUND' => 'هذه البطولة غير موجودة.',
  'CHATHAB_EVENT_CLOSED' => 'التسجيل بهذه البطولة مسدود.',
  'CHATHAB_EVENT_STARTED' => 'بدت البطولة.',
  'CHATHAB_EVENT_FULL' => 'اكتمل العدد بهذه البطولة.',
  'CHATHAB_EVENT_NOT_CHECKIN' => 'تأكيد الحضور بعده ما بدأ.',
  'CHATHAB_EVENT_NOT_REGISTERED' => 'أنت مو مسجّل بهذه البطولة.',
  'CHATHAB_EVENT_PHONE_REQUIRED' =>
    'هذه البطولة تحتاج رقم هاتف موثّق. وثّق رقمك من حسابك وسجّل.',
  'CHATHAB_EVENT_FORBIDDEN' => 'ما تگدر تسجّل بهذه البطولة.',
  'CHATHAB_EVENT_ANNOUNCE_LIMIT' =>
    'انعلن عنها قبل شوية. الإعلان مرة كل 6 ساعات.',
  'CHATHAB_MONITOR_FORBIDDEN' =>
    'المراقبة للطاولات العامة وطاولات البطولات فقط.',
  'CHATHAB_MONITOR_USER_NOT_AT_TABLE' => 'هذا الشخص ما كان على هذه الطاولة.',
  'MONITOR_GAME_NOT_FOUND' => 'هذه اللعبة غير موجودة.',
  'DOMINO_ROOM_NOT_FOUND' => 'هذه الطاولة غير موجودة.',
  'FORBIDDEN_PERMISSION' => 'ما عندك صلاحية مراقبة الألعاب.',
  'GAME_DISABLED' => 'اللعبة متوقفة حاليًا.',
  'PHONE_VERIFICATION_REQUIRED' => 'وثّق رقم هاتفك أولًا حتى تلعب.',
  'RATE_LIMIT_EXCEEDED' => 'طلبات كثيرة. انتظر شوية وحاول مرة ثانية.',
  '' => 'تعذر الاتصال باللعبة. تحقق من الشبكة وحاول مجددًا.',
  _ => 'تعذر تنفيذ الحركة.',
};
