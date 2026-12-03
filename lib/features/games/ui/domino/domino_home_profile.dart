import 'package:flutter/material.dart';

import 'domino_common.dart';

class DominoLevelCard extends StatelessWidget {
  const DominoLevelCard({required this.profile, super.key});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final from = dInt(profile['levelXp']);
    final to = dInt(profile['nextLevelXp']);
    final xp = dInt(profile['xp']);
    final progress = to > from
        ? ((xp - from) / (to - from)).clamp(0.0, 1.0)
        : 0.0;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(colors: [dominoFelt, Color(0xFF0E2219)]),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Color(0xFFF6ECD9)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'مستوى ${dInt(profile['level'])}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: dominoGold,
                    ),
                  ),
                ),
                Text(
                  '${dInt(profile['wins'])} فوز من ${dInt(profile['games'])}',
                ),
                if (dInt(profile['streak']) > 1) ...[
                  const SizedBox(width: 10),
                  Text('🔥 ${dInt(profile['streak'])}'),
                ],
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                color: dominoGold,
                backgroundColor: Colors.white12,
              ),
            ),
            const SizedBox(height: 6),
            Text('باقي ${to - xp} خبرة للمستوى التالي'),
          ],
        ),
      ),
    );
  }
}

class DominoDailyGift extends StatelessWidget {
  const DominoDailyGift({required this.gift, required this.onClaim, super.key});

  final Map<String, dynamic> gift;
  final VoidCallback? onClaim;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ready = gift['ready'] == true;
    final today = dInt(gift['day']);
    final days = gift['days'] as List? ?? const [];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.card_giftcard_rounded),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ready ? 'هديتك اليومية جاهزة' : 'استلمت هدية اليوم',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (ready)
                FilledButton(
                  key: const ValueKey('domino-gift'),
                  onPressed: onClaim,
                  child: Text('+${dInt(gift['xp'])}'),
                )
              else
                const Icon(Icons.check_circle_rounded),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (i, xp) in days.indexed)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: i + 1 < today || (i + 1 == today && !ready)
                          ? dominoGold.withValues(alpha: 0.45)
                          : colors.surface,
                      border: i + 1 == today
                          ? Border.all(color: dominoGold)
                          : null,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          Text('${i + 1}'),
                          Text(
                            '${dInt(xp)}',
                            style: Theme.of(context).textTheme.labelSmall,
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
}

class DominoTasks extends StatelessWidget {
  const DominoTasks({required this.tasks, required this.onClaim, super.key});

  final List<Map<String, dynamic>> tasks;
  final void Function(String id)? onClaim;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('مهام اليوم', style: Theme.of(context).textTheme.titleMedium),
      for (final task in tasks)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${task['name']}'),
          subtitle: _Progress(dInt(task['progress']), dInt(task['goal'])),
          trailing: task['claimed'] == true
              ? const Icon(Icons.check_circle_rounded)
              : dInt(task['progress']) >= dInt(task['goal'])
              ? FilledButton(
                  key: ValueKey('domino-task-${task['id']}'),
                  onPressed: onClaim == null
                      ? null
                      : () => onClaim!('${task['id']}'),
                  child: Text('+${dInt(task['xp'])}'),
                )
              : Text('+${dInt(task['xp'])} خبرة'),
        ),
    ],
  );
}

class DominoBadges extends StatelessWidget {
  const DominoBadges({required this.badges, super.key});

  final List<Map<String, dynamic>> badges;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('الإنجازات', style: Theme.of(context).textTheme.titleMedium),
      for (final badge in badges)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            badge['done'] == true
                ? Icons.workspace_premium_rounded
                : Icons.lock_outline_rounded,
            color: badge['done'] == true ? const Color(0xFFC9963F) : null,
          ),
          title: Text('${badge['name']}'),
          subtitle: badge['done'] == true
              ? Text('فتحت: ${badge['gift']}')
              : _Progress(dInt(badge['progress']), dInt(badge['goal'])),
          trailing: badge['done'] == true ? null : Text('🎁 ${badge['gift']}'),
        ),
    ],
  );
}

class _Progress extends StatelessWidget {
  const _Progress(this.value, this.goal);

  final int value;
  final int goal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: goal > 0 ? (value / goal).clamp(0.0, 1.0) : 0,
              minHeight: 6,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text('$value / $goal', textDirection: TextDirection.ltr),
      ],
    ),
  );
}

class DominoGifts extends StatelessWidget {
  const DominoGifts({required this.profile, super.key});

  final Map<String, dynamic> profile;

  static const _kinds = {
    'tiles': ('قطع', Icons.view_agenda_rounded),
    'table': ('طاولة', Icons.table_bar_rounded),
    'hand': ('كف', Icons.back_hand_rounded),
    'reaction': ('تفاعل', Icons.emoji_emotions_rounded),
    'phrase': ('جملة', Icons.chat_bubble_rounded),
    'back': ('ظهر القطع', Icons.flip_rounded),
    'sleeve': ('ملابس', Icons.checkroom_rounded),
    'room': ('مكان', Icons.nightlife_rounded),
    'person': ('شخصية', Icons.person_rounded),
    'finish': ('احتفال', Icons.celebration_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final items = Map<String, dynamic>.from(profile['items'] as Map? ?? {});
    final next = <(String, Map<dynamic, dynamic>)>[
      for (final kind in _kinds.keys)
        for (final item in (items[kind] as List? ?? const []))
          if (item is Map && item['unlocked'] != true && item['badge'] == null)
            (kind, item),
    ]..sort((a, b) => dInt(a.$2['level']).compareTo(dInt(b.$2['level'])));
    if (next.isEmpty) return const Text('فتحت كل الهدايا 🎉');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('هداياك القادمة', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SizedBox(
          height: 124,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: next.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final (kind, item) = next[i];
              final (label, icon) = _kinds[kind]!;
              return Container(
                width: 116,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Icon(icon),
                      const SizedBox(height: 6),
                      Text('${item['name']}'),
                      Text('$label • مستوى ${dInt(item['level'])}'),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
