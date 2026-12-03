import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../domino/domino_common.dart';

/// The server catalog (chathab.service.js): the only words from the stands,
/// and quick chips for the players.
const chathabPhrases = [
  ('trust_me', 'صدگني 😇'),
  ('doubt', 'ما أصدگ 🤨'),
  ('luck', 'حظ أوفر 🍀'),
  ('nice', 'لعبة حلوة 👏'),
  ('hurry', 'يلا بسرعة ⏳'),
  ('hello', 'هلا بالجميع 👋'),
  ('bravo', 'عفية عليك 💪'),
];

/// Reactions a player at the table may throw in (the bots use them too).
const chathabReactions = {
  'laugh': '😂',
  'clap': '👏',
  'thumb': '👍',
  'tea': '☕',
  'wow': '😮',
  'think': '🤔',
  'say_sorry': '🙏',
  'say_good': '🌟',
};

const chathabReportReasons = ['كلام غير لائق', 'إزعاج أو تكرار', 'تلاعب أو غش'];

typedef ChathabSend = Future<String?> Function({String? text, String? phrase});
typedef ChathabReport = Future<String?> Function({
  int? messageId,
  int? userId,
  required String reason,
});

/// Asks why, then reports; null when the player changed their mind.
Future<String?> chathabAskReason(BuildContext context, String about) =>
    showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text('ليش تبلّغ عن $about؟'),
        children: [
          for (final reason in chathabReportReasons)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, reason),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(reason),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );

/// The chat drawer: the table's messages, quick phrases, and (for players)
/// a short text line. A long press on a message reports it or hides its
/// writer on this phone only.
class ChathabChatSheet extends StatefulWidget {
  const ChathabChatSheet({
    required this.state,
    required this.muted,
    required this.watching,
    required this.onSend,
    required this.onReport,
    this.myUserId,
    super.key,
  });

  /// The table snapshot, kept fresh by the table screen.
  final ValueListenable<Map<String, dynamic>> state;

  /// People this phone does not show.
  final ValueNotifier<Set<int>> muted;
  final bool watching;
  final int? myUserId;
  final ChathabSend onSend;
  final ChathabReport onReport;

  @override
  State<ChathabChatSheet> createState() => _ChathabChatSheetState();
}

class _ChathabChatSheetState extends State<ChathabChatSheet> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _note;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send({String? text, String? phrase}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final note = await widget.onSend(text: text, phrase: phrase);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _note = note;
      if (text != null && note == null) _text.clear();
    });
  }

  Future<void> _options(Map<String, dynamic> message) async {
    final userId = dInt(message['userId']);
    if (userId <= 0 || userId == widget.myUserId) return;
    final name = '${message['name'] ?? ''}'.trim();
    final hidden = widget.muted.value.contains(userId);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('chathab-report-message'),
              leading: const Icon(Icons.flag_outlined),
              title: const Text('بلّغ عن هاي الرسالة'),
              onTap: () => Navigator.pop(sheet, 'report'),
            ),
            ListTile(
              key: const ValueKey('chathab-mute-user'),
              leading: Icon(
                hidden ? Icons.volume_up_outlined : Icons.volume_off_outlined,
              ),
              title: Text(
                hidden ? 'رجّع رسائل $name' : 'اخفي رسائل $name عندي',
              ),
              onTap: () => Navigator.pop(sheet, 'mute'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'mute') {
      widget.muted.value = {...widget.muted.value}
        ..removeWhere((id) => hidden && id == userId)
        ..addAll([if (!hidden) userId]);
      return;
    }
    final reason = await chathabAskReason(context, 'الرسالة');
    if (!mounted || reason == null) return;
    final note = await widget.onReport(
      messageId: dInt(message['id']),
      reason: reason,
    );
    if (mounted) setState(() => _note = note ?? 'وصل بلاغك للمشرفين. شكرًا 🌿');
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final size = MediaQuery.sizeOf(context);
    final height = (size.height * 0.76).clamp(420.0, 720.0);
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 8),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: dominoGold.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.forum_rounded, color: dominoGold),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'سوالف الطاولة',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            widget.watching
                                ? 'تگدر تشجّع بعبارة جاهزة'
                                : 'الكلام الطيب يخلي اللعبة أحلى',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق المحادثة',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ValueListenableBuilder<Set<int>>(
                  valueListenable: widget.muted,
                  builder: (_, muted, _) => ValueListenableBuilder(
                    valueListenable: widget.state,
                    builder: (_, state, _) {
                      final messages = dList(state['messages'])
                          .where((m) => !muted.contains(dInt(m['userId'])))
                          .toList()
                          .reversed
                          .toList();
                      if (messages.isEmpty) {
                        return const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.waving_hand_rounded,
                                size: 36,
                                color: dominoGold,
                              ),
                              SizedBox(height: 10),
                              Text('بعد محد حچى. سلّم على الطاولة 👋'),
                            ],
                          ),
                        );
                      }
                      return ListView.builder(
                        reverse: true,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        itemCount: messages.length,
                        itemBuilder: (_, i) => _Line(
                          message: messages[i],
                          mine: dInt(messages[i]['userId']) == widget.myUserId,
                          onLongPress: () => unawaited(_options(messages[i])),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (_note != null)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _note!,
                      key: const ValueKey('chathab-chat-note'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final (id, text) in chathabPhrases)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ActionChip(
                          key: ValueKey('chathab-phrase-$id'),
                          label: Text(text),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 10,
                          ),
                          onPressed: _sending
                              ? null
                              : () => unawaited(_send(phrase: id)),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.watching)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Text(
                    'المتفرجين يرسلون العبارات الجاهزة بس.',
                    style: TextStyle(fontSize: 12),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('chathab-chat-text'),
                          controller: _text,
                          maxLength: 120,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.send,
                          decoration: InputDecoration(
                            hintText: 'اكتب كلمة حلوة…',
                            counterText: '',
                            filled: true,
                            fillColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton.filled(
                          key: const ValueKey('chathab-chat-send'),
                          tooltip: 'إرسال',
                          onPressed: _sending ? null : _submit,
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.arrow_upward_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _submit() {
    final text = _text.text.trim();
    if (text.isNotEmpty) unawaited(_send(text: text));
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.message,
    required this.mine,
    required this.onLongPress,
  });

  final Map<String, dynamic> message;
  final bool mine;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final name = '${message['name'] ?? ''}'.trim();
    final scheme = Theme.of(context).colorScheme;
    final rawAt = '${message['at'] ?? message['createdAt'] ?? ''}';
    final at = DateTime.tryParse(rawAt)?.toLocal();
    final time = at == null
        ? ''
        : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            constraints: const BoxConstraints(minHeight: 44, maxWidth: 300),
            decoration: BoxDecoration(
              color: mine
                  ? dominoGold.withValues(alpha: 0.25)
                  : scheme.surfaceContainerHighest,
              borderRadius: BorderRadiusDirectional.only(
                topStart: const Radius.circular(16),
                topEnd: const Radius.circular(16),
                bottomStart: Radius.circular(mine ? 5 : 16),
                bottomEnd: Radius.circular(mine ? 16 : 5),
              ),
              border: message['kind'] == 'phrase'
                  ? Border.all(color: dominoGold.withValues(alpha: 0.6))
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      mine ? 'أنت' : (name.isEmpty ? 'متفرج' : name),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.brandGreen,
                      ),
                    ),
                    if (time.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        time,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${message['body'] ?? ''}',
                  style: const TextStyle(height: 1.3),
                ),
                if (message['kind'] == 'phrase')
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'عبارة جاهزة',
                      style: TextStyle(
                        fontSize: 9,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
