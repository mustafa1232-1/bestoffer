import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/realtime/maslaki_realtime_service.dart';
import '../../data/domino_api.dart';
import '../../data/game_error.dart';
import 'domino_common.dart';
import 'domino_cup_screen.dart';
import 'domino_event_screen.dart';
import 'domino_friends_sheet.dart';
import 'domino_scene_view.dart';
import 'domino_talk_bar.dart';
import 'domino_voice_bar.dart';

typedef DominoSceneBuilder = Widget? Function(DominoSceneController controller);

final dominoShareProvider = Provider<Future<void> Function(ShareParams params)>(
  (_) => (params) async {
    await SharePlus.instance.share(params);
  },
);

/// The picture the page made, or null when it is not one it could have made.
Uint8List? dominoPicture(Object? data) {
  const prefix = 'data:image/jpeg;base64,';
  if (data is! String ||
      data.length > 4 * 1024 * 1024 ||
      !data.startsWith(prefix)) {
    return null;
  }
  try {
    final bytes = base64Decode(data.substring(prefix.length));
    return bytes.isEmpty || bytes.length > 3 * 1024 * 1024 ? null : bytes;
  } on FormatException {
    return null;
  }
}

class DominoRoomScreen extends ConsumerStatefulWidget {
  const DominoRoomScreen({
    required this.initial,
    this.profile,
    this.watch = false,
    this.fromCup = false,
    this.sceneBuilder = buildDominoScene,
    super.key,
  }) : tutorial = false;

  /// The page teaches by itself: nothing is asked of the server.
  const DominoRoomScreen.tutorial({
    this.profile,
    this.sceneBuilder = buildDominoScene,
    super.key,
  }) : initial = const {},
       watch = false,
       fromCup = false,
       tutorial = true;

  /// The room snapshot that opened this table.
  final Map<String, dynamic> initial;
  final Map<String, dynamic>? profile;

  /// A guest at the table: only looks.
  final bool watch;

  /// Opened by the cup's bracket, which is waiting underneath.
  final bool fromCup;
  final bool tutorial;
  final DominoSceneBuilder sceneBuilder;

  @override
  ConsumerState<DominoRoomScreen> createState() => _DominoRoomScreenState();
}

