import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/realtime/maslaki_realtime_service.dart';
import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../mimo/mimo_character.dart';
import '../../data/chathab_api.dart';
import '../../data/game_error.dart';
import '../domino/domino_common.dart';
import 'chathab_cards.dart';
import 'chathab_chat.dart';
import 'chathab_3d_scene_view.dart';
import 'chathab_scene.dart';
import 'chathab_sounds.dart';
import 'chathab_table_fx.dart';
import 'chathab_table_seat.dart';
import 'chathab_voice_bar.dart';

/// Opens the tournament page of an event (chathab_event_screen.dart).
typedef ChathabEventScreenBuilder = Widget Function(int eventId);

/// The live «چاي وچذب» table (docs/chathab_spec.md v2): the café scene with
/// the opponents on its chairs, the viewer's hand as a fan of real cards, and
/// the chat, the voice and the tea-glass roulette around them. Server-authoritative: every move asks the server and
/// shows what it answers.
class ChathabTableScreen extends ConsumerStatefulWidget {
  const ChathabTableScreen({
    required this.initial,
    this.watch = false,
    this.fromEvent = false,
    this.eventScreen,
    this.moderatorFetch,
    this.scene3dBuilder,
    super.key,
  });

  /// The room snapshot that opened this table.
  final Map<String, dynamic> initial;

  /// A guest in the stands: no hand, phrases only.
  final bool watch;

  /// Opened by the event's bracket, which is waiting underneath.
  final bool fromEvent;

  /// The bracket, for a tournament table not opened from it.
  final ChathabEventScreenBuilder? eventScreen;

  /// A moderator from the monitor: the table comes from the audited admin
  /// route (never counted as a watcher), and nothing can be sent from here.
  final Future<Map<String, dynamic>> Function()? moderatorFetch;

  /// Builds the live 3D page (tests stand in a plain box); null: the bundled
  /// web view, where the platform has one.
  @visibleForTesting
  final Widget? Function(Chathab3dSceneController controller)? scene3dBuilder;

  @override
  ConsumerState<ChathabTableScreen> createState() => _ChathabTableScreenState();
}

