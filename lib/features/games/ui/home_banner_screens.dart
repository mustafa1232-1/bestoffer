import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../customer/ui/home_games_banner.dart';
import '../data/home_banner_api.dart';
import '../data/tournaments_api.dart';
import 'chathab/chathab_event_screen.dart';
import 'chathab/chathab_home_screen.dart';
import 'domino/domino_common.dart';
import 'domino/domino_event_screen.dart';
import 'domino/domino_home_screen.dart';
import 'knowledge_game_screen.dart';
import 'maslaki_games_screen.dart';

/// Where a tap on the home banner goes: the game (or its tournament) the
/// admin chose, else the games page.
Future<void> openHomeBannerTarget(
  BuildContext context,
  HomeGamesBannerConfig banner,
) {
  final eventId = banner.eventId;
  Future<void> push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  return switch (banner.game) {
    'domino' when eventId != null => push(DominoEventScreen(eventId: eventId)),
    'domino' => push(const DominoHomeScreen()),
    'chathab' when eventId != null => openChathabEvent(context, eventId),
    'chathab' => openChathabHome(context),
    'knowledge' => push(const KnowledgeGameScreen()),
    _ => push(const MaslakiGamesScreen()),
  };
}

Future<void> openHomeBannerEditor(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const AdminHomeBannerScreen()));

/// Admin (competitions.manage): edit the «ألعاب مسلكي» banner with a live
/// preview.
class AdminHomeBannerScreen extends ConsumerStatefulWidget {
  const AdminHomeBannerScreen({super.key, this.initial});

  /// Pre-filled values, e.g. from a tournament that was just created.
  final HomeGamesBannerConfig? initial;

  @override
  ConsumerState<AdminHomeBannerScreen> createState() =>
      _AdminHomeBannerScreenState();
}

class _AdminHomeBannerScreenState extends ConsumerState<AdminHomeBannerScreen> {
  final _title = TextEditingController();
  final _subtitle = TextEditingController();
  final _badge = TextEditingController();
  HomeGamesBannerConfig _banner = const HomeGamesBannerConfig();
  List<Map<String, dynamic>> _events = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _badge.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final state = await ref.read(homeBannerApiProvider).load();
      final events = await ref
          .read(tournamentsApiProvider)
          .asAdmin()
          .hosted()
          .catchError((_) => const <Map<String, dynamic>>[]);
      if (!mounted) return;
      _apply(widget.initial ?? state.banner);
      setState(() {
        _events = events
            .where(
              (e) => !{'cancelled', 'completed'}.contains('${e['status']}'),
            )
            .toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      _apply(widget.initial ?? const HomeGamesBannerConfig());
      setState(() {
        _loading = false;
        _error = tournamentErrorText(error);
      });
    }
  }

  void _apply(HomeGamesBannerConfig banner) {
    _banner = banner;
    _title.text = banner.title;
    _subtitle.text = banner.subtitle;
    _badge.text = banner.badge;
  }

  HomeGamesBannerConfig get _draft => _banner.copyWith(
    title: _title.text.trim(),
    subtitle: _subtitle.text.trim(),
    badge: _badge.text.trim(),
  );

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = DateTime.tryParse(_banner.date ?? '') ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: current.isBefore(now) ? now : current,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (day == null || !mounted) return;
    final iso =
        '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    setState(() => _banner = _banner.copyWith(date: () => iso));
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft.title.length < 2) {
      setState(() => _error = 'اكتب عنوان اللوحة.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(homeBannerApiProvider).save(draft);
      ref.invalidate(homeGamesBannerProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم حفظ لوحة الألعاب')));
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = tournamentErrorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final gameEvents = _events
        .where((e) => '${e['game']}' == draft.game)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('لوحة الألعاب في الرئيسية')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  HomeGamesBanner(config: draft, onTap: () {}),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const ValueKey('banner-enabled'),
                    contentPadding: EdgeInsets.zero,
                    value: draft.enabled,
                    onChanged: (v) =>
                        setState(() => _banner = _banner.copyWith(enabled: v)),
                    title: const Text('إظهار اللوحة في الرئيسية'),
                  ),
                  TextField(
                    key: const ValueKey('banner-title'),
                    controller: _title,
                    maxLength: 40,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'العنوان (آخر كلمة تظهر ذهبية)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  TextField(
                    key: const ValueKey('banner-subtitle'),
                    controller: _subtitle,
                    maxLength: 70,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'السطر الثاني',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  TextField(
                    key: const ValueKey('banner-badge'),
                    controller: _badge,
                    maxLength: 24,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'كلمة قبل التاريخ (مثل: بطولة)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_rounded),
                    title: const Text('التاريخ'),
                    subtitle: Text(draft.displayDate ?? 'بدون تاريخ'),
                    onTap: () => unawaited(_pickDate()),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (draft.date != null)
                          IconButton(
                            tooltip: 'إزالة التاريخ',
                            onPressed: () => setState(
                              () =>
                                  _banner = _banner.copyWith(date: () => null),
                            ),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        const Icon(Icons.edit_calendar_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'اللون',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in homeBannerColors.entries)
                        ChoiceChip(
                          key: ValueKey('banner-color-${entry.key}'),
                          selected: draft.color == entry.key,
                          avatar: CircleAvatar(backgroundColor: entry.value),
                          label: Text(homeBannerColorNames[entry.key] ?? ''),
                          onSelected: (_) => setState(
                            () => _banner = _banner.copyWith(color: entry.key),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'عند الضغط تفتح',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final g in homeBannerGames)
                        ChoiceChip(
                          key: ValueKey('banner-game-$g'),
                          selected: draft.game == g,
                          label: Text(homeBannerGameNames[g] ?? g),
                          onSelected: (_) => setState(
                            () => _banner = _banner.copyWith(
                              game: g,
                              eventId: () => null,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (draft.game == 'domino' || draft.game == 'chathab') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      key: const ValueKey('banner-event'),
                      initialValue:
                          gameEvents.any((e) => dInt(e['id']) == draft.eventId)
                          ? draft.eventId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'بطولة معيّنة (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('بدون: تفتح صفحة اللعبة'),
                        ),
                        for (final e in gameEvents)
                          DropdownMenuItem<int?>(
                            value: dInt(e['id']),
                            child: Text(
                              '${e['title']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        final event = gameEvents
                            .where((e) => dInt(e['id']) == id)
                            .firstOrNull;
                        final starts = DateTime.tryParse(
                          '${event?['startsAt'] ?? ''}',
                        )?.toLocal();
                        setState(
                          () => _banner = _banner.copyWith(
                            eventId: () => id,
                            date: starts == null
                                ? null
                                : () =>
                                      '${starts.year.toString().padLeft(4, '0')}-${starts.month.toString().padLeft(2, '0')}-${starts.day.toString().padLeft(2, '0')}',
                          ),
                        );
                      },
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const ValueKey('banner-save'),
                    onPressed: _saving ? null : () => unawaited(_save()),
                    icon: const Icon(Icons.save_rounded),
                    label: Text(_saving ? 'لحظة…' : 'حفظ'),
                  ),
                ],
              ),
      ),
    );
  }
}
