import 'dart:async';

import 'package:flutter/material.dart';

import 'chathab/chathab_cards.dart';

/// Shared bits of the admin games monitor (docs/chathab_spec.md section 3).

const monitorCoffee = Color(0xFF2A1A10);
const monitorCream = Color(0xFFF6ECD9);
const monitorLive = Color(0xFFE0533D);

/// Names of the games the monitor knows; anything else shows its own title.
const monitorGameNames = {
  'domino': 'دومينو',
  'chathab': 'چاي وچذب',
  'knowledge': 'خريطة المعرفة',
};

String monitorStatusName(Object? status) => switch ('$status') {
  'open' => 'التسجيل مفتوح',
  'checkin' => 'تأكيد الحضور',
  'active' => 'جارية',
  'completed' => 'انتهت',
  _ => 'ملغاة',
};

Color monitorStatusColor(Object? status) => switch ('$status') {
  'active' => monitorLive,
  'checkin' => const Color(0xFFD7A93B),
  'open' => const Color(0xFF3C8D5A),
  _ => const Color(0xFF8A8F98),
};

String monitorPhaseName(Object? phase) => switch ('$phase') {
  'waiting' => 'بانتظار اللاعبين',
  'playing' => 'اللعب جاري',
  'round_over' => 'استراحة بين الجولات',
  'game_over' => 'انتهت اللعبة',
  _ => '',
};

/// `2026/11/26 20:00 بتوقيت بغداد` (UTC+3, no daylight saving).
String monitorBaghdadText(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '';
  final b = at.toUtc().add(const Duration(hours: 3));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${b.year}/${two(b.month)}/${two(b.day)} ${two(b.hour)}:${two(b.minute)} بتوقيت بغداد';
}

/// How long ago, in Iraqi words: «قبل 3 دقائق».
String monitorAgo(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '';
  final s = DateTime.now().difference(at).inSeconds;
  if (s < 60) return 'هسة';
  if (s < 3600) return 'قبل ${s ~/ 60} د';
  if (s < 86400) return 'قبل ${s ~/ 3600} س';
  return 'قبل ${s ~/ 86400} يوم';
}

/// A small coloured pill: «● مباشر», «3 طاولات».
class MonitorPill extends StatelessWidget {
  const MonitorPill(this.text, {this.color, this.icon, super.key});

  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A player's «صينية الاستكانات»: [drunk] of the six glasses are empty,
/// and the sour one shows once they are [out] (not when they [left]). On a coffee chip, since the
/// tray is drawn for the dark café and some monitor cards are light.
class MonitorGlasses extends StatelessWidget {
  const MonitorGlasses(
    this.drunk, {
    this.out = false,
    this.left = false,
    this.size = 12,
    super.key,
  });

  final int drunk;
  final bool out;
  final bool left;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    decoration: BoxDecoration(
      color: monitorCoffee,
      borderRadius: BorderRadius.circular(8),
    ),
    child: ChathabGlassTray(drunk: drunk, out: out, left: left, size: size),
  );
}

/// Refreshes a monitor page every [every] while it is on screen: not under
/// another page, and not while the app sits in the background.
mixin MonitorPolling<T extends StatefulWidget> on State<T> {
  Timer? _poll;
  bool _polling = false;

  Duration get pollEvery;

  /// One refresh; errors are the page's business.
  Future<void> refresh();

  void startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(pollEvery, (_) => unawaited(_tick()));
  }

  Future<void> _tick() async {
    // Under another page (or a sheet) nothing is asked.
    if (!mounted || _polling || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    _polling = true;
    try {
      await refresh();
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
