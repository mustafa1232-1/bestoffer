import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/domino_api.dart';
import '../../data/game_error.dart';
import 'domino_common.dart';
import 'domino_room_screen.dart';
import 'domino_scene_view.dart';

/// The knockout cup. Without [cupId] it joins the open one.
class DominoCupScreen extends ConsumerStatefulWidget {
  const DominoCupScreen({
    this.cupId,
    this.profile,
    this.sceneBuilder = buildDominoScene,
    super.key,
  });

  final int? cupId;
  final Map<String, dynamic>? profile;
  final DominoSceneBuilder sceneBuilder;

  @override
  ConsumerState<DominoCupScreen> createState() => _DominoCupScreenState();
}

class _DominoCupScreenState extends ConsumerState<DominoCupScreen>
    with WidgetsBindingObserver {
  static const _done = {'completed', 'cancelled', 'finished'};

  Map<String, dynamic>? _view;
  String? _error;
  Timer? _poll;
  Timer? _clock;
  DateTime? _startsAt;
  bool _loading = false;
  bool _busy = false;
  bool _foreground = true;

  /// The table that was already opened by itself; afterwards only by a tap.
  int _opened = 0;

  DominoApi get _api => ref.read(dominoApiProvider);
  Map<String, dynamic> get _cup => dMap(_view?['cup']);
  int get _cupId => dInt(_cup['id']);
  int get _myRoom => dInt(_view?['myRoomId']);
  bool get _visible =>
      mounted && _foreground && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_startsAt != null && _visible) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    final returned = visible && !_foreground;
    _foreground = visible;
    if (returned) unawaited(_load());
  }

  void _schedule() {
    _poll?.cancel();
    if (!mounted || _done.contains('${_cup['status']}')) return;
    if (_view == null) return; // The error offers a retry.
    _poll = Timer(const Duration(milliseconds: 2500), () => unawaited(_load()));
  }

  Future<void> _load() async {
    if (_loading || !mounted) return;
    if (_view != null && !_visible) return _schedule();
    _loading = true;
    try {
      final id = _cupId > 0 ? _cupId : widget.cupId ?? 0;
      final view = id > 0 ? await _api.cup(id) : await _api.joinCup();
      if (!mounted) return;
      final ms = dInt(dMap(view['cup'])['startsInMs']);
      setState(() {
        _view = view;
        _error = null;
        _startsAt = ms > 0
            ? DateTime.now().add(Duration(milliseconds: ms))
            : null;
      });
      if (_myRoom > 0 && _myRoom != _opened && _visible && !_busy) {
        unawaited(_enter(_myRoom));
      }
    } catch (error) {
      if (!mounted) return;
      if (_view == null) {
        setState(() => _error = dominoErrorText(error));
      } else if (gameErrorCode(error) == 'DOMINO_CUP_NOT_FOUND') {
        closeDominoScreen(context);
      }
    } finally {
      _loading = false;
      _schedule();
    }
  }

  Future<void> _enter(int roomId) async {
    if (_busy) return;
    _busy = true;
    _opened = roomId;
    try {
      final state = await _api.snapshot(roomId);
      if (!mounted || !_visible) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DominoRoomScreen(
            initial: state,
            profile: widget.profile,
            fromCup: true,
            sceneBuilder: widget.sceneBuilder,
          ),
        ),
      );
    } catch (error) {
      if (mounted) _say(dominoErrorText(error));
    } finally {
      _busy = false;
      if (mounted) unawaited(_load());
    }
  }

  Future<void> _watch(int roomId) async {
    if (_busy) return;
    _busy = true;
    try {
      final state = await _api.watch(roomId);
      if (!mounted || !_visible) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DominoRoomScreen(
            initial: state,
            profile: widget.profile,
            watch: true,
            fromCup: true,
            sceneBuilder: widget.sceneBuilder,
          ),
        ),
      );
    } catch (error) {
      if (mounted) _say(dominoErrorText(error));
    } finally {
      _busy = false;
      if (mounted) unawaited(_load());
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    _busy = true;
    try {
      await _api.leaveCup(_cupId);
      if (mounted) closeDominoScreen(context);
    } catch (error) {
      if (!mounted) return;
      _say(dominoErrorText(error));
    } finally {
      _busy = false;
      if (mounted) unawaited(_load());
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('بطولة الكأس')),
    body: DominoLoad(
      ready: _view != null,
      error: _error,
      onRetry: () => unawaited(_load()),
      builder: (_) => _content(),
    ),
  );

  Widget _content() {
    final players = dList(_view!['players']);
    final matches = dList(_view!['matches']);
    final bySlot = {for (final p in players) dInt(p['slot']): p};
    final me = players.where((p) => p['me'] == true).firstOrNull;
    final lobby = _cup['status'] == 'lobby';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _status(me),
        if (_myRoom > 0) ...[
          const SizedBox(height: 10),
          FilledButton(
            key: const ValueKey('domino-cup-room'),
            onPressed: () => unawaited(_enter(_myRoom)),
            child: const Text('ادخل طاولتك'),
          ),
        ],
        if (lobby && me != null) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            key: const ValueKey('domino-cup-leave'),
            onPressed: () => unawaited(_leave()),
            child: const Text('انسحب من البطولة'),
          ),
        ],
        if (lobby || matches.isEmpty) ...[
          DominoTitle('المشاركون ${players.length} من 8'),
          for (final player in players) _player(player),
        ] else
          for (final (round, label) in const [
            ('qf', 'ربع النهائي'),
            ('sf', 'نصف النهائي'),
            ('f', 'النهائي'),
          ])
            if (matches.any((m) => m['round'] == round)) ...[
              DominoTitle(label),
              for (final match in matches.where((m) => m['round'] == round))
                _match(match, bySlot),
            ],
      ],
    );
  }

  Widget _status(Map<String, dynamic>? me) {
    final left = _startsAt?.difference(DateTime.now()).inSeconds ?? 0;
    final winner = '${_cup['winnerName'] ?? ''}'.trim();
    final (icon, text) = switch ('${_cup['status']}') {
      'lobby' => (
        Icons.hourglass_bottom_rounded,
        left > 0 ? 'تبدأ البطولة بعد $left ثانية' : 'تبدأ البطولة الآن…',
      ),
      'cancelled' => (Icons.close_rounded, 'أُلغيت هذه البطولة.'),
      'completed' || 'finished' =>
        _cup['champion'] == true
            ? (Icons.emoji_events_rounded, 'مبروك! أنت بطل الكأس 🏆')
            : (Icons.emoji_events_rounded, 'البطل: $winner'),
      _ =>
        me?['out'] == true
            ? (Icons.visibility_rounded, 'خرجت من البطولة. تفرّج على الباقي.')
            : _myRoom > 0
            ? (Icons.play_arrow_rounded, 'مباراتك جارية.')
            : (
                Icons.hourglass_bottom_rounded,
                left > 0
                    ? 'مباراتك القادمة بعد $left ثانية'
                    : 'مباراتك القادمة بعد قليل…',
              ),
    };
    return DominoCard(
      color: const Color(0xFF3A2A12),
      child: Row(
        children: [
          Icon(icon, color: dominoGold, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Color(0xFFF6ECD9), fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _player(Map<String, dynamic> player) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: DominoAvatar(
      person: player['person'],
      imageUrl: player['imageUrl'],
      isBot: player['isBot'] == true,
    ),
    title: Text(
      '${player['name'] ?? ''}${player['me'] == true ? ' (أنت)' : ''}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );

  Widget _match(
    Map<String, dynamic> match,
    Map<int, Map<String, dynamic>> bySlot,
  ) {
    final roomId = dInt(match['roomId']);
    final live = match['live'] == true && roomId > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DominoCard(
        key: ValueKey('domino-match-${match['round']}-${match['idx']}'),
        // The first round is not shown to guests.
        onTap: !live || (match['round'] == 'qf' && roomId != _myRoom)
            ? null
            : () => unawaited(
                roomId == _myRoom ? _enter(roomId) : _watch(roomId),
              ),
        child: Column(
          children: [
            _side(match, 'a', 'scoreA', bySlot),
            const Divider(height: 14),
            _side(match, 'b', 'scoreB', bySlot),
            if (live)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.circle, size: 10, color: Colors.redAccent),
                    SizedBox(width: 6),
                    Flexible(child: Text('مباشر')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _side(
    Map<String, dynamic> match,
    String key,
    String scoreKey,
    Map<int, Map<String, dynamic>> bySlot,
  ) {
    final side = dMap(match[key]);
    // Slots may start at 0, so "nobody yet" is a missing slot, not a zero.
    final player = side['slot'] == null ? null : bySlot[dInt(side['slot'])];
    final name = '${side['name'] ?? player?['name'] ?? ''}'.trim();
    final won =
        match['winnerSlot'] != null &&
        side['slot'] != null &&
        dInt(match['winnerSlot']) == dInt(side['slot']);
    final style = TextStyle(
      fontWeight: won || player?['me'] == true ? FontWeight.w700 : null,
      color: match['winnerSlot'] != null && !won
          ? Theme.of(context).colorScheme.outline
          : null,
    );
    return Row(
      children: [
        DominoAvatar(
          person: player?['person'],
          imageUrl: player?['imageUrl'],
          isBot: player?['isBot'] == true,
          radius: 15,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name.isEmpty ? 'بانتظار الفائز' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (won) const Icon(Icons.check_rounded, size: 18),
        if (match[scoreKey] != null)
          Text(' ${dInt(match[scoreKey])}', style: style),
      ],
    );
  }
}
