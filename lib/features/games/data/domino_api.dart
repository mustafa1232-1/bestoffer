import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/state/auth_controller.dart';
import 'game_error.dart';

final dominoApiProvider = Provider<DominoApi>(
  (ref) => DominoApi(ref.read(dioClientProvider).dio),
);

class DominoApi {
  const DominoApi(this.dio);

  final Dio dio;
  static const _base = '/api/games/domino';

  Future<Map<String, dynamic>> home() async =>
      _map((await dio.get<dynamic>('$_base/home')).data);

  Future<Map<String, dynamic>> equip(String kind, String id) async => _map(
    (await dio.put<dynamic>(
      '$_base/look',
      data: {'kind': kind, 'id': id},
    )).data,
  );

  /// Both answer `{profile, reward}`.
  Future<Map<String, dynamic>> claimGift() => _post('/gift', const {});

  Future<Map<String, dynamic>> claimTask(String id) =>
      _post('/tasks/$id/claim', const {});

  Future<Map<String, dynamic>> createRoom({
    required String mode,
    required String visibility,
    required int target,
    required int botLevel,
    bool draw = true,
  }) => _post('/rooms', {
    'mode': mode,
    'visibility': visibility,
    'target': target,
    'botLevel': botLevel,
    if (!draw) 'rules': {'draw': false},
  });

  Future<Map<String, dynamic>> quick({
    required String mode,
    required int target,
    required int botLevel,
  }) => _post('/quick', {'mode': mode, 'target': target, 'botLevel': botLevel});

  Future<Map<String, dynamic>> join(String code) =>
      _post('/rooms/join', {'code': code.trim().toUpperCase()});

  Future<Map<String, dynamic>> snapshot(int roomId) async =>
      _map((await dio.get<dynamic>('$_base/rooms/$roomId')).data);

  /// The table as a guest sees it: never a hand, never a seat.
  Future<Map<String, dynamic>> watch(int roomId) =>
      _get('/rooms/$roomId/watch');

  Future<List<Map<String, dynamic>>> live() async =>
      _rows((await _get('/live'))['tables']);

  Future<List<Map<String, dynamic>>> friends() async =>
      _rows((await _get('/friends'))['friends']);

  Future<void> invite(int roomId, int userId) async {
    await _post('/rooms/$roomId/invite', {'userId': userId});
  }

  Future<void> dismissInvite(int roomId) async {
    await _post('/invites/$roomId/dismiss', const {});
  }

  Future<Map<String, dynamic>> league() => _get('/league');

  Future<Map<String, dynamic>> history() => _get('/history');

  Future<Map<String, dynamic>> joinCup() => _post('/cups/join', const {});

  Future<Map<String, dynamic>> cup(int id) => _get('/cups/$id');

  Future<void> leaveCup(int id) async {
    await _post('/cups/$id/leave', const {});
  }

  /// Scheduled public tournaments: upcoming, running and recent.
  Future<List<Map<String, dynamic>>> events() async =>
      _rows((await _get('/events'))['events']);

  Future<Map<String, dynamic>> event(int id) => _get('/events/$id');

  Future<Map<String, dynamic>> registerEvent(int id) =>
      _post('/events/$id/register', const {});

  Future<Map<String, dynamic>> unregisterEvent(int id) =>
      _post('/events/$id/unregister', const {});

  Future<Map<String, dynamic>> checkInEvent(int id) =>
      _post('/events/$id/checkin', const {});

  /// 2 v 2 events: choose a partner among the registered (null drops them).
  Future<Map<String, dynamic>> choosePartner(int eventId, int? partnerUserId) =>
      _post('/events/$eventId/partner', {'partnerUserId': partnerUserId});

  /// Tournament tables: ready to deal before the talk minute is up.
  Future<Map<String, dynamic>> ready(int roomId) =>
      _post('/rooms/$roomId/ready', const {});

  /// Never hold a tournament table for its talk minute.
  Future<Map<String, dynamic>> setAlwaysReady(bool on) async => _map(
    (await dio.put<dynamic>(
      '$_base/settings/always-ready',
      data: {'alwaysReady': on},
    )).data,
  );

  // ---- admin (competitions.manage)

  static const _admin = '/api/games/admin/domino/events';

  Future<List<Map<String, dynamic>>> adminEvents() async =>
      _rows(_map((await dio.get<dynamic>(_admin)).data)['events']);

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

  /// `{url, token}` of the friends' voice channel.
  Future<Map<String, dynamic>> voice(int roomId) =>
      _post('/rooms/$roomId/voice', const {});

  Future<Map<String, dynamic>> start(int roomId) =>
      _post('/rooms/$roomId/start', const {});

  /// The same table again; friends of a private table meet in one new lobby.
  Future<Map<String, dynamic>> again(int roomId) =>
      _post('/rooms/$roomId/again', const {});

