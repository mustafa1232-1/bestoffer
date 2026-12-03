import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/tournaments_api.dart';

/// Opens the public text chat of a tournament (no voice).
Future<void> openTournamentChat(
  BuildContext context, {
  required String game,
  required int eventId,
  String title = '',
  bool admin = false,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => TournamentChatScreen(
      game: game,
      eventId: eventId,
      title: title,
      admin: admin,
    ),
  ),
);

/// A small "public chat" button for event screens' app bars.
class TournamentChatButton extends StatelessWidget {
  const TournamentChatButton({
    required this.game,
    required this.eventId,
    this.title = '',
    this.admin = false,
    super.key,
  });

  final String game;
  final int eventId;
  final String title;
  final bool admin;

  @override
  Widget build(BuildContext context) => IconButton(
    key: ValueKey('tournament-chat-$game-$eventId'),
    tooltip: 'شات البطولة',
    icon: const Icon(Icons.forum_outlined),
    onPressed: () => unawaited(
      openTournamentChat(
        context,
        game: game,
        eventId: eventId,
        title: title,
        admin: admin,
      ),
    ),
  );
}

/// Everyone of one tournament in one written chat: its players and its host
/// write, anyone allowed to see the event reads, moderators may hide.
class TournamentChatScreen extends ConsumerStatefulWidget {
  const TournamentChatScreen({
    required this.game,
    required this.eventId,
    this.title = '',
    this.admin = false,
    this.pollEvery = const Duration(seconds: 4),
    super.key,
  });

  final String game;
  final int eventId;
  final String title;
  final bool admin;
  final Duration pollEvery;

  @override
  ConsumerState<TournamentChatScreen> createState() =>
      _TournamentChatScreenState();
}

class _TournamentChatScreenState extends ConsumerState<TournamentChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <Map<String, dynamic>>[];
  Timer? _poll;
  bool _loaded = false;
  bool _canPost = false;
  bool _sending = false;
  int _maxLength = 300;
  String? _error;

  TournamentsApi get _api {
    final api = ref.read(tournamentsApiProvider);
    return widget.admin ? api.asAdmin() : api;
  }

  int get _lastId =>
      _messages.isEmpty ? 0 : (_messages.last['id'] as num).toInt();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _poll = Timer.periodic(widget.pollEvery, (_) => unawaited(_load()));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _take(Map<String, dynamic> data) {
    final rows = TournamentsApi.rows(data['messages']);
    final known = {for (final m in _messages) m['id']};
    final fresh = rows.where((m) => !known.contains(m['id'])).toList();
    setState(() {
      _loaded = true;
      _error = null;
      _canPost = data['canPost'] == true;
      final max = data['maxLength'];
      if (max is num) _maxLength = max.toInt();
      _messages.addAll(fresh);
      if (_messages.length > 300) {
        _messages.removeRange(0, _messages.length - 300);
      }
    });
    if (fresh.isNotEmpty) _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    }
  });

  Future<void> _load() async {
    try {
      final data = await _api.chat(widget.game, widget.eventId, after: _lastId);
      if (mounted) _take(data);
    } catch (error) {
      if (mounted && !_loaded) {
        setState(() => _error = tournamentErrorText(error));
      }
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final data = await _api.sendChat(widget.game, widget.eventId, text);
      _text.clear();
      if (mounted) _take(data);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tournamentErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _hide(Map<String, dynamic> message) async {
    final hidden = message['hidden'] != true;
    try {
      await _api.hideChat((message['id'] as num).toInt(), hidden: hidden);
      if (mounted) setState(() => message['hidden'] = hidden);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tournamentErrorText(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('شات البطولة'),
            if (widget.title.isNotEmpty)
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              color: scheme.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'دردشة مكتوبة لكل لاعبين البطولة (بدون صوت). الكلام الصوتي داخل غرفة اللعب.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            Expanded(child: _body(scheme)),
            if (_canPost) _composer(scheme),
            if (_loaded && !_canPost)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'الكتابة للاعبين البطولة ومنظّمها.',
                  key: const ValueKey('tournament-chat-readonly'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(ColorScheme scheme) {
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    if (_messages.isEmpty) {
      return Center(
        child: Text(
          'ما أحد كتب بعد. كون أول واحد 👋',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    }
    return ListView.builder(
      key: const ValueKey('tournament-chat-list'),
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: _messages.length,
      itemBuilder: (_, i) => _bubble(_messages[i], scheme),
    );
  }

  Widget _bubble(Map<String, dynamic> m, ColorScheme scheme) {
    final mine = m['mine'] == true;
    final hidden = m['hidden'] == true;
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 300),
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Opacity(
        opacity: hidden ? 0.45 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!mine)
              Text(
                '${m['name']}${m['host'] == true ? ' • المنظّم' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: m['host'] == true
                      ? const Color(0xFFB07A1E)
                      : scheme.primary,
                ),
              ),
            Text('${m['body']}'),
            if (widget.admin && m['flagged'] == true && m['original'] != null)
              Text(
                'الأصل: ${m['original']}',
                style: const TextStyle(fontSize: 11, color: Colors.red),
              ),
          ],
        ),
      ),
    );
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: widget.admin
          ? GestureDetector(
              onLongPress: () => unawaited(_hide(m)),
              child: bubble,
            )
          : bubble,
    );
  }

  Widget _composer(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('tournament-chat-input'),
            controller: _text,
            maxLength: _maxLength,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => unawaited(_send()),
            decoration: const InputDecoration(
              hintText: 'اكتب للكل…',
              counterText: '',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          key: const ValueKey('tournament-chat-send'),
          onPressed: _sending ? null : () => unawaited(_send()),
          icon: const Icon(Icons.send_rounded),
        ),
      ],
    ),
  );
}
