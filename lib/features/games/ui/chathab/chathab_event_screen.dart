import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/chathab_api.dart';
import '../domino/domino_common.dart';
import '../domino/domino_room_screen.dart' show dominoShareProvider;
import 'chathab_avatar.dart';
import 'chathab_cards.dart';
import 'chathab_common.dart';
import 'chathab_table_screen.dart';
import '../tournaments/tournament_chat_screen.dart';

/// A scheduled «چاي وچذب» tournament: countdown, registration, check-in, rounds
/// of tables of up to four (the winner of each goes through) and the final
/// everyone can watch. Like domino_event_screen.dart, with tables for duels.
class ChathabEventScreen extends ConsumerStatefulWidget {
  const ChathabEventScreen({required this.eventId, super.key});

  final int eventId;

  @override
  ConsumerState<ChathabEventScreen> createState() => _ChathabEventScreenState();
}

class _ChathabEventScreenState extends ConsumerState<ChathabEventScreen>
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

  ChathabApi get _api => ref.read(chathabApiProvider);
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
      // Opened again (say, from "your table started") on top of itself: the
      // page below already follows the tournament.
      _duplicate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  /// Something on screen counts down: the start, or a table about to begin.
  bool get _counting {
    if (const {'open', 'checkin'}.contains(_status)) return true;
    bool soon(Object? node) => switch (node) {
      final Map m => _left('startsInMs', dMap(m)) > 0 || m.values.any(soon),
      final List l => l.any(soon),
      _ => false,
    };
    return soon(_view);
  }

  /// The one-second clock runs only while something counts down (no idle
  /// rebuilds of a finished bracket); each load starts it again if needed.
  void _syncClock() {
    if (!_counting) {
      _clock?.cancel();
      _clock = null;
    } else {
      _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_counting) return _syncClock();
        if (_visible) setState(() {});
      });
    }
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
      // My table started: straight in, once.
      if (_myRoom > 0 && _myRoom != _opened && _visible && !_busy) {
        unawaited(_enter(_myRoom));
      }
    } catch (error) {
      if (!mounted) return;
      if (_view == null) setState(() => _error = chathabErrorText(error));
    } finally {
      _loading = false;
      _schedule();
    }
  }

  void _show(Map<String, dynamic> view) {
    setState(() {
      _view = view;
      _error = null;
      _loadedAt = DateTime.now();
    });
    _syncClock();
  }

  Future<void> _act(Future<Map<String, dynamic>> Function() call) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final view = await call();
      if (mounted) _show(view);
    } catch (error) {
      if (mounted) _say(chathabErrorText(error));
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
          builder: (_) =>
              ChathabTableScreen(initial: state, watch: watch, fromEvent: true),
        ),
      );
    } catch (error) {
      if (mounted) _say(chathabErrorText(error));
    } finally {
      _busy = false;
      if (!watch && !shown) _opened = 0;
      if (mounted) unawaited(_load());
    }
  }

  Future<void> _enter(int roomId) => _open(roomId, watch: false);
  Future<void> _watch(int roomId) => _open(roomId, watch: true);

  Future<void> _share() async {
    final prize = '${_event['prize'] ?? ''}'.trim();
    final text = [
      '🏆 ${_event['title'] ?? 'بطولة چاي وچذب'}',
      'بطولة «چاي وچذب» العائلية بتطبيق مسلكي، ${chathabWhen(_event['startsAt'])}.',
      if (prize.isNotEmpty) 'الجائزة: $prize',
      'حمّل التطبيق وسجّل من قسم الألعاب ← چاي وچذب.',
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
      title: Text('${_event['title'] ?? 'بطولة چاي وچذب'}'),
      actions: [
        if (_view != null)
          TournamentChatButton(
            game: 'chathab',
            eventId: widget.eventId,
            title: '${_event['title'] ?? ''}',
          ),
        if (_view != null && _status != 'cancelled')
          IconButton(
            key: const ValueKey('chathab-event-share'),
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
        if (rounds.isNotEmpty)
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
        chathabClock(_left('startsInMs')),
        'تبدأ ${chathabWhen(_event['startsAt'])}',
      ),
      'checkin' => (
        chathabClock(_left('startsInMs')),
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
        _me['champion'] == true ? 'مبروك! أنت البطل 🏆' : 'بطل البطولة 🏆',
      ),
      _ => ('أُلغيت', 'أُلغيت هذه البطولة.'),
    };
    return Container(
      key: const ValueKey('chathab-event-hero'),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A3018), chathabCoffee],
        ),
        border: Border.all(color: dominoGold.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          if (_status == 'completed' && champion.isNotEmpty)
            ChathabAvatar(
              person: champion['person'],
              imageUrl: champion['imageUrl'] as String?,
              look: const {'crown': 'champ'},
              radius: 34,
            )
          else
            const Icon(Icons.emoji_events_rounded, color: dominoGold, size: 52),
          const SizedBox(height: 8),
          Text(
            headline,
            key: const ValueKey('chathab-event-headline'),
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
            style: const TextStyle(color: chathabCream),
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
                        color: chathabCream,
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
            style: TextStyle(
              color: chathabCream.withValues(alpha: 0.75),
              fontSize: 13,
            ),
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
    void big(String key, String label, IconData icon, VoidCallback onTap) =>
        buttons.add(
          FilledButton.icon(
            key: ValueKey(key),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: dominoGold,
              foregroundColor: chathabCoffee,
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
    switch (_status) {
      case 'open' || 'checkin':
        if (!registered) {
          big(
            'chathab-event-register',
            _status == 'checkin' ? 'سجّل وأكّد حضورك' : 'سجّل بالبطولة',
            Icons.how_to_reg_rounded,
            () => unawaited(_act(() => _api.registerEvent(widget.eventId))),
          );
        } else if (_status == 'checkin' && !checkedIn) {
          big(
            'chathab-event-checkin',
            'أنا حاضر',
            Icons.check_circle_rounded,
            () => unawaited(_act(() => _api.checkInEvent(widget.eventId))),
          );
        } else {
          buttons.add(
            _note(
              Icons.verified_rounded,
              checkedIn
                  ? 'حضورك مؤكد. خلّك قريب، طاولتك تنفتح بالقرعة.'
                  : 'أنت مسجّل. قبل البداية بـ${dInt(dMap(_event['rules'])['checkinMinutes'])} دقيقة يوصلك إشعار تأكد بيه حضورك.',
            ),
          );
        }
        if (registered) {
          buttons.add(
            TextButton(
              key: const ValueKey('chathab-event-unregister'),
              onPressed: _busy
                  ? null
                  : () => unawaited(
                      _act(() => _api.unregisterEvent(widget.eventId)),
                    ),
              child: const Text('إلغاء التسجيل'),
            ),
          );
        }
      case 'active':
        if (_myRoom > 0) {
          big(
            'chathab-event-room',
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
            'chathab-event-final',
            'تفرّج على النهائي مباشر',
            Icons.live_tv_rounded,
            () => unawaited(_watch(finalRoom)),
          );
        }
    }
    return buttons;
  }

  Widget _note(IconData icon, String text) => DominoCard(
    color: chathabRoast,
    child: Row(
      children: [
        Icon(icon, color: dominoGold),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(color: chathabCream)),
        ),
      ],
    ),
  );

  Widget _next(Map<String, dynamic> next) {
    final ms = _left('startsInMs', next);
    final rivals = [
      for (final name
          in (next['opponents'] is List ? next['opponents'] as List : const []))
        if ('$name'.trim().isNotEmpty) '$name',
    ];
    return DominoCard(
      key: const ValueKey('chathab-event-next'),
      color: chathabRoast,
      child: Row(
        children: [
          const Icon(Icons.timer_rounded, color: dominoGold, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                if (next['round'] != null)
                  'طاولتك الجاية: ${next['round']}'
                else
                  'طاولتك الجاية',
                if (rivals.isNotEmpty) 'وياك: ${rivals.join('، ')}',
                next['waiting'] == true
                    ? 'بانتظار نهاية باقي الطاولات'
                    : ms > 0
                    ? 'تبدأ بعد ${chathabClock(ms)}'
                    : 'تبدأ الآن…',
              ].join('\n'),
              style: const TextStyle(color: chathabCream, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _bracket(List<Map<String, dynamic>> rounds) {
    final open = rounds.indexWhere(
      (r) => dList(r['tables']).any((t) => t['winnerSlot'] == null),
    );
    final current = open < 0 ? rounds.length - 1 : open;
    final shown = (_round ?? current).clamp(0, rounds.length - 1);
    final tables = dList(rounds[shown]['tables']);
    final last = shown == rounds.length - 1 && tables.length == 1;
    return [
      const DominoTitle('شجرة البطولة'),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final (i, round) in rounds.indexed)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  key: ValueKey('chathab-event-round-$i'),
                  label: Text('${round['label'] ?? ''}'),
                  selected: i == shown,
                  onSelected: (_) => setState(() => _round = i),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      for (final table in tables) _table(table, final_: last),
    ];
  }

  bool _isMine(Map<String, dynamic> table) {
    final slot = _me['slot'];
    return slot != null &&
        dList(table['players']).any((p) => p['slot'] == slot);
  }

  Widget _table(Map<String, dynamic> table, {required bool final_}) {
    final roomId = dInt(table['roomId']);
    final live = table['live'] == true && roomId > 0;
    final mine = _isMine(table);
    final ms = _left('startsInMs', table);
    final decided = table['winnerSlot'] != null;
    final everyone = dList(_view!['players']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DominoCard(
        key: ValueKey('chathab-event-table-${table['idx']}'),
        color: final_ ? chathabRoast : null,
        onTap: !live
            ? null
            : () => unawaited(mine ? _enter(roomId) : _watch(roomId)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              final_
                  ? '🏆 الطاولة النهائية'
                  : 'طاولة ${dInt(table['idx']) + 1}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: final_ ? dominoGold : null,
              ),
            ),
            const SizedBox(height: 6),
            for (final p in dList(table['players']))
              _seat(p, everyone, decided, final_),
            if (live || ms > 0 || table['bye'] == true)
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
                          table['lastRound'] == true
                              ? 'مباشر · آخر جولة'
                              : mine
                              ? 'مباشر · طاولتك'
                              : 'مباشر · اضغط للمشاهدة',
                          style: TextStyle(color: final_ ? chathabCream : null),
                        ),
                      ),
                    ] else if (ms > 0)
                      Text(
                        'تبدأ بعد ${chathabClock(ms)}',
                        style: TextStyle(color: final_ ? chathabCream : null),
                      )
                    else
                      Text(
                        'تأهل مباشر بلا طاولة',
                        style: TextStyle(color: final_ ? chathabCream : null),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _seat(
    Map<String, dynamic> seat,
    List<Map<String, dynamic>> everyone,
    bool decided,
    bool dark,
  ) {
    final player = everyone.where((p) => p['slot'] == seat['slot']).firstOrNull;
    final won = seat['winner'] == true;
    // v2: each table player carries the glasses drunk from their tray.
    final drunk = seat['drunk'];
    final me = player?['me'] == true;
    final style = TextStyle(
      fontWeight: won || me ? FontWeight.w700 : null,
      color: decided && !won
          ? Theme.of(context).colorScheme.outline
          : dark
          ? chathabCream
          : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          ChathabAvatar(
            person: player?['person'],
            imageUrl: player?['imageUrl'] as String?,
            radius: 15,
            out: decided && !won,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${seat['name'] ?? ''}${me ? ' (أنت)' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (won)
            const Icon(Icons.emoji_events_rounded, size: 18, color: dominoGold),
          // Glasses are drawn for a dark café; a light card gets a dark chip.
          if (drunk is num)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: chathabCoffee,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ChathabGlassTray(
                drunk: drunk.toInt(),
                out: seat['out'] == true,
                left: seat['left'] == true,
                size: 12,
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(Map<String, dynamic> player) => Chip(
    avatar: ChathabAvatar(
      person: player['person'],
      imageUrl: player['imageUrl'] as String?,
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
    final lines = [
      'كل دور طاولات من 2 إلى 4 لاعبين بالقرعة، والفائز بكل طاولة يتأهل للدور اللي بعده.',
      'آخر طاولة هي النهائي، والفائز بيها بطل البطولة ويلبس «تاج البطل» 👑.',
      'لكل طاولة ${dInt(rules['matchMinutes'])} دقيقة. إذا خلص الوقت، الكشف الجاي هو الأخير، واللي باقي وشرب أقل استكانات يفوز.',
      'أكّد حضورك قبل البداية بـ${dInt(rules['checkinMinutes'])} دقيقة، واللي ما يأكد ما يدخل القرعة.',
      'اللي ما يلعب أول 3 دقائق من طاولته، أو يطلع منها، يخرج من البطولة.',
      'طاولات البطولة يراقبها المشرفون (الدردشة والصوت) حتى تبقى اللعبة نظيفة للعائلة.',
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

/// The tournament card, on the «چاي وچذب» home and the games list.
class ChathabEventCard extends StatelessWidget {
  const ChathabEventCard({required this.event, required this.onTap, super.key});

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
            ? 'أنت مسجّل · ${chathabWhen(event['startsAt'])}'
            : '${chathabWhen(event['startsAt'])} · سجّل هسة',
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
      key: ValueKey('chathab-event-card-${dInt(event['id'])}'),
      color: const Color(0xFF4A3018),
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
                  '${event['title'] ?? 'بطولة چاي وچذب'}',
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
                    style: const TextStyle(color: chathabCream),
                  ),
                Text(line, style: const TextStyle(color: chathabCream)),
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
Future<void> openChathabEvent(BuildContext context, int eventId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChathabEventScreen(eventId: eventId),
      ),
    );