class _ChathabTableScreenState extends ConsumerState<ChathabTableScreen>
    with WidgetsBindingObserver {
  late Map<String, dynamic> _state = widget.initial;
  late final _live = ValueNotifier<Map<String, dynamic>>(widget.initial);
  final _muted = ValueNotifier<Set<int>>(const {});
  final _selected = <String>{};

  /// Seat → (tick, sour) of the penalty glass being drunk right now.
  final _drinks = <int, (int, bool)>{};
  final _bubbles = <int, String>{};
  final _motions = <int, (String, int)>{};
  final _looks = <int, Map<String, double>>{};

  /// Seat → the head turn the server relayed (`chathab_look`), 10 s at most.
  final _seatLooks = <int, Map<String, double>>{};
  final _seatLookTimers = <int, Timer>{};

  /// Seats whose penalty glass is still waiting for the reveal to go: their
  /// tray in the 3D page keeps that glass full until they lift it.
  final _pendingDrinks = <int>{};
  int _motionTicks = 0;

  /// My own head turn going to the server: one at least 250 ms apart.
  Timer? _lookCooldown;
  (double, double)? _lookPending;
  (double, double)? _lookSent;
  final _timers = <Object, Timer>{};
  Set<int> _speakers = const {};
  StreamSubscription<dynamic>? _realtime;
  Timer? _poll;
  Timer? _tick;
  Timer? _eventPoll;
  Route<dynamic>? _sheet;
  DateTime _at = DateTime.now();
  MimoMood _mood = MimoMood.happy;
  String? _host;
  Map<String, dynamic>? _reveal;
  bool _confetti = false;
  bool _fetching = false;
  bool _again = false;
  bool _acting = false;
  bool _leaving = false;
  bool _foreground = true;
  bool _routeCurrent = true;
  bool _eventChecking = false;
  bool _nextNoted = false;
  int _failures = 0;
  int _seenSeq = 0;
  int _seenMessage = 0;
  int _unread = 0;
  int _drinkTicks = 0;
  bool _precached = false;
  final _scene3d = Chathab3dSceneController();
  Widget? _scene3dView;
  bool _scene3dSupported = true;
  bool _scene3dReady = false;
  String? _lastScene3dState;

  /// Where the 3D page drew each opponent (by seat) and the played cards.
  Map<int, ChathabAnchor> _anchorSeats = const {};
  Offset? _anchorPile;
  ChathabMotionSender? _motionSender;

  ChathabApi get _api => ref.read(chathabApiProvider);
  Map<String, dynamic> get _room => dMap(_state['room']);
  Map<String, dynamic> get _game => dMap(_state['game']);
  List<Map<String, dynamic>> get _seats => dList(_state['seats']);
  int get _roomId => dInt(_room['id']);
  int get _eventId => dInt(_room['eventId']);
  int? get _mySeat => _state['mySeat'] is num ? dInt(_state['mySeat']) : null;
  bool get _moderator => widget.moderatorFetch != null;
  bool get _playing => !widget.watch && !_moderator && _mySeat != null;
  bool get _over => const ['completed', 'cancelled'].contains(_room['status']);
  bool get _lobby => _room['status'] == 'lobby';
  bool get _voice => _playing && _state['voiceAvailable'] == true && !_over;
  int? get _myUserId =>
      dInt(_state['viewerId']).nonZero ??
      (_playing ? dInt(_seatAt(_mySeat)['userId']).nonZero : null);

  Map<String, dynamic> _seatAt(int? seat) =>
      _seats.where((s) => dInt(s['seat']) == seat).firstOrNull ?? const {};
  String _nameOf(Object? seat) {
    final s = _seatAt(seat is num ? seat.toInt() : -1);
    if (s.isEmpty) return 'لاعب';
    if (dInt(s['seat']) == _mySeat && _playing) return 'أنت';
    final name = '${s['name'] ?? ''}'.trim();
    return name.isEmpty ? 'لاعب' : name;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _seenSeq = dInt(_game['seq']);
    _seenMessage = _lastMessageId(_state);
    _host = _hostHint();
    _scene3d.onMessage = (message) {
      if (!mounted) return;
      switch (message['type']) {
        case 'ready':
          setState(() => _scene3dReady = true);
          _lastScene3dState = null;
          // A (re)loaded page starts running; keep it paused while covered.
          if (!_foreground || !_routeCurrent) _syncScenePause();
        case 'unsupported':
          setState(() {
            _scene3dSupported = false;
            _anchorSeats = const {};
            _anchorPile = null;
          });
        case 'anchors':
          final seats = message['seats'];
          final next = <int, ChathabAnchor>{
            if (seats is Map)
              for (final MapEntry(:key, :value) in seats.entries)
                ?int.tryParse('$key'): ?ChathabAnchor.parse(value),
          };
          setState(() {
            _anchorSeats = next;
            _anchorPile = chathabAnchorPoint(message['pile']);
          });
        case 'look':
          final yaw = _unit(message['yaw']);
          final pitch = _unit(message['pitch']);
          if (yaw != null && pitch != null && _lookActive) {
            _forwardLook(yaw, pitch);
            unawaited(
              _motionSender?.call({
                    'kind': 'look',
                    'yaw': yaw,
                    'pitch': pitch,
                  }) ??
                  Future<void>.value(),
            );
          }
        case 'select':
          _selectFromPage(message['ids']);
      }
    };
    _scene3dView = (widget.scene3dBuilder ?? buildChathab3dScene)(_scene3d);
    if (_playing) unawaited(_bindRealtime());
    _schedule();
    _followEvent();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A sheet, dialog or pushed route over the table pauses the 3D page.
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current != _routeCurrent) {
      _routeCurrent = current;
      _syncScenePause();
    }
    if (_precached) return;
    _precached = true;
    precacheChathabArt(context);
  }

  void _syncScenePause() => _scene3d.send({
    'type': _foreground && _routeCurrent ? 'resume' : 'pause',
  });

  // ---- head turns (docs/chathab_spec.md "Visual v5": look-around, head sync)

  /// A finite number kept in −1..1 and rounded to 0.05, or null.
  static double? _unit(Object? raw) {
    if (raw is! num || !raw.isFinite) return null;
    return ((raw.toDouble().clamp(-1.0, 1.0) * 20).round() / 20).toDouble();
  }

  /// `{yaw, pitch}` when [raw] carries a head turn, else null.
  static Map<String, double>? _lookOf(Object? raw) {
    if (raw is! Map) return null;
    final yaw = _unit(raw['yaw']);
    if (yaw == null) return null;
    return {'yaw': yaw, 'pitch': _unit(raw['pitch']) ?? 0};
  }

  /// The head turn a snapshot carries for a seat, if any (seats[].look holds
  /// it next to the Maslaki look items, or in its own field).
  static Map<String, double>? _snapshotLook(Map<String, dynamic> s) =>
      _lookOf(s['headLook']) ?? _lookOf(s['gaze']) ?? _lookOf(s['look']);

  /// Only a seated player of a running table, with the table on screen.
  bool get _lookActive =>
      _playing &&
      !_over &&
      !_lobby &&
      _room['status'] == 'active' &&
      _foreground &&
      _routeCurrent &&
      !_leaving;

  /// Sends the newest head turn, at most one every 250 ms (the last one
  /// inside a quiet spell goes when it ends). Errors are dropped: looks are
  /// lossy hints, never part of the game.
  void _forwardLook(double yaw, double pitch) {
    _lookPending = (yaw, pitch);
    if (_lookCooldown == null) _flushLook();
  }

  void _flushLook() {
    final next = _lookPending;
    _lookPending = null;
    _lookCooldown = null;
    if (next == null || next == _lookSent || !mounted || !_lookActive) return;
    _lookSent = next;
    unawaited(_postLook(_roomId, next.$1, next.$2));
    _lookCooldown = Timer(_lookEvery, _flushLook);
  }

  static const _lookEvery = Duration(milliseconds: 250);

  Future<void> _postLook(int roomId, double yaw, double pitch) async {
    try {
      await _api.look(roomId, yaw, pitch);
    } catch (_) {
      // A lost look is replaced by the next one.
    }
  }

  /// `chathab_look {roomId, seat, yaw, pitch}`: another player turned their
  /// head. Straight to the page (no rebuild of the table), and kept for the
  /// next state for 10 s.
  void _onSeatLook(Map<String, dynamic> data) {
    final seat = data['seat'];
    final look = _lookOf(data);
    if (seat is! num || look == null) return;
    final s = seat.toInt();
    if (s == _mySeat && _playing) return;
    _seatLooks[s] = look;
    _seatLookTimers.remove(s)?.cancel();
    _seatLookTimers[s] = Timer(const Duration(seconds: 10), () {
      _seatLookTimers.remove(s);
      _seatLooks.remove(s);
    });
    if (_scene3dReady && _scene3dSupported) {
      _scene3d.send({'type': 'look', 'seat': s, ...look});
    }
  }

  /// The page picked cards in its 3D hand: the same choice «العب» plays.
  void _selectFromPage(Object? raw) {
    if (!_playing || raw is! List) return;
    final hand = {for (final c in dList(_game['hand'])) '${c['id']}'};
    final ids = <String>{
      for (final id in raw)
        if (hand.contains('$id')) '$id',
    }.take(3).toSet();
    if (ids.length == _selected.length && ids.containsAll(_selected)) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(ids);
    });
    unawaited(HapticFeedback.selectionClick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _tick?.cancel();
    _eventPoll?.cancel();
    _lookCooldown?.cancel();
    for (final timer in [..._timers.values, ..._seatLookTimers.values]) {
      timer.cancel();
    }
    unawaited(_realtime?.cancel());
    _live.dispose();
    _muted.dispose();
    _scene3d.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    final returned = visible && !_foreground;
    _foreground = visible;
    _syncScenePause();
    if (returned) unawaited(_refresh());
  }

  Future<void> _bindRealtime() async {
    try {
      final stream = await ref
          .read(maslakiRealtimeServiceProvider)
          .subscribeDefaultUserChannel();
      if (!mounted || stream == null) return;
      _realtime = stream.listen((event) {
        if (dInt(event.data['roomId']) != _roomId || !mounted) return;
        if (event.event == 'chathab_room_updated') {
          unawaited(_refresh());
        } else if (event.event == 'chathab_look') {
          _onSeatLook(event.data);
        }
      });
    } catch (_) {
      // Polling alone keeps the table going.
    }
  }

  // ---- keeping up with the server

  void _schedule() {
    _poll?.cancel();
    if (!mounted || _leaving) return;
    final playing = _game['phase'] == 'playing';
    final delay = _over
        ? null
        : _failures > 2
        ? const Duration(seconds: 4)
        // Against the bots nobody else announces their moves.
        : playing && _playing && _room['visibility'] == 'solo'
        ? const Duration(milliseconds: 1200)
        : const Duration(milliseconds: 2500);
    if (delay != null) _poll = Timer(delay, () => unawaited(_refresh()));
    // Counting down a lobby or the pause between rounds, second by second.
    final counting =
        _state['startsInMs'] != null || _state['nextDealInMs'] != null;
    if (counting && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!counting) {
      _tick?.cancel();
      _tick = null;
    }
  }

  Future<void> _refresh() async {
    if (!mounted || !_foreground || _leaving) return;
    // A move in flight answers with the newest state itself.
    if (_fetching || _acting) {
      _again = true;
      return;
    }
    _fetching = true;
    final roomId = _roomId;
    try {
      final next = await (_moderator
          ? widget.moderatorFetch!()
          : widget.watch
          ? _api.watch(roomId)
          : _api.snapshot(roomId));
      if (!mounted || roomId != _roomId) return;
      _failures = 0;
      _apply(next);
    } catch (error) {
      if (!mounted || roomId != _roomId) return;
      final code = gameErrorCode(error);
      if (const {
        'CHATHAB_ROOM_FORBIDDEN',
        'CHATHAB_ROOM_NOT_FOUND',
        'CHATHAB_ROOM_BLOCKED',
        'CHATHAB_MONITOR_FORBIDDEN',
      }.contains(code)) {
        _close(
          widget.watch || _moderator
              ? 'انتهت مشاهدة هذه الطاولة.'
              : chathabErrorText(error),
        );
        return;
      }
      if (++_failures == 3) _toast('الاتصال ضعيف. نحاول الاتصال من جديد…');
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
    final wasLastRound = _game['lastRound'] == true;
    setState(() {
      _state = next;
      _at = DateTime.now();
      if (sameRoom) {
        _absorb();
        _turnBell();
      } else {
        // Another table (again, or the next tournament round): start fresh.
        _seenSeq = dInt(_game['seq']);
        _seenMessage = _lastMessageId(next);
        _reveal = null;
        _confetti = false;
        _selected.clear();
        _pendingDrinks.clear();
        _seatLooks.clear();
        _lookSent = null;
        _host = _hostHint();
      }
      final hand = {for (final c in dList(_game['hand'])) '${c['id']}'};
      _selected.removeWhere((id) => !hand.contains(id));
    });
    _live.value = next;
    if (_game['lastRound'] == true && !wasLastRound) {
      unawaited(HapticFeedback.mediumImpact());
    }
    if (room['status'] == 'cancelled') {
      if (_eventId > 0) {
        _toast('انتهت الطاولة بانسحاب أو غياب. شوف النتيجة بالبطولة.');
        unawaited(_toEvent());
      } else {
        _close('انتهت هذه الطاولة.');
      }
    }
    _followEvent();
  }

  late final ChathabSounds _sounds = ref.read(chathabSoundsProvider);
  bool _wasMyTurn = false;
  int _cardTake = 0;

  /// Only once the table is really there (not for a page that just opened on
  /// old news), and never for someone in the stands.
  void _sound(ChathabSound sound, {Duration delay = Duration.zero}) {
    if (!mounted || !_foreground) return;
    _sounds.play(sound, delay: delay);
  }

  /// A bell when the turn comes to me.
  void _turnBell() {
    final mine =
        _playing && _game['phase'] == 'playing' && _game['turn'] == _mySeat;
    if (mine && !_wasMyTurn) _sound(ChathabSound.turn);
    _wasMyTurn = mine;
  }

  static int _lastMessageId(Map<String, dynamic> state) =>
      dList(state['messages'])
          .fold(0, (top, m) => dInt(m['id']) > top ? dInt(m['id']) : top);

  /// What happened since the last look: Mimo's face, the reveal, the sour
  /// glasses, the bubbles over the chairs.
  void _absorb() {
    final events = dList(_game['events'])
        .where((e) => dInt(e['seq']) > _seenSeq)
        .toList();
    _seenSeq = dInt(_game['seq']).clamp(_seenSeq, 1 << 30);
    Map<String, dynamic>? call, over, play, deal;
    final drinks = <Map<String, dynamic>>[];
    for (final e in events) {
      final seat = dInt(e['seat']);
      switch (e['type']) {
        case 'deal':
          deal = e;
          _sound(ChathabSound.deal);
        case 'play':
          play = e;
          _motion(seat, 'play');
          // One card laid per card played, a beat apart, each a different take.
          for (var i = 0; i < dInt(e['count']).clamp(1, 3); i++) {
            _sound(
              ChathabSound.cards[(_cardTake++) % ChathabSound.cards.length],
              delay: Duration(milliseconds: 140 * i),
            );
          }
        case 'call':
          call = e;
          _motion(seat, 'call');
          // The previous player laid their last card: the call is automatic.
          if (e['auto'] == true) {
            _say(seat, 'خلص ورقه… چذّاب! 🫵');
          }
          _sound(ChathabSound.call);
          // The played cards are turned over.
          _sound(
            ChathabSound.reveal,
            delay: const Duration(milliseconds: 700),
          );
        case 'game_over':
          over = e;
          _motion(dInt(e['winner']), 'win', hold: const Duration(seconds: 4));
          _sound(ChathabSound.win);
        case 'drink':
          drinks.add(e);
        case 'out':
          _motion(seat, 'leave', hold: const Duration(seconds: 3));
          if (e['left'] == true) _sound(ChathabSound.out);
          _say(
            seat,
            e['left'] == true ? 'طلع من الطاولة 👋' : 'شرب الحامض وطلع 😖',
          );
        case 'react':
          _motion(seat, 'react');
          _sound(ChathabSound.react);
          final emoji = chathabReactions['${e['reaction']}'];
          if (emoji != null) _say(seat, emoji);
      }
    }
    for (final m in dList(_state['messages'])) {
      final id = dInt(m['id']);
      if (id <= _seenMessage) continue;
      _seenMessage = id;
      if (_muted.value.contains(dInt(m['userId']))) continue;
      if (dInt(m['userId']) != _myUserId || _myUserId == null) {
        if (_sheet == null) _unread++;
      }
      if (m['seat'] is num) _say(dInt(m['seat']), '${m['body'] ?? ''}');
    }
    if (over != null) {
      final winner = dInt(over['winner']);
      final me = winner == _mySeat && _playing;
      _confetti = !MediaQuery.disableAnimationsOf(context);
      _later('confetti', const Duration(seconds: 3), () => _confetti = false);
      _feel(
        me ? MimoMood.dancing : MimoMood.happy,
        me ? 'فزت! عاشت إيدك 🏆' : 'مبروك لـ${_nameOf(winner)} 🏆',
        hold: true,
      );
      if (me) unawaited(HapticFeedback.mediumImpact());
    }
    // A glass of their own tray: sweet, or the sour one (out). After a call
    // it flies once the reveal has gone, since the panel covers the heads.
    for (final e in drinks) {
      final seat = dInt(e['seat']);
      final sour = e['sour'] == true;
      void pour() {
        _pendingDrinks.remove(seat);
        _motion(seat, 'drink', hold: const Duration(milliseconds: 2800));
        _drinks[seat] = (++_drinkTicks, sour);
        _sound(ChathabSound.sip);
        _later(
          'drink-$seat',
          const Duration(milliseconds: 4200),
          () => _drinks.remove(seat),
        );
        if (seat == _mySeat && _playing) {
          unawaited(HapticFeedback.heavyImpact());
        }
      }

      if (call == null) {
        pour();
      } else {
        _drinks.remove(seat);
        _pendingDrinks.add(seat);
        _later('drink-$seat', _revealFor, pour);
      }
    }
    if (call != null) {
      final lie = call['lie'] == true;
      _reveal = call;
      _later('reveal', _revealFor, () => _reveal = null);
      if (over == null) {
        final target = _nameOf(call['target']);
        _feel(MimoMood.shocked, '${_nameOf(call['seat'])} گال: چذّاب! 😮');
        _later('mood-after-call', const Duration(milliseconds: 1100), () {
          _mood = lie ? MimoMood.laughing : MimoMood.relieved;
          _host = lie ? 'انكشف $target! 😂' : '$target طلع صادق 😇';
        });
      }
    } else if (over == null && play != null) {
      _feel(
        MimoMood.thinking,
        '${_nameOf(play['seat'])} نزّل ${dInt(play['count'])} ويگول كلها ${chathabKindName(_game['symbol'])}',
      );
    } else if (over == null && deal != null) {
      _feel(
        MimoMood.happy,
        'جولة جديدة! ورقة الطاولة: ${chathabKindName(deal['symbol'] ?? _game['symbol'])}',
      );
    }
  }

  /// Mimo's face and words; back to calm after a while unless [hold].
  void _feel(MimoMood mood, String line, {bool hold = false}) {
    _mood = mood;
    _host = line;
    _timers.remove('mood-after-call')?.cancel();
    if (hold) return _timers.remove('calm')?.cancel();
    _later('calm', const Duration(milliseconds: 4200), () {
      _mood = MimoMood.idle;
      _host = _hostHint();
    });
  }

  void _say(int seat, String text) {
    if (text.trim().isEmpty) return;
    _bubbles[seat] = text.length > 40 ? '${text.substring(0, 40)}…' : text;
    _later(
      'bubble-$seat',
      const Duration(milliseconds: 3200),
      () => _bubbles.remove(seat),
    );
  }

  void _motion(
    int seat,
    String kind, {
    Duration hold = const Duration(seconds: 2),
  }) {
    // Unique per motion: a caller who then drinks gets two distinct gestures.
    _motions[seat] = (kind, ++_motionTicks);
    _later('motion-$seat', hold, () => _motions.remove(seat));
  }

  void _onRemoteMotion(int userId, Map<String, dynamic> data) {
    if (!mounted || data['kind'] != 'look') return;
    final yaw = (data['yaw'] as num?)?.toDouble();
    final pitch = (data['pitch'] as num?)?.toDouble();
    if (yaw == null || pitch == null || !yaw.isFinite || !pitch.isFinite) {
      return;
    }
    setState(() {
      _looks[userId] = {
        'yaw': yaw.clamp(-1.0, 1.0),
        'pitch': pitch.clamp(-1.0, 1.0),
      };
    });
    _later('look-$userId', const Duration(seconds: 3), () {
      _looks.remove(userId);
    });
  }

  /// How long the «چذّاب!» reveal stays before the glass flies.
  static const _revealFor = Duration(milliseconds: 2400);

  void _later(Object key, Duration after, VoidCallback run) {
    _timers.remove(key)?.cancel();
    _timers[key] = Timer(after, () {
      _timers.remove(key);
      if (mounted) setState(run);
    });
  }

  /// What Mimo says when nothing new happened.
  String _hostHint() {
    final game = _game;
    if (_lobby) return 'هلا بيكم! ننتظر اللاعبين ☕';
    switch (game['phase']) {
      case 'round_over':
        return 'استراحة چاي… الجولة الجاية هسة';
      case 'game_over':
        final winner = game['winner'];
        return winner == null ? 'خلصت اللعبة' : 'مبروك لـ${_nameOf(winner)} 🏆';
    }
    if (game['turn'] == _mySeat && _playing) {
      return game['mustCall'] == true
          ? 'ما عندك ورق، گول «چذّاب!»'
          : 'دورك! نزّل ورقة أو أكثر 😉';
    }
    return 'دور ${_nameOf(game['turn'])}…';
  }

  // ---- the tournament around this table

  /// After this table, the next one of the event opens by itself.
  void _followEvent() {
    if (!mounted || _leaving || _eventPoll != null || _eventId <= 0) return;
    if (!_over || widget.watch || _moderator) return;
    _eventPoll = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => unawaited(_checkEvent()),
    );
  }

  Future<void> _checkEvent() async {
    bool visible() =>
        mounted &&
        _foreground &&
        !_leaving &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (_eventChecking || !visible()) return;
    _eventChecking = true;
    try {
      final view = await _api.event(_eventId);
      if (!mounted) return;
      final event = dMap(view['event']);
      final me = dMap(event['me']);
      if (event['status'] != 'active' ||
          me['slot'] == null ||
          me['out'] == true) {
        _eventPoll?.cancel();
        return;
      }
      if (!visible()) return;
      final next = dInt(view['myRoomId']);
      if (next > 0 && next != _roomId) {
        final snapshot = await _api.snapshot(next);
        if (!visible() || !mounted) return;
        _leaving = true;
        _eventPoll?.cancel();
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ChathabTableScreen(
              initial: snapshot,
              fromEvent: widget.fromEvent,
              eventScreen: widget.eventScreen,
            ),
          ),
        );
        return;
      }
      final ms = dInt(dMap(view['myNext'])['startsInMs']);
      if (ms > 0 && !_nextNoted) {
        _nextNoted = true;
        _toast('تأهلت! طاولتك الجاية بعد ${(ms / 1000).ceil()} ثانية');
      }
    } catch (_) {
      // Asked again soon; the bracket is one tap away.
    } finally {
      _eventChecking = false;
    }
  }

  /// Back to the bracket, which is below this screen or takes its place.
  Future<void> _toEvent() async {
    final builder = widget.eventScreen;
    if (widget.fromEvent || builder == null || _eventId <= 0) return _exit();
    _stop();
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => builder(_eventId)),
    );
  }

  // ---- moves

  /// One move at a time; a refused one puts the table back as the server has it.
  Future<void> _move(Future<Map<String, dynamic>> Function() run) async {
    if (_acting || !_playing) return;
    setState(() => _acting = true);
    try {
      final next = await run();
      if (!mounted) return;
      _failures = 0;
      _acting = false;
      _apply(next);
    } catch (error) {
      Map<String, dynamic>? current;
      try {
        current = await _api.snapshot(_roomId);
      } catch (_) {
        // Still offline: the table stays as it last was.
      }
      if (!mounted) return;
      _acting = false;
      if (current != null) _apply(current);
      _toast(chathabErrorText(error));
    } finally {
      if (mounted) {
        setState(() => _acting = false);
        _again = false;
        _schedule();
      }
    }
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.remove(id)) return;
      if (_selected.length >= 3) {
        _toast('تگدر تنزّل ثلاث ورقات بالكثير');
        return;
      }
      _selected.add(id);
    });
    unawaited(HapticFeedback.selectionClick());
  }

  Future<void> _play() async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    await _move(() => _api.play(_roomId, ids));
  }

  Future<void> _react(String id) async {
    try {
      await _api.react(_roomId, id);
      if (!mounted) return;
      setState(() => _say(_mySeat ?? -1, chathabReactions[id] ?? ''));
      await _refresh();
    } catch (error) {
      if (mounted) _toast(chathabErrorText(error));
    }
  }

  Future<void> _playAgain() async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final next = await _api.again(_roomId);
      if (!mounted) return;
      _acting = false;
      _apply(next);
    } catch (error) {
      if (mounted) _toast(chathabErrorText(error));
    } finally {
      if (mounted) {
        setState(() => _acting = false);
        _schedule();
      }
    }
  }

  // ---- chat

  Future<String?> _send({String? text, String? phrase}) async {
    try {
      final answer = await _api.chat(_roomId, text: text, phrase: phrase);
      if (!mounted) return null;
      unawaited(_refresh());
      if (answer['muted'] == true) {
        return 'الدردشة موقوفة عنك مؤقتًا بسبب كلام غير لائق.';
      }
      if (answer['flagged'] == true) return 'انخفى كلام غير لائق من رسالتك 🙈';
      return null;
    } catch (error) {
      return chathabErrorText(error);
    }
  }

  Future<String?> _report({
    int? messageId,
    int? userId,
    required String reason,
  }) async {
    try {
      await _api.report(
        _roomId,
        messageId: messageId,
        userId: userId,
        reason: reason,
      );
      return null;
    } catch (error) {
      return chathabErrorText(error);
    }
  }

  Future<void> _openChat() async {
    if (_sheet != null) return;
    setState(() => _unread = 0);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) {
        _sheet = ModalRoute.of(sheet);
        return ChathabChatSheet(
          state: _live,
          muted: _muted,
          watching: !_playing,
          myUserId: _myUserId,
          onSend: _send,
          onReport: _report,
        );
      },
    );
    _sheet = null;
    if (mounted) setState(() => _unread = 0);
  }

  /// A long press on a chair: hide that player's words here, or report them.
  Future<void> _seatOptions(Map<String, dynamic> seat) async {
    final userId = dInt(seat['userId']);
    if (userId <= 0 || userId == _myUserId || _moderator) return;
    final name = '${seat['name'] ?? ''}'.trim();
    final hidden = _muted.value.contains(userId);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                hidden ? Icons.volume_up_outlined : Icons.volume_off_outlined,
              ),
              title: Text(
                hidden ? 'رجّع رسائل $name' : 'اخفي رسائل $name عندي',
              ),
              onTap: () => Navigator.pop(sheet, 'mute'),
            ),
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: Text('بلّغ عن $name'),
              onTap: () => Navigator.pop(sheet, 'report'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'mute') {
      _muted.value = hidden
          ? ({..._muted.value}..remove(userId))
          : {..._muted.value, userId};
      return setState(() => _bubbles.remove(dInt(seat['seat'])));
    }
    final reason = await chathabAskReason(context, name);
    if (!mounted || reason == null) return;
    final error = await _report(userId: userId, reason: reason);
    if (mounted) _toast(error ?? 'وصل بلاغك للمشرفين. شكرًا 🌿');
  }

  // ---- leaving

  Future<void> _askLeave() async {
    if (_leaving) return;
    final running = _playing && !_over && !_lobby;
    if (!running) return _leave();
    final cup = _eventId > 0;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('تطلع من الطاولة؟'),
        content: Text(
          cup ? 'هاي طاولة بطولة: إذا طلعت، تطلع من البطولة وتخسر مكانك.' : 'اللعبة بعدها شغالة. إذا طلعت، لاعب آلي ياخذ مكانك وتنحسب عليك لعبة.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('chathab-stay'),
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('أبقى'),
          ),
          FilledButton(
            key: const ValueKey('chathab-leave-sure'),
            style: FilledButton.styleFrom(backgroundColor: chathabRed),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('أطلع'),
          ),
        ],
      ),
    );
    if (sure == true && mounted) await _leave();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    final tellServer = _playing && !_over;
    _stop();
    if (tellServer) {
      try {
        await _api.leave(_roomId);
      } catch (_) {
        // The seat plays by itself when its player stays away.
      }
    }
    if (!mounted) return;
    if (_eventId > 0) {
      _leaving = false;
      return _toEvent();
    }
    _exit();
  }

  void _stop() {
    _leaving = true;
    _poll?.cancel();
    _tick?.cancel();
    _eventPoll?.cancel();
  }

  /// Only this table and its own sheet, never a screen opened above them.
  void _exit() {
    _stop();
    final sheet = _sheet;
    if (sheet != null && sheet.isActive) sheet.navigator?.removeRoute(sheet);
    closeDominoScreen(context);
  }

  void _close(String text) {
    if (_leaving) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    _exit();
    messenger?.showSnackBar(SnackBar(content: Text(text)));
  }

  void _toast(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
      );
  }

  int _msLeft(Object? ms) =>
      (dInt(ms) - DateTime.now().difference(_at).inMilliseconds).clamp(
        0,
        1 << 30,
      );

  // ---- the page

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final game = _game;
    final reveal = _reveal;
    final settings = ref.watch(appSettingsControllerProvider);
    final use3d =
        _scene3dView != null &&
        _scene3dSupported &&
        settings.performanceMode.name != 'lite';
    // The live 3D page holds my real cards itself (v5); until it is up, and
    // in the 2.5D fallback, Flutter's own fan does.
    final pageHand = use3d && _scene3dReady && _showHand;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_askLeave());
      },
      child: Scaffold(
        backgroundColor: chathabCoffee,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (_, box) => Column(
              children: [
                _topBar(),
                if (_state['monitored'] == true)
                  const ChathabBanner(
                    key: ValueKey('chathab-monitored'),
                    icon: Icons.shield_outlined,
                    text: 'هاي الطاولة يراقبها المشرفون (الدردشة والصوت)',
                    color: AppColors.brandNavy,
                  ),
                if (game['lastRound'] == true && !_over)
                  const ChathabBanner(
                    key: ValueKey('chathab-last-round'),
                    icon: Icons.hourglass_bottom_rounded,
                    text: 'خلص الوقت: هاي آخر جولة، واللي شرب أقل يفوز',
                    color: chathabRed,
                  ),
                if (_moderator)
                  const ChathabBanner(
                    key: ValueKey('chathab-moderating'),
                    icon: Icons.admin_panel_settings_outlined,
                    text: 'وضع المشرف: تشوف الطاولة بس، ما ترسل ولا يبين اسمك',
                    color: AppColors.brandNavy,
                  )
                else if (!_playing)
                  const ChathabBanner(
                    key: ValueKey('chathab-watching'),
                    icon: Icons.visibility_outlined,
                    text:
                        'أنت تتفرج 👀 ما تشوف ورق أحد، وتگدر ترسل عبارات جاهزة',
                    color: AppColors.brandBlue,
                  ),
                if (_voice)
                  ChathabVoiceBar(
                    key: ValueKey('voice-$_roomId'),
                    roomId: _roomId,
                    onSpeakers: (ids) {
                      if (mounted) setState(() => _speakers = ids);
                    },
                    onMotion: _onRemoteMotion,
                    onMotionSender: (sender) => _motionSender = sender,
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, area) {
                      final fan = _showHand && !pageHand
                          ? _fanFor(area.biggest, dList(game['hand']).length)
                          : null;
                      final bottomInset = fan?.height ?? 0;
                      // The HUD grows a little on tablets, shrinks on a short scene.
                      final hs = math
                          .min(area.maxWidth / 360, area.maxHeight / 330)
                          .clamp(0.85, 1.45);
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: _scene(
                                use3d: use3d,
                                pageHand: pageHand,
                                topInset: _hudHeight * hs,
                                bottomInset: bottomInset,
                              ),
                            ),
                          ),
                          // The viewer's own hands, holding the real cards.
                          if (fan != null)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: fan.height,
                              child: _hand(fan, area.maxWidth),
                            ),
                          Positioned(
                            top: 4,
                            left: 6,
                            width: (area.maxWidth - 12) / hs,
                            child: Transform.scale(
                              scale: hs,
                              alignment: Alignment.topLeft,
                              child: _hud(),
                            ),
                          ),
                          // What the bottom seat just said or threw in.
                          if (_bubbles[_baseSeat] case final said?)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: bottomInset + 4,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 220,
                                  ),
                                  child: ChathabBubble(
                                    text: said,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          if (reveal != null)
                            Align(
                              // In 3D the cards flip on the table itself: the
                              // words go low, over my own (lowered) fan.
                              alignment: pageHand
                                  ? const Alignment(0, 0.92)
                                  : const Alignment(0, -0.2),
                              child: ChathabReveal(
                                key: ValueKey('reveal-${reveal['seq']}'),
                                cards: [
                                  for (final c
                                      in reveal['cards'] is List
                                          ? reveal['cards'] as List
                                          : const [])
                                    '$c',
                                ],
                                // The card the call was judged against, not the
                                // next round's (an old event falls back).
                                symbol:
                                    '${reveal['symbol'] ?? game['symbol'] ?? ''}',
                                lie: reveal['lie'] == true,
                                callerName: _nameOf(reveal['seat']),
                                liarName: _nameOf(reveal['target']),
                                drinkerName: _nameOf(reveal['drinker']),
                              ),
                            ),
                          if (_confetti && !still)
                            const Positioned.fill(child: ChathabConfetti()),
                        ],
                      );
                    },
                  ),
                ),
                // The bottom never pushes the scene off: it scrolls instead.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * 0.6),
                  child: SingleChildScrollView(child: _bottom()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final watchers = dInt(_state['watchers']);
    final round = dInt(_game['round']);
    final symbol = '${_game['symbol'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('chathab-leave'),
            tooltip: 'رجوع',
            color: chathabCream,
            onPressed: () => unawaited(_askLeave()),
            icon: const BackButtonIcon(),
          ),
          // The game's logo, in words: gold on coffee, like logo.webp.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'چاي وچذب',
                    style: TextStyle(
                      color: dominoGold,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                      shadows: [
                        Shadow(
                          color: Color(0xFF6B3A12),
                          offset: Offset(0, 2),
                          blurRadius: 2,
                        ),
                      ],
                    ),
                  ),
                  if (round > 0 && !_lobby)
                    Text(
                      'الجولة $round',
                      style: const TextStyle(color: chathabCream, fontSize: 11),
                    ),
                ],
              ),
            ),
          ),
          if (chathabKindNames.containsKey(symbol) && !_lobby)
            Semantics(
              label: 'ورقة الطاولة ${chathabKindName(symbol)}',
              child: Container(
                key: const ValueKey('chathab-symbol'),
                padding: const EdgeInsetsDirectional.fromSTEB(3, 3, 8, 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF14213D),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: dominoGold),
                ),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChathabCard(kind: symbol, width: 24),
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 52),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            chathabKindName(symbol),
                            style: const TextStyle(
                              color: chathabCream,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (watchers > 0)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: Semantics(
                label: '$watchers يتفرجون',
                child: Container(
                  key: const ValueKey('chathab-watchers'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: chathabRoast,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '👀 $watchers',
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(color: chathabCream, fontSize: 12),
                  ),
                ),
              ),
            ),
          // Sound effects on or off; remembered on this device.
          ValueListenableBuilder<bool>(
            valueListenable: _sounds.on,
            builder: (_, on, _) => IconButton(
              key: const ValueKey('chathab-sound'),
              tooltip: on ? 'كتم الأصوات' : 'تشغيل الأصوات',
              color: chathabCream,
              onPressed: () => unawaited(_sounds.toggle()),
              icon: Icon(
                on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              ),
            ),
          ),
          // The monitor itself shows a moderator the whole chat.
          if (!_moderator)
            IconButton(
              key: const ValueKey('chathab-chat'),
              tooltip: 'الدردشة',
              color: chathabCream,
              onPressed: () => unawaited(_openChat()),
              icon: Badge(
                isLabelVisible: _unread > 0,
                label: Text('${_unread.clamp(0, 99)}'),
                child: const Icon(Icons.chat_bubble_outline_rounded),
              ),
            ),
        ],
      ),
    );
  }

  // ---- the scene

  List<int> _perSeat(Object? list) => [
    for (final v in list is List ? list : const []) dInt(v),
  ];

  /// The seat at the bottom: mine, or seat 0 for watchers and moderators.
  int? get _baseSeat {
    if (_playing) return _mySeat;
    final seats = [for (final s in _seats) dInt(s['seat'])]..sort();
    return seats.firstOrNull;
  }

  /// The other seats in turn order after the bottom one, with their chairs.
  List<(Map<String, dynamic>, ChathabSpot)> _opponents() {
    final seats = [..._seats]
      ..sort((a, b) => dInt(a['seat']).compareTo(dInt(b['seat'])));
    final base = seats.indexWhere((s) => dInt(s['seat']) == _baseSeat);
    final others = base < 0
        ? seats
        : [
            for (var i = 1; i < seats.length; i++)
              seats[(base + i) % seats.length],
          ];
    final spots = chathabSpotsFor(others.length);
    return [for (var i = 0; i < spots.length; i++) (others[i], spots[i])];
  }

  int _drunkOf(Map<String, dynamic> s) {
    final seat = dInt(s['seat']);
    final drunk = _perSeat(_game['drunk']);
    return seat < drunk.length ? drunk[seat] : dInt(s['drunk']);
  }

  bool _outOf(Map<String, dynamic> s) => s['out'] == true || s['gone'] == true;

  /// Out without a drink (a walk-out or a no-show): no sour glass to show.
  bool _walkedOut(Map<String, dynamic> s) =>
      s['left'] == true || (s['gone'] == true && s['out'] != true);

  bool _turnOf(int seat) =>
      _game['phase'] == 'playing' &&
      _game['turn'] != null &&
      dInt(_game['turn']) == seat;

  bool _wonBy(int seat) {
    final winner = _game['winner'] ?? _room['winnerSeat'];
    return winner != null &&
        dInt(winner) == seat &&
        (_game['phase'] == 'game_over' || _over);
  }

  Widget _plate(
    Map<String, dynamic> s, {
    double unit = 1,
    bool showCards = false,
  }) {
    final seat = dInt(s['seat']);
    final counts = _perSeat(_game['counts']);
    final turn = _turnOf(seat);
    final mine = seat == _mySeat && _playing;
    final name = '${s['name'] ?? ''}'.trim();
    return ChathabSeatPlate(
      seat: s,
      name: mine ? 'أنت' : (name.isEmpty ? 'لاعب' : name),
      drunk: _drunkOf(s),
      cards: showCards ? (seat < counts.length ? counts[seat] : 0) : null,
      turn: turn,
      turnLeft: turn && _state['turnEndsInMs'] != null
          ? Duration(milliseconds: _msLeft(_state['turnEndsInMs']))
          : null,
      turnTotal: dInt(_state['turnSeconds']).clamp(1, 120),
      turnKey: '${_room['stateVersion']}',
      out: _outOf(s),
      walkedOut: _walkedOut(s),
      winner: _wonBy(seat),
      speaking: _speakers.contains(dInt(s['userId'])),
      away: s['away'] == true,
      unit: unit,
      onLongPress: () => unawaited(_seatOptions(s)),
    );
  }

  /// What the 3D page needs of one seat (docs/chathab_spec.md v5 contract).
  Map<String, dynamic> _seatState(
    Map<String, dynamic> s, {
    required String spot,
    required String? kind,
    required int cards,
  }) {
    final seat = dInt(s['seat']);
    final drunk = _drunkOf(s);
    return {
      'seat': seat,
      'spot': spot,
      'speaking': _speakers.contains(dInt(s['userId'])),
      'turn': _turnOf(seat),
      'out': _outOf(s),
      'kind': kind,
      'cards': _outOf(s) ? 0 : cards,
      'skin': seat.isEven ? 'medium' : 'dark',
      'appearance': dMap(s['look']),
      'look': _seatLooks[seat] ?? _snapshotLook(s) ?? _looks[dInt(s['userId'])],
      // The glass waiting for the reveal stays full until it is lifted.
      'drunk': _pendingDrinks.contains(seat) ? math.max(0, drunk - 1) : drunk,
      if (_drinks[seat] case (_, final sour)) 'sour': sour,
      if (_motions[seat] case final motion?) ...{
        'action': motion.$1,
        'actionTick': motion.$2,
      },
    };
  }

  /// The call being shown, as the page flips it: kinds, verdict, who.
  Map<String, dynamic>? get _revealState {
    final reveal = _reveal;
    if (reveal == null) return null;
    return {
      'seq': reveal['seq'],
      'cards': [
        for (final c in reveal['cards'] is List ? reveal['cards'] as List : [])
          '$c',
      ],
      'lie': reveal['lie'] == true,
      'target': reveal['target'],
      'caller': reveal['seat'],
    };
  }

  Widget _scene({
    required bool use3d,
    required bool pageHand,
    double topInset = 0,
    double bottomInset = 0,
  }) {
    final counts = _perSeat(_game['counts']);
    final opponents = _opponents();
    final spotOf = {for (final (s, spot) in opponents) dInt(s['seat']): spot};
    final kinds = chathabSeatKinds({
      for (final (s, spot) in opponents) spot: dMap(s['look']),
    });
    int cardsOf(Map<String, dynamic> s) {
      final seat = dInt(s['seat']);
      return seat < counts.length ? counts[seat] : 0;
    }

    Offset? at(int seat) => seat == _baseSeat
        ? chathabBottomPoint
        : (spotOf[seat] == null ? null : chathabSpotHead(spotOf[seat]!));
    final turn = _game['phase'] == 'playing' && _game['turn'] != null
        ? at(dInt(_game['turn']))
        : null;
    final settings = ref.watch(appSettingsControllerProvider);
    if (use3d) {
      final base = _seatAt(_baseSeat);
      // Watchers sit behind the bottom chair and see its player too.
      final watching = !_playing && base.isNotEmpty;
      final hand = dList(_game['hand']);
      final viewer = _playing ? _baseSeat : null;
      final viewerSeat = viewer == null ? const <String, dynamic>{} : base;
      final sceneState = <String, dynamic>{
        'seats': [
          for (final (s, spot) in opponents)
            _seatState(
              s,
              spot: spot.name,
              kind: kinds[spot],
              cards: cardsOf(s),
            ),
          if (watching)
            _seatState(
              base,
              spot: 'south',
              kind: chathabPreferredKind(dMap(base['look'])),
              cards: cardsOf(base),
            ),
        ],
        'mySeat': _baseSeat,
        'watch': watching,
        'turn': _game['turn'],
        'actionTick': dInt(_game['seq']),
        'viewerAction': viewer == null ? null : _motions[viewer]?.$1,
        'viewerActionTick': viewer == null ? 0 : _motions[viewer]?.$2 ?? 0,
        'viewerCards': hand.length,
        if (viewerSeat.isNotEmpty) ...{
          'viewerDrunk': _pendingDrinks.contains(viewer)
              ? math.max(0, _drunkOf(viewerSeat) - 1)
              : _drunkOf(viewerSeat),
          'viewerSour': _drinks[viewer]?.$2 == true,
          'viewerLook': dMap(viewerSeat['look']),
        },
        // v5: the page holds my real cards and lets me pick them; the 2.5D
        // fallback (and the moment before the page is up) keeps Flutter's fan.
        'viewerHand': pageHand ? 'page' : (_showHand ? 'flutter' : 'none'),
        if (pageHand) ...{
          'hand': [
            for (final c in hand) {'id': '${c['id']}', 'kind': '${c['kind']}'},
          ],
          'selected': [
            for (final c in hand)
              if (_selected.contains('${c['id']}')) '${c['id']}',
          ],
        },
        'pile': dInt(_game['pile']),
        'reveal': _revealState,
        'reducedMotion':
            MediaQuery.disableAnimationsOf(context) ||
            !settings.effectiveAnimationsEnabled,
        // Page DPR/fps tiers: full 1.5 / 30, balanced 1.25 / 30, low 1 / 20.
        'quality': settings.performanceMode.name == 'full'
            ? 'full'
            : 'balanced',
        // A seated player of a running table shares their head turn.
        'sendLook': _lookActive,
      };
      final signature = sceneState.toString();
      if (_scene3dReady && signature != _lastScene3dState) {
        _lastScene3dState = signature;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scene3d.send({'type': 'state', 'state': sceneState});
        });
      }
    }
    return ChathabScene(
      focus: turn,
      pile: dInt(_game['pile']),
      showPile: !_lobby,
      animatedBackground: use3d ? _scene3dView : null,
      anchors: use3d && _scene3dReady && _anchorSeats.isNotEmpty
          ? ChathabAnchors(
              seats: {
                for (final (s, spot) in opponents)
                  spot: ?_anchorSeats[dInt(s['seat'])],
              },
              pile: _anchorPile,
            )
          : null,
      topInset: topInset,
      bottomInset: bottomInset,
      seats: [
        for (final (s, spot) in opponents)
          ChathabSceneSeat(
            key: ValueKey('chathab-seat-${dInt(s['seat'])}'),
            spot: spot,
            plate: _plate(s),
            badge: ChathabCountBadge(
              cards: cardsOf(s),
              winner: _wonBy(dInt(s['seat'])),
            ),
            bubble: _bubbles[dInt(s['seat'])],
            dim: _outOf(s) ? 0.55 : 0,
          ),
      ],
      drinks: [
        for (final MapEntry(key: seat, value: (tick, sour)) in _drinks.entries)
          if (at(seat) case final to?)
            ChathabSceneDrink(
              tick: tick,
              to: seat == _baseSeat ? to : to.translate(0, -40),
              sour: sour,
              spot: spotOf[seat],
            ),
      ],
    );
  }

  // ---- the HUD over the scene (docs/chathab_spec.md v4)

  /// Room kept free at the top of the scene for the HUD.
  static const _hudHeight = 58.0;

  /// Top-left what just happened, top-centre whose turn with its ring,
  /// top-right my tray and my odds. Laid out left to right on purpose.
  Widget _hud() {
    final turnSeat = _game['phase'] == 'playing' && _game['turn'] != null
        ? dInt(_game['turn'])
        : null;
    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 9,
          child: Align(alignment: Alignment.topLeft, child: _hostLine()),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 6,
          child: turnSeat == null
              ? const SizedBox.shrink()
              : _turnBadge(turnSeat),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 8,
          child: Align(
            alignment: Alignment.topRight,
            child: _playing ? _myTray() : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }

  /// Mimo's one line about the table: the last thing that happened.
  Widget _hostLine() => Container(
    key: const ValueKey('chathab-host'),
    padding: const EdgeInsetsDirectional.fromSTEB(3, 2, 8, 2),
    decoration: BoxDecoration(
      color: chathabCream.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4)],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Still: no breathing loop while the table is idle.
        SizedBox(
          width: 22,
          height: 24,
          child: MimoCharacter(
            mood: _mood,
            animate: false,
            semanticLabel: 'ميمو، مضيّف الطاولة',
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            _host ?? _hostHint(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: chathabRoast,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _turnBadge(int seat) {
    final mine = seat == _mySeat && _playing;
    final left = _state['turnEndsInMs'] == null
        ? null
        : Duration(milliseconds: _msLeft(_state['turnEndsInMs']));
    final label = mine ? 'الدور عليك' : 'دور ${_nameOf(seat)}';
    return Semantics(
      label: label,
      child: Column(
        key: const ValueKey('chathab-turn'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (left != null)
            ChathabTurnRing(
              key: ValueKey('ring-${_room['stateVersion']}'),
              left: left,
              total: dInt(_state['turnSeconds']).clamp(1, 120),
              size: 26,
              mine: mine,
            ),
          const SizedBox(height: 2),
          ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xCC14213D),
                borderRadius: BorderRadius.circular(10),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: mine ? dominoGold : chathabCream,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// «دورك» (lit on my turn), my own tray of six and my odds while alive.
  Widget _myTray() {
    final s = _seatAt(_mySeat);
    if (s.isEmpty) return const SizedBox.shrink();
    final drunk = _drunkOf(s);
    final out = _outOf(s);
    final mine = _turnOf(dInt(s['seat']));
    const small = TextStyle(color: chathabCream, fontSize: 10, height: 1.15);
    return Container(
      key: const ValueKey('chathab-my-tray'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xD914213D),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: mine ? dominoGold : const Color(0x66E9C27A),
          width: mine ? 2 : 1,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topRight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              mine ? 'دورك' : 'صينيتك',
              style: TextStyle(
                color: mine ? dominoGold : chathabCream,
                fontSize: 12,
                fontWeight: FontWeight.w900,
                height: 1.1,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChathabGlassTray(
                  drunk: drunk,
                  out: out,
                  left: _walkedOut(s),
                  size: 11,
                ),
                const SizedBox(width: 4),
                Text(
                  '$drunk/${ChathabGlassTray.glasses}',
                  textScaler: TextScaler.noScaling,
                  style: small,
                ),
              ],
            ),
            if (!out)
              Text(
                'احتمال السلامة ${chathabSafetyOdds(drunk)}%',
                key: const ValueKey('chathab-odds'),
                style: small,
              ),
          ],
        ),
      ),
    );
  }

  // ---- under the scene

  /// The hand and the moves, the lobby, or the end.
  Widget _bottom() {
    final phase = _game['phase'];
    final children = <Widget>[];
    if (_over || phase == 'game_over') {
      children.add(_endActions());
    } else if (_lobby) {
      if (_playing) children.add(_lobbyActions());
      if (!_playing && !_moderator) children.add(_phrasesButton());
    } else {
      children.add(_baseRow());
      if (_playing) {
        children
          ..add(_moves())
          ..add(_reactions());
      } else if (!_moderator) {
        children.add(_phrasesButton());
      }
    }
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A1B10), chathabRoast],
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: Color(0x66E9C27A))),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _wide(Widget child) =>
      SizedBox(width: double.infinity, height: 48, child: child);

  Widget _phrasesButton() => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: _wide(
      OutlinedButton.icon(
        key: const ValueKey('chathab-phrases'),
        style: OutlinedButton.styleFrom(foregroundColor: chathabCream),
        onPressed: () => unawaited(_openChat()),
        icon: const Icon(Icons.campaign_outlined),
        label: const FittedBox(child: Text('شجّع بعبارة جاهزة')),
      ),
    ),
  );

  /// The bottom seat's own plate and what to do now.
  Widget _baseRow() {
    final s = _seatAt(_baseSeat);
    return Row(
      children: [
        if (s.isNotEmpty)
          Flexible(
            flex: 5,
            child: KeyedSubtree(
              key: ValueKey('chathab-seat-${dInt(s['seat'])}'),
              child: _plate(s, unit: 0.55, showCards: !_playing),
            ),
          ),
        if (_playing) ...[
          const SizedBox(width: 8),
          Expanded(flex: 6, child: _hint()),
        ],
      ],
    );
  }

  Widget _hint() {
    final game = _game;
    final mine = game['phase'] == 'playing' && game['turn'] == _mySeat;
    final mustCall = game['mustCall'] == true;
    final kind = chathabKindName(game['symbol']);
    final last = dMap(game['lastPlay']);
    final text = !mine
        ? game['phase'] == 'round_over'
              ? _state['nextDealInMs'] == null
                    ? 'استراحة چاي قصيرة بين الجولات ☕'
                    : 'استراحة چاي ☕ التوزيع بعد ${(_msLeft(_state['nextDealInMs']) / 1000).ceil()} ثانية'
              : 'انتظر دور ${_nameOf(game['turn'])}…'
        : mustCall
        ? 'ما عندك ورق: لازم تكشف اللي قبلك'
        : _selected.isEmpty
        ? 'اختار من ورقة إلى ثلاث، وگول إنها $kind'
        : 'راح تگول: ${_selected.length} $kind${last.isEmpty ? '' : ' (أو اكشف ${_nameOf(last['seat'])})'}';
    return Text(
      text,
      key: const ValueKey('chathab-hint'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: chathabCream, fontSize: 12, height: 1.25),
    );
  }

  /// My hand is held over the bottom of the scene while a game runs.
  bool get _showHand =>
      _playing && !_lobby && !_over && _game['phase'] != 'game_over';

  /// How big the held fan is in [area]: big cards, never more than about a
  /// sixth of the scene's height each, the wrists sized to hold them.
  ({double card, double step, double wrists, double lift, double height})
  _fanFor(Size area, int n) {
    final count = n.clamp(1, 8);
    final card = math
        .min((area.width - 24) / (1 + (count - 1) * 0.62), area.height * 0.15)
        .clamp(40.0, 92.0);
    final wrists = math.min(area.width, card * 3.7);
    // The palms are ~110 px of the 512 cell above the strip's foot.
    final lift = wrists * 0.2;
    final height = math.max(
      lift + card * 1.42 + card * 0.3 + 6,
      ChathabWrists.heightFor(wrists),
    );
    return (
      card: card,
      step: card * 0.62,
      wrists: wrists,
      lift: lift,
      height: height,
    );
  }

  /// My hand as a fan of real cards held in both hands; picked ones rise.
  Widget _hand(
    ({double card, double step, double wrists, double lift, double height}) fan,
    double width,
  ) {
    final hand = dList(_game['hand']);
    final mine = _game['phase'] == 'playing' && _game['turn'] == _mySeat;
    final still = MediaQuery.disableAnimationsOf(context);
    final can = mine && !_acting && _game['mustCall'] != true;
    final n = hand.length;
    final w = fan.card;
    final mid = (n - 1) / 2;
    final start = (width - (w + fan.step * (n - 1))) / 2;
    return RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The sleeves and wrists, behind the cards.
          Positioned(
            left: (width - fan.wrists) / 2,
            bottom: 0,
            child: IgnorePointer(child: ChathabWrists(width: fan.wrists)),
          ),
          if (hand.isEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: fan.lift,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xCC1B120C),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'ما عندك ورق بإيدك',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ),
            ),
          for (final (i, card) in hand.indexed)
            () {
              final id = '${card['id']}';
              final picked = _selected.contains(id);
              final off = i - mid;
              return Positioned(
                left: start + fan.step * i,
                // Outer cards sit a little lower, like a held fan.
                bottom: fan.lift - off * off * w * 0.035,
                child: Semantics(
                  button: true,
                  enabled: can,
                  selected: picked,
                  hint: can
                      ? (picked
                            ? 'دوس حتى تشيل الاختيار'
                            : 'دوس حتى تختارها، من ١ لـ ٣ ورقات')
                      : 'مو دورك',
                  child: GestureDetector(
                    key: ValueKey('chathab-card-$id'),
                    onTap: can ? () => _toggle(id) : null,
                    child: TweenAnimationBuilder<double>(
                      // Dealt one after another, sliding up from the table.
                      key: ValueKey('deal-${_game['round']}-$id'),
                      tween: Tween(begin: still ? 1 : 0, end: 1),
                      duration: still
                          ? Duration.zero
                          : Duration(milliseconds: 260 + 90 * i),
                      curve: Curves.easeOutBack,
                      builder: (_, t, child) => Transform.translate(
                        offset: Offset(0, (1 - t) * 50),
                        child: Opacity(
                          opacity: t.clamp(0.0, 1.0),
                          child: child,
                        ),
                      ),
                      child: AnimatedContainer(
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        transformAlignment: Alignment.bottomCenter,
                        transform: Matrix4.translationValues(
                          0,
                          picked ? -w * 0.3 : 0,
                          0,
                        )..rotateZ(off * 0.09),
                        child: Opacity(
                          opacity: mine ? 1 : 0.85,
                          child: ChathabCard(
                            kind: '${card['kind']}',
                            width: w,
                            selected: picked,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }

  Widget _moves() {
    final game = _game;
    final mine = game['phase'] == 'playing' && game['turn'] == _mySeat;
    final canCall = game['canCall'] == true && !_acting;
    final mustCall = game['mustCall'] == true;
    final canPlay =
        mine &&
        !mustCall &&
        !_acting &&
        _selected.isNotEmpty &&
        _selected.length <= 3;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          if (!mustCall)
            Expanded(
              child: ChathabPillButton(
                key: const ValueKey('chathab-play'),
                label: _selected.isEmpty
                    ? 'العب'
                    : 'العب (${_selected.length})',
                onPressed: canPlay ? () => unawaited(_play()) : null,
              ),
            ),
          if (canCall) ...[
            if (!mustCall) const SizedBox(width: 10),
            Expanded(
              child: ChathabPillButton(
                key: const ValueKey('chathab-call'),
                label: 'چذّاب!',
                navy: true,
                onPressed: () => unawaited(_move(() => _api.call(_roomId))),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _reactions() => SizedBox(
    height: 42,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final MapEntry(key: id, value: emoji) in chathabReactions.entries)
          IconButton(
            key: ValueKey('chathab-react-$id'),
            tooltip: 'تفاعل',
            onPressed: () => unawaited(_react(id)),
            icon: Text(
              emoji,
              textScaler: TextScaler.noScaling,
              style: const TextStyle(fontSize: 22),
            ),
          ),
      ],
    ),
  );

  Widget _countdown(Object? ms, String label) {
    if (ms == null) return const SizedBox.shrink();
    final s = (_msLeft(ms) / 1000).ceil();
    return Text(
      '$label $s ثانية',
      style: const TextStyle(color: chathabCream, fontSize: 12),
    );
  }

  Widget _lobbyActions() {
    final code = '${_room['inviteCode'] ?? ''}';
    final host = dInt(_room['hostUserId']) == _myUserId && _myUserId != null;
    final seated = _seats.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _countdown(_state['startsInMs'], 'نبدي بعد'),
        if (code.isNotEmpty)
          ListTile(
            dense: true,
            textColor: chathabCream,
            iconColor: chathabCream,
            leading: const Icon(Icons.key_rounded),
            title: Text(
              'رمز الطاولة: $code',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: const Text('دزّه لأهلك وأصدقائك حتى يگعدون وياك'),
            trailing: IconButton(
              tooltip: 'نسخ الرمز',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (mounted) _toast('تم نسخ رمز الطاولة');
              },
              icon: const Icon(Icons.copy_rounded),
            ),
          ),
        if (host && _room['visibility'] == 'private')
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('chathab-start'),
                  onPressed: seated >= 2 && !_acting
                      ? () => unawaited(_move(() => _api.start(_roomId)))
                      : null,
                  child: const FittedBox(child: Text('ابدي')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('chathab-start-fill'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: chathabCream,
                  ),
                  onPressed: _acting
                      ? null
                      : () => unawaited(
                          _move(() => _api.start(_roomId, fill: true)),
                        ),
                  child: const FittedBox(
                    child: Text('أكمل بلاعبين آليين وابدأ'),
                  ),
                ),
              ),
            ],
          )
        else
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'ننتظر الباقين يگعدون… ☕',
              style: TextStyle(color: chathabCream),
            ),
          ),
      ],
    );
  }

  /// The winner, the reward, and the way on.
  Widget _endActions() {
    final reward = dMap(_state['reward']);
    final gained = dInt(reward['gained']);
    final winner = _game['winner'] ?? _room['winnerSeat'];
    final me = winner != null && dInt(winner) == _mySeat && _playing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (winner != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              me ? '🏆 فزت! آخر واحد بالطاولة' : '🏆 ${_nameOf(winner)} فاز',
              key: const ValueKey('chathab-winner'),
              style: const TextStyle(
                color: dominoGold,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        if (gained > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              reward['leveledUp'] == true
                  ? '+$gained خبرة · طلعت للمستوى ${dInt(reward['level'])} 🎉'
                  : '+$gained خبرة',
              key: const ValueKey('chathab-reward'),
              style: const TextStyle(
                color: dominoGold,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(height: 4),
        if (_eventId > 0)
          _wide(
            FilledButton.icon(
              key: const ValueKey('chathab-to-event'),
              onPressed: () => unawaited(_toEvent()),
              icon: const Icon(Icons.account_tree_outlined),
              label: const FittedBox(child: Text('رجوع للبطولة')),
            ),
          )
        else if (_playing)
          Row(
            children: [
              Expanded(
                child: ChathabPillButton(
                  key: const ValueKey('chathab-again'),
                  label: 'نلعب مرة ثانية',
                  height: 48,
                  onPressed: _acting ? null : () => unawaited(_playAgain()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: chathabCream,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () => unawaited(_leave()),
                  child: const FittedBox(child: Text('رجوع')),
                ),
              ),
            ],
          )
        else
          _wide(
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: chathabCream),
              onPressed: () => unawaited(_leave()),
              child: const Text('رجوع'),
            ),
          ),
      ],
    );
  }
}

extension on int {
  int? get nonZero => this == 0 ? null : this;
}
