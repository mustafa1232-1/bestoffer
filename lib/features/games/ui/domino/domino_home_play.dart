import 'package:flutter/material.dart';

import '../../data/domino_api.dart';
import 'domino_common.dart';

final dominoBigButton = FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(54),
);

/// The options of a new game and the ways into one.
class DominoPlay extends StatefulWidget {
  const DominoPlay({
    required this.busy,
    required this.api,
    required this.onEnter,
    super.key,
  });

  final bool busy;
  final DominoApi api;
  final void Function(Future<Map<String, dynamic>> Function() open) onEnter;

  @override
  State<DominoPlay> createState() => _DominoPlayState();
}

class _DominoPlayState extends State<DominoPlay>
    with AutomaticKeepAliveClientMixin {
  final _code = TextEditingController();
  String _mode = 'duel';
  int _target = 101;
  int _botLevel = 2;
  bool _draw = true;

  // The choices stay when the page is scrolled.
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _join() {
    final code = _code.text.trim();
    if (code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الرمز يتكون من 6 أحرف وأرقام.')),
      );
      return;
    }
    widget.onEnter(() => widget.api.join(code));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final titles = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('شكل اللعب', style: titles),
        const SizedBox(height: 8),
        _choices<String>(dominoModes, _mode, (value) => _mode = value),
        const SizedBox(height: 14),
        Text('اللعب إلى', style: titles),
        const SizedBox(height: 8),
        _choices<int>(
          const {51: '51', 101: '101', 151: '151'},
          _target,
          (value) => _target = value,
        ),
        const SizedBox(height: 14),
        Text('مستوى اللاعب الآلي', style: titles),
        const SizedBox(height: 8),
        _choices<int>(
          const {1: 'سهل', 2: 'وسط', 3: 'محترف'},
          _botLevel,
          (value) => _botLevel = value,
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const ValueKey('domino-quick'),
          style: dominoBigButton,
          onPressed: widget.busy
              ? null
              : () => widget.onEnter(
                  () => widget.api.quick(
                    mode: _mode,
                    target: _target,
                    botLevel: _botLevel,
                  ),
                ),
          icon: const Icon(Icons.groups_rounded),
          label: const Text('العب مع الناس'),
        ),
        // Four players always deal every tile: there is nothing to draw.
        if (!_allDealt) ...[
          const SizedBox(height: 14),
          Text('قانون الآلي وطاولة الأصدقاء', style: titles),
          const SizedBox(height: 8),
          _choices<bool>(
            const {true: 'سحب', false: 'بدون سحب'},
            _draw,
            (value) => _draw = value,
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _open('solo', 'ضد الآلي')),
            const SizedBox(width: 10),
            Expanded(child: _open('private', 'طاولة أصدقاء')),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('domino-code'),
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
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(88, 56)),
              onPressed: widget.busy ? null : _join,
              child: const Text('ادخل'),
            ),
          ],
        ),
      ],
    );
  }

  bool get _allDealt => _mode == 'pairs' || _mode == 'quad';

  Widget _open(String visibility, String label) => OutlinedButton(
    key: ValueKey('domino-$visibility'),
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
    onPressed: widget.busy
        ? null
        : () => widget.onEnter(
            () => widget.api.createRoom(
              mode: _mode,
              visibility: visibility,
              target: _target,
              botLevel: _botLevel,
              draw: _draw || _allDealt,
            ),
          ),
    child: Text(label),
  );

  Widget _choices<T>(Map<T, String> options, T value, void Function(T) set) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in options.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: entry.key == value,
              onSelected: (_) => setState(() => set(entry.key)),
            ),
        ],
      );
}
