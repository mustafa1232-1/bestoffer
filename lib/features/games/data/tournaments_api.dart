import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/state/auth_controller.dart';
import 'game_error.dart';

final tournamentsApiProvider = Provider<TournamentsApi>(
  (ref) => TournamentsApi(ref.read(dioClientProvider).dio),
);

/// The games a host can run a tournament of.
const tournamentGames = ['domino', 'chathab', 'knowledge'];

String tournamentGameTitle(String game) => switch (game) {
  'domino' => 'الدومينو',
  'chathab' => 'چاي وچذب',
  'knowledge' => 'خريطة المعرفة',
  _ => 'لعبة',
};

/// Hosted tournaments (backend `games/tournaments.js`): hosts, invitations,
/// adding people by account number, 2 v 2 domino pairs.
///
/// [admin] talks to `/admin/tournaments` (competitions.manage): the same host
/// routes for any hosted event, plus granting and revoking hosts.
class TournamentsApi {
  const TournamentsApi(this.dio, {this.admin = false});

  final Dio dio;
  final bool admin;

  TournamentsApi asAdmin() => TournamentsApi(dio, admin: true);

  String get _base =>
      admin ? '/api/games/admin/tournaments' : '/api/games/tournaments';

  // ---- me

  /// `{isHost, pendingInvites}`
  Future<Map<String, dynamic>> me() => _get('/me');

  Future<List<Map<String, dynamic>>> invites() async =>
      rows((await _get('/invites'))['invites']);

  /// `{status, game, eventId}`
  Future<Map<String, dynamic>> respond(int inviteId, {required bool accept}) =>
      _post('/invites/$inviteId/respond', {'accept': accept});

  /// By account number or by name. Never phones.
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final data = _map(
      (await dio.get<dynamic>(
        '$_base/users',
        queryParameters: {'q': query.trim()},
      )).data,
    );
    return rows(data['users']);
  }

  // ---- hosts

  Future<List<Map<String, dynamic>>> hosted() async =>
      rows((await _get('/hosted'))['events']);

  /// `body`: title, prize, startsAt (ISO), maxPlayers, teamSize (domino),
  /// target/finalTarget (domino), inviteOnly.
  Future<Map<String, dynamic>> create(String game, Map<String, dynamic> body) =>
      _post('/$game/events', body);

  Future<Map<String, dynamic>> view(String game, int eventId) =>
      _get('/$game/events/$eventId');

  Future<Map<String, dynamic>> cancel(String game, int eventId) =>
      _post('/$game/events/$eventId/cancel', const {});

  Future<Map<String, dynamic>> start(String game, int eventId) =>
      _post('/$game/events/$eventId/start', const {});

  Future<Map<String, dynamic>> addPlayer(
    String game,
    int eventId,
    int userId,
  ) => _post('/$game/events/$eventId/players', {'userId': userId});

  Future<Map<String, dynamic>> removePlayer(
    String game,
    int eventId,
    int userId,
  ) async => _map(
    (await dio.delete<dynamic>('$_base/$game/events/$eventId/players/$userId'))
        .data,
  );

  Future<Map<String, dynamic>> invite(String game, int eventId, int userId) =>
      _post('/$game/events/$eventId/invites', {'userId': userId});

  Future<Map<String, dynamic>> cancelInvite(
    String game,
    int eventId,
    int userId,
  ) async => _map(
    (await dio.delete<dynamic>('$_base/$game/events/$eventId/invites/$userId'))
        .data,
  );

  /// 2 v 2 domino: pair [userId] with [partnerUserId], or split them (null).
  Future<Map<String, dynamic>> pair(
    int eventId,
    int userId,
    int? partnerUserId,
  ) => _post('/domino/events/$eventId/pairs', {
    'userId': userId,
    'partnerUserId': partnerUserId,
  });

  // ---- the public text chat of a tournament (no voice)

  /// `{canPost, maxLength, messages}`; with [after], only newer messages.
  Future<Map<String, dynamic>> chat(
    String game,
    int eventId, {
    int after = 0,
  }) async => _map(
    (await dio.get<dynamic>(
      '$_base/$game/events/$eventId/chat',
      queryParameters: {if (after > 0) 'after': after},
    )).data,
  );

  Future<Map<String, dynamic>> sendChat(
    String game,
    int eventId,
    String text,
  ) => _post('/$game/events/$eventId/chat', {'text': text});

  /// Moderators: hide (or show again) one message.
  Future<Map<String, dynamic>> hideChat(int messageId, {bool hidden = true}) =>
      _post('/chat/$messageId/hide', {'hidden': hidden});

  // ---- admin

  /// Admin only: the prize of a hosted tournament ('' clears it).
  Future<Map<String, dynamic>> setPrize(
    String game,
    int eventId,
    String prize,
  ) => _post('/$game/events/$eventId/prize', {'prize': prize});

  Future<List<Map<String, dynamic>>> hosts() async =>
      rows((await _get('/hosts'))['hosts']);

  Future<List<Map<String, dynamic>>> grantHost(
    int userId, {
    String note = '',
  }) async =>
      rows((await _post('/hosts', {'userId': userId, 'note': note}))['hosts']);

  Future<List<Map<String, dynamic>>> revokeHost(int userId) async => rows(
    _map((await dio.delete<dynamic>('$_base/hosts/$userId')).data)['hosts'],
  );

  // ---- plumbing

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async => _map((await dio.post<dynamic>('$_base$path', data: body)).data);

  Future<Map<String, dynamic>> _get(String path) async =>
      _map((await dio.get<dynamic>('$_base$path')).data);

  static List<Map<String, dynamic>> rows(dynamic value) => [
    if (value is List)
      for (final row in value)
        if (row is Map) Map<String, dynamic>.from(row),
  ];

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
}

