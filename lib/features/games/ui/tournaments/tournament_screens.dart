import 'dart:async';

import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/home_banner_api.dart';
import '../../data/tournaments_api.dart';
import '../chathab/chathab_event_screen.dart';
import '../domino/domino_common.dart';
import '../domino/domino_event_screen.dart';
import '../home_banner_screens.dart';
import '../knowledge_game_screen.dart';
import 'tournament_manage_screen.dart';

/// Opens an event the way its players see it.
Future<void> openTournamentEvent(
  BuildContext context,
  String game,
  int eventId,
) => switch (game) {
  'domino' => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DominoEventScreen(eventId: eventId),
    ),
  ),
  'chathab' => openChathabEvent(context, eventId),
  _ => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const KnowledgeGameScreen())),
};

String tournamentWhen(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (at == null) return 'بدون موعد';
  const days = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final m = at.minute.toString().padLeft(2, '0');
  return '${days[at.weekday - 1]} ${at.day}/${at.month} • $h:$m ${at.hour < 12 ? 'ص' : 'م'}';
}

String tournamentStatusText(String status) => switch (status) {
  'open' || 'registration' => 'التسجيل مفتوح',
  'checkin' => 'تأكيد الحضور',
  'active' => 'جارية',
  'completed' => 'انتهت',
  'cancelled' => 'ملغاة',
  _ => status,
};

/// On the games page: my invitations, and for a host, their tournaments.
class TournamentsEntry extends ConsumerStatefulWidget {
  const TournamentsEntry({super.key});

  @override
  ConsumerState<TournamentsEntry> createState() => _TournamentsEntryState();
}

class _TournamentsEntryState extends ConsumerState<TournamentsEntry> {
  Map<String, dynamic>? _me;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final me = await ref.read(tournamentsApiProvider).me();
      if (mounted) setState(() => _me = me);
    } catch (_) {
      // The rest of the games page works without it.
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    if (me == null) return const SizedBox.shrink();
    final invites = dInt(me['pendingInvites']);
    final host = me['isHost'] == true;
    if (invites == 0 && !host) return const SizedBox.shrink();
    final tokens = context.maslakiTokens;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        key: const ValueKey('tournaments-entry'),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (invites > 0)
              ListTile(
                key: const ValueKey('tournament-invites-tile'),
                leading: Badge.count(
                  count: invites,
                  child: const Icon(Icons.mail_outline_rounded),
                ),
                title: const Text(
                  'دعوات البطولات',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
                subtitle: Text(
                  invites == 1
                      ? 'عندك دعوة تنتظر ردك'
                      : 'عندك $invites دعوات تنتظر ردك',
                  style: TextStyle(color: tokens.textSecondary),
                ),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => unawaited(_open(const TournamentInvitesScreen())),
              ),
            if (host)
              ListTile(
                key: const ValueKey('tournament-host-tile'),
                leading: const Icon(
                  Icons.emoji_events_rounded,
                  color: Color(0xFFB8862E),
                ),
                title: const Text(
                  'بطولاتي (منظّم)',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
                subtitle: Text(
                  'سوِّ بطولة دومينو أو چاي وچذب أو معرفة وادعُ الناس',
                  style: TextStyle(color: tokens.textSecondary),
                ),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => unawaited(_open(const TournamentHostScreen())),
              ),
          ],
        ),
      ),
    );
  }
}

// ---- invitations

class TournamentInvitesScreen extends ConsumerStatefulWidget {
  const TournamentInvitesScreen({super.key});

  @override
  ConsumerState<TournamentInvitesScreen> createState() =>
      _TournamentInvitesScreenState();
}

