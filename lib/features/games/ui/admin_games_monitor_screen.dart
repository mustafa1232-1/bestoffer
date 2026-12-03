import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/chathab_api.dart';
import 'admin_games_monitor_bracket.dart';
import 'admin_games_monitor_common.dart';
import 'admin_games_monitor_knowledge.dart';
import 'admin_games_monitor_table.dart';
import 'chathab/chathab_avatar.dart';
import 'chathab/chathab_cards.dart';
import 'domino/domino_common.dart';

/// Admin: watch over the games (permission `games.monitor`). Game cards →
/// that game's tournaments and live tables → the bracket → one table with its
/// chat, reports, mute and listen-only voice. docs/chathab_spec.md section 3.
///
/// Moderators look like a guest of the stands: never a hand, never a seat.
class AdminGamesMonitorScreen extends ConsumerStatefulWidget {
  const AdminGamesMonitorScreen({super.key});

  @override
  ConsumerState<AdminGamesMonitorScreen> createState() =>
      _AdminGamesMonitorScreenState();
}

class _AdminGamesMonitorScreenState
    extends ConsumerState<AdminGamesMonitorScreen>
    with MonitorPolling {
  List<Map<String, dynamic>>? _games;
  String? _error;

  @override
  Duration get pollEvery => const Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
    startPolling();
  }

  @override
  Future<void> refresh() async {
    try {
      final games = await ref.read(chathabApiProvider).monitorGames();
      if (mounted) {
        setState(() {
          _games = games;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = chathabErrorText(error));
    }
  }

  void _open(Map<String, dynamic> game) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdminMonitorEventsScreen(
          game: '${game['game']}',
          title: '${game['title'] ?? monitorGameNames[game['game']] ?? ''}',
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('مراقبة الألعاب'),
      actions: [
        IconButton(
          key: const ValueKey('monitor-tournament-hosts'),
          tooltip: 'منظّمو البطولات',
          onPressed: () => unawaited(
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AdminTournamentHostsScreen(),
              ),
            ),
          ),
          icon: const Icon(Icons.manage_accounts_rounded),
        ),
      ],
    ),
    body: DominoLoad(
      ready: _games != null,
      error: _error,
      onRetry: () => unawaited(refresh()),
      builder: (_) => RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const _Notice(),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                // Two cards side by side when there is room, else stacked.
                final two = box.maxWidth >= 520;
                final width = two ? (box.maxWidth - 12) / 2 : box.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final game in _games!)
                      SizedBox(
                        width: width,
                        child: _GameCard(game: game, onTap: () => _open(game)),
                      ),
                  ],
                );
              },
            ),
            if (_games!.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'ما كو ألعاب للمراقبة.',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Monitoring is disclosed, never secret: say so to the moderator too.
class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: dominoGold.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(14),
    ),
    child: const Row(
      children: [
        Icon(Icons.shield_moon_rounded, color: Color(0xFFB4862F)),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'اللاعبين بطاولات البطولات والطاولات العامة يعرفون إنها مراقبة. '
            'كل مشاهدة واستماع يتسجل باسمك.',
          ),
        ),
      ],
    ),
  );
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.game, required this.onTap});

  final Map<String, dynamic> game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final id = '${game['game']}';
    final live = dInt(game['liveTables']);
    final active = dInt(game['activeEvents']);
    final upcoming = dInt(game['upcomingEvents']);
    return Material(
      key: ValueKey('monitor-game-$id'),
      color: id == 'domino'
          ? dominoFelt
          : id == 'knowledge'
          ? const Color(0xFF174C3A)
          : monitorCoffee,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 76,
                child: id == 'domino'
                    ? const _DominoArt()
                    : id == 'knowledge'
                    ? const Icon(
                        Icons.explore_rounded,
                        size: 64,
                        color: monitorCream,
                      )
                    : const _ChathabArt(),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${game['title'] ?? monitorGameNames[id] ?? id}',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: monitorCream,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        MonitorPill(
                          '$live طاولة مباشرة',
                          icon: Icons.circle,
                          color: live > 0 ? monitorLive : monitorCream,
                        ),
                        MonitorPill('$active بطولة جارية', color: dominoGold),
                        MonitorPill('$upcoming قادمة', color: monitorCream),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left_rounded, color: monitorCream),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two tiles leaning on each other: «دومينو» at a glance.
class _DominoArt extends StatelessWidget {
  const _DominoArt();

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Transform.rotate(angle: -0.25, child: const _Tile(top: 6, bottom: 3)),
      Transform.translate(
        offset: const Offset(16, 6),
        child: Transform.rotate(
          angle: 0.2,
          child: const _Tile(top: 5, bottom: 1),
        ),
      ),
    ],
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.top, required this.bottom});

  final int top;
  final int bottom;

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 58,
    decoration: BoxDecoration(
      color: const Color(0xFFFBF6EA),
      borderRadius: BorderRadius.circular(6),
      boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
    ),
    child: CustomPaint(painter: _PipsPainter(top, bottom)),
  );
}

class _PipsPainter extends CustomPainter {
  const _PipsPainter(this.top, this.bottom);

  final int top;
  final int bottom;