String tournamentErrorText(Object error) => switch (gameErrorCode(error)) {
  'TOURNAMENT_HOST_REQUIRED' => 'هاي الميزة للمنظّمين فقط.',
  'TOURNAMENT_NOT_YOURS' => 'هاي البطولة مو مالتك.',
  'TOURNAMENT_NOT_FOUND' ||
  'DOMINO_EVENT_NOT_FOUND' ||
  'CHATHAB_EVENT_NOT_FOUND' => 'البطولة غير موجودة.',
  'TOURNAMENT_INVITE_NOT_FOUND' => 'الدعوة غير موجودة.',
  'TOURNAMENT_CLOSED' ||
  'DOMINO_EVENT_CLOSED' ||
  'CHATHAB_EVENT_CLOSED' ||
  'EVENT_CLOSED' => 'التسجيل بهاي البطولة مسدود.',
  'DOMINO_EVENT_STARTED' ||
  'CHATHAB_EVENT_STARTED' => 'البطولة بدأت، ما يصير تغيّر الهسة.',
  'DOMINO_EVENT_FULL' || 'CHATHAB_EVENT_FULL' || 'EVENT_FULL' => 'اكتمل العدد.',
  'DOMINO_EVENT_INVITE_ONLY' ||
  'CHATHAB_EVENT_INVITE_ONLY' ||
  'TOURNAMENT_INVITE_ONLY' => 'هاي البطولة بالدعوات فقط.',
  'DOMINO_EVENT_PHONE_REQUIRED' ||
  'CHATHAB_EVENT_PHONE_REQUIRED' => 'تحتاج رقم هاتف موثّق.',
  'DOMINO_EVENT_NOT_REGISTERED' => 'اللاعب مو مسجّل بالبطولة.',
  'DOMINO_EVENT_NOT_TEAMS' || 'TOURNAMENT_NOT_TEAMS' => 'هاي البطولة مو فرق.',
  'TOURNAMENT_NEEDS_TWO_FULL_TEAMS' => 'تحتاج لاعبَين على الأقل.',
  'TOURNAMENT_NOT_STARTABLE' => 'ما يصير تبدأها هسة (انتظر موعدها).',
  'TOURNAMENT_STARTS_ON_TIME' => 'هاي البطولة تبدأ وحدها بموعدها.',
  'TOURNAMENT_NOT_CANCELLABLE' => 'ما يصير تلغيها هسة.',
  'TOURNAMENT_PLAYER_NOT_REMOVABLE' => 'ما يصير تشيله هسة.',
  'TOURNAMENT_EDIT_UNSUPPORTED' => 'ما يصير تعدّل هاي البطولة.',
  'TOURNAMENT_CHAT_PLAYERS_ONLY' => 'الكتابة للاعبين البطولة ومنظّمها.',
  'TOURNAMENT_CHAT_TOO_FAST' => 'على كيفك، انتظر ثانية.',
  'USER_NOT_FOUND' => 'ما لگينا حساب بهذا الرقم.',
  'DOMINO_IN_EVENT' || 'CHATHAB_IN_EVENT' => 'اللاعب داخل ببطولة ثانية هسة.',
  'DOMINO_ALREADY_PLAYING' ||
  'CHATHAB_ALREADY_PLAYING' => 'اللاعب عنده لعبة جارية.',
  'VALIDATION_ERROR' => 'تأكد من المعلومات.',
  'RATE_LIMIT_EXCEEDED' => 'طلبات كثيرة. انتظر شوية.',
  '' => 'تعذر الاتصال. تحقق من الشبكة.',
  _ => 'ما تمت العملية.',
};
