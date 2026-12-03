import 'package:flutter/material.dart';

import '../domino/domino_common.dart';
import 'chathab_avatar.dart';
import 'chathab_cards.dart';

/// The looks, in the order the picker shows them.
const chathabLookKinds = {
  'person': 'الشخصية',
  'frame': 'الإطار',
  'hat': 'الطاقية',
  'scarf': 'الچفية',
  'crown': 'التاج',
};

/// Level, XP to the next level, wins and games.
class ChathabLevelCard extends StatelessWidget {
  const ChathabLevelCard({required this.profile, super.key});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final from = dInt(profile['levelXp']);
    final to = dInt(profile['nextLevelXp']);
    final xp = dInt(profile['xp']);
    final progress = to > from
        ? ((xp - from) / (to - from)).clamp(0.0, 1.0)
        : 1.0;
    return DominoCard(
      key: const ValueKey('chathab-level'),
      color: chathabRoast,
      child: Row(
        children: [
          ChathabAvatar(look: dMap(profile['look']), radius: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'المستوى ${dInt(profile['level']).clamp(1, 999)}',
                  style: const TextStyle(
                    color: dominoGold,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    color: dominoGold,
                    backgroundColor: chathabCoffee,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${dInt(profile['wins'])} فوز · ${dInt(profile['games'])} لعبة'
                  ' · كشفت ${dInt(dMap(profile['stats'])['caught'])} چذّاب',
                  style: const TextStyle(color: chathabCream, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Maslaki outfits: each kind a row, locked items say how they open.
class ChathabLookPicker extends StatelessWidget {
  const ChathabLookPicker({
    required this.profile,
    required this.onPick,
    super.key,
  });

  final Map<String, dynamic> profile;
  final void Function(String kind, String id)? onPick;

  @override
  Widget build(BuildContext context) {
    final look = dMap(profile['look']);
    final items = dMap(profile['items']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DominoTitle('شكلك على الطاولة'),
        for (final MapEntry(key: kind, value: title)
            in chathabLookKinds.entries)
          if (dList(items[kind]).isNotEmpty) ...[
            Text(title, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            SizedBox(
              height: 118,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final item in dList(items[kind]))
                    _choice(context, kind, item, look),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _choice(
    BuildContext context,
    String kind,
    Map<String, dynamic> item,
    Map<String, dynamic> look,
  ) {
    final id = '${item['id'] ?? ''}';
    final open = item['unlocked'] == true;
    final worn = '${look[kind] ?? (kind == 'person' ? 'shab' : 'none')}' == id;
    final preview = {...look, kind: id};
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: worn
            ? dominoGold.withValues(alpha: 0.25)
            : scheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: worn ? dominoGold : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('chathab-look-$kind-$id'),
          onTap: !open || worn || onPick == null
              ? null
              : () => onPick!(kind, id),
          child: SizedBox(
            width: 86,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: open ? 1 : 0.45,
                        child: ChathabAvatar(look: preview, radius: 22),
                      ),
                      if (!open) const Icon(Icons.lock_rounded, size: 20),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    open ? '${item['name'] ?? ''}' : '${item['lock'] ?? ''}',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, height: 1.2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Public and tournament tables anyone can watch.
class ChathabLiveTables extends StatelessWidget {
  const ChathabLiveTables({
    required this.tables,
    required this.onWatch,
    super.key,
  });

  final List<Map<String, dynamic>> tables;
  final void Function(int roomId)? onWatch;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const DominoTitle('طاولات تگدر تتفرج عليها'),
      for (final table in tables)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DominoCard(
            color: chathabRoast,
            key: ValueKey('chathab-watch-${dInt(table['roomId'])}'),
            onTap: onWatch == null
                ? null
                : () => onWatch!(dInt(table['roomId'])),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      for (final p in dList(table['players']))
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ChathabAvatar(
                              person: p['person'],
                              radius: 16,
                              out: p['out'] == true,
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 64),
                              child: Text(
                                '${p['name'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: chathabCream,
                                ),
                              ),
                            ),
                            ChathabGlassTray(
                              drunk: dInt(p['drunk']),
                              out: p['out'] == true,
                              left: p['left'] == true,
                              size: 11,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  children: [
                    if (table['visibility'] == 'cup')
                      const Icon(Icons.emoji_events_rounded, color: dominoGold),
                    const Icon(
                      Icons.visibility_rounded,
                      size: 18,
                      color: chathabCream,
                    ),
                    Text(
                      '${dInt(table['watchers'])}',
                      style: const TextStyle(color: chathabCream),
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

/// `02:14:05`, or days when it is that far.
String chathabClock(int ms) {
  final left = Duration(milliseconds: ms);
  if (left.inDays > 0) return dominoTimeLeft(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  final h = left.inHours;
  final m = left.inMinutes % 60;
  final s = left.inSeconds % 60;
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

const _weekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

/// `يوم الأحد 30/11 الساعة 8:00 مساءً` in Baghdad time.
String chathabWhen(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '';
  final b = at.toUtc().add(const Duration(hours: 3));
  final hour = b.hour % 12 == 0 ? 12 : b.hour % 12;
  final half = b.hour < 12 ? 'صباحًا' : 'مساءً';
  final minute = b.minute.toString().padLeft(2, '0');
  return 'يوم ${_weekdays[b.weekday - 1]} ${b.day}/${b.month} الساعة $hour:$minute $half';
}
