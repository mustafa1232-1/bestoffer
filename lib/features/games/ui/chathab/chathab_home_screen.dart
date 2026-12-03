import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/chathab_api.dart';
import '../domino/domino_common.dart';
import '../domino/domino_room_screen.dart' show dominoShareProvider;
import 'chathab_cards.dart';
import 'chathab_common.dart';
import 'chathab_event_screen.dart';
import 'chathab_table_fx.dart';
import 'chathab_table_screen.dart';
import 'chathab_tutorial.dart';

/// The «چاي وچذب» lobby: quick play, friends by code, bots, tournaments,
/// tables to watch, the level and the Maslaki outfits.
class ChathabHomeScreen extends ConsumerStatefulWidget {
  const ChathabHomeScreen({super.key});

  @override
  ConsumerState<ChathabHomeScreen> createState() => _ChathabHomeScreenState();
}

class _ChathabHomeScreenState extends ConsumerState<ChathabHomeScreen> {
  Map<String, dynamic>? _home;
  String? _error;
  bool _busy = false;
  int _bots = 3;
  final _code = TextEditingController();

  ChathabApi get _api => ref.read(chathabApiProvider);
  Map<String, dynamic> get _profile => dMap(_home?['profile']);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final home = await _api.home();
      if (mounted) {
        setState(() {
          _home = home;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = chathabErrorText(error));
    }
  }

