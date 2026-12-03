import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/chathab_api.dart';
import '../data/games_api.dart';
import '../state/team_code_voice_controller.dart';
import 'admin_games_monitor_common.dart';
import 'chathab/chathab_avatar.dart';
import 'chathab/chathab_cards.dart';
import 'chathab/chathab_table_screen.dart';
import 'domino/domino_common.dart';

/// Admin: one live table as a moderator sees it, refreshed every 2 s while
/// on screen. The table drawn simply (seats, glass trays or scores, turn,
/// pile, the table card and the last revealed play), the whole chat with
/// flagged originals, reports, chat mute, and for «چاي وچذب» a hidden
/// listen-only seat in the voice channel.
class AdminMonitorTableScreen extends ConsumerStatefulWidget {
  const AdminMonitorTableScreen({
    required this.game,
    required this.roomId,
    this.watchBuilder,
    super.key,
  });

  final String game;
  final int roomId;

  /// The player-facing guest screen; tests swap it for a stand-in.
  final Widget Function(Map<String, dynamic> snapshot)? watchBuilder;

  @override
  ConsumerState<AdminMonitorTableScreen> createState() =>
      _AdminMonitorTableScreenState();
}

class _AdminMonitorTableScreenState
    extends ConsumerState<AdminMonitorTableScreen>
    with MonitorPolling {
  final _voice = TeamCodeVoiceController();
  Map<String, dynamic>? _snap;
  String? _error;
  bool _busy = false;

  bool get _chathab => widget.game == 'chathab';

  /// A reported private table: its reports and reported messages, nothing live.
  bool get _reportOnly => _snap?['reportOnly'] == true;
  ChathabApi get _api => ref.read(chathabApiProvider);

  @override
  Duration get pollEvery => const Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _voice.addListener(_changed);
    unawaited(refresh());
    startPolling();
  }

  @override
  void dispose() {
    _voice
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Future<void> refresh() async {
    try {
      final snap = await _api.monitorRoom(widget.game, widget.roomId);
      if (mounted) {
        setState(() {
          _snap = snap;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = chathabErrorText(error));
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() call, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await call();
      _say(done);
      await refresh();
    } catch (error) {
      _say(chathabErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---- listen-only voice

  Future<Map<String, dynamic>> _access() async {
    try {
      return {
        ...await _api.monitorListen(widget.roomId),
        'enabled': true,
        'permissions': {'canPublish': false},
      };
    } on DioException catch (error) {
      // A refusal is final; only a lost connection is tried again.
      if (error.response == null) rethrow;
      return {'enabled': false, 'reason': chathabErrorText(error)};
    }
  }

  bool get _voiceWaiting => const {
    TeamCodeVoiceState.connecting,
    TeamCodeVoiceState.reconnecting,
    TeamCodeVoiceState.requestingPermission,
  }.contains(_voice.state);

  Future<void> _listen() async {
    if (_voice.isConnected || _voiceWaiting) return _voice.disconnect();
    await _voice.connect(
      ref.read(gamesApiProvider),
      widget.roomId,
      force: true,
      startMuted: true,
      accessProvider: _access,
    );
  }

  String get _voiceText => switch (_voice.state) {
    TeamCodeVoiceState.idle => 'ما تسمع أحد. اضغط حتى تستمع بصمت.',
    TeamCodeVoiceState.connected =>
      'تستمع للمكالمة 🎧 (ما يسمعونك ولا يشوفونك)',
    TeamCodeVoiceState.disabled =>
      (_voice.error ?? '').isEmpty ? 'الصوت غير متاح الآن.' : _voice.error!,
    TeamCodeVoiceState.error => 'تعذر اتصال الصوت',
    _ => 'جارٍ ربط الصوت…',
  };

  // ---- mute

  Future<void> _mute(int userId, String name) async {
    final minutes = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'كتم دردشة $name',
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
            ),
            for (final (m, label) in const [
              (10, '10 دقائق'),
              (30, 'نص ساعة'),
              (60, 'ساعة'),
              (180, '3 ساعات'),
              (1440, 'يوم كامل'),
            ])
              ListTile(
                key: ValueKey('monitor-mute-$m'),
                leading: const Icon(Icons.timer_outlined),
                title: Text(label),
                onTap: () => Navigator.pop(sheet, m),
              ),
            ListTile(
              key: const ValueKey('monitor-mute-0'),
              leading: const Icon(Icons.volume_up_rounded),
              title: const Text('رفع الكتم'),
              onTap: () => Navigator.pop(sheet, 0),
            ),
          ],
        ),
      ),
    );
    if (minutes == null) return;
    await _run(
      () => _api.monitorMute(widget.roomId, userId, minutes),
      minutes == 0 ? 'انرفع الكتم عن $name' : 'انكتمت دردشة $name',
    );
  }

  void _watch() {
    final snap = _snap;
    if (snap == null) return;
    // Through the audited admin route: never a counted watcher, never
    // closed by a block or a reported private table, and nothing to send.
    final builder =
        widget.watchBuilder ??
        (Map<String, dynamic> s) => ChathabTableScreen(
          initial: s,
          watch: true,
          moderatorFetch: () => _api.monitorRoom('chathab', widget.roomId),
        );
    unawaited(
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => builder(snap))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        '${monitorGameNames[widget.game] ?? widget.game} · طاولة #${widget.roomId}',
      ),
    ),
    body: DominoLoad(
      ready: _snap != null,
      error: _error,
      onRetry: () => unawaited(refresh()),
      builder: (_) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MonitorPill(
                _error!,
                icon: Icons.wifi_off_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          _status(),
          const SizedBox(height: 10),
          if (_reportOnly)
            const Padding(
              key: ValueKey('monitor-report-only'),
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'طاولة أصدقاء خاصة: تظهر هنا البلاغات والرسائل المُبلّغ عنها بس، بلا مشاهدة ولا استماع.',
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            _MonitorBoard(snap: _snap!, chathab: _chathab),
            const SizedBox(height: 12),
            _actions(),
          ],
          if (_chathab) ..._chatSection(),
          if (_chathab) ..._mutedSection(),
          if (_chathab) ..._reportsSection(),
        ],
      ),
    ),
  );

  Widget _status() {
    final room = dMap(_snap!['room']);
    final game = dMap(_snap!['game']);
    final cup = room['visibility'] == 'cup';
    final live = room['status'] == 'active';
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        MonitorPill(
          live ? 'مباشر' : (room['status'] == 'lobby' ? 'بالانتظار' : 'انتهت'),
          icon: Icons.circle,
          color: live ? monitorLive : null,
        ),
        MonitorPill(
          cup
              ? 'طاولة بطولة'
              : room['visibility'] == 'private'
              ? 'طاولة أصدقاء (مُبلّغ عنها)'
              : 'طاولة عامة',
          color: cup ? const Color(0xFFB4862F) : null,
        ),
        if (monitorPhaseName(game['phase']).isNotEmpty)
          MonitorPill(monitorPhaseName(game['phase'])),
        if (dInt(game['round']) > 0)
          MonitorPill('الجولة ${dInt(game['round'])}'),
        if (game['lastRound'] == true)
          const MonitorPill('آخر جولة ⏳', color: monitorLive),
        if (!_reportOnly)
          MonitorPill(
            '${dInt(_snap!['watchers'])} يتفرجون',
            icon: Icons.visibility_rounded,
          ),
      ],
    );
  }

  Widget _actions() {
    final listening = _voice.isConnected || _voiceWaiting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            // Domino has no moderator mode: its live board above is the view.
            if (_chathab)
              FilledButton.icon(
                key: const ValueKey('monitor-watch'),
                onPressed: _watch,
                icon: const Icon(Icons.tv_rounded),
                label: const Text('شاهد الطاولة'),
              ),
            if (_chathab)
              FilledButton.tonalIcon(
                key: const ValueKey('monitor-listen'),
                onPressed: () => unawaited(_listen()),
                icon: Icon(
                  listening
                      ? Icons.headset_off_rounded
                      : Icons.headphones_rounded,
                ),
                label: Text(listening ? 'وقف الاستماع' : 'استمع للمكالمة'),
              ),
            if (_voice.needsAudioStart)
              IconButton(
                tooltip: 'تشغيل الصوت',
                onPressed: () => unawaited(_voice.startAudio()),
                icon: const Icon(Icons.play_circle_outline_rounded),
              ),
          ],
        ),
        if (_chathab)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _voiceText,
              key: const ValueKey('monitor-voice-state'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  List<Widget> _chatSection() {
    final chat = dList(_snap!['chat']).reversed.toList();
    final flagged = chat.where((m) => m['flagged'] == true).length;
    return [
      DominoTitle(
        'الدردشة (${chat.length})${flagged > 0 ? ' · $flagged مخفية ⚠️' : ''}',
      ),
      if (chat.isEmpty)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text('ما أحد كتب شي بعد.', textAlign: TextAlign.center),
        ),
      for (final m in chat) _message(m),
    ];
  }

  Widget _message(Map<String, dynamic> m) {
    final scheme = Theme.of(context).colorScheme;
    final flagged = m['flagged'] == true;
    final userId = dInt(m['userId']);
    final name = '${m['name'] ?? ''}'.trim().isEmpty ? 'لاعب' : '${m['name']}';
    return Container(
      key: ValueKey('monitor-msg-${m['id']}'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: flagged
            ? scheme.errorContainer.withValues(alpha: 0.6)
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: flagged ? Border.all(color: scheme.error) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    name,
                    if (m['seat'] != null) 'كرسي ${dInt(m['seat']) + 1}',
                    if (m['kind'] == 'phrase') 'عبارة جاهزة',
                    monitorAgo(m['at']),
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 2),
                Text('${m['body'] ?? ''}'),
                if (flagged && '${m['original'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'الأصل (للمشرفين فقط): ${m['original']}',
                      style: TextStyle(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (userId > 0)
            IconButton(
              key: ValueKey('monitor-mute-msg-${m['id']}'),
              tooltip: 'كتم $name',
              onPressed: _busy ? null : () => unawaited(_mute(userId, name)),
              icon: const Icon(Icons.speaker_notes_off_outlined),
            ),
        ],
      ),
    );
  }

  List<Widget> _mutedSection() {
    final muted = dList(_snap!['muted']);
    if (muted.isEmpty) return const [];
    return [
      const DominoTitle('مكتومين هسة'),
      for (final m in muted)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.speaker_notes_off_rounded),
          title: Text('${m['name'] ?? ''}'),
          subtitle: Text('باقي ${dominoTimeLeft(m['mutedForMs'])}'),
          trailing: TextButton(
            onPressed: _busy
                ? null
                : () => unawaited(
                    _run(
                      () =>
                          _api.monitorMute(widget.roomId, dInt(m['userId']), 0),
                      'انرفع الكتم عن ${m['name'] ?? ''}',
                    ),
                  ),
            child: const Text('رفع الكتم'),
          ),
        ),
    ];
  }

  List<Widget> _reportsSection() {
    final reports = dList(_snap!['reports']);
    final open = reports.where((r) => r['resolvedAt'] == null).length;
    return [
      DominoTitle(
        'البلاغات (${reports.length})${open > 0 ? ' · $open مفتوح' : ''}',
      ),
      if (reports.isEmpty)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'ما كو بلاغات على هاي الطاولة 👍',
            textAlign: TextAlign.center,
          ),
        ),
      for (final r in reports) _report(r),
    ];
  }

  Widget _report(Map<String, dynamic> r) {
    final done = r['resolvedAt'] != null;
    final reported = dInt(r['reportedUserId']);
    final name = '${r['reportedName'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DominoCard(
        key: ValueKey('monitor-report-${r['id']}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  done ? Icons.check_circle_rounded : Icons.flag_rounded,
                  color: done ? Colors.green : monitorLive,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${r['reporterName'] ?? ''} بلّغ على ${name.isEmpty ? 'رسالة' : name}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(monitorAgo(r['createdAt'])),
              ],
            ),
            const SizedBox(height: 4),
            Text('السبب: ${r['reason'] ?? ''}'),
            if ('${r['messageBody'] ?? ''}'.isNotEmpty)
              Text('الرسالة: «${r['messageBody']}»'),
            Wrap(
              spacing: 8,
              children: [
                if (reported > 0)
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_mute(reported, name)),
                    icon: const Icon(Icons.speaker_notes_off_outlined),
                    label: const Text('كتم'),
                  ),
                if (!done)
                  TextButton.icon(
                    key: ValueKey('monitor-resolve-${r['id']}'),
                    onPressed: _busy
                        ? null
                        : () => unawaited(
                            _run(
                              () => _api.monitorResolveReport(dInt(r['id'])),
                              'انحل البلاغ',
                            ),
                          ),
                    icon: const Icon(Icons.done_rounded),
                    label: const Text('تمت المعالجة'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The table drawn plainly: seats around, the pile (or the chain) between.
class _MonitorBoard extends StatelessWidget {
  const _MonitorBoard({required this.snap, required this.chathab});

  final Map<String, dynamic> snap;
  final bool chathab;

  @override
  Widget build(BuildContext context) {
    final game = dMap(snap['game']);
    final seats = dList(snap['seats']);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: chathab ? monitorCoffee : dominoFelt,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: dominoGold.withValues(alpha: 0.4)),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: monitorCream),
        child: Column(
          children: [
            _middle(game, seats),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final width = (box.maxWidth - 8) / 2;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in seats)
                      SizedBox(
                        width: width,
                        child: _Seat(seat: s, game: game, chathab: chathab),
                      ),
                  ],
                );
              },
            ),
            if (chathab) _events(game, seats),
          ],
        ),
      ),
    );
  }

  String _nameOf(List<Map<String, dynamic>> seats, Object? seat) =>
      '${seats.where((s) => s['seat'] == seat).firstOrNull?['name'] ?? 'لاعب'}';

  Widget _middle(Map<String, dynamic> game, List<Map<String, dynamic>> seats) {
    if (!chathab) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          MonitorPill(
            'النتيجة ${dominoScores(game['scores'])}',
            color: dominoGold,
          ),
          MonitorPill(
            '${dList(game['chain']).length} حجر على الطاولة',
            color: monitorCream,
          ),
          MonitorPill('${dInt(game['boneyard'])} بالسوق', color: monitorCream),
        ],
      );
    }
    final symbol = '${game['symbol'] ?? ''}';
    final pile = dInt(game['pile']);
    final last = dMap(game['lastPlay']);
    // The last «چذّاب!» of the game: its play turned face up, with the verdict.
    final call = dList(game['events']).lastWhere(
      (e) => e['type'] == 'call',
      orElse: () => const <String, dynamic>{},
    );
    final shown = [
      for (final kind
          in call['cards'] is List ? call['cards'] as List : const [])
        '$kind',
    ];
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (chathabKinds.containsKey(symbol)) ...[
              ChathabCard(kind: symbol, width: 40),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                symbol.isEmpty
                    ? 'ما انوزع الورق بعد'
                    : 'ورقة الطاولة: ${chathabKindName(symbol)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: monitorCream,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // A short stack of face-down cards; the count says the rest.
              SizedBox(
                width: 34 + 6.0 * (pile.clamp(1, 5) - 1),
                child: Stack(
                  children: [
                    if (pile == 0)
                      const Opacity(
                        opacity: 0.25,
                        child: ChathabCardBack(width: 34),
                      )
                    else
                      for (var i = 0; i < pile.clamp(1, 5); i++)
                        PositionedDirectional(
                          start: 6.0 * i,
                          child: const ChathabCardBack(width: 34),
                        ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  [
                    'الكومة: $pile',
                    if (last.isNotEmpty)
                      '${_nameOf(seats, last['seat'])} نزّل ${dInt(last['count'])}',
                  ].join('\n'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: monitorCream),
                ),
              ),
            ],
          ),
        ),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'آخر كشف: ${_nameOf(seats, call['seat'])} على ${_nameOf(seats, call['target'])} · '
            '${call['lie'] == true ? 'طلع يچذب 😅' : 'طلع صادق 😇'}'
            // The called round's table card (an old event: the current one).
            '\nورقة الطاولة چانت ${chathabKindName(call['symbol'] ?? game['symbol'])}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: monitorCream, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Wrap(
            key: const ValueKey('monitor-revealed'),
            spacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final kind in shown) ChathabCard(kind: kind, width: 38),
            ],
          ),
        ],
      ],
    );
  }

  /// The last few happenings, in words.
  Widget _events(Map<String, dynamic> game, List<Map<String, dynamic>> seats) {
    String line(Map<String, dynamic> e) => switch ('${e['type']}') {
      'deal' => '🃏 وزعنا الجولة ${dInt(e['round'])}',
      'play' => '⬇️ ${_nameOf(seats, e['seat'])} نزّل ${dInt(e['count'])}',
      'call' =>
        '🔎 ${_nameOf(seats, e['seat'])} گال «چذّاب!» على ${_nameOf(seats, e['target'])}: '
            '${e['lie'] == true ? 'طلع يچذب 😅' : 'طلع صادق 😇'}',
      'drink' =>
        e['sour'] == true
            ? '😖 ${_nameOf(seats, e['seat'])} طلعله الاستكان الحامض'
            : '😮‍💨 ${_nameOf(seats, e['seat'])} شرب استكان حلو (${dInt(e['drunk'])}/6)',
      'out' =>
        e['left'] == true
            ? '👋 ${_nameOf(seats, e['seat'])} طلع من الطاولة'
            : '👋 ${_nameOf(seats, e['seat'])} طلع من اللعب',
      'game_over' => '🏆 الفايز ${_nameOf(seats, e['winner'])}',
      _ => '',
    };
    final lines = [for (final e in dList(game['events']).reversed) line(e)]
        .where((l) => l.isNotEmpty)
        .take(5)
        .toList();
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          lines.join('\n'),
          style: const TextStyle(color: monitorCream, height: 1.5),
        ),
      ),
    );
  }
}

