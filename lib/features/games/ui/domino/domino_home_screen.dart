import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/domino_api.dart';
import 'domino_common.dart';
import 'domino_cup_screen.dart';
import 'domino_event_screen.dart';
import 'domino_history_screen.dart';
import 'domino_home_play.dart';
import 'domino_home_profile.dart';
import 'domino_home_social.dart';
import 'domino_league_screen.dart';
import 'domino_person_picker.dart';
import 'domino_room_screen.dart';
import 'domino_scene_view.dart';

class DominoHomeScreen extends ConsumerStatefulWidget {
  const DominoHomeScreen({
    this.inviteRoomId,
    this.sceneBuilder = buildDominoScene,
    super.key,
  });

  /// The table a notification invited to; asked about once loaded.
  final int? inviteRoomId;
  final DominoSceneBuilder sceneBuilder;

  @override
  ConsumerState<DominoHomeScreen> createState() => _DominoHomeScreenState();
}

class _DominoHomeScreenState extends ConsumerState<DominoHomeScreen> {
  Map<String, dynamic>? _home;
  List<Map<String, dynamic>> _live = const [];
  List<Map<String, dynamic>> _friends = const [];
  final _dismissed = <int>{};
  late int _inviteRoomId = widget.inviteRoomId ?? 0;
  String? _error;
  bool _busy = false;

  DominoApi get _api => ref.read(dominoApiProvider);
  Map<String, dynamic>? get _profile {
    final profile = _home?['profile'];
    return profile is Map ? Map<String, dynamic>.from(profile) : null;
  }

  /// Declined here, or already seated at it.
  List<Map<String, dynamic>> get _invites => [
    for (final invite in dList(_home?['invites']))
      if (!_dismissed.contains(dInt(invite['roomId'])) &&
          dInt(invite['roomId']) != dInt(_home?['activeRoomId']))
        invite,
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    unawaited(_loadPeople());
    try {
      final home = await _api.home();
      if (!mounted) return;
      setState(() {
        _home = home;
        _error = null;
      });
      unawaited(_askInvite());
    } catch (error) {
      if (mounted) setState(() => _error = dominoErrorText(error));
    }
  }

  /// Extras: the game is playable without them.
  Future<void> _loadPeople() async {
    await Future.wait([
      _quiet(_api.live, (rows) => _live = rows),
      _quiet(_api.friends, (rows) => _friends = rows),
    ]);
  }

  Future<void> _quiet(
    Future<List<Map<String, dynamic>>> Function() run,
    void Function(List<Map<String, dynamic>> rows) set,
  ) async {
    try {
      final rows = await run();
      if (mounted) setState(() => set(rows));
    } catch (_) {
      // The list keeps what it had.
    }
  }

