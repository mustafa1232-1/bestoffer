import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/social/state/social_controller.dart';
import '../network/api_error_mapper.dart';

/// Report and block for content other users post (open market listings and
/// private chats). App Store guideline 1.2 asks for both.
///
/// Reports go to the existing user-report endpoint, which the admin panel
/// already lists under social user reports. Blocking uses the existing
/// relation block (it also stops chats) and hides the blocked user's
/// listings on this device.

const _blockedUsersKey = 'moderation.blocked_user_ids.v1';

class BlockedUsersController extends StateNotifier<Set<int>> {
  BlockedUsersController() : super(const <int>{}) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_blockedUsersKey) ?? const <String>[];
      final ids = raw.map(int.tryParse).whereType<int>().toSet();
      if (ids.isNotEmpty) state = {...state, ...ids};
    } catch (_) {
      // Keep the in-memory list when storage is unavailable.
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _blockedUsersKey,
        state.map((e) => '$e').toList(),
      );
    } catch (_) {}
  }

  void add(int userId) {
    if (userId <= 0 || state.contains(userId)) return;
    state = {...state, userId};
    _save();
  }

  void remove(int userId) {
    if (!state.contains(userId)) return;
    state = {...state}..remove(userId);
    _save();
  }
}

final blockedUsersProvider =
    StateNotifierProvider<BlockedUsersController, Set<int>>(
      (ref) => BlockedUsersController(),
    );

const reportReasons = <String>[
  'محتوى مسيء أو غير لائق',
  'احتيال أو نصب',
  'إزعاج أو رسائل مزعجة',
  'تحرش أو تهديد',
  'سلعة ممنوعة',
  'سبب آخر',
];

/// Shows the report form and sends it. Returns true when the report was sent.
Future<bool> reportUserContent(
  BuildContext context,
  WidgetRef ref, {
  required int userId,
  required String title,
  String? contextNote,
}) async {
  if (userId <= 0) return false;
  var reason = reportReasons.first;
  final detailsController = TextEditingController();
  final approved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        scrollable: true,
        title: Text(title, textAlign: TextAlign.start),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'اختر سبب البلاغ. فريق مسلكي يراجع البلاغات خلال 24 ساعة.',
            ),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: reason,
              onChanged: (value) {
                if (value != null) setLocal(() => reason = value);
              },
              child: Column(
                children: [
                  for (final item in reportReasons)
                    RadioListTile<String>(
                      key: ValueKey('report-reason-$item'),
                      value: item,
                      title: Text(item),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
            TextField(
              controller: detailsController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'تفاصيل إضافية (اختياري)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const ValueKey('report-submit'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('إرسال البلاغ'),
          ),
        ],
      ),
    ),
  );
  final extra = detailsController.text.trim();
  detailsController.dispose();
  if (approved != true || !context.mounted) return false;

  final details = [
    if ((contextNote ?? '').trim().isNotEmpty) contextNote!.trim(),
    if (extra.isNotEmpty) extra,
  ].join('\n');
  try {
    await ref
        .read(socialApiProvider)
        .reportUser(userId: userId, reason: reason, details: details);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال البلاغ. شكراً لك.')),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mapAnyError(e, fallback: 'تعذر إرسال البلاغ.'))),
      );
    }
    return false;
  }
}

/// Asks to confirm, then blocks the user. Returns true when blocked.
Future<bool> blockUser(
  BuildContext context,
  WidgetRef ref, {
  required int userId,
  String? name,
}) async {
  if (userId <= 0) return false;
  final who = (name ?? '').trim().isEmpty ? 'هذا المستخدم' : name!.trim();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('حظر $who؟'),
      content: const Text(
        'لن يستطيع مراسلتك أو الاتصال بك، ولن تظهر لك إعلاناته في السوق المفتوح.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey('block-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('حظر'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await ref.read(socialApiProvider).blockRelation(userId);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mapAnyError(e, fallback: 'تعذر حظر المستخدم.'))),
      );
    }
    return false;
  }
  ref.read(blockedUsersProvider.notifier).add(userId);
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('تم حظر $who.')));
  }
  return true;
}

enum _ModerationAction { report, block }

/// "⋮" menu with Report and Block.
class UserModerationMenuButton extends ConsumerWidget {
  const UserModerationMenuButton({
    super.key,
    required this.userId,
    required this.reportTitle,
    this.userName,
    this.contextNote,
    this.onBlocked,
  });

  final int userId;
  final String reportTitle;
  final String? userName;
  final String? contextNote;
  final VoidCallback? onBlocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (userId <= 0) return const SizedBox.shrink();
    return PopupMenuButton<_ModerationAction>(
      key: const ValueKey('moderation-menu'),
      tooltip: 'إبلاغ أو حظر',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (action) async {
        switch (action) {
          case _ModerationAction.report:
            await reportUserContent(
              context,
              ref,
              userId: userId,
              title: reportTitle,
              contextNote: contextNote,
            );
          case _ModerationAction.block:
            final blocked = await blockUser(
              context,
              ref,
              userId: userId,
              name: userName,
            );
            if (blocked) onBlocked?.call();
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          key: ValueKey('moderation-report'),
          value: _ModerationAction.report,
          child: ListTile(
            leading: Icon(Icons.flag_outlined),
            title: Text('إبلاغ'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          key: ValueKey('moderation-block'),
          value: _ModerationAction.block,
          child: ListTile(
            leading: Icon(Icons.block_rounded),
            title: Text('حظر المستخدم'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}
