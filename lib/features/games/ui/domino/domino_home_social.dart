import 'package:flutter/material.dart';

import 'domino_common.dart';

class DominoInvites extends StatelessWidget {
  const DominoInvites({
    required this.invites,
    required this.onAccept,
    required this.onDismiss,
    super.key,
  });

  final List<Map<String, dynamic>> invites;
  final void Function(Map<String, dynamic> invite)? onAccept;
  final void Function(Map<String, dynamic> invite) onDismiss;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final invite in invites)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: DominoCard(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    DominoAvatar(imageUrl: invite['fromImageUrl']),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${invite['fromName'] ?? 'صديقك'} يدعوك إلى طاولته',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${dominoModes['${invite['mode']}'] ?? 'دومينو'}'
                  ' • إلى ${dInt(invite['target'])}',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton(
                      key: ValueKey('domino-invite-${dInt(invite['roomId'])}'),
                      onPressed: onAccept == null
                          ? null
                          : () => onAccept!(invite),
                      child: const Text('انضم'),
                    ),
                    TextButton(
                      key: ValueKey('domino-dismiss-${dInt(invite['roomId'])}'),
                      onPressed: () => onDismiss(invite),
                      child: const Text('تجاهل'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

class DominoLeagueCard extends StatelessWidget {
  const DominoLeagueCard({
    required this.league,
    required this.onTap,
    super.key,
  });

  final Map<String, dynamic> league;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rank = dInt(league['rank']);
    return DominoCard(
      key: const ValueKey('domino-league'),
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            Icons.military_tech_rounded,
            size: 34,
            color: dominoTierColor(league['tier']),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'دوري ${dominoTierName(league['tier'], league['tierName'])}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  '${dInt(league['points'])} نقطة'
                  '${rank > 0 ? ' • المركز $rank' : ''}',
                ),
                if (dInt(league['endsInMs']) > 0)
                  Text(
                    'ينتهي بعد ${dominoTimeLeft(league['endsInMs'])}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class DominoCupCard extends StatelessWidget {
  const DominoCupCard({required this.joined, required this.onTap, super.key});

  final bool joined;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DominoCard(
    key: const ValueKey('domino-cup'),
    color: const Color(0xFF3A2A12),
    onTap: onTap,
    child: Row(
      children: [
        const Icon(Icons.emoji_events_rounded, size: 34, color: dominoGold),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                joined ? 'عُد إلى بطولتك' : 'بطولة الكأس',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: dominoGold),
              ),
              const Text(
                '8 لاعبين، والخاسر يخرج',
                style: TextStyle(color: Color(0xFFF6ECD9)),
              ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded, color: dominoGold),
      ],
    ),
  );
}

class DominoLiveTables extends StatelessWidget {
  const DominoLiveTables({
    required this.tables,
    required this.onWatch,
    super.key,
  });

  final List<Map<String, dynamic>> tables;
  final void Function(int roomId)? onWatch;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const DominoTitle('طاولات مباشرة'),
      for (final table in tables.take(12))
        ListTile(
          key: ValueKey('domino-live-${dInt(table['roomId'])}'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.visibility_rounded),
          title: Text(
            [
              for (final p in dList(table['players']))
                '${p['name'] ?? ''}'.trim(),
            ].where((name) => name.isNotEmpty).join('، '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              dominoModes['${table['mode']}'] ?? '',
              dominoScores(table['scores']),
              if (dInt(table['watchers']) > 0)
                '${dInt(table['watchers'])} متفرج',
            ].where((text) => text.isNotEmpty).join(' • '),
          ),
          trailing: const Text('تفرّج'),
          onTap: onWatch == null ? null : () => onWatch!(dInt(table['roomId'])),
        ),
    ],
  );
}

/// One friend of the list, at home and in the invite sheet.
class DominoFriendTile extends StatelessWidget {
  const DominoFriendTile({
    required this.friend,
    required this.action,
    super.key,
  });

  final Map<String, dynamic> friend;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final playing = friend['playing'] == true;
    final online = friend['online'] == true || playing;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Badge(
        isLabelVisible: online,
        backgroundColor: playing ? Colors.orange : Colors.green,
        child: DominoAvatar(imageUrl: friend['imageUrl']),
      ),
      title: Text(
        '${friend['name'] ?? ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          playing
              ? 'يلعب الآن'
              : online
              ? 'متصل'
              : 'غير متصل',
          if (dInt(friend['level']) > 0) 'مستوى ${dInt(friend['level'])}',
        ].join(' • '),
      ),
      trailing: action,
    );
  }
}

class DominoFriends extends StatelessWidget {
  const DominoFriends({
    required this.friends,
    required this.onInvite,
    super.key,
  });

  final List<Map<String, dynamic>> friends;
  final void Function(int userId)? onInvite;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const DominoTitle('أصدقاؤك'),
      for (final friend in dominoFriendOrder(friends).take(8))
        DominoFriendTile(
          friend: friend,
          action: friend['playing'] == true
              ? const SizedBox.shrink()
              : OutlinedButton(
                  key: ValueKey('domino-friend-${dInt(friend['userId'])}'),
                  onPressed: onInvite == null
                      ? null
                      : () => onInvite!(dInt(friend['userId'])),
                  child: const Text('ادعُه'),
                ),
        ),
    ],
  );
}

/// Who can answer now comes first.
List<Map<String, dynamic>> dominoFriendOrder(
  List<Map<String, dynamic>> friends,
) {
  int weight(Map<String, dynamic> f) => f['playing'] == true
      ? 1
      : f['online'] == true
      ? 0
      : 2;
  return [for (var w = 0; w < 3; w++) ...friends.where((f) => weight(f) == w)];
}