class _TournamentInvitesScreenState
    extends ConsumerState<TournamentInvitesScreen> {
  List<Map<String, dynamic>>? _invites;
  String? _error;
  int? _busy;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await ref.read(tournamentsApiProvider).invites();
      if (mounted) {
        setState(() {
          _invites = rows;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = tournamentErrorText(error));
    }
  }

  Future<void> _respond(Map<String, dynamic> invite, bool accept) async {
    final id = dInt(invite['id']);
    setState(() => _busy = id);
    try {
      final out = await ref
          .read(tournamentsApiProvider)
          .respond(id, accept: accept);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(accept ? 'انحجز مكانك بالبطولة 🎉' : 'رفضت الدعوة'),
        ),
      );
      await _load();
      if (accept && mounted) {
        await openTournamentEvent(
          context,
          '${out['game']}',
          dInt(out['eventId']),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tournamentErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invites = _invites;
    return Scaffold(
      appBar: AppBar(title: const Text('دعوات البطولات')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            if (invites == null && _error == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (invites != null && invites.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('ما عندك دعوات هسة.')),
              ),
            for (final invite in invites ?? const <Map<String, dynamic>>[])
              Card(
                key: ValueKey('invite-${invite['id']}'),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${invite['title']}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${invite['gameTitle']}${dInt(invite['teamSize']) == 2 ? ' • فرق 2 ضد 2' : ''} • ${tournamentWhen(invite['startsAt'])}',
                      ),
                      if ('${invite['hostName']}'.isNotEmpty)
                        Text('المنظّم: ${invite['hostName']}'),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              key: ValueKey('invite-accept-${invite['id']}'),
                              onPressed: _busy == null
                                  ? () => unawaited(_respond(invite, true))
                                  : null,
                              child: const Text('أقبل'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              key: ValueKey('invite-decline-${invite['id']}'),
                              onPressed: _busy == null
                                  ? () => unawaited(_respond(invite, false))
                                  : null,
                              child: const Text('أعتذر'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---- a host's tournaments

class TournamentHostScreen extends ConsumerStatefulWidget {
  const TournamentHostScreen({this.admin = false, super.key});

  /// From the admin panel: every hosted tournament, managed as their host would.
  final bool admin;

  @override
  ConsumerState<TournamentHostScreen> createState() =>
      _TournamentHostScreenState();
}

class _TournamentHostScreenState extends ConsumerState<TournamentHostScreen> {
  List<Map<String, dynamic>>? _events;
  String? _error;

  TournamentsApi get _api {
    final api = ref.read(tournamentsApiProvider);
    return widget.admin ? api.asAdmin() : api;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // Whether the creator may also put a new tournament on the home banner.
    ref.listenManual(homeGamesBannerProvider, (_, _) {});
  }

  Future<void> _load() async {
    try {
      final rows = await _api.hosted();
      if (mounted) {
        setState(() {
          _events = rows;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = tournamentErrorText(error));
    }
  }

  Future<void> _create() async {
    final banner =
        ref.read(homeGamesBannerProvider).value ??
        const HomeGamesBannerState(banner: HomeGamesBannerConfig());
    final made = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          TournamentCreateSheet(api: _api, canEditBanner: banner.canEdit),
    );
    if (made == null || !mounted) return;
    await _load();
    final event = dMap(made['event']);
    if (!mounted || event.isEmpty) return;
    // Put the new tournament on the home banner: the admin checks and saves.
    if (made['showOnHome'] == true) {
      final current = banner.banner;
      final game = '${made['game']}';
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AdminHomeBannerScreen(
            initial: current.copyWith(
              enabled: true,
              game: game,
              eventId: () => game == 'knowledge' ? null : dInt(event['id']),
              date: () => made['homeDate'] as String?,
            ),
          ),
        ),
      );
      if (!mounted) return;
    }
    await _manage('${made['game']}', dInt(event['id']));
  }

  Future<void> _manage(String game, int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TournamentManageScreen(
          game: game,
          eventId: id,
          admin: widget.admin,
        ),
      ),
    );
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.admin ? 'البطولات المنظَّمة' : 'بطولاتي'),
      ),
      floatingActionButton: widget.admin
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('tournament-create'),
              onPressed: () => unawaited(_create()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('بطولة جديدة'),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            if (events == null && _error == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (events != null && events.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    'ما عندك بطولات بعد. اضغط «بطولة جديدة».',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            for (final e in events ?? const <Map<String, dynamic>>[])
              Card(
                key: ValueKey('hosted-${e['game']}-${e['id']}'),
                child: ListTile(
                  title: Text(
                    '${e['title']}',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  subtitle: Text(
                    '${tournamentGameTitle('${e['game']}')}${dInt(e['teamSize']) == 2 ? ' 2 ضد 2' : ''}'
                    ' • ${tournamentStatusText('${e['status']}')} • ${dInt(e['registered'])}/${dInt(e['maxPlayers'])}'
                    '\n${tournamentWhen(e['startsAt'])}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () =>
                      unawaited(_manage('${e['game']}', dInt(e['id']))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---- creating one

class TournamentCreateSheet extends StatefulWidget {
  const TournamentCreateSheet({
    required this.api,
    this.canEditBanner = false,
    super.key,
  });

  final TournamentsApi api;

  /// The creator may edit the home games banner (competitions.manage).
  final bool canEditBanner;

  @override
  State<TournamentCreateSheet> createState() => _TournamentCreateSheetState();
}

class _TournamentCreateSheetState extends State<TournamentCreateSheet> {
  final _title = TextEditingController();
  String _game = 'domino';
  int _teamSize = 2;
  int _players = 40;
  int _target = 51;
  bool _inviteOnly = true;
  bool _showOnHome = false;
  DateTime _startsAt = _defaultStart();
  bool _busy = false;
  String? _error;

  static DateTime _defaultStart() {
    final t = DateTime.now().add(const Duration(days: 1));
    return DateTime(t.year, t.month, t.day, 20);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  int get _maxPlayers => _game == 'knowledge' ? 64 : 128;

  Future<void> _pickTime() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 120)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startsAt),
    );
    if (time == null || !mounted) return;
    setState(
      () => _startsAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.length < 3) {
      setState(() => _error = 'اكتب اسم البطولة (3 أحرف على الأقل).');
      return;
    }
    if (_startsAt.isBefore(DateTime.now().add(const Duration(minutes: 2)))) {
      setState(() => _error = 'اختار موعد بالمستقبل.');
      return;
    }
    final players = _game == 'domino' && _teamSize == 2 && _players.isOdd
        ? _players + 1
        : _players;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final made = await widget.api.create(_game, {
        'title': title,
        'startsAt': _startsAt.toUtc().toIso8601String(),
        'maxPlayers': players.clamp(_game == 'knowledge' ? 2 : 4, _maxPlayers),
        'inviteOnly': _inviteOnly,
        if (_game == 'domino') ...{
          'teamSize': _teamSize,
          'target': _target,
          'finalTarget': _target == 31 ? 51 : 101,
        },
      });
      final d = _startsAt;
      String two(int n) => n.toString().padLeft(2, '0');
      if (mounted) {
        Navigator.of(context).pop({
          ...made,
          if (_showOnHome) ...{
            'showOnHome': true,
            'homeDate': '${d.year}-${two(d.month)}-${two(d.day)}',
          },
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = tournamentErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'بطولة جديدة',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            key: const ValueKey('tournament-game'),
            segments: [
              for (final g in tournamentGames)
                ButtonSegment(
                  value: g,
                  label: FittedBox(child: Text(tournamentGameTitle(g))),
                ),
            ],
            selected: {_game},
            onSelectionChanged: (s) => setState(() {
              _game = s.first;
              if (_players > _maxPlayers) _players = _maxPlayers;
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('tournament-title'),
            controller: _title,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'اسم البطولة',
              border: OutlineInputBorder(),
            ),
          ),
          // The prize is the admin's to set, after the tournament is made.
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(Icons.card_giftcard_rounded, size: 18),
                SizedBox(width: 6),
                Expanded(child: Text('الجائزة يحددها الأدمن.')),
              ],
            ),
          ),
          if (_game == 'domino') ...[
            const Text(
              'شكل اللعب',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              key: const ValueKey('tournament-team-size'),
              segments: const [
                ButtonSegment(value: 2, label: Text('فرق 2 ضد 2')),
                ButtonSegment(value: 1, label: Text('فردي 1 ضد 1')),
              ],
              selected: {_teamSize},
              onSelectionChanged: (s) => setState(() => _teamSize = s.first),
            ),
            const SizedBox(height: 10),
            const Text(
              'اللعب إلى',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 31, label: Text('31')),
                ButtonSegment(value: 51, label: Text('51')),
                ButtonSegment(value: 101, label: Text('101')),
              ],
              selected: {_target},
              onSelectionChanged: (s) => setState(() => _target = s.first),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              const Expanded(
                child: Text(
                  'عدد اللاعبين',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: _players > 4
                    ? () => setState(
                        () => _players -= _game == 'domino' && _teamSize == 2
                            ? 2
                            : 1,
                      )
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text(
                '$_players',
                key: const ValueKey('tournament-players'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              IconButton(
                onPressed: _players < _maxPlayers
                    ? () => setState(
                        () => _players += _game == 'domino' && _teamSize == 2
                            ? 2
                            : 1,
                      )
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_rounded),
            title: const Text('الموعد'),
            subtitle: Text(tournamentWhen(_startsAt.toIso8601String())),
            trailing: const Icon(Icons.edit_calendar_rounded),
            onTap: () => unawaited(_pickTime()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _inviteOnly,
            onChanged: (v) => setState(() => _inviteOnly = v),
            title: const Text('بالدعوات فقط'),
            subtitle: const Text('ما يدخلها إلا اللي تضيفهم أو تدعوهم'),
          ),
          if (widget.canEditBanner)
            SwitchListTile(
              key: const ValueKey('tournament-show-on-home'),
              contentPadding: EdgeInsets.zero,
              value: _showOnHome,
              onChanged: (v) => setState(() => _showOnHome = v),
              title: const Text('اعرضها على لوحة الألعاب في الرئيسية'),
              subtitle: const Text(
                'بعد الإنشاء تفتح اللوحة بلعبتها وتاريخها، تعدّل اللون والكلام وتحفظ',
              ),
            ),
          if (_game != 'knowledge')
            const Text(
              'قبل الموعد بربع ساعة يفتح «تأكيد الحضور»، واللي ما يأكّد ما يدخل القرعة.',
              style: TextStyle(fontSize: 12),
            )
          else
            const Text(
              'تبدأ القرعة وحدها بالموعد، أو تگدر تبدأها أنت بعد الموعد.',
              style: TextStyle(fontSize: 12),
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('tournament-create-submit'),
            onPressed: _busy ? null : () => unawaited(_submit()),
            child: Text(_busy ? 'لحظة…' : 'سوِّ البطولة'),
          ),
        ],
      ),
    ),
  );
}