  /// A tapped notification: one question, then the table.
  Future<void> _askInvite() async {
    final roomId = _inviteRoomId;
    if (roomId <= 0) return;
    _inviteRoomId = 0;
    if (roomId == dInt(_home?['activeRoomId'])) {
      return _enter(() => _api.snapshot(roomId));
    }
    final invite = _invites
        .where((row) => dInt(row['roomId']) == roomId)
        .firstOrNull;
    if (invite == null) return _say('انتهت هذه الدعوة.');
    final join = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('دعوة دومينو'),
        content: Text('${invite['fromName'] ?? 'صديقك'} يدعوك إلى طاولته.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('لاحقًا'),
          ),
          FilledButton(
            key: const ValueKey('domino-invite-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('انضم'),
          ),
        ],
      ),
    );
    if (join == true && mounted) await _accept(invite);
  }

  Future<void> _accept(Map<String, dynamic> invite) =>
      _enter(() => _api.join('${invite['code'] ?? ''}'));

  Future<void> _dismiss(Map<String, dynamic> invite) async {
    final roomId = dInt(invite['roomId']);
    setState(() => _dismissed.add(roomId));
    try {
      await _api.dismissInvite(roomId);
    } catch (_) {
      // Hidden here; the server lets it expire.
    }
  }

  Future<void> _enter(
    Future<Map<String, dynamic>> Function() open, {
    bool watch = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final state = await open();
      if (!mounted) return;
      await _push(
        DominoRoomScreen(
          initial: state,
          profile: _profile,
          watch: watch,
          sceneBuilder: widget.sceneBuilder,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _say(dominoErrorText(error));
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) unawaited(_load());
  }

  /// A private table with the invitation already on its way.
  Future<Map<String, dynamic>> _tableWith(int userId) async {
    final messenger = ScaffoldMessenger.of(context);
    final state = await _api.createRoom(
      mode: 'duel',
      visibility: 'private',
      target: 101,
      botLevel: 2,
    );
    try {
      await _api.invite(dInt(dMap(state['room'])['id']), userId);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(dominoErrorText(error))));
    }
    return state;
  }

  Future<void> _claim(Future<Map<String, dynamic>> Function() run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final out = await run();
      if (!mounted) return;
      final reward = dMap(out['reward']);
      final items = [
        for (final item in dList(reward['unlocked'])) '${item['name']}',
      ];
      setState(() => _home = {...?_home, 'profile': out['profile']});
      _say(
        [
          '+${dInt(reward['gained'])} خبرة',
          if (reward['leveledUp'] == true)
            'صعدت للمستوى ${dInt(reward['level'])}',
          if (items.isNotEmpty) 'فتحت: ${items.join('، ')}',
        ].join(' • '),
      );
    } catch (error) {
      if (!mounted) return;
      _say(dominoErrorText(error));
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick(String person) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final profile = await _api.equip('person', person);
      if (mounted) setState(() => _home = {...?_home, 'profile': profile});
    } catch (error) {
      if (mounted) _say(dominoErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('دومينو'),
      actions: [
        // Learning needs no server, so it stays open when the lobby does not.
        if (_home == null && _error != null)
          IconButton(
            key: const ValueKey('domino-tutorial-offline'),
            tooltip: 'تعلّم اللعب',
            onPressed: () => unawaited(
              _push(
                DominoRoomScreen.tutorial(sceneBuilder: widget.sceneBuilder),
              ),
            ),
            icon: const Icon(Icons.school_rounded),
          ),
        IconButton(
          key: const ValueKey('domino-history'),
          tooltip: 'سجل ألعابي',
          onPressed: () => unawaited(_push(const DominoHistoryScreen())),
          icon: const Icon(Icons.history_rounded),
        ),
      ],
    ),
    body: DominoLoad(
      ready: _home != null,
      error: _error,
      onRetry: () => unawaited(_load()),
      builder: (_) =>
          RefreshIndicator(onRefresh: _load, child: _content(_home!)),
    ),
  );

  Widget _content(Map<String, dynamic> home) {
    final profile = _profile ?? const <String, dynamic>{};
    final active = dInt(home['activeRoomId']);
    final cupId = dInt(dMap(home['cup'])['id']);
    final league = dMap(home['league']);
    final invites = _invites;
    final board = dList(home['leaderboard']);
    final event = dMap(home['event']);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (invites.isNotEmpty)
          DominoInvites(
            invites: invites,
            onAccept: _busy ? null : (i) => unawaited(_accept(i)),
            onDismiss: (i) => unawaited(_dismiss(i)),
          ),
        if (event.isNotEmpty) ...[
          DominoEventCard(
            event: event,
            onTap: _busy
                ? null
                : () => unawaited(
                    _push(
                      DominoEventScreen(
                        eventId: dInt(event['id']),
                        profile: _profile,
                        sceneBuilder: widget.sceneBuilder,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 12),
        ],
        DominoLevelCard(profile: profile),
        if (profile['gift'] is Map) ...[
          const SizedBox(height: 12),
          DominoDailyGift(
            gift: dMap(profile['gift']),
            onClaim: _busy ? null : () => unawaited(_claim(_api.claimGift)),
          ),
        ],
        const SizedBox(height: 16),
        if (active > 0)
          FilledButton.icon(
            key: const ValueKey('domino-resume'),
            style: dominoBigButton,
            onPressed: _busy
                ? null
                : () => unawaited(_enter(() => _api.snapshot(active))),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('أكمل لعبتك الجارية'),
          )
        else
          DominoPlay(
            busy: _busy,
            api: _api,
            onEnter: (open) => unawaited(_enter(open)),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('domino-tutorial'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: _busy
              ? null
              : () => unawaited(
                  _push(
                    DominoRoomScreen.tutorial(
                      profile: _profile,
                      sceneBuilder: widget.sceneBuilder,
                    ),
                  ),
                ),
          icon: const Icon(Icons.school_rounded),
          label: const Text('تعلّم اللعب'),
        ),
        const SizedBox(height: 16),
        DominoCupCard(
          joined: cupId > 0,
          onTap: _busy
              ? null
              : () => unawaited(
                  _push(
                    DominoCupScreen(
                      cupId: cupId > 0 ? cupId : null,
                      profile: _profile,
                      sceneBuilder: widget.sceneBuilder,
                    ),
                  ),
                ),
        ),
        if (league.isNotEmpty) ...[
          const SizedBox(height: 10),
          DominoLeagueCard(
            league: league,
            onTap: () => unawaited(_push(const DominoLeagueScreen())),
          ),
        ],
        DominoPersonPicker(
          profile: profile,
          onPick: _busy ? null : (id) => unawaited(_pick(id)),
        ),
        if (_friends.isNotEmpty)
          DominoFriends(
            friends: _friends,
            onInvite: _busy || active > 0
                ? null
                : (id) => unawaited(_enter(() => _tableWith(id))),
          ),
        if (_live.isNotEmpty)
          DominoLiveTables(
            tables: _live,
            onWatch: _busy
                ? null
                : (id) => unawaited(_enter(() => _api.watch(id), watch: true)),
          ),
        if (profile['tasks'] is List) ...[
          const SizedBox(height: 22),
          DominoTasks(
            tasks: dList(profile['tasks']),
            onClaim: _busy
                ? null
                : (id) => unawaited(_claim(() => _api.claimTask(id))),
          ),
        ],
        const SizedBox(height: 22),
        DominoGifts(profile: profile),
        if (profile['badges'] is List) ...[
          const SizedBox(height: 22),
          DominoBadges(badges: dList(profile['badges'])),
        ],
        if (board.isNotEmpty) ...[
          const DominoTitle('الأوائل'),
          for (final (i, row) in board.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text('${i + 1}')),
              title: Text(
                '${row['name'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text('${dInt(row['wins'])} فوز'),
              trailing: Text('مستوى ${dInt(row['level'])}'),
            ),
        ],
      ],
    );
  }
}