class _DominoRoomScreenState extends ConsumerState<DominoRoomScreen>
    with WidgetsBindingObserver {
  final _scene = DominoSceneController();
  late final Widget? _view = widget.sceneBuilder(_scene);
  late Map<String, dynamic> _state = widget.initial;
  Map<String, dynamic>? _profile;
  StreamSubscription<dynamic>? _realtime;
  Timer? _poll;
  Timer? _cupPoll;
  Timer? _loading;
  Route<dynamic>? _sheet;
  Future<void>? _againCall;
  bool _ready = false;
  bool _fetching = false;
  bool _again = false;
  bool _acting = false;
  bool _leaving = false;
  bool _cupNoted = false;
  bool _lastRoundNoted = false;
  bool _cupChecking = false;
  bool _foreground = true;
  bool _unsupported = false;
  int _failures = 0;

  DominoApi get _api => ref.read(dominoApiProvider);
  Map<String, dynamic> get _room => dMap(_state['room']);
  int get _roomId => dInt(_room['id']);
  bool get _playing => !widget.watch && !widget.tutorial;
  int get _eventId => dInt(_room['eventId']);
  bool get _cup => widget.fromCup || dInt(_room['cupId']) > 0 || _eventId > 0;
  bool get _voice =>
      _playing &&
      (_room['visibility'] == 'private' || _eventId > 0) &&
      _state['voiceAvailable'] == true;

  /// A talk table's window (tournament: before the first deal and between
  /// hands; a friends' table: between hands, its lobby talks freely).
  Map<String, dynamic> get _talk => dMap(_state['talk']);
  bool get _showTalk =>
      _playing &&
      _talk.isNotEmpty &&
      !_over &&
      (_eventId > 0 || _room['status'] == 'active');

  /// What the widgets around the page depend on.
  String get _frame {
    final talk = _talk;
    final open = talk['open'] == true;
    final bucket = open ? dInt(talk['endsInMs']) ~/ 5000 : 0;
    return '$_roomId $_voice $_over $open ${talk['meReady']} '
        '${talk['alwaysReady']} ${dList(talk['ready']).length} $bucket';
  }

  Future<void> _talkReady() async {
    try {
      _apply(await _api.ready(_roomId));
    } catch (error) {
      if (mounted) _toast(dominoErrorText(error));
    }
  }

  Future<void> _alwaysReady(bool on) async {
    try {
      await _api.setAlwaysReady(on);
      if (mounted) {
        _toast(
          on
              ? 'صرت دائماً مستعد: ما تنتظر دقيقة السوالف'
              : 'رجعت دقيقة السوالف',
        );
      }
      await _refresh();
    } catch (error) {
      if (mounted) _toast(dominoErrorText(error));
    }
  }

  bool get _over => const ['completed', 'cancelled'].contains(_room['status']);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _profile = widget.profile;
    _scene.onMessage = (message) => unawaited(_onMessage(message));
    if (!widget.tutorial) {
      if (_playing) unawaited(_bindRealtime());
      _schedule();
      _followCup();
    }
    if (_view != null) {
      _loading = Timer(const Duration(seconds: 25), () {
        if (mounted && !_ready) setState(() => _unsupported = true);
      });
    }
  }

  @override
  void dispose() {
    _loading?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _cupPoll?.cancel();
    unawaited(_realtime?.cancel());
    _scene.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On the web a tap inside the table only makes the app 'inactive'.
    final visible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    final returned = visible && !_foreground;
    _foreground = visible;
    if (returned) unawaited(_refresh());
  }

  Future<void> _bindRealtime() async {
    try {
      final stream = await ref
          .read(maslakiRealtimeServiceProvider)
          .subscribeDefaultUserChannel();
      if (!mounted || stream == null) return;
      _realtime = stream.listen((event) {
        if (event.event == 'domino_room_updated' &&
            dInt(event.data['roomId']) == _roomId) {
          unawaited(_refresh());
        }
      });
    } catch (_) {
      // Polling alone keeps the table going.
    }
  }

  void _schedule() {
    _poll?.cancel();
    if (!mounted || _leaving || widget.tutorial) return;
    final game = dMap(_state['game']);
    final playing = game['phase'] == 'playing';
    final mine = _playing && playing && game['turn'] == _state['mySeat'];
    final delay = _over
        ? null
        : _failures > 2
        ? const Duration(seconds: 4)
        // Nothing changes while it is my turn, except my own time running out.
        : mine
        ? const Duration(seconds: 3)
        // Against the bots nobody else announces their moves.
        : playing && _playing && _room['visibility'] == 'solo'
        ? const Duration(milliseconds: 600)
        : const Duration(milliseconds: 1200);
    if (delay != null) _poll = Timer(delay, () => unawaited(_refresh()));
  }

  Future<void> _refresh() async {
    if (!mounted || !_foreground || _leaving || widget.tutorial) return;
    // A move in flight answers with the newest state itself.
    if (_fetching || _acting) {
      _again = true;
      return;
    }
    _fetching = true;
    final roomId = _roomId;
    try {
      final next = await (widget.watch
          ? _api.watch(roomId)
          : _api.snapshot(roomId));
      if (!mounted || roomId != _roomId) return;
      _failures = 0;
      _apply(next);
    } catch (error) {
      if (!mounted || roomId != _roomId) return;
      final code = gameErrorCode(error);
      if (const {
        'DOMINO_ROOM_FORBIDDEN',
        'DOMINO_ROOM_NOT_FOUND',
        'DOMINO_ROOM_BLOCKED',
      }.contains(code)) {
        _close(
          widget.watch ? 'انتهت مشاهدة هذه الطاولة.' : dominoErrorText(error),
        );
        return;
      }
      if (++_failures == 3) _toast('الاتصال ضعيف. نحاول من جديد…');
    } finally {
      _fetching = false;
      if (_again && !_acting) {
        _again = false;
        scheduleMicrotask(() => unawaited(_refresh()));
      } else {
        _schedule();
      }
    }
  }

  void _apply(Map<String, dynamic> next) {
    final room = dMap(next['room']);
    final sameRoom = dInt(room['id']) == _roomId;
    if (sameRoom && dInt(room['stateVersion']) < dInt(_room['stateVersion'])) {
      return;
    }
    final finished = room['status'] == 'completed' && (!sameRoom || !_over);
    final frame = _frame;
    _state = next;
    if (frame != _frame) setState(() {});
    if (_ready) _scene.send({'type': 'state', 'state': next});
    _followCup();
    if (dMap(next['game'])['lastRound'] == true && !_lastRoundNoted) {
      _lastRoundNoted = true;
      _toast('خلص الوقت: هاي آخر جولة، والمتقدم بعدها يفوز');
    }
    if (room['status'] == 'cancelled' && dInt(room['eventId']) > 0) {
      // A walkover: the result is on the bracket, wherever this table came from.
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('انتهت المباراة بانسحاب أو غياب. شوف النتيجة بالشجرة.'),
        ),
      );
      unawaited(_toCup());
    } else if (room['status'] == 'cancelled') {
      _close('أُغلقت هذه الطاولة.');
    } else if (finished && _playing) {
      unawaited(_reloadProfile());
    }
  }

  /// The next match starts by itself, also for a player still looking at the
  /// result of this one or watching another.
  void _followCup() {
    final done = _over || widget.watch;
    if (!mounted || _leaving || _cupPoll != null || !done) return;
    if (dInt(_room['cupId']) <= 0 && _eventId <= 0) return;
    _cupPoll = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => unawaited(_checkCup()),
    );
  }

  Future<void> _checkCup() async {
    bool visible() =>
        mounted &&
        _foreground &&
        !_leaving &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (_cupChecking || !visible()) return;
    _cupChecking = true;
    try {
      if (_eventId > 0) return await _checkEvent(visible);
      final view = await _api.cup(dInt(_room['cupId']));
      if (!mounted) return;
      final cup = dMap(view['cup']);
      final me = dList(view['players'])
          .where((player) => player['me'] == true)
          .firstOrNull;
      if (cup['status'] != 'active' || me == null || me['out'] == true) {
        return _cupPoll?.cancel();
      }
      if (!visible()) return;
      final next = dInt(view['myRoomId']);
      if (next > 0 && next != _roomId) return await _toCup();
      final ms = dInt(cup['startsInMs']);
      if (ms > 0 && !_cupNoted) {
        _cupNoted = true;
        _toast('مباراتك القادمة بعد ${(ms / 1000).ceil()} ثانية');
      }
    } catch (_) {
      // Asked again soon; the bracket is still one tap away.
    } finally {
      _cupChecking = false;
    }
  }

  Future<void> _checkEvent(bool Function() visible) async {
    final view = await _api.event(_eventId);
    if (!mounted) return;
    final event = dMap(view['event']);
    final me = dMap(event['me']);
    if (event['status'] != 'active' ||
        me['slot'] == null ||
        me['out'] == true) {
      return _cupPoll?.cancel();
    }
    if (!visible()) return;
    final next = dInt(view['myRoomId']);
    if (next > 0 && next != _roomId) return _toCup();
    final ms = dInt(dMap(view['myNext'])['startsInMs']);
    if (ms > 0 && !_cupNoted) {
      _cupNoted = true;
      _toast('تأهلت! مباراتك القادمة بعد ${(ms / 1000).ceil()} ثانية');
    }
  }

  Future<void> _reloadProfile() async {
    try {
      final home = await _api.home();
      if (!mounted) return;
      _sendProfile(dMap(home['profile']));
    } catch (_) {
      // The level is refreshed the next time the game opens.
    }
  }

  void _sendProfile(Map<String, dynamic> profile) {
    if (profile.isEmpty) return;
    _profile = profile;
    if (_ready) _scene.send({'type': 'profile', 'profile': profile});
  }

  void _toast(String text) => _scene.send({'type': 'toast', 'text': text});

  Future<void> _onMessage(Map<String, dynamic> message) async {
    if (!mounted) return;
    switch (message['type']) {
      case 'ready':
        _ready = true;
        _loading?.cancel();
        final profile = _profile;
        if (profile != null) {
          _sendProfile(profile);
        } else if (!widget.tutorial) {
          unawaited(_reloadProfile());
        }
        if (widget.tutorial) return _scene.send({'type': 'tutorial'});
        _scene.send({'type': 'state', 'state': _state});
      case 'unsupported':
        setState(() => _unsupported = true);
      case 'resync':
        await _refresh();
      case 'haptic':
        unawaited(switch (message['kind']) {
          'heavy' => HapticFeedback.heavyImpact(),
          'medium' || 'success' => HapticFeedback.mediumImpact(),
          _ => HapticFeedback.lightImpact(),
        });
      case 'shareImage':
        await _shareImage(message);
      case 'leave' || 'tutorialDone':
        await _leave();
      case 'cup':
        await _toCup();
      default:
        if (_playing) await _onPlayerMessage(message);
    }
  }

  Future<void> _onPlayerMessage(Map<String, dynamic> message) async {
    switch (message['type']) {
      case 'play':
        final tile = message['tile'];
        if (tile is! List || tile.length != 2) return;
        await _move(
          () => _api.play(_roomId, [
            for (final n in tile) dInt(n),
          ], '${message['end']}'),
        );
      case 'draw':
        await _move(() => _api.draw(_roomId));
      case 'pass':
        await _move(() => _api.pass(_roomId));
      case 'start':
        await _move(() => _api.start(_roomId));
      case 'react':
        try {
          await _api.react(_roomId, '${message['id']}');
          await _refresh();
        } catch (error) {
          if (mounted) _toast(dominoErrorText(error));
        }
      case 'equip':
        try {
          final profile = await _api.equip(
            '${message['kind']}',
            '${message['id']}',
          );
          if (mounted) _sendProfile(profile);
        } catch (error) {
          if (!mounted) return;
          _toast(dominoErrorText(error));
          await _reloadProfile();
          await _refresh();
        }
      case 'share':
        await _share('${message['code']}');
      case 'invite':
        await _inviteFriends();
      case 'again':
        if (_cup) return _toCup();
        if (_acting || _leaving) return;
        await (_againCall = _playAgain());
    }
  }

  Future<void> _inviteFriends() async {
    if (!_scene.interactive.value) return;
    _scene.interactive.value = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) {
        _sheet = ModalRoute.of(sheet);
        return DominoFriendsSheet(roomId: _roomId);
      },
    );
    _sheet = null;
    if (mounted) _scene.interactive.value = true;
  }

  /// Back to the bracket, which is below this screen or takes its place.
  Future<void> _toCup() async {
    if (_leaving || !_cup || !(_over || widget.watch)) return;
    if (widget.fromCup) return _leave();
    _leaving = true;
    _poll?.cancel();
    _cupPoll?.cancel();
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => _eventId > 0
            ? DominoEventScreen(
                eventId: _eventId,
                profile: _profile,
                sceneBuilder: widget.sceneBuilder,
              )
            : DominoCupScreen(
                cupId: dInt(_room['cupId']),
                profile: _profile,
                sceneBuilder: widget.sceneBuilder,
              ),
      ),
    );
  }

  Future<void> _shareImage(Map<String, dynamic> message) async {
    final bytes = dominoPicture(message['data']);
    if (bytes == null) return _toast('تعذرت مشاركة الصورة');
    final text = '${message['text'] ?? ''}'.trim();
    final box = context.findRenderObject();
    try {
      await ref.read(dominoShareProvider)(
        ShareParams(
          text: text.isEmpty
              ? null
              : text.substring(0, text.length.clamp(0, 300)),
          files: [XFile.fromData(bytes, mimeType: 'image/jpeg')],
          fileNameOverrides: const ['domino.jpg'],
          sharePositionOrigin: box is RenderBox
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
    } catch (_) {
      if (mounted) _toast('تعذرت مشاركة الصورة');
    }
  }

  /// One move at a time; a refused one puts the table back as the server has it.
  Future<void> _move(Future<Map<String, dynamic>> Function() run) async {
    if (_acting || !_playing) return;
    _acting = true;
    try {
      final next = await run();
      if (!mounted) return;
      _failures = 0;
      _apply(next);
    } catch (error) {
      Map<String, dynamic>? current;
      try {
        current = await _api.snapshot(_roomId);
      } catch (_) {
        // Still offline: the page falls back to what it last had.
      }
      if (!mounted) return;
      if (current != null) _state = current;
      _scene.send({
        'type': 'reject',
        'text': dominoErrorText(error),
        'state': ?current,
      });
    } finally {
      _acting = false;
      _again = false;
      _schedule();
    }
  }

  Future<void> _playAgain() async {
    if (_acting) return;
    _acting = true;
    try {
      final next = await _api.again(_roomId);
      if (mounted) _apply(next);
    } catch (error) {
      if (mounted) _toast(dominoErrorText(error));
    } finally {
      _acting = false;
      _schedule();
    }
  }

  Future<void> _share(String code) async {
    final text = 'العب وياي دومينو على مسلكي. رمز الطاولة: $code';
    try {
      await ref.read(dominoShareProvider)(ShareParams(text: text));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) _toast('نُسخ رمز الطاولة');
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    _poll?.cancel();
    _cupPoll?.cancel();
    final again = _againCall;
    if (again != null && _acting) {
      // The answer may seat this player at a new table: leave that one too.
      _toast('لحظة…');
      await again;
      if (!mounted) return;
    }
    if (!_over && _playing) {
      try {
        await _api.leave(_roomId);
      } catch (_) {
        // The seat plays by itself when its player stays away.
      }
    }
    if (mounted) _exit();
  }

  /// Back without the table's own question (still loading, or no 3D here).
  /// A tournament match is not conceded that way: its seat waits, and the
  /// no-show rule settles it if the player does not come back.
  Future<void> _backOut() async {
    if (_eventId <= 0 || _over || !_playing) return _leave();
    if (_leaving) return;
    _leaving = true;
    _poll?.cancel();
    _cupPoll?.cancel();
    _exit();
  }

  /// Only this table and its own sheet, never a screen opened above them.
  void _exit() {
    final sheet = _sheet;
    if (sheet != null && sheet.isActive) sheet.navigator?.removeRoute(sheet);
    closeDominoScreen(context);
  }

  void _close(String text) {
    if (_leaving) return;
    _leaving = true;
    _poll?.cancel();
    final messenger = ScaffoldMessenger.maybeOf(context);
    _exit();
    messenger?.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final view = _unsupported ? null : _view;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // The page asks before a running game is abandoned.
        if (_ready && view != null && !_unsupported) {
          _scene.send({'type': 'back'});
        } else {
          unawaited(_backOut());
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0C0806),
        body: SafeArea(
          child: Column(
            children: [
              if (_showTalk)
                DominoTalkBar(
                  key: ValueKey('talk-$_roomId'),
                  talk: _talk,
                  people: dList(_state['seats'])
                      .where((s) => s['isBot'] != true)
                      .length,
                  onReady: _talkReady,
                  onAlwaysReady: _alwaysReady,
                ),
              if (_voice)
                DominoVoiceBar(
                  key: ValueKey('voice-$_roomId'),
                  roomId: _roomId,
                  tournament: _talk.isNotEmpty,
                  canTalk: _talk.isEmpty || _talk['open'] == true,
                ),
              Expanded(
                key: const ValueKey('domino-table'),
                child:
                    view ?? _NotSupported(onExit: () => unawaited(_backOut())),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotSupported extends StatelessWidget {
  const _NotSupported({required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.view_in_ar_outlined,
            color: Colors.white70,
            size: 44,
          ),
          const SizedBox(height: 12),
          const Text(
            'هذا الجهاز لا يدعم الطاولة ثلاثية الأبعاد.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onExit, child: const Text('رجوع')),
        ],
      ),
    ),
  );
}