class _Seat extends StatelessWidget {
  const _Seat({required this.seat, required this.game, required this.chathab});

  final Map<String, dynamic> seat;
  final Map<String, dynamic> game;
  final bool chathab;

  @override
  Widget build(BuildContext context) {
    final index = dInt(seat['seat']);
    final playing = '${game['phase']}' == 'playing';
    final turn = playing && game['turn'] == seat['seat'];
    // Domino's winner is a side (seats 0 and 2 together in teams).
    final winner =
        game['winner'] != null &&
        game['winner'] == (chathab ? seat['seat'] : seat['side']);
    final counts = game['counts'] is List ? game['counts'] as List : const [];
    final cards = index < counts.length ? dInt(counts[index]) : 0;
    final out = seat['out'] == true || seat['gone'] == true;
    final still = MediaQuery.disableAnimationsOf(context);
    final scores = game['scores'] is List ? game['scores'] as List : const [];
    final side = dInt(seat['side']);
    return AnimatedContainer(
      duration: still ? Duration.zero : const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: turn ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: turn || winner ? dominoGold : Colors.transparent,
          width: 2,
        ),
      ),
      child: Row(
        children: [
          chathab
              ? ChathabAvatar(
                  look: dMap(seat['look']),
                  imageUrl: '${seat['imageUrl'] ?? ''}',
                  radius: 18,
                  out: out,
                )
              : DominoAvatar(
                  person: dMap(seat['look'])['person'],
                  imageUrl: seat['imageUrl'],
                  isBot: seat['isBot'] == true,
                  radius: 18,
                ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${winner ? '🏆 ' : ''}${seat['name'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: monitorCream,
                  ),
                ),
                if (chathab)
                  MonitorGlasses(
                    dInt(seat['drunk'] ?? _at(game['drunk'], index)),
                    out: seat['out'] == true,
                    left: seat['left'] == true,
                  )
                else if (side < scores.length)
                  Text(
                    'نقاط ${dInt(scores[side])}',
                    style: const TextStyle(color: monitorCream, fontSize: 12),
                  ),
                Text(
                  [
                    '$cards ${chathab ? 'ورقة' : 'حجر'}',
                    if (turn) 'دوره ⏳',
                    if (seat['isBot'] == true) 'آلي',
                    if (seat['away'] == true) 'غايب',
                    if (out) 'طالع',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: monitorCream, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [list][i] as an int, or 0 (per-seat game arrays such as `drunk`).
int _at(Object? list, int i) =>
    list is List && i >= 0 && i < list.length ? dInt(list[i]) : 0;
