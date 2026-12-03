import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/domino_api.dart';
import 'domino_common.dart';

class DominoHistoryScreen extends ConsumerStatefulWidget {
  const DominoHistoryScreen({super.key});

  @override
  ConsumerState<DominoHistoryScreen> createState() =>
      _DominoHistoryScreenState();
}

class _DominoHistoryScreenState extends ConsumerState<DominoHistoryScreen> {
  Map<String, dynamic>? _history;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final history = await ref.read(dominoApiProvider).history();
      if (!mounted) return;
      setState(() {
        _history = history;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = dominoErrorText(error));
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل الدومينو'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'ألعابي'),
            Tab(text: 'خصومي'),
          ],
        ),
      ),
      body: DominoLoad(
        ready: _history != null,
        error: _error,
        onRetry: () => unawaited(_load()),
        builder: (_) => TabBarView(
          children: [
            _list(
              dList(_history!['games']).map(_game).toList(),
              'لم تُكمل أي لعبة بعد.',
            ),
            _list(
              dList(_history!['rivals']).map(_rival).toList(),
              'لم تلعب ضد أحد بعد.',
            ),
          ],
        ),
      ),
    ),
  );

  Widget _list(List<Widget> rows, String empty) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: rows.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(empty, textAlign: TextAlign.center),
              ),
            ]
          : rows,
    ),
  );

  Widget _game(Map<String, dynamic> game) {
    final won = game['won'] == true;
    final ended = DateTime.tryParse('${game['endedAt'] ?? ''}')?.toLocal();
    final others = dList(game['others'])
        .map((p) => '${p['name'] ?? ''}'.trim())
        .where((n) => n.isNotEmpty);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        won ? Icons.emoji_events_rounded : Icons.flag_outlined,
        color: won ? const Color(0xFFC9963F) : null,
        semanticLabel: won ? 'فوز' : 'خسارة',
      ),
      title: Text(
        others.isEmpty ? 'دومينو' : others.join('، '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          won ? 'فوز' : 'خسارة',
          dominoModes['${game['mode']}'] ?? '',
          dominoScores(game['scores']),
          if (ended != null) '${ended.year}/${ended.month}/${ended.day}',
        ].where((text) => text.isNotEmpty).join(' • '),
      ),
    );
  }

  Widget _rival(Map<String, dynamic> rival) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: DominoAvatar(person: rival['person'], imageUrl: rival['imageUrl']),
    title: Text(
      '${rival['name'] ?? ''}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      '${dInt(rival['games'])} لعبة • فزت ${dInt(rival['wins'])}'
      ' • خسرت ${dInt(rival['losses'])}',
    ),
  );
}
