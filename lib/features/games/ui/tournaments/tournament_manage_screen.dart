import 'dart:async';

import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/tournaments_api.dart';
import '../admin_games_monitor_bracket.dart';
import '../admin_games_monitor_knowledge.dart';
import '../domino/domino_common.dart';
import 'tournament_chat_screen.dart';
import 'tournament_screens.dart';

/// A host's page for one tournament: who is in, add by account number, find
/// anyone by name and invite them, pair 2 v 2 domino teams, start or cancel.
class TournamentManageScreen extends ConsumerStatefulWidget {
  const TournamentManageScreen({
    required this.game,
    required this.eventId,
    this.admin = false,
    super.key,
  });

  final String game;
  final int eventId;
  final bool admin;

  @override
  ConsumerState<TournamentManageScreen> createState() =>
      _TournamentManageScreenState();
}

class _TournamentManageScreenState
    extends ConsumerState<TournamentManageScreen> {
  final _byId = TextEditingController();
  final _search = TextEditingController();
  Map<String, dynamic>? _view;
  List<Map<String, dynamic>> _found = const [];
  String? _error;
  bool _busy = false;
  Timer? _debounce;
  Timer? _poll;

  TournamentsApi get _api {
    final api = ref.read(tournamentsApiProvider);
    return widget.admin ? api.asAdmin() : api;
  }

  Map<String, dynamic> get _event => dMap(_view?['event']);
  String get _status => '${_event['status'] ?? ''}';
  bool get _open => const ['open', 'checkin', 'registration'].contains(_status);
  bool get _teams => widget.game == 'domino' && dInt(_event['teamSize']) == 2;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // The draw and the rounds move on their own: keep the page fresh.
    _poll = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_load()),
    );
  }

  @override
  void dispose() {
    _byId.dispose();
    _search.dispose();
    _debounce?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final view = await _api.view(widget.game, widget.eventId);
      if (mounted) {
        setState(() {
          _view = view;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = tournamentErrorText(error));
    }
  }

  Future<void> _run(
    Future<Map<String, dynamic>> Function() action, {
    String? done,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final out = await action();
      if (!mounted) return;
      if (out['event'] != null && out['players'] != null) {
        setState(() => _view = out);
      } else {
        await _load();
      }
      if (done != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tournamentErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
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
        // A failed search just shows nothing new.
      }
    });
  }

  Future<void> _addById() async {
    final id = int.tryParse(_byId.text.trim());
    if (id == null || id <= 0) return;
    await _run(
      () => _api.addPlayer(widget.game, widget.eventId, id),
      done: 'انضاف اللاعب ✅',
    );
    _byId.clear();
  }

  Future<void> _confirm(
    String title,
    String body,
    Future<void> Function() action,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('نعم'),
          ),
        ],
      ),
    );
    if (ok == true) await action();
  }

  /// Admin only: sets (or clears) the tournament's prize.
  Future<void> _editPrize() async {
    final prize = await showDialog<String>(
      context: context,
      builder: (_) => _PrizeDialog(initial: '${_event['prize'] ?? ''}'),
    );
    if (prize == null || !mounted) return;
    await _run(
      () => _api.setPrize(widget.game, widget.eventId, prize),
      done: prize.isEmpty ? 'انشالت الجائزة' : 'انحفظت الجائزة 🎁',
    );
  }

  Future<void> _choosePartner(
    Map<String, dynamic> player,
    List<Map<String, dynamic>> players,
  ) async {
    final me = dInt(player['userId']);
    final free = players
        .where((p) => dInt(p['userId']) != me && p['partnerUserId'] == null)
        .toList();
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              'شريك ${player['name']}',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            subtitle: const Text('اللي ما له شريك تختاره القرعة'),
          ),
          if (player['partnerUserId'] != null)
            ListTile(
              leading: const Icon(Icons.link_off_rounded),
              title: const Text('فك الشراكة'),
              onTap: () => Navigator.pop(context, 0),
            ),
          for (final p in free)
            ListTile(
              leading: const Icon(Icons.person_add_alt_1_rounded),
              title: Text('${p['name']}'),
              subtitle: Text('رقم الحساب ${p['userId']}'),
              onTap: () => Navigator.pop(context, dInt(p['userId'])),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await _run(
      () => _api.pair(widget.eventId, me, picked == 0 ? null : picked),
      done: picked == 0 ? 'انفكّت الشراكة' : 'صاروا فريق واحد 🤝',
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final tokens = context.maslakiTokens;
    final players = dList(view?['players']);
    final invites = dList(view?['invites']);
    final nameOf = {for (final p in players) dInt(p['userId']): '${p['name']}'};
    final inPlayers = {for (final p in players) dInt(p['userId'])};
    final pending = {
      for (final i in invites)
        if (i['status'] == 'pending') dInt(i['userId']),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text('${_event['title'] ?? 'البطولة'}'),
        actions: [
          TournamentChatButton(
            game: widget.game,
            eventId: widget.eventId,
            title: '${_event['title'] ?? ''}',
            admin: widget.admin,
          ),
          IconButton(
            onPressed: () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تحديث',
          ),
        ],
      ),
      body: view == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${tournamentGameTitle(widget.game)}${_teams
                                ? ' • فرق 2 ضد 2'
                                : widget.game == 'chathab'
                                ? ' • طاولات 4'
                                : ' • 1 ضد 1'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${tournamentStatusText(_status)} • ${tournamentWhen(_event['startsAt'])}',
                          ),
                          Text(
                            'المسجّلون: ${dInt(_event['registered'])} من ${dInt(_event['maxPlayers'])}'
                            '${_event['checkedIn'] != null && widget.game != 'knowledge' ? ' • أكّدوا الحضور: ${dInt(_event['checkedIn'])}' : ''}',
                          ),
                          if (_event['inviteOnly'] == true)
                            Text(
                              'بالدعوات فقط',
                              style: TextStyle(color: tokens.textSecondary),
                            ),
                          // The prize: set by the admin only; a host just sees it.
                          Row(
                            children: [
                              const Icon(Icons.card_giftcard_rounded, size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${_event['prize'] ?? ''}'.trim().isEmpty
                                      ? (widget.admin
                                            ? 'الجائزة: لم تُحدَّد بعد'
                                            : 'الجائزة: يحددها الأدمن')
                                      : 'الجائزة: ${_event['prize']}',
                                  key: const ValueKey('tournament-prize-text'),
                                ),
                              ),
                              if (widget.admin && _status != 'cancelled')
                                TextButton(
                                  key: const ValueKey('tournament-prize-edit'),
                                  onPressed: _busy
                                      ? null
                                      : () => unawaited(_editPrize()),
                                  child: const Text('حدّد الجائزة'),
                                ),
                            ],
                          ),
                          if (dMap(_event['champion']).isNotEmpty &&
                              '${dMap(_event['champion'])['name']}'.isNotEmpty)
                            Text(
                              '🏆 البطل: ${dMap(_event['champion'])['name']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                key: const ValueKey('tournament-open-event'),
                                onPressed: () => unawaited(
                                  // An admin is not a player of an invite-only
                                  // event: they follow it in the games monitor.
                                  widget.admin
                                      ? Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                widget.game == 'knowledge'
                                                ? AdminKnowledgeBracketScreen(
                                                    eventId: widget.eventId,
                                                    title:
                                                        '${_event['title'] ?? ''}',
                                                  )
                                                : AdminMonitorBracketScreen(
                                                    game: widget.game,
                                                    eventId: widget.eventId,
                                                    title:
                                                        '${_event['title'] ?? ''}',
                                                  ),
                                          ),
                                        )
                                      : openTournamentEvent(
                                          context,
                                          widget.game,
                                          widget.eventId,
                                        ),
                                ),
                                icon: const Icon(Icons.account_tree_rounded),
                                label: const Text('الشجرة والجداول'),
                              ),
                              if (widget.game == 'knowledge' &&
                                  _status == 'registration')
                                FilledButton.icon(
                                  key: const ValueKey('tournament-start'),
                                  onPressed: _busy
                                      ? null
                                      : () => unawaited(
                                          _confirm(
                                            'تبدأ القرعة؟',
                                            'تتوزع المواجهات هسة ويبدأ اللعب.',
                                            () => _run(
                                              () => _api.start(
                                                widget.game,
                                                widget.eventId,
                                              ),
                                              done: 'بدأت البطولة',
                                            ),
                                          ),
                                        ),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('ابدأ القرعة'),
                                ),
                              if (_open)
                                TextButton.icon(
                                  key: const ValueKey('tournament-cancel'),
                                  onPressed: _busy
                                      ? null
                                      : () => unawaited(
                                          _confirm(
                                            'تلغي البطولة؟',
                                            'ينبلغ كل المسجلين وما يصير ترجعها.',
                                            () => _run(
                                              () => _api.cancel(
                                                widget.game,
                                                widget.eventId,
                                              ),
                                              done: 'أُلغيت البطولة',
                                            ),
                                          ),
                                        ),
                                  icon: const Icon(
                                    Icons.cancel_outlined,
                                    color: Colors.red,
                                  ),
                                  label: const Text(
                                    'إلغاء',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_open) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'إضافة برقم الحساب',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('tournament-add-id'),
                            controller: _byId,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              hintText: 'رقم حساب اللاعب (ID)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onSubmitted: (_) => unawaited(_addById()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey('tournament-add-id-submit'),
                          onPressed: _busy ? null : () => unawaited(_addById()),
                          child: const Text('أضف'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'ادعُ أي شخص (حتى لو مو صديقك)',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const ValueKey('tournament-search'),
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
                        key: ValueKey('found-${u['userId']}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(
                          child: Icon(Icons.person_rounded),
                        ),
                        title: Text('${u['name']}'),
                        subtitle: Text('رقم الحساب ${u['userId']}'),
                        trailing: inPlayers.contains(dInt(u['userId']))
                            ? const Chip(label: Text('مسجّل'))
                            : pending.contains(dInt(u['userId']))
                            ? const Chip(label: Text('مدعو'))
                            : Wrap(
                                spacing: 4,
                                children: [
                                  TextButton(
                                    key: ValueKey(
                                      'found-invite-${u['userId']}',
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () => unawaited(
                                            _run(
                                              () => _api.invite(
                                                widget.game,
                                                widget.eventId,
                                                dInt(u['userId']),
                                              ),
                                              done: 'انبعثت الدعوة ✉️',
                                            ),
                                          ),
                                    child: const Text('ادعُ'),
                                  ),
                                  TextButton(
                                    key: ValueKey('found-add-${u['userId']}'),
                                    onPressed: _busy
                                        ? null
                                        : () => unawaited(
                                            _run(
                                              () => _api.addPlayer(
                                                widget.game,
                                                widget.eventId,
                                                dInt(u['userId']),
                                              ),
                                              done: 'انضاف ✅',
                                            ),
                                          ),
                                    child: const Text('أضف'),
                                  ),
                                ],
                              ),
                      ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'اللاعبون (${players.length})',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  if (_teams && _open)
                    Text(
                      'اضغط على لاعب حتى تختار شريكه. اللي ما له شريك تختاره القرعة.',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                  for (final p in players)
                    ListTile(
                      key: ValueKey('player-${p['userId']}'),
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: p['checkedIn'] == true
                            ? const Color(0xFF2E7D4F)
                            : null,
                        child: Icon(
                          p['checkedIn'] == true
                              ? Icons.check_rounded
                              : Icons.person_rounded,
                          color: p['checkedIn'] == true ? Colors.white : null,
                        ),
                      ),
                      title: Text('${p['name']}'),
                      subtitle: Text(
                        [
                          'رقم الحساب ${p['userId']}',
                          if (_teams && p['partnerUserId'] != null)
                            'الشريك: ${nameOf[dInt(p['partnerUserId'])] ?? p['partnerUserId']}',
                          if (p['out'] == true) 'خرج',
                        ].join(' • '),
                      ),
                      onTap: _teams && _open
                          ? () => unawaited(_choosePartner(p, players))
                          : null,
                      trailing: _open
                          ? IconButton(
                              tooltip: 'شيله',
                              icon: const Icon(
                                Icons.person_remove_alt_1_outlined,
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(
                                      _confirm(
                                        'تشيل ${p['name']}؟',
                                        'ينشال من قائمة البطولة.',
                                        () => _run(
                                          () => _api.removePlayer(
                                            widget.game,
                                            widget.eventId,
                                            dInt(p['userId']),
                                          ),
                                        ),
                                      ),
                                    ),
                            )
                          : null,
                    ),
                  if (invites.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'الدعوات',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    for (final i in invites)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${i['name']}'),
                        subtitle: Text(switch ('${i['status']}') {
                          'pending' => 'تنتظر الرد',
                          'accepted' => 'قبل ✅',
                          'declined' => 'اعتذر',
                          _ => 'ملغاة',
                        }),
                        trailing: i['status'] == 'pending' && _open
                            ? TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => unawaited(
                                        _run(
                                          () => _api.cancelInvite(
                                            widget.game,
                                            widget.eventId,
                                            dInt(i['userId']),
                                          ),
                                        ),
                                      ),
                                child: const Text('اسحبها'),
                              )
                            : null,
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// The admin's prize editor; owns its text field for as long as it is shown.
class _PrizeDialog extends StatefulWidget {
  const _PrizeDialog({required this.initial});

  final String initial;

  @override
  State<_PrizeDialog> createState() => _PrizeDialogState();
}

class _PrizeDialogState extends State<_PrizeDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('جائزة البطولة'),
    content: TextField(
      key: const ValueKey('tournament-prize-field'),
      controller: _controller,
      maxLength: 120,
      autofocus: true,
      decoration: const InputDecoration(
        hintText: 'مثلاً: كأس وميداليات للفريق الفائز',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('رجوع'),
      ),
      FilledButton(
        key: const ValueKey('tournament-prize-save'),
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('احفظ'),
      ),
    ],
  );
}