  /// Opens a table (or a table to watch) and comes back to a fresh lobby.
  Future<void> _enter(
    Future<Map<String, dynamic>> Function() open, {
    bool watch = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final state = await open();
      if (!mounted) return;
      final code = '${dMap(state['room'])['inviteCode'] ?? ''}';
      // A new friends' table: its code is the first thing to send.
      if (!watch &&
          code.isNotEmpty &&
          dMap(state['room'])['status'] == 'lobby') {
        await _offerCode(code);
        if (!mounted) return;
      }
      await _push(ChathabTableScreen(initial: state, watch: watch));
    } catch (error) {
      if (!mounted) return;
      _say(chathabErrorText(error));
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

  void _join() {
    final code = _code.text.trim();
    if (code.length != 6) return _say('الرمز يتكون من 6 أحرف وأرقام.');
    unawaited(_enter(() => _api.join(code)));
  }

  Future<void> _offerCode(String code) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'طاولتك جاهزة! دز الرمز لأهلك وأصدقائك',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SelectableText(
              code,
              key: const ValueKey('chathab-invite-code'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 34,
                letterSpacing: 6,
                fontWeight: FontWeight.w900,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey('chathab-share-code'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: () => unawaited(_shareCode(code)),
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('شارك الرمز'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('chathab-enter-lobby'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => Navigator.of(sheet).pop(),
              child: const Text('ادخل الطاولة'),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _shareCode(String code) async {
    final box = context.findRenderObject();
    try {
      await ref.read(dominoShareProvider)(
        ShareParams(
          text: [
            'تعال نلعب «چاي وچذب» 🃏☕ بتطبيق مسلكي!',
            'رمز الطاولة: $code',
            'من قسم الألعاب ← چاي وچذب ← ادخل بالرمز.',
          ].join('\n'),
          sharePositionOrigin: box is RenderBox
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
    } catch (_) {
      if (mounted) _say('تعذرت المشاركة');
    }
  }

  Future<void> _equip(String kind, String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final profile = await _api.equip(kind, id);
      if (mounted) setState(() => _home = {...?_home, 'profile': profile});
    } catch (error) {
      if (mounted) _say(chathabErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// No featured event: the list, or a word that none is on.
  Future<void> _events() async {
    if (_busy) return;
    setState(() => _busy = true);
    List<Map<String, dynamic>> events;
    try {
      events = await _api.events();
    } catch (error) {
      if (mounted) _say(chathabErrorText(error));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (events.isEmpty) {
      return _say('ماكو بطولة هسة. ترقّبها، نبلّغك أول ما تنفتح 🏆');
    }
    if (events.length == 1) return _openEvent(dInt(events.first['id']));
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            for (final event in events)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ChathabEventCard(
                  event: event,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    unawaited(_openEvent(dInt(event['id'])));
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEvent(int id) => _push(ChathabEventScreen(eventId: id));

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('چاي وچذب'),
      actions: [
        IconButton(
          key: const ValueKey('chathab-tutorial-icon'),
          tooltip: 'شلون نلعب؟',
          onPressed: () => unawaited(showChathabTutorial(context)),
          icon: const Icon(Icons.help_outline_rounded),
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
    final active = dInt(home['activeRoomId']);
    final event = dMap(home['event']);
    final live = dList(home['live']);
    final badges = dList(_profile['badges']);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        const _Hero(),
        const SizedBox(height: 12),
        if (event.isNotEmpty)
          ChathabEventCard(
            event: event,
            onTap: _busy
                ? null
                : () => unawaited(_openEvent(dInt(event['id']))),
          )
        else
          DominoCard(
            key: const ValueKey('chathab-events'),
            color: chathabRoast,
            onTap: _busy ? null : () => unawaited(_events()),
            child: const Row(
              children: [
                Icon(Icons.emoji_events_rounded, size: 34, color: dominoGold),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'البطولات: طاولات ورا طاولات لحد ما يطلع البطل',
                    style: TextStyle(color: chathabCream),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: dominoGold),
              ],
            ),
          ),
        const SizedBox(height: 12),
        ChathabLevelCard(profile: _profile),
        const SizedBox(height: 16),
        if (active > 0)
          ChathabPillButton(
            key: const ValueKey('chathab-resume'),
            onPressed: _busy
                ? null
                : () => unawaited(_enter(() => _api.snapshot(active))),
            label: 'ارجع لطاولتك الجارية',
          )
        else
          ..._play(),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('chathab-tutorial'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: () => unawaited(showChathabTutorial(context)),
          icon: const Icon(Icons.school_rounded),
          label: const Text('شلون نلعب؟'),
        ),
        if (live.isNotEmpty)
          ChathabLiveTables(
            tables: live,
            onWatch: _busy
                ? null
                : (id) => unawaited(_enter(() => _api.watch(id), watch: true)),
          ),
        ChathabLookPicker(
          profile: _profile,
          onPick: _busy ? null : (kind, id) => unawaited(_equip(kind, id)),
        ),
        if (badges.isNotEmpty) ...[
          const DominoTitle('الأوسمة'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final badge in badges)
                Chip(
                  avatar: Icon(
                    badge['done'] == true
                        ? Icons.verified_rounded
                        : Icons.lock_outline_rounded,
                    size: 18,
                    color: badge['done'] == true ? dominoGold : null,
                  ),
                  label: Text(
                    '${badge['name'] ?? ''}'
                    '${badge['done'] == true ? '' : ' ${dInt(badge['progress'])}/${dInt(badge['goal'])}'}',
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Text(
          'لعبة عائلية: بلا فلوس ولا رهان، والكلام المسيء يتصفّى تلقائيًا.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  List<Widget> _play() {
    final titles = Theme.of(context).textTheme.titleMedium;
    return [
      // Gold for the main way in, navy for the others (the table's pills).
      ChathabPillButton(
        key: const ValueKey('chathab-quick'),
        onPressed: _busy ? null : () => unawaited(_enter(_api.quick)),
        label: 'العب مع الناس',
      ),
      const DominoTitle('ضد الآلي'),
      Text('كم لاعب آلي يگعد وياك؟', style: titles),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final n in const [1, 2, 3])
            ChoiceChip(
              key: ValueKey('chathab-bots-$n'),
              label: Text('$n'),
              selected: _bots == n,
              onSelected: (_) => setState(() => _bots = n),
            ),
        ],
      ),
      const SizedBox(height: 10),
      ChathabPillButton(
        key: const ValueKey('chathab-solo'),
        navy: true,
        height: 50,
        onPressed: _busy
            ? null
            : () => unawaited(
                _enter(() => _api.createRoom(visibility: 'solo', bots: _bots)),
              ),
        label: 'العب ضد الآلي',
      ),
      const DominoTitle('مع الأهل والأصدقاء'),
      ChathabPillButton(
        key: const ValueKey('chathab-private'),
        navy: true,
        height: 50,
        onPressed: _busy
            ? null
            : () => unawaited(
                _enter(() => _api.createRoom(visibility: 'private')),
              ),
        label: 'افتح طاولة وادعُ بالرمز',
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('chathab-code'),
              controller: _code,
              maxLength: 6,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'رمز طاولة صديق',
                counterText: '',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _join(),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 96,
            child: ChathabPillButton(
              key: const ValueKey('chathab-join'),
              height: 52,
              onPressed: _busy ? null : _join,
              label: 'ادخل',
            ),
          ),
        ],
      ),
    ];
  }
}

/// The game's logo on the café dark, one line of what it is, and the
/// four faces of the deck: the game in one look.
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('chathab-hero'),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF2A1A0E), chathabCoffee],
      ),
      border: Border.all(color: dominoGold.withValues(alpha: 0.5)),
    ),
    child: Column(
      children: [
        // logo.webp (600×405) carries the name, so it is the label too.
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 600 / 405,
            child: Image.asset(
              'assets/games/chathab/logo.webp',
              fit: BoxFit.cover,
              cacheWidth: 600,
              semanticLabel: 'چاي وچذب',
              errorBuilder: (_, _, _) => const Center(
                child: Text(
                  'چاي وچذب',
                  style: TextStyle(
                    color: dominoGold,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'نزّل ورقك مقلوب، وإذا شكّيت باللي قبلك گول «چذّاب!». اللي ينكشف يشرب استكان من صينيته… وواحد منها حامض 😖',
          textAlign: TextAlign.center,
          style: TextStyle(color: chathabCream, height: 1.5),
        ),
        const SizedBox(height: 10),
        // The four portraits, each with its name under it.
        Row(
          key: const ValueKey('chathab-hero-cards'),
          children: [
            for (final kind in chathabKindNames.keys)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: LayoutBuilder(
                    builder: (_, box) => Column(
                      children: [
                        ChathabCard(
                          kind: kind,
                          width: box.maxWidth.clamp(40, 84).toDouble(),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          chathabKindName(kind),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: dominoGold,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Opens the lobby, also from a notification or another screen.
Future<void> openChathabHome(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const ChathabHomeScreen()));
