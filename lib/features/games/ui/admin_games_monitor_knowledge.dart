import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/chathab_api.dart';
import '../data/tournaments_api.dart';
import 'admin_games_monitor_common.dart';
import 'domino/domino_common.dart';
import 'tournaments/tournament_screens.dart';

/// A knowledge tournament as moderators follow it: players, the bracket and
/// its live matches (tap one to watch it).
class AdminKnowledgeBracketScreen extends ConsumerStatefulWidget {
  const AdminKnowledgeBracketScreen({
    required this.eventId,
    required this.title,
    super.key,
  });

  final int eventId;
  final String title;

  @override
  ConsumerState<AdminKnowledgeBracketScreen> createState() =>
      _AdminKnowledgeBracketScreenState();
}

class _AdminKnowledgeBracketScreenState
    extends ConsumerState<AdminKnowledgeBracketScreen>
    with MonitorPolling {
  Map<String, dynamic>? _view;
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
    try {
      final view = await ref
          .read(chathabApiProvider)
          .monitorEvent('knowledge', widget.eventId);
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: DominoLoad(
      ready: _view != null,
      error: _error,
      onRetry: () => unawaited(refresh()),
      builder: (_) => RefreshIndicator(onRefresh: refresh, child: _body()),
    ),
  );

  Widget _body() {
    final event = dMap(_view!['event']);
    final players = dList(_view!['players']);
    final rounds = dList(dMap(_view!['bracket'])['rounds']);
    final live = {
      for (final id in (_view!['liveMatchIds'] as List? ?? const [])) dInt(id),
    };
    final host = dMap(event['host']);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        DominoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${event['title'] ?? ''}',
                      style: Theme.of(context).textTheme.titleMedium,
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
                  monitorBaghdadText(event['startsAt']),
                  '${players.length} لاعب • 1 ضد 1',
                  if (host.isNotEmpty) 'المنظّم: ${host['name']}',
                  if ('${dMap(event['champion'])['name'] ?? ''}'.isNotEmpty)
                    'البطل: ${dMap(event['champion'])['name']} 🏆',
                ].join('\n'),
              ),
            ],
          ),
        ),
        if (rounds.isEmpty) ...[
          const DominoTitle('المسجلون'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in players) Chip(label: Text('${p['name']}')),
            ],
          ),
        ],
        for (final round in rounds) ...[
          DominoTitle(_roundName(dInt(round['number']), rounds.length)),
          for (final match in dList(round['matches']))
            if (match['teamA'] != null || match['teamB'] != null)
              _match(match, live),
        ],
      ],
    );
  }

  String _roundName(int number, int total) {
    final left = total - number;
    if (left == 0) return 'النهائي';
    if (left == 1) return 'نصف النهائي';
    if (left == 2) return 'ربع النهائي';
    return 'الدور $number';
  }

  Widget _match(Map<String, dynamic> match, Set<int> live) {
    final a = dMap(match['teamA']);
    final b = dMap(match['teamB']);
    final id = dInt(match['id']);
    final winner = dInt(match['winnerTeamId']);
    final isLive = live.contains(id);
    Widget side(Map<String, dynamic> team, int score) => Row(
      children: [
        Expanded(
          child: Text(
            team.isEmpty ? '—' : '${team['name']}',
            style: TextStyle(
              fontWeight: winner != 0 && dInt(team['id']) == winner
                  ? FontWeight.w900
                  : null,
            ),
          ),
        ),
        Text('$score'),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: DominoCard(
        key: ValueKey('knowledge-match-$id'),
        onTap: isLive
            ? () => unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AdminKnowledgeMatchScreen(matchId: id),
                  ),
                ),
              )
            : null,
        child: Column(
          children: [
            if (isLive)
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: MonitorPill(
                  'مباشر',
                  icon: Icons.circle,
                  color: monitorLive,
                ),
              ),
            side(a, dInt(match['scoreA'])),
            side(b, dInt(match['scoreB'])),
            if (b.isEmpty && a.isNotEmpty || a.isEmpty && b.isNotEmpty)
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('تأهل مباشر', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}

/// One knowledge match, live: both sides, the score, the question and how
/// many answered. Team chats stay private.
class AdminKnowledgeMatchScreen extends ConsumerStatefulWidget {
  const AdminKnowledgeMatchScreen({required this.matchId, super.key});

  final int matchId;

  @override
  ConsumerState<AdminKnowledgeMatchScreen> createState() =>
      _AdminKnowledgeMatchScreenState();
}

class _AdminKnowledgeMatchScreenState
    extends ConsumerState<AdminKnowledgeMatchScreen>
    with MonitorPolling {
  Map<String, dynamic>? _view;
  String? _error;

  @override
  Duration get pollEvery => const Duration(seconds: 3);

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
          .monitorRoom('knowledge', widget.matchId);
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('مواجهة #${widget.matchId}')),
    body: DominoLoad(
      ready: _view != null,
      error: _error,
      onRetry: () => unawaited(refresh()),
      builder: (_) => _body(),
    ),
  );

  Widget _body() {
    final match = dMap(_view!['match']);
    final question = dMap(_view!['question']);
    final messages = dList(_view!['messages']);
    Widget side(Map<String, dynamic> s) => Expanded(
      child: DominoCard(
        child: Column(
          children: [
            Text(
              '${s['name']}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            Text(
              '${dInt(s['score'])}',
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
            ),
            Text('جاوب ${dInt(s['answered'])}/${dList(s['members']).length}'),
          ],
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Text(
          '${match['eventTitle'] ?? ''} • ${monitorStatusName(match['status'])}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            side(dMap(match['a'])),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('ضد', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
            side(dMap(match['b'])),
          ],
        ),
        const SizedBox(height: 12),
        if (question.isNotEmpty)
          DominoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'السؤال ${dInt(question['number'])}'
                  '${question['endsInMs'] != null && question['closed'] != true ? ' • باقي ${(dInt(question['endsInMs']) / 1000).ceil()} ث' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text('${question['text'] ?? 'يستعدون للسؤال…'}'),
                for (final option in (question['options'] as List? ?? const []))
                  Text('• $option'),
              ],
            ),
          ),
        if (messages.isNotEmpty) ...[
          const DominoTitle('الدردشة العامة'),
          for (final m in messages) Text('${m['name']}: ${m['body']}'),
        ],
      ],
    );
  }
}