  // Pip spots of a 3×3 grid, per value.
  static const _spots = {
    0: <int>[],
    1: [4],
    2: [0, 8],
    3: [0, 4, 8],
    4: [0, 2, 6, 8],
    5: [0, 2, 4, 6, 8],
    6: [0, 2, 3, 5, 6, 8],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final half = size.height / 2;
    canvas.drawLine(
      Offset(4, half),
      Offset(size.width - 4, half),
      Paint()
        ..color = Colors.black26
        ..strokeWidth = 1.2,
    );
    final pip = Paint()..color = const Color(0xFF2A1A10);
    void face(int value, double y0) {
      for (final s in _spots[value]!) {
        final x = size.width * (0.25 + 0.25 * (s % 3));
        final y = y0 + half * (0.25 + 0.25 * (s ~/ 3));
        canvas.drawCircle(Offset(x, y), 2.6, pip);
      }
    }

    face(top, 0);
    face(bottom, half);
  }

  @override
  bool shouldRepaint(_PipsPainter old) =>
      old.top != top || old.bottom != bottom;
}

/// A small fan of «چاي وچذب» cards: ميمو, الباشا, الست.
class _ChathabArt extends StatelessWidget {
  const _ChathabArt();

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      for (final (i, kind) in const ['ace', 'king', 'queen'].indexed)
        Transform.translate(
          offset: Offset((i - 1) * 16, i == 1 ? -4 : 2),
          child: Transform.rotate(
            angle: (i - 1) * 0.28,
            child: ChathabCard(kind: kind, width: 34),
          ),
        ),
    ],
  );
}

/// One game: its tournaments (newest first) and its live public tables.
class AdminMonitorEventsScreen extends ConsumerStatefulWidget {
  const AdminMonitorEventsScreen({
    required this.game,
    required this.title,
    super.key,
  });

  final String game;
  final String title;

  @override
  ConsumerState<AdminMonitorEventsScreen> createState() =>
      _AdminMonitorEventsScreenState();
}

class _AdminMonitorEventsScreenState
    extends ConsumerState<AdminMonitorEventsScreen>
    with MonitorPolling {
  List<Map<String, dynamic>>? _events;
  List<Map<String, dynamic>> _live = const [];
  String? _error;

  @override
  Duration get pollEvery => const Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
    startPolling();
  }

  @override
  Future<void> refresh() async {
    final api = ref.read(chathabApiProvider);
    try {
      final events = await api.monitorEvents(widget.game);
      final live = await api.monitorLive(widget.game);
      if (mounted) {
        setState(() {
          _events = events;
          _live = live;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = chathabErrorText(error));
    }
  }

  void _push(Widget screen) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('مراقبة ${widget.title}')),
    body: DominoLoad(
      ready: _events != null,
      error: _error,
      onRetry: () => unawaited(refresh()),
      builder: (_) => RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            const DominoTitle('البطولات'),
            if (_events!.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('ما كو بطولات بعد.', textAlign: TextAlign.center),
              ),
            for (final event in _events!) _event(event),
            const DominoTitle('الطاولات المباشرة'),
            if (_live.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'ما كو طاولة عامة شغالة هسة.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final table in _live) _table(table),
          ],
        ),
      ),
    ),
  );

  Widget _event(Map<String, dynamic> event) {
    final status = event['status'];
    final champion = dMap(event['champion']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DominoCard(
        key: ValueKey('monitor-event-${event['id']}'),
        onTap: () => _push(
          widget.game == 'knowledge'
              ? AdminKnowledgeBracketScreen(
                  eventId: dInt(event['id']),
                  title: '${event['title'] ?? ''}',
                )
              : AdminMonitorBracketScreen(
                  game: widget.game,
                  eventId: dInt(event['id']),
                  title: '${event['title'] ?? ''}',
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.emoji_events_rounded, color: dominoGold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${event['title'] ?? ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                MonitorPill(
                  monitorStatusName(status),
                  color: monitorStatusColor(status),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                monitorBaghdadText(event['startsAt']),
                '${dInt(event['registered'])} مسجل من ${dInt(event['maxPlayers'])}'
                    '${status == 'open' ? '' : ' · ${dInt(event['checkedIn'])} حاضر'}',
                if ('${champion['name'] ?? ''}'.isNotEmpty)
                  'البطل: ${champion['name']} 🏆',
              ].where((l) => l.isNotEmpty).join('\n'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _table(Map<String, dynamic> table) {
    final roomId = dInt(table['roomId']);
    final cup = table['visibility'] == 'cup';
    final players = dList(table['players']);
    final chathab = widget.game == 'chathab';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DominoCard(
        key: ValueKey('monitor-live-$roomId'),
        onTap: () => _push(
          widget.game == 'knowledge'
              ? AdminKnowledgeMatchScreen(matchId: roomId)
              : AdminMonitorTableScreen(game: widget.game, roomId: roomId),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      const MonitorPill(
                        'مباشر',
                        icon: Icons.circle,
                        color: monitorLive,
                      ),
                      MonitorPill(
                        cup ? 'طاولة بطولة' : 'طاولة عامة',
                        color: cup ? dominoGold : null,
                      ),
                      Text('#$roomId'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final p in players)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            chathab
                                ? ChathabAvatar(person: p['person'], radius: 13)
                                : DominoAvatar(
                                    person: p['person'],
                                    isBot: p['isBot'] == true,
                                    radius: 13,
                                  ),
                            const SizedBox(width: 4),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 110),
                              child: Text(
                                '${p['name'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.visibility_rounded),
          ],
        ),
      ),
    );
  }
}
