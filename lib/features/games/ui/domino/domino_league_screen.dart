import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/domino_api.dart';
import 'domino_common.dart';

class DominoLeagueScreen extends ConsumerStatefulWidget {
  const DominoLeagueScreen({super.key});

  @override
  ConsumerState<DominoLeagueScreen> createState() => _DominoLeagueScreenState();
}

class _DominoLeagueScreenState extends ConsumerState<DominoLeagueScreen> {
  Map<String, dynamic>? _league;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final league = await ref.read(dominoApiProvider).league();
      if (!mounted) return;
      setState(() {
        _league = league;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = dominoErrorText(error));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الدوري الأسبوعي')),
    body: DominoLoad(
      ready: _league != null,
      error: _error,
      onRetry: () => unawaited(_load()),
      builder: (_) => RefreshIndicator(onRefresh: _load, child: _content()),
    ),
  );

  Widget _content() {
    final league = _league!;
    final players = dList(league['players']);
    final last = dMap(league['last']);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tier in dominoTiers.entries)
              Chip(
                avatar: Icon(Icons.military_tech_rounded, color: tier.value.$2),
                label: Text(tier.value.$1),
                side: tier.key == dInt(league['tier'])
                    ? BorderSide(color: tier.value.$2, width: 2)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        DominoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'دوري ${dominoTierName(league['tier'], league['tierName'])}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('نقاطك: ${dInt(league['points'])}'),
              if (dInt(league['rank']) > 0)
                Text('مركزك: ${dInt(league['rank'])}'),
              Text('ينتهي بعد ${dominoTimeLeft(league['endsInMs'])}'),
            ],
          ),
        ),
        if (last.isNotEmpty) ...[
          const SizedBox(height: 12),
          DominoCard(
            child: Text(
              [
                'الأسبوع الماضي: '
                    '${switch ('${last['result']}') {
                      'up' => 'صعدت',
                      'down' => 'نزلت',
                      _ => 'بقيت في مكانك',
                    }}'
                    ' في دوري ${dominoTierName(last['tier'])}',
                if (dInt(last['rank']) > 0) 'المركز ${dInt(last['rank'])}',
                if (dInt(last['prizeXp']) > 0)
                  'جائزتك +${dInt(last['prizeXp'])} خبرة',
              ].join(' • '),
            ),
          ),
        ],
        const SizedBox(height: 8),
        const Text(
          'تُحسب ألعاب الناس فقط: الفوز 3 نقاط والخسارة نقطة.'
          ' الأوائل يصعدون، وآخر الترتيب ينزل.',
        ),
        const SizedBox(height: 8),
        if (players.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'لم يلعب أحد هذا الأسبوع بعد. كن الأول!',
              textAlign: TextAlign.center,
            ),
          ),
        for (final player in players) _row(player),
      ],
    );
  }

  Widget _row(Map<String, dynamic> player) {
    final zone = '${player['zone']}';
    final me = player['me'] == true;
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: me ? colors.primaryContainer : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 26),
            child: Text('${dInt(player['rank'])}'),
          ),
          DominoAvatar(
            person: player['person'],
            imageUrl: player['imageUrl'],
            radius: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              me ? '${player['name'] ?? ''} (أنت)' : '${player['name'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text('${dInt(player['points'])}'),
          const SizedBox(width: 4),
          Icon(
            switch (zone) {
              'up' => Icons.arrow_upward_rounded,
              'down' => Icons.arrow_downward_rounded,
              _ => Icons.remove_rounded,
            },
            size: 18,
            semanticLabel: switch (zone) {
              'up' => 'منطقة الصعود',
              'down' => 'منطقة النزول',
              _ => 'باقٍ',
            },
            color: switch (zone) {
              'up' => Colors.green,
              'down' => colors.error,
              _ => colors.outline,
            },
          ),
        ],
      ),
    );
  }
}
