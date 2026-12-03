import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/domino_api.dart';
import 'domino_common.dart';
import 'domino_home_social.dart';

/// The friends to call to a private table.
class DominoFriendsSheet extends ConsumerStatefulWidget {
  const DominoFriendsSheet({required this.roomId, super.key});

  final int roomId;

  @override
  ConsumerState<DominoFriendsSheet> createState() => _DominoFriendsSheetState();
}

class _DominoFriendsSheetState extends ConsumerState<DominoFriendsSheet> {
  List<Map<String, dynamic>>? _friends;
  String? _error;
  String? _note;
  final _sent = <int>{};
  final _sending = <int>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final friends = await ref.read(dominoApiProvider).friends();
      if (!mounted) return;
      setState(() {
        _friends = dominoFriendOrder(friends);
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = dominoErrorText(error));
    }
  }

  Future<void> _invite(int userId) async {
    if (!_sending.add(userId)) return;
    setState(() => _note = null);
    try {
      await ref.read(dominoApiProvider).invite(widget.roomId, userId);
      _sent.add(userId);
    } catch (error) {
      _note = dominoErrorText(error);
    } finally {
      _sending.remove(userId);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.6,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'ادعُ أصدقاءك',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _note!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            child: DominoLoad(
              ready: _friends != null,
              error: _error,
              onRetry: () => unawaited(_load()),
              builder: (_) => _friends!.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'لا أصدقاء بعد. شارك رمز الطاولة بدلًا من ذلك.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [for (final f in _friends!) _tile(f)],
                    ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tile(Map<String, dynamic> friend) {
    final id = dInt(friend['userId']);
    final sent = _sent.contains(id);
    return DominoFriendTile(
      friend: friend,
      action: FilledButton.tonal(
        key: ValueKey('domino-invite-friend-$id'),
        onPressed: sent || _sending.contains(id)
            ? null
            : () => unawaited(_invite(id)),
        child: Text(sent ? 'دُعي' : 'ادعُه'),
      ),
    );
  }
}
