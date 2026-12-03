import 'dart:async';

import 'package:flutter/material.dart';

/// A tournament table talks before the first deal and between hands, for at
/// most a minute: "ready" ends it early once everyone is ready, and "always
/// ready" never holds the table at all. `talk` is the snapshot's `talk`.
class DominoTalkBar extends StatefulWidget {
  const DominoTalkBar({
    required this.talk,
    required this.people,
    required this.onReady,
    required this.onAlwaysReady,
    super.key,
  });

  final Map<String, dynamic> talk;

  /// People (not bots) at the table.
  final int people;
  final Future<void> Function() onReady;
  final Future<void> Function(bool on) onAlwaysReady;

  @override
  State<DominoTalkBar> createState() => _DominoTalkBarState();
}

class _DominoTalkBarState extends State<DominoTalkBar> {
  Timer? _tick;
  DateTime _endsAt = DateTime.now();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sync();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.talk['open'] == true) setState(() {});
    });
  }

  @override
  void didUpdateWidget(DominoTalkBar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final ms = widget.talk['endsInMs'];
    _endsAt = DateTime.now().add(
      Duration(milliseconds: ms is num ? ms.toInt() : 0),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const cream = Color(0xFFF6ECD9);
    final open = widget.talk['open'] == true;
    final meReady = widget.talk['meReady'] == true;
    final always = widget.talk['alwaysReady'] == true;
    final ready = widget.talk['ready'];
    final readyCount = ready is List ? ready.length : 0;
    final left = _endsAt.difference(DateTime.now()).inSeconds.clamp(0, 99);
    return Material(
      color: open ? const Color(0xFF2B1A0E) : const Color(0xFF1B120C),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            Icon(
              open ? Icons.forum_rounded : Icons.do_not_disturb_on_outlined,
              color: cream,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              // Two short lines fit a 360-wide phone next to the buttons.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    open ? 'وقت السوالف ⏳ $left ث' : 'اللعب شغّال',
                    key: const ValueKey('domino-talk-text'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: cream,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    open
                        ? 'مستعدين $readyCount/${widget.people}'
                        : 'الكلام بين الجولات',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: cream.withValues(alpha: 0.75),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            if (open && !meReady)
              FilledButton(
                key: const ValueKey('domino-talk-ready'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE9C27A),
                  foregroundColor: const Color(0xFF2B1A0E),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _busy ? null : () => unawaited(_do(widget.onReady)),
                child: const Text('مستعد'),
              )
            else if (open)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  'مستعد ✓',
                  style: TextStyle(
                    color: Colors.greenAccent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'دائماً مستعد: ما تنتظر دقيقة السوالف',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'دائماً',
                    style: TextStyle(color: cream, fontSize: 12),
                  ),
                  Switch(
                    key: const ValueKey('domino-talk-always'),
                    value: always,
                    onChanged: _busy
                        ? null
                        : (v) => unawaited(_do(() => widget.onAlwaysReady(v))),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