/// Admin: who may organise tournaments (game_tournament_host), and every
/// hosted tournament.
class AdminTournamentHostsScreen extends ConsumerStatefulWidget {
  const AdminTournamentHostsScreen({super.key});

  @override
  ConsumerState<AdminTournamentHostsScreen> createState() =>
      _AdminTournamentHostsScreenState();
}

class _AdminTournamentHostsScreenState
    extends ConsumerState<AdminTournamentHostsScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>>? _hosts;
  List<Map<String, dynamic>> _found = const [];
  String? _error;
  bool _busy = false;
  Timer? _debounce;

  TournamentsApi get _api => ref.read(tournamentsApiProvider).asAdmin();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final hosts = await _api.hosts();
      if (mounted) {
        setState(() {
          _hosts = hosts;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = tournamentErrorText(error));
    }
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final query = text.trim();
      if (query.length < 2 && int.tryParse(query) == null) {
        if (mounted) setState(() => _found = const []);
        return;
      }
      try {
        final rows = await _api.searchUsers(query);
        if (mounted && _search.text.trim() == query) {
          setState(() => _found = rows);
        }
      } catch (_) {
        // Nothing new to show.
      }
    });
  }

  Future<void> _run(
    Future<List<Map<String, dynamic>>> Function() action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final hosts = await action();
      if (mounted) setState(() => _hosts = hosts);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tournamentErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hosts = _hosts;
    final ids = {
      for (final h in hosts ?? const <Map<String, dynamic>>[])
        dInt(h['userId']),
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('منظّمو البطولات'),
        actions: [
          TextButton.icon(
            key: const ValueKey('admin-hosted-tournaments'),
            onPressed: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TournamentHostScreen(admin: true),
                ),
              ),
            ),
            icon: const Icon(Icons.emoji_events_rounded),
            label: const Text('البطولات'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const Text(
              'المنظّم يگدر يسوي بطولات دومينو وچاي وچذب وخريطة المعرفة، ويضيف الناس برقم الحساب أو يدعوهم.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('admin-host-search'),
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'ابحث بالاسم أو رقم الحساب',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: _onSearch,
            ),
            for (final u in _found)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${u['name']}'),
                subtitle: Text('رقم الحساب ${u['userId']}'),
                trailing: ids.contains(dInt(u['userId']))
                    ? const Chip(label: Text('منظّم'))
                    : FilledButton(
                        key: ValueKey('admin-grant-${u['userId']}'),
                        onPressed: _busy
                            ? null
                            : () => unawaited(
                                _run(() => _api.grantHost(dInt(u['userId']))),
                              ),
                        child: const Text('اجعله منظّم'),
                      ),
              ),
            const SizedBox(height: 16),
            const Text(
              'المنظّمون',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            if (hosts == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (hosts != null && hosts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('ما كو منظّمين بعد.'),
              ),
            for (final h in hosts ?? const <Map<String, dynamic>>[])
              ListTile(
                key: ValueKey('admin-host-${h['userId']}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.emoji_events_rounded,
                  color: dominoGold,
                ),
                title: Text('${h['name']}'),
                subtitle: Text('رقم الحساب ${h['userId']}'),
                trailing: IconButton(
                  tooltip: 'شيل الصلاحية',
                  icon: const Icon(
                    Icons.remove_circle_outline,
                    color: Colors.red,
                  ),
                  onPressed: _busy
                      ? null
                      : () => unawaited(
                          _run(() => _api.revokeHost(dInt(h['userId']))),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
