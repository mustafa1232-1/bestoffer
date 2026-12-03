import 'package:flutter/material.dart';

import '../../../../core/media/cached_app_image.dart';

const dominoGold = Color(0xFFE9C27A);
const dominoFelt = Color(0xFF173D2C);

const dominoModes = {
  'duel': '1 ضد 1',
  'trio': '3 لاعبين',
  'pairs': 'فريقين 2×2',
  'quad': '4 لاعبين فردي',
};

/// Faces of the characters of the 3D table, by the same ids.
const dominoFaces = {
  'shab': '🧑🏻',
  'khala': '🧕🏻',
  'sara': '🧕🏻',
  'noor': '👩🏻',
  'zahraa': '🧕🏻',
  'maryam': '👧🏻',
  'ali': '👦🏻',
  'hussein': '🧢',
  'yousif': '🤓',
  'haji': '👴🏻',
  'ustath': '👨🏻‍🏫',
  'usta': '👨🏻‍🔧',
  'doctora': '👩🏻‍⚕️',
  'captain': '👨🏻‍✈️',
  'sheikh': '👳🏻‍♂️',
  'singer': '👨🏻‍🎤',
  'pasha': '🤵🏻',
  'champ': '🏆',
};

const dominoTiers = {
  1: ('برونزي', Color(0xFFB0764A)),
  2: ('فضي', Color(0xFF9AA5B1)),
  3: ('ذهبي', Color(0xFFD7A93B)),
  4: ('أسطورة', Color(0xFF8A5BD1)),
};

Color dominoTierColor(Object? tier) =>
    dominoTiers[dInt(tier)]?.$2 ?? dominoTiers[1]!.$2;

String dominoTierName(Object? tier, [Object? name]) {
  final text = '${name ?? ''}'.trim();
  return text.isNotEmpty ? text : dominoTiers[dInt(tier)]?.$1 ?? 'برونزي';
}

/// How long is left, in the two largest units.
String dominoTimeLeft(Object? ms) {
  final left = Duration(milliseconds: dInt(ms).clamp(0, 1 << 40));
  if (left.inDays > 0) return '${left.inDays} يوم و${left.inHours % 24} ساعة';
  if (left.inHours > 0) {
    return '${left.inHours} ساعة و${left.inMinutes % 60} دقيقة';
  }
  return '${left.inMinutes} دقيقة';
}

/// `40 - 25` for the sides of a table, whatever shape the server used.
String dominoScores(Object? scores) => scores is List
    ? scores.map((s) => '${dInt(s)}').join(' - ')
    : scores is Map
    ? scores.values.map((s) => '${dInt(s)}').join(' - ')
    : '';

class DominoAvatar extends StatelessWidget {
  const DominoAvatar({
    this.person,
    this.imageUrl,
    this.isBot = false,
    this.radius = 20,
    super.key,
  });

  final Object? person;
  final Object? imageUrl;
  final bool isBot;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = '${imageUrl ?? ''}'.trim();
    final face = dominoFaces['${person ?? ''}'];
    final fallback = Center(
      child: face != null
          ? Image.asset(
              'assets/games/domino/p_$person.webp',
              width: radius * 2,
              height: radius * 2,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => Text(
                face,
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: radius * 1.05, height: 1.1),
              ),
            )
          : Icon(
              isBot ? Icons.smart_toy_rounded : Icons.person_rounded,
              size: radius * 1.1,
            ),
    );
    return Container(
      width: radius * 2,
      height: radius * 2,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      child: url.isEmpty
          ? fallback
          : CachedAppImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => fallback,
            ),
    );
  }
}

class DominoCard extends StatelessWidget {
  const DominoCard({required this.child, this.color, this.onTap, super.key});

  final Widget child;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Theme.of(context).colorScheme.surfaceContainerHighest,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    ),
  );
}

class DominoTitle extends StatelessWidget {
  const DominoTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// Loading, an error with a retry, or the content.
class DominoLoad extends StatelessWidget {
  const DominoLoad({
    required this.ready,
    required this.error,
    required this.onRetry,
    required this.builder,
    super.key,
  });

  final bool ready;
  final String? error;
  final VoidCallback onRetry;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ready
      ? Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Builder(builder: builder),
          ),
        )
      : Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: onRetry,
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
        );
}

/// Closes the screen of [context], even while another one covers it.
void closeDominoScreen(BuildContext context) {
  final route = ModalRoute.of(context);
  final navigator = Navigator.of(context);
  if (route == null || route.isCurrent) return navigator.pop();
  if (route.isActive) navigator.removeRoute(route);
}

Map<String, dynamic> dMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

List<Map<String, dynamic>> dList(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) Map<String, dynamic>.from(row),
];

int dInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