  Future<void> leave(int roomId) async {
    await _post('/rooms/$roomId/leave', const {});
  }

  Future<void> react(int roomId, String reaction) async {
    await _post('/rooms/$roomId/react', {'reaction': reaction});
  }

  Future<Map<String, dynamic>> play(int roomId, List<int> tile, String end) =>
      _command('/rooms/$roomId/play', {'tile': tile, 'end': end});

  Future<Map<String, dynamic>> draw(int roomId) =>
      _command('/rooms/$roomId/draw', const {});

  Future<Map<String, dynamic>> pass(int roomId) =>
      _command('/rooms/$roomId/pass', const {});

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

String dominoErrorText(Object error) => switch (gameErrorCode(error)) {
  'DOMINO_ROOM_NOT_FOUND' => 'لا توجد طاولة بهذا الرمز.',
  'VALIDATION_ERROR' => 'الرمز غير صحيح.',
  'DOMINO_ROOM_FULL' => 'الطاولة مكتملة.',
  'DOMINO_ROOM_STARTED' => 'بدأ اللعب على هذه الطاولة.',
  'DOMINO_ROOM_FINISHED' || 'DOMINO_NOT_PLAYING' => 'انتهت هذه اللعبة.',
  'DOMINO_ROOM_FORBIDDEN' => 'لم تعد جالسًا على هذه الطاولة.',
  'DOMINO_ROOM_BLOCKED' =>
    'لا يمكنك الانضمام: يوجد على الطاولة لاعب بينك وبينه حظر.',
  'DOMINO_ALREADY_PLAYING' => 'لديك طاولة جارية. أكملها أو غادرها أولًا.',
  'DOMINO_ITEM_LOCKED' => 'هذه القطعة لم تُفتح بعد.',
  'DOMINO_ALREADY_CLAIMED' => 'استلمتها من قبل.',
  'DOMINO_TASK_OPEN' => 'أكمل المهمة أولًا.',
  'DOMINO_REACTION_TOO_FAST' => 'انتظر لحظة قبل التفاعل التالي.',
  'DOMINO_NOT_YOUR_TURN' => 'ليس دورك الآن.',
  'DOMINO_HOST_REQUIRED' => 'صاحب الطاولة هو من يبدأ.',
  'DOMINO_IN_CUP' => 'أنت مشارك في بطولة. أكملها أولًا.',
  'DOMINO_CUP_NOT_FOUND' => 'هذه البطولة غير موجودة.',
  'DOMINO_CUP_STARTED' => 'بدأت البطولة ولا يمكن الانسحاب منها الآن.',
  'DOMINO_INVITE_LIMIT' => 'أرسلت دعوات كثيرة. انتظر قليلًا ثم أعد المحاولة.',
  'DOMINO_FRIEND_REQUIRED' => 'يمكنك دعوة أصدقائك فقط.',
  'DOMINO_VOICE_UNAVAILABLE' => 'الصوت غير متاح الآن.',
  'DOMINO_IN_EVENT' => 'أنت مسجّل حضورك ببطولة جارية. العب مبارياتها أولًا.',
  'DOMINO_EVENT_NOT_FOUND' => 'هذه البطولة غير موجودة.',
  'DOMINO_EVENT_CLOSED' => 'التسجيل بهذه البطولة مغلق.',
  'DOMINO_EVENT_STARTED' => 'بدأت البطولة.',
  'DOMINO_EVENT_FULL' => 'اكتمل العدد بهذه البطولة.',
  'DOMINO_EVENT_NOT_CHECKIN' => 'تأكيد الحضور لم يبدأ بعد.',
  'DOMINO_EVENT_NOT_REGISTERED' => 'لست مسجلًا بهذه البطولة.',
  'DOMINO_EVENT_PHONE_REQUIRED' =>
    'هذه البطولة تحتاج رقم هاتف موثّق. وثّق رقمك من حسابك ثم سجّل.',
  'DOMINO_EVENT_FORBIDDEN' => 'لا يمكنك التسجيل بهذه البطولة.',
  'DOMINO_EVENT_ANNOUNCE_LIMIT' =>
    'أُعلن عنها قبل قليل. يمكن الإعلان مرة كل 6 ساعات.',
  'GAME_DISABLED' => 'اللعبة متوقفة حاليًا.',
  'PHONE_VERIFICATION_REQUIRED' => 'وثّق رقم هاتفك أولًا حتى تلعب.',
  'RATE_LIMIT_EXCEEDED' => 'طلبات كثيرة. انتظر قليلًا ثم أعد المحاولة.',
  '' => 'تعذر الاتصال باللعبة. تحقق من الشبكة وحاول مجددًا.',
  _ => 'تعذر تنفيذ الحركة.',
};
