import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/chathab_api.dart';
import 'admin_games_monitor_common.dart';
import 'admin_games_monitor_table.dart';
import 'chathab/chathab_avatar.dart';
import 'domino/domino_common.dart';

/// Admin: one tournament's bracket as a moderator sees it (nobody is "me").
/// Domino rounds are duels (`rounds[].matches`), «چاي وچذب» rounds are tables
/// of up to four (`rounds[].tables`). Any table that was dealt opens the
/// monitor view; live ones are marked.
class AdminMonitorBracketScreen extends ConsumerStatefulWidget {
  const AdminMonitorBracketScreen({
    required this.game,
    required this.eventId,
    this.title = '',
    super.key,
  });

  final String game;
  final int eventId;
  final String title;

  @override
  ConsumerState<AdminMonitorBracketScreen> createState() =>
      _AdminMonitorBracketScreenState();
}

class _AdminMonitorBracketScreenState
    extends ConsumerState<AdminMonitorBracketScreen>
    with MonitorPolling {
  Map<String, dynamic>? _view;
  String? _error;
  int? _round;

  bool get _chathab => widget.game == 'chathab';
  String get _key => _chathab ? 'tables' : 'matches';

  @override
  Duration get pollEvery => const Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
    startPolling();
  }

  @override
  Future<void> refresh() async {
    try {
      final view = await ref
          .read(chathabApiProvider)
          .monitorEvent(widget.game, widget.eventId);
      if (mounted) {
        setState(() {
          _view = view;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = chathabErrorText(error));
    }
  }

  void _openTable(int roomId) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AdminMonitorTableScreen(game: widget.game, roomId: roomId),
      ),
    ),
  );

  Map<String, dynamic> _player(Object? slot) =>
      dList(_view!['players']).where((p) => p['slot'] == slot).firstOrNull ??
      const {};

  @override
  Widget build(BuildContext context) {
    final event = dMap(_view?['event']);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${event['title'] ?? widget.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: DominoLoad(
        ready: _view != null,
        error: _error,
        onRetry: () => unawaited(refresh()),
        builder: (_) {
          final rounds = dList(_view!['rounds']);
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _header(event),
                if (rounds.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'الشجرة تنرسم من تبدي البطولة.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._bracket(rounds),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _header(Map<String, dynamic> event) {
    final champion = dMap(event['champion']);
    final current = '${_view!['currentRound'] ?? ''}';
    return DominoCard(
      color: _chathab ? monitorCoffee : dominoFelt,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: monitorCream, height: 1.4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    monitorBaghdadText(event['startsAt']),
                    style: const TextStyle(color: monitorCream),
                  ),
                ),
                MonitorPill(
                  monitorStatusName(event['status']),
                  color: monitorStatusColor(event['status']),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                '${dInt(event['registered'])} مسجل · ${dInt(event['checkedIn'])} حاضر',
                if (current.isNotEmpty) 'الدور الحالي: $current',
                if ('${event['prize'] ?? ''}'.trim().isNotEmpty)
                  'الجائزة: ${event['prize']} 🎁',
                if ('${champion['name'] ?? ''}'.isNotEmpty)
                  'البطل: ${champion['name']} 🏆',
              ].join('\n'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _bracket(List<Map<String, dynamic>> rounds) {
    final open = rounds.indexWhere(
      (r) => dList(r[_key]).any((t) => t['winnerSlot'] == null),
    );
    final current = open < 0 ? rounds.length - 1 : open;
    final shown = (_round ?? current).clamp(0, rounds.length - 1);
    final last = shown == rounds.length - 1;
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
                  key: ValueKey('monitor-round-$i'),
                  label: Text('${round['label'] ?? ''}'),
                  selected: i == shown,
                  onSelected: (_) => setState(() => _round = i),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      for (final table in dList(rounds[shown][_key]))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _chathab
              ? _chathabTable(table, finalRound: last)
              : _duel(table, finalRound: last),
        ),
    ];
  }

  /// The tap and the «live» line shared by both games.
  Widget _box(
    Map<String, dynamic> table, {
    required bool finalRound,
    required Widget child,
  }) {
    final roomId = dInt(table['roomId']);
    final live = table['live'] == true && roomId > 0;
    final ms = dInt(table['startsInMs']);
    final note = live
        ? (table['lastRound'] == true
              ? 'مباشر · آخر جولة · اضغط للمراقبة'
              : 'مباشر · اضغط للمراقبة')
        : table['bye'] == true
        ? 'عبر بدون لعب'
        : table['walkover'] == true
        ? 'فوز بالغياب'
        : ms > 0
        ? 'تبدأ بعد ${dominoTimeLeft(ms)}'
        : roomId > 0
        ? (_chathab ? 'انتهت · اضغط لمراجعة الدردشة' : 'انتهت · اضغط للمراجعة')
        : '';
    return DominoCard(
      key: ValueKey('monitor-table-${table['idx']}'),
      color: finalRound ? const Color(0xFF3A2A12) : null,
      onTap: roomId > 0 ? () => _openTable(roomId) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child,
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (live) ...[
                    const Icon(Icons.circle, size: 10, color: monitorLive),
                    const SizedBox(width: 6),
                  ],
                  Flexible(child: Text(note, textAlign: TextAlign.center)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _duel(Map<String, dynamic> match, {required bool finalRound}) {
    final decided = match['winnerSlot'] != null;
    Widget side(String key, String score) {
      final s = dMap(match[key]);
      final player = _player(s['slot']);
      final won =
          decided && s['slot'] != null && s['slot'] == match['winnerSlot'];
      return Row(
        children: [
          DominoAvatar(
            person: player['person'],
            imageUrl: player['imageUrl'],
            radius: 15,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.isEmpty ? 'بانتظار الفائز' : '${s['name'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: won ? FontWeight.w700 : null,
                // The side that went out stays readable, just dimmer.
                color: decided && !won
                    ? monitorCream.withValues(alpha: 0.6)
                    : null,
              ),
            ),
          ),
          if (won)
            const Icon(Icons.emoji_events_rounded, size: 18, color: dominoGold),
          if (s.isNotEmpty && (decided || match['live'] == true))
            Text(' ${dInt(match[score])}'),
        ],
      );
    }

    return _box(
      match,
      finalRound: finalRound,
      child: Column(
        children: [
          side('a', 'scoreA'),
          const Divider(height: 14),
          side('b', 'scoreB'),
        ],
      ),
    );
  }

  Widget _chathabTable(Map<String, dynamic> table, {required bool finalRound}) {
    final players = dList(table['players']);
    final decided = table['winnerSlot'] != null;
    return _box(
      table,
      finalRound: finalRound,
      child: Column(
        children: [
          for (final p in players)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  ChathabAvatar(
                    person: _player(p['slot'])['person'],
                    imageUrl: '${_player(p['slot'])['imageUrl'] ?? ''}',
                    radius: 15,
                    out: decided && p['winner'] != true,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${p['name'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: p['winner'] == true
                            ? FontWeight.w700
                            : null,
                      ),
                    ),
                  ),
                  if (p['winner'] == true)
                    const Icon(
                      Icons.emoji_events_rounded,
                      size: 18,
                      color: dominoGold,
                    )
                  else if (p['drunk'] != null)
                    MonitorGlasses(
                      dInt(p['drunk']),
                      out: p['out'] == true,
                      left: p['left'] == true,
                    ),
                ],
              ),
            ),
          if (players.isEmpty) const Text('بانتظار الفائزين'),
        ],
      ),
    );
  }
}
