import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/domino_api.dart';
import 'domino_common.dart';
import 'domino_room_screen.dart';
import 'domino_scene_view.dart';
import '../tournaments/tournament_chat_screen.dart';

const _ink = Color(0xFFF6ECD9);
const _night = Color(0xFF241707);

/// A scheduled public tournament: countdown, registration, check-in, the
/// live bracket and the final everyone can watch.
class DominoEventScreen extends ConsumerStatefulWidget {
  const DominoEventScreen({
    required this.eventId,
    this.profile,
    this.sceneBuilder = buildDominoScene,
    super.key,
  });

  final int eventId;
  final Map<String, dynamic>? profile;
  final DominoSceneBuilder sceneBuilder;

  @override
  ConsumerState<DominoEventScreen> createState() => _DominoEventScreenState();
}

class _DominoEventScreenState extends ConsumerState<DominoEventScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _view;
  String? _error;
  Timer? _poll;
  Timer? _clock;
  DateTime _loadedAt = DateTime.now();
  bool _loading = false;
  bool _busy = false;
  bool _foreground = true;
  int? _round;

  /// The table already opened by itself; afterwards only by a tap.
  int _opened = 0;

  /// Events with a page open now; a second page of one closes itself.
  static final _openEvents = <int>{};
  bool _duplicate = false;

  DominoApi get _api => ref.read(dominoApiProvider);
  Map<String, dynamic> get _event => dMap(_view?['event']);
  Map<String, dynamic> get _me => dMap(_event['me']);
  String get _status => '${_event['status'] ?? ''}';
  int get _myRoom => dInt(_view?['myRoomId']);
  bool get _visible =>
      mounted && _foreground && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    if (!_openEvents.add(widget.eventId)) {
      // Opened again (say, from "your match started") on top of itself: the
      // page below already follows the match.
      _duplicate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_view != null && _visible) setState(() {});
    });
  }

  @override
  void dispose() {
    if (!_duplicate) {
      _openEvents.remove(widget.eventId);
      WidgetsBinding.instance.removeObserver(this);
    }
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

  /// Fast while it is on, slow while it is days away.
  void _schedule() {
    _poll?.cancel();
    if (!mounted || _view == null) return;
    if (const {'completed', 'cancelled'}.contains(_status)) return;
    final soon = _status != 'open' || _left('checkinOpensInMs') < 120000;
    _poll = Timer(
      Duration(milliseconds: soon ? 3000 : 20000),
      () => unawaited(_load()),
    );
  }

  /// Milliseconds left of a server countdown, counted down on this device.
  int _left(String key, [Map<String, dynamic>? from]) {
    final ms = dInt((from ?? _event)[key]);
    if (ms <= 0) return 0;
    final gone = DateTime.now().difference(_loadedAt).inMilliseconds;
    return (ms - gone).clamp(0, ms);
  }

  Future<void> _load() async {
    if (_loading || !mounted) return;
    if (_view != null && !_visible) return _schedule();
    _loading = true;
    try {
      final view = await _api.event(widget.eventId);
      if (!mounted) return;
      _show(view);
      if (_myRoom > 0 && _myRoom != _opened && _visible && !_busy) {
        unawaited(_enter(_myRoom));
      }
    } catch (error) {
      if (!mounted) return;
      if (_view == null) setState(() => _error = dominoErrorText(error));
    } finally {
      _loading = false;
      _schedule();
    }
  }

  void _show(Map<String, dynamic> view) => setState(() {
    _view = view;
    _error = null;
    _loadedAt = DateTime.now();
  });

  Future<void> _act(Future<Map<String, dynamic>> Function() call) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final view = await call();
      if (mounted) _show(view);
    } catch (error) {
      if (mounted) _say(dominoErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
      _schedule();
    }
  }

  Future<void> _open(int roomId, {required bool watch}) async {
    if (_busy) return;
    _busy = true;
    if (!watch) _opened = roomId;
    var shown = false;
    try {
      final state = watch
          ? await _api.watch(roomId)
          : await _api.snapshot(roomId);
      if (!mounted || !_visible) return;
      shown = true;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DominoRoomScreen(
            initial: state,
            profile: widget.profile,
            watch: watch,
            fromCup: true,
            sceneBuilder: widget.sceneBuilder,
          ),
        ),
      );
    } catch (error) {
      if (mounted) _say(dominoErrorText(error));
    } finally {
      _busy = false;
      if (!watch && !shown) _opened = 0;
      if (mounted) unawaited(_load());
    }
  }

  Future<void> _enter(int roomId) => _open(roomId, watch: false);
  Future<void> _watch(int roomId) => _open(roomId, watch: true);

  Future<void> _share() async {
    final when = _when(_event['startsAt']);
    final prize = '${_event['prize'] ?? ''}'.trim();
    final text = [
      '🏆 ${_event['title'] ?? 'بطولة دومينو'}',
      'بطولة دومينو مفتوحة للكل بتطبيق مسلكي، $when.',
      if (prize.isNotEmpty) 'الجائزة: $prize',
      'حمّل التطبيق وسجّل من قسم الألعاب ← الدومينو.',
    ].join('\n');
    final box = context.findRenderObject();
    try {
      await ref.read(dominoShareProvider)(
        ShareParams(
          text: text,
          sharePositionOrigin: box is RenderBox
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
    } catch (_) {
      if (mounted) _say('تعذرت المشاركة');
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${_event['title'] ?? 'بطولة الدومينو'}'),
      actions: [
        if (_view != null)
          TournamentChatButton(
            game: 'domino',
            eventId: widget.eventId,
            title: '${_event['title'] ?? ''}',
          ),
        if (_view != null && !const {'cancelled'}.contains(_status))
          IconButton(
            key: const ValueKey('domino-event-share'),
            tooltip: 'شارك البطولة',
            onPressed: () => unawaited(_share()),
            icon: const Icon(Icons.ios_share_rounded),
          ),
      ],
    ),
    body: DominoLoad(
      ready: _view != null,
      error: _error,
      onRetry: () => unawaited(_load()),
      builder: (_) => RefreshIndicator(onRefresh: _load, child: _content()),
    ),
  );

  Widget _content() {
    final players = dList(_view!['players']);
    final rounds = dList(_view!['rounds']);
    final started = rounds.isNotEmpty;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        _hero(),
        const SizedBox(height: 12),
        ..._actions(),
        if (_view!['myNext'] is Map) ...[
          const SizedBox(height: 12),
          _next(dMap(_view!['myNext'])),
        ],
        const SizedBox(height: 8),
        if (started)
          ..._bracket(rounds)
        else ...[
          DominoTitle(
            _status == 'checkin'
                ? 'الحاضرون ${dInt(_event['checkedIn'])} من ${dInt(_event['registered'])}'
                : 'المسجلون ${dInt(_event['registered'])}',
          ),
          if (players.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('كن أول من يسجّل!'),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final p in players) _chip(p)],
          ),
        ],
        const SizedBox(height: 18),
        _rules(),
      ],
    );
  }

  Widget _hero() {
    final prize = '${_event['prize'] ?? ''}'.trim();
    final champion = dMap(_event['champion']);
    final (headline, sub) = switch (_status) {
      'open' => (
        _clockText(_left('startsInMs')),
        'تبدأ ${_when(_event['startsAt'])}',
      ),
      'checkin' => (
        _clockText(_left('startsInMs')),
        'تأكيد الحضور مفتوح. القرعة عند البداية.',
      ),
      'active' => (
        '${_view!['currentRound'] ?? 'البطولة جارية'}',
        'البطولة جارية الآن 🔴',
      ),
      'completed' => (
        '${champion['name'] ?? ''}'.trim().isEmpty
            ? 'انتهت البطولة'
            : '${champion['name']}',
        champion['team'] == true
            ? (_me['champion'] == true
                  ? 'مبروك! فريقكم البطل 🏆'
                  : 'أبطال البطولة 🏆')
            : _me['champion'] == true
            ? 'مبروك! أنت البطل 🏆'
            : 'بطل البطولة 🏆',
      ),
      _ => ('أُلغيت', 'أُلغيت هذه البطولة.'),
    };
    return Container(
      key: const ValueKey('domino-event-hero'),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A3412), _night],
        ),
        border: Border.all(color: dominoGold.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          if (_status == 'completed' && champion.isNotEmpty)
            DominoAvatar(
              person: champion['person'],
              imageUrl: champion['imageUrl'],
              radius: 34,
            )
          else
            const Icon(Icons.emoji_events_rounded, color: dominoGold, size: 52),
          const SizedBox(height: 8),
          Text(
            headline,
            key: const ValueKey('domino-event-headline'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: dominoGold,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _ink),
          ),
          if (prize.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: dominoGold.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.card_giftcard_rounded,
                    color: dominoGold,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'الجائزة: $prize',
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '${dInt(_event['registered'])} مسجل · ${dInt(_event['maxPlayers'])} مكان',
            style: TextStyle(color: _ink.withValues(alpha: 0.75), fontSize: 13),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions() {
    final registered = _me['registered'] == true;
    final checkedIn = _me['checkedIn'] == true;
    final finalRoom = dInt(_view!['finalRoomId']);
    final buttons = <Widget>[];
    void big(String key, String label, IconData icon, VoidCallback? onTap) =>
        buttons.add(
          FilledButton.icon(
            key: ValueKey(key),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: dominoGold,
              foregroundColor: _night,
              textStyle: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: _busy ? null : onTap,
            icon: Icon(icon),
            label: Text(label),
          ),
        );
    void small(String key, String label, VoidCallback onTap) => buttons.add(
      TextButton(
        key: ValueKey(key),
        onPressed: _busy ? null : onTap,
        child: Text(label),
      ),
    );
    switch (_status) {
      case 'open' || 'checkin':
        if (!registered) {
          big(
            'domino-event-register',
            _status == 'checkin' ? 'سجّل وأكّد حضورك' : 'سجّل بالبطولة',
            Icons.how_to_reg_rounded,
            () => unawaited(_act(() => _api.registerEvent(widget.eventId))),
          );
        } else if (_status == 'checkin' && !checkedIn) {
          big(
            'domino-event-checkin',
            'أنا حاضر',
            Icons.check_circle_rounded,
            () => unawaited(_act(() => _api.checkInEvent(widget.eventId))),
          );
        } else {
          buttons.add(
            _note(
              Icons.verified_rounded,
              checkedIn
                  ? 'حضورك مؤكد. لا تطلع من التطبيق، مباراتك تبدأ بالقرعة.'
                  : 'أنت مسجّل. قبل البداية بـ${dInt(dMap(_event['rules'])['checkinMinutes'])} دقيقة يوصلك إشعار تأكد بيه حضورك.',
            ),
          );
        }
        if (registered && dInt(_event['teamSize']) == 2) {
          buttons.add(_partnerCard());
        }
        if (registered) {
          small(
            'domino-event-unregister',
            'إلغاء التسجيل',
            () => unawaited(_act(() => _api.unregisterEvent(widget.eventId))),
          );
        }
      case 'active':
        if (_myRoom > 0) {
          big(
            'domino-event-room',
            'ادخل طاولتك',
            Icons.play_arrow_rounded,
            () => unawaited(_enter(_myRoom)),
          );
        } else if (_me['registered'] == true && _me['slot'] == null) {
          buttons.add(
            _note(
              Icons.info_outline_rounded,
              'ما دخلت القرعة: ما أكدت حضورك بالوقت أو اكتمل العدد. تگدر تتفرج على البطولة.',
            ),
          );
        } else if (_me['slot'] != null && _me['out'] == true) {
          buttons.add(
            _note(
              Icons.visibility_rounded,
              'خرجت من البطولة. تفرّج على الباقي.',
            ),
          );
        }
        if (finalRoom > 0 && finalRoom != _myRoom) {
          if (buttons.isNotEmpty) buttons.add(const SizedBox(height: 8));
          big(
            'domino-event-final',
            'تفرّج على النهائي مباشر',
            Icons.live_tv_rounded,
            () => unawaited(_watch(finalRoom)),
          );
        }
    }
    return buttons;
  }

  /// 2 v 2: who I play with. Two people who chose each other are one team;
  /// anyone without one is paired by lot at the draw.
  Widget _partnerCard() {
    final players = dList(_view!['players']);
    final mine = players.firstWhere(
      (p) => p['me'] == true,
      orElse: () => const <String, dynamic>{},
    );
    final myId = dInt(mine['userId']);
    final partnerId = dInt(_me['partnerUserId']);
    final partner = players.firstWhere(
      (p) => dInt(p['userId']) == partnerId,
      orElse: () => const <String, dynamic>{},
    );
    final mutual = partner.isNotEmpty && dInt(partner['partnerUserId']) == myId;
    final text = partnerId == 0
        ? 'بطولة فرق 2 ضد 2: اختار شريكك، أو تختاره القرعة.'
        : mutual
        ? 'شريكك: ${partner['name']} ✓ فريقكم مؤكد.'
        : 'اخترت ${partner['name'] ?? 'شريك'}. ينتظر يختارك هو هم حتى يتأكد الفريق.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _note(Icons.people_alt_rounded, text),
        TextButton.icon(
          key: const ValueKey('domino-event-partner'),
          onPressed: _busy
              ? null
              : () => unawaited(_pickPartner(players, myId)),
          icon: const Icon(Icons.handshake_rounded),
          label: Text(partnerId == 0 ? 'اختار شريك' : 'غيّر الشريك'),
        ),
      ],
    );
  }

  Future<void> _pickPartner(
    List<Map<String, dynamic>> players,
    int myId,
  ) async {
    final others = players
        .where((p) => dInt(p['userId']) > 0 && dInt(p['userId']) != myId)
        .toList();
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        builder: (context, controller) => ListView(
          controller: controller,
          children: [
            const ListTile(
              title: Text(
                'اختار شريكك',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: Text(
                'من المسجلين بالبطولة. يتأكد الفريق لما يختارك هو هم.',
              ),
            ),
            if (dInt(_me['partnerUserId']) > 0)
              ListTile(
                leading: const Icon(Icons.link_off_rounded),
                title: const Text('بدون شريك (تختاره القرعة)'),
                onTap: () => Navigator.pop(context, 0),
              ),
            for (final p in others)
              ListTile(
                leading: const Icon(Icons.person_rounded),
                title: Text('${p['name']}'),
                subtitle: dInt(p['partnerUserId']) == myId
                    ? const Text('اختارك شريك 🤝')
                    : p['partnerUserId'] != null
                    ? const Text('عنده شريك')
                    : null,
                onTap: () => Navigator.pop(context, dInt(p['userId'])),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await _act(
      () => _api.choosePartner(widget.eventId, picked == 0 ? null : picked),
    );
  }

  Widget _note(IconData icon, String text) => DominoCard(
    color: const Color(0xFF2E2210),
    child: Row(
      children: [
        Icon(icon, color: dominoGold),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(color: _ink)),
        ),
      ],
    ),
  );

  Widget _next(Map<String, dynamic> next) {
    final ms = _left('startsInMs', next);
    final rival = '${next['opponent'] ?? ''}'.trim();
    return DominoCard(
      key: const ValueKey('domino-event-next'),
      color: const Color(0xFF3A2A12),
      child: Row(
        children: [
          const Icon(Icons.timer_rounded, color: dominoGold, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                'مباراتك القادمة: ${next['round'] ?? ''}',
                if (rival.isNotEmpty) 'ضد $rival',
                next['waiting'] == true || rival.isEmpty
                    ? 'بانتظار نهاية مباراة خصمك'
                    : ms > 0
                    ? 'تبدأ بعد ${_clockText(ms)}'
                    : 'تبدأ الآن…',
              ].join('\n'),
              style: const TextStyle(color: _ink, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _bracket(List<Map<String, dynamic>> rounds) {
    final open = rounds.indexWhere(
      (r) => dList(r['matches']).any((m) => m['winnerSlot'] == null),
    );
    final current = open < 0 ? rounds.length - 1 : open;
    final shown = (_round ?? current).clamp(0, rounds.length - 1);
    final matches = dList(rounds[shown]['matches']);
    return [
      const DominoTitle('الشجرة'),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final (i, round) in rounds.indexed)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  key: ValueKey('domino-event-round-$i'),
                  label: Text('${round['label'] ?? ''}'),
                  selected: i == shown,
                  onSelected: (_) => setState(() => _round = i),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      for (final match in matches)
        _match(match, final_: shown == rounds.length - 1),
    ];
  }

  Widget _match(Map<String, dynamic> match, {required bool final_}) {
    final roomId = dInt(match['roomId']);
    final live = match['live'] == true && roomId > 0;
    final mine = _isMine(match);
    final ms = _left('startsInMs', match);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DominoCard(
        key: ValueKey('domino-event-match-${match['idx']}'),
        color: final_ ? const Color(0xFF3A2A12) : null,
        onTap: !live
            ? null
            : () => unawaited(mine ? _enter(roomId) : _watch(roomId)),
        child: Column(
          children: [
            _side(match, 'a', 'scoreA'),
            const Divider(height: 14),
            _side(match, 'b', 'scoreB'),
            if (live || ms > 0 || match['walkover'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (live) ...[
                      const Icon(
                        Icons.circle,
                        size: 10,
                        color: Colors.redAccent,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          match['lastRound'] == true
                              ? 'مباشر · آخر جولة'
                              : mine
                              ? 'مباشر · طاولتك'
                              : 'مباشر · اضغط للمشاهدة',
                        ),
                      ),
                    ] else if (ms > 0)
                      Text('تبدأ بعد ${_clockText(ms)}')
                    // An empty place is a bye; a side that did not turn up lost by absence.
                    else if ('${dMap(match['a'])['name'] ?? ''}'
                            .trim()
                            .isEmpty ||
                        '${dMap(match['b'])['name'] ?? ''}'.trim().isEmpty)
                      const Text('تأهل مباشر')
                    else
                      const Text('فوز بالغياب'),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool _isMine(Map<String, dynamic> match) {
    final slot = _me['slot'];
    if (slot == null) return false;
    return dMap(match['a'])['slot'] == slot || dMap(match['b'])['slot'] == slot;
  }

  Widget _side(Map<String, dynamic> match, String key, String scoreKey) {
    final side = dMap(match[key]);
    final players = dList(_view!['players']);
    final player = side['slot'] == null
        ? null
        : players.where((p) => p['slot'] == side['slot']).firstOrNull;
    final name = '${side['name'] ?? ''}'.trim();
    final decided = match['winnerSlot'] != null;
    final won =
        decided &&
        side['slot'] != null &&
        dInt(match['winnerSlot']) == dInt(side['slot']);
    final empty = side.isEmpty || name.isEmpty;
    final style = TextStyle(
      fontWeight: won || player?['me'] == true ? FontWeight.w700 : null,
      // The side that went out stays readable on the dark card, just dimmer.
      color: decided && !won ? _ink.withValues(alpha: 0.6) : null,
    );
    return Row(
      children: [
        DominoAvatar(
          person: player?['person'],
          imageUrl: player?['imageUrl'],
          radius: 15,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            empty
                ? (decided || match['live'] == true
                      ? 'لا أحد'
                      : 'بانتظار الفائز')
                : '$name${player?['me'] == true ? ' (أنت)' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (won)
          const Icon(Icons.emoji_events_rounded, size: 18, color: dominoGold),
        if (!empty &&
            (decided || match['live'] == true) &&
            match['walkover'] != true)
          Text(' ${dInt(match[scoreKey])}', style: style),
      ],
    );
  }

  Widget _chip(Map<String, dynamic> player) => Chip(
    avatar: DominoAvatar(
      person: player['person'],
      imageUrl: player['imageUrl'],
      radius: 12,
    ),
    label: Text(
      '${player['name'] ?? ''}${player['me'] == true ? ' (أنت)' : ''}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    side: player['checkedIn'] == true
        ? const BorderSide(color: Colors.green)
        : null,
  );

  Widget _rules() {
    final rules = dMap(_event['rules']);
    final teams = dInt(_event['teamSize']) == 2;
    final lines = [
      if (teams)
        'فرق 2 ضد 2 والفريق الخسران يطلع. الشركاء اللي اختاروا بعض يلعبون سوا، والباقي تختارهم القرعة.'
      else
        'المباريات 1 ضد 1، والخاسر يطلع. القرعة عشوائية عند البداية.',
      'بداية كل مباراة وبين الجولات: دقيقة سوالف بالصوت، أو يبدأ التوزيع لما الكل يضغط «مستعد». أثناء اللعب ما أكو صوت.',
      'المباراة لـ${dInt(rules['target'])} نقطة، والنهائي لـ${dInt(rules['finalTarget'])}.',
      'لكل مباراة ${dInt(rules['matchMinutes'])} دقيقة. إذا خلص الوقت، الجولة الجاية هي الأخيرة والمتقدم يفوز.',
      'أكّد حضورك قبل البداية بـ${dInt(rules['checkinMinutes'])} دقيقة، واللي ما يأكد ما يدخل القرعة.',
      'اللي ما يلعب أول 3 دقائق من مباراته، أو يطلع من الطاولة، يخسرها.',
      if (rules['requireVerified'] == true)
        'التسجيل للحسابات اللي رقمها موثّق فقط.',
      'الدخول مجاني. ما بيها رهان ولا فلوس.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DominoTitle('القواعد'),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  '),
                Expanded(child: Text(line)),
              ],
            ),
          ),
      ],
    );
  }
}

/// `02:14:05`, or `3 يوم` when it is days away.
String _clockText(int ms) {
  final left = Duration(milliseconds: ms);
  if (left.inDays > 0) return dominoTimeLeft(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  final h = left.inHours;
  final m = left.inMinutes % 60;
  final s = left.inSeconds % 60;
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

const _weekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

/// `يوم الأحد 30/11 الساعة 8:00 مساءً` in Baghdad time.
String _when(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '';
  final b = at.toUtc().add(const Duration(hours: 3));
  final hour = b.hour % 12 == 0 ? 12 : b.hour % 12;
  final half = b.hour < 12 ? 'صباحًا' : 'مساءً';
  final minute = b.minute.toString().padLeft(2, '0');
  return 'يوم ${_weekdays[b.weekday - 1]} ${b.day}/${b.month} الساعة $hour:$minute $half';
}

/// The tournament card on the domino home.
class DominoEventCard extends StatelessWidget {
  const DominoEventCard({required this.event, required this.onTap, super.key});

  final Map<String, dynamic> event;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final status = '${event['status'] ?? ''}';
    final me = dMap(event['me']);
    final champion = dMap(event['champion']);
    final line = switch (status) {
      'open' =>
        me['registered'] == true
            ? 'أنت مسجّل · ${_when(event['startsAt'])}'
            : '${_when(event['startsAt'])} · سجّل هسة',
      'checkin' =>
        me['checkedIn'] == true
            ? 'حضورك مؤكد · تبدأ قريبًا'
            : me['registered'] == true
            ? 'أكّد حضورك هسة!'
            : 'تبدأ قريبًا · لحّك سجّل',
      'active' => 'جارية الآن 🔴 · تفرّج',
      'completed' => 'البطل: ${champion['name'] ?? ''}',
      _ => '',
    };
    return DominoCard(
      key: const ValueKey('domino-event-card'),
      color: const Color(0xFF4A3412),
      onTap: onTap,
      child: Row(
        children: [
          const Icon(Icons.emoji_events_rounded, size: 40, color: dominoGold),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${event['title'] ?? 'بطولة الدومينو'}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: dominoGold,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if ('${event['prize'] ?? ''}'.trim().isNotEmpty)
                  Text(
                    'الجائزة: ${event['prize']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _ink),
                  ),
                Text(line, style: const TextStyle(color: _ink)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: dominoGold),
        ],
      ),
    );
  }
}

/// Opens the event, also from a notification.
Future<void> openDominoEvent(BuildContext context, int eventId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DominoEventScreen(eventId: eventId),
      ),
    );
