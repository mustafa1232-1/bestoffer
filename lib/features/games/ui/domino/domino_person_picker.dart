import 'package:flutter/material.dart';

import 'domino_common.dart';

/// The character that sits at the table for me.
class DominoPersonPicker extends StatelessWidget {
  const DominoPersonPicker({
    required this.profile,
    required this.onPick,
    super.key,
  });

  final Map<String, dynamic> profile;
  final void Function(String id)? onPick;

  @override
  Widget build(BuildContext context) {
    final people = dList(dMap(profile['items'])['person']);
    if (people.isEmpty) return const SizedBox.shrink();
    final mine = '${dMap(profile['look'])['person'] ?? 'shab'}';
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DominoTitle('شخصيتك على الطاولة'),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: people.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final person = people[i];
              final id = '${person['id']}';
              final open = person['unlocked'] == true;
              final lock = '${person['lock'] ?? ''}'.trim();
              final state = id == mine
                  ? 'أنت'
                  : open
                  ? 'اختر'
                  : lock.isNotEmpty
                  ? lock
                  : 'مستوى ${dInt(person['level'])}';
              return Semantics(
                selected: id == mine,
                button: open,
                child: Material(
                  color: colors.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: id == mine
                        ? const BorderSide(color: dominoGold, width: 2)
                        : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('domino-person-$id'),
                    onTap: open && id != mine && onPick != null
                        ? () => onPick!(id)
                        : null,
                    child: Opacity(
                      opacity: open ? 1 : 0.55,
                      child: Container(
                        width: 104,
                        padding: const EdgeInsets.all(8),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            children: [
                              DominoAvatar(person: id, radius: 34),
                              const SizedBox(height: 6),
                              Text('${person['name'] ?? ''}'),
                              Row(
                                children: [
                                  if (!open)
                                    const Icon(Icons.lock_rounded, size: 14),
                                  Text(
                                    state,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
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
