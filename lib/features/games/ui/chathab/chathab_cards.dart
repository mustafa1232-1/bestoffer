import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../domino/domino_common.dart';

/// The café of «چاي وچذب»: dark coffee, warm cream, the domino gold.
const chathabCoffee = Color(0xFF0C0806);
const chathabRoast = Color(0xFF1B120C);
const chathabCream = Color(0xFFF6ECD9);
const chathabRed = Color(0xFFC8372D);

/// Card faces (docs/chathab_spec.md v2): the deck is A, K, Q and two jokers.
const chathabKindNames = {
  'ace': 'ميمو',
  'king': 'الباشا',
  'queen': 'الست',
  'joker': 'الچذّاب',
};
const chathabKindLetters = {
  'ace': 'A',
  'king': 'K',
  'queen': 'Q',
  'joker': '★',
};

/// Name, short sign and accent colour of each kind (for small chips).
const chathabKinds = {
  'ace': ('ميمو', 'A', AppColors.brandGreen),
  'king': ('الباشا', 'K', Color(0xFF8C2F2A)),
  'queen': ('الست', 'Q', Color(0xFF7A3B6E)),
  'joker': ('الچذّاب', '★', Color(0xFFB8862B)),
};

String chathabKindName(Object? kind) => chathabKindNames['$kind'] ?? '';

/// Every picture of the table, decoded before the first frame needs it.
const chathabArt = [
  'assets/games/chathab/scene.webp',
  'assets/games/chathab/p_ace.webp',
  'assets/games/chathab/p_king.webp',
  'assets/games/chathab/p_queen.webp',
  'assets/games/chathab/p_joker.webp',
  'assets/brand/maslaki_logo.png',
  chathabHandsSheet,
];

/// One decode per picture for every card size (a per-width cacheWidth would
/// be a new cache key, and a fresh decode, for each size on screen).
const _portraitPx = 300, _logoPx = 160;
const _logo = 'assets/brand/maslaki_logo.png';

ImageProvider _portrait(String kind) =>
    chathabArtImage('assets/games/chathab/p_$kind.webp');

/// Exactly the providers the cards draw (so the warm-up is a cache hit).
ImageProvider chathabArtImage(String path) => path == _logo
    ? const ResizeImage(AssetImage(_logo), width: _logoPx)
    : path == chathabHandsSheet
    ? const ResizeImage(
        AssetImage(chathabHandsSheet),
        width: _handsSheetDecodePx,
      )
    : path.contains('/p_')
    ? ResizeImage(AssetImage(path), width: _portraitPx)
    : AssetImage(path);

void precacheChathabArt(BuildContext context) {
  for (final path in chathabArt) {
    precacheImage(chathabArtImage(path), context, onError: (_, _) {});
  }
}

const _cardCream = Color(0xFFFBF3E2);
const _cardInk = Color(0xFF3A2414);
const _navy = Color(0xFF14213D);

/// A face-up card: cream frame, the rank letter in two corners and the
/// portrait (which carries its own name banner) inside.
class ChathabCard extends StatelessWidget {
  const ChathabCard({
    required this.kind,
    this.width = 64,
    this.selected = false,
    super.key,
  });

  final String kind;
  final double width;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final w = width;
    final letter = chathabKindLetters[kind] ?? '?';
    final corner = TextStyle(
      color: kind == 'joker' ? const Color(0xFFB8862B) : _cardInk,
      fontSize: w * 0.17,
      fontWeight: FontWeight.w900,
      height: 1,
    );
    return Semantics(
      label: 'ورقة ${chathabKindName(kind)}',
      selected: selected,
      child: Container(
        width: w,
        height: w * 1.42,
        padding: EdgeInsets.all(w * 0.06),
        decoration: BoxDecoration(
          color: _cardCream,
          borderRadius: BorderRadius.circular(w * 0.12),
          border: Border.all(
            color: selected ? dominoGold : const Color(0xFFC9A66B),
            width: selected ? 3 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: selected
                  ? const Color(0x99E9C27A)
                  : const Color(0x55000000),
              blurRadius: selected ? 8 : 5,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Stack(
          children: [
            // The portrait sits a little in, under the corner letters.
            Positioned.fill(
              top: w * 0.16,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(w * 0.07),
                child: Image(
                  image: _portrait(kind),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  filterQuality: FilterQuality.medium,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: chathabKinds[kind]?.$3 ?? Colors.grey,
                    child: Center(
                      child: Text(
                        letter,
                        style: corner.copyWith(
                          fontSize: w * 0.4,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: 0,
              start: w * 0.02,
              child: Text(
                letter,
                textScaler: TextScaler.noScaling,
                style: corner,
              ),
            ),
            PositionedDirectional(
              top: 0,
              end: w * 0.02,
              child: Transform.rotate(
                angle: math.pi,
                child: Text(
                  letter,
                  textScaler: TextScaler.noScaling,
                  style: corner,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A face-down card: navy, a gold Maslaki lattice and the logo in a medallion.
class ChathabCardBack extends StatelessWidget {
  const ChathabCardBack({this.width = 64, super.key});

  final double width;

  @override
  Widget build(BuildContext context) {
    final w = width;
    return Semantics(
      label: 'ورقة مقلوبة',
      child: Container(
        width: w,
        height: w * 1.42,
        decoration: BoxDecoration(
          color: _navy,
          borderRadius: BorderRadius.circular(w * 0.12),
          border: Border.all(color: const Color(0xFFF5F0E6), width: w * 0.04),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 4,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: CustomPaint(
          painter: const _BackPainter(),
          child: Center(
            child: Container(
              width: w * 0.46,
              height: w * 0.46,
              padding: EdgeInsets.all(w * 0.05),
              decoration: BoxDecoration(
                color: _navy,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.brandGold,
                  width: w * 0.025,
                ),
              ),
              child: Image(
                image: chathabArtImage(_logo),
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The gold inner line and a lattice of small diamonds; never repaints.
class _BackPainter extends CustomPainter {
  const _BackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final inset = size.width * 0.1;
    final inner = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, size.width * 0.018)
      ..color = AppColors.brandGold.withValues(alpha: 0.85);
    canvas.drawRRect(
      RRect.fromRectAndRadius(inner, Radius.circular(size.width * 0.08)),
      gold,
    );
    canvas.save();
    canvas.clipRect(inner.deflate(2));
    final lattice = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, size.width * 0.01)
      ..color = AppColors.brandGold.withValues(alpha: 0.3);
    final step = size.width / 4;
    for (var d = -size.height; d < size.width + size.height; d += step) {
      canvas
        ..drawLine(Offset(d, 0), Offset(d + size.height, size.height), lattice)
        ..drawLine(Offset(d, size.height), Offset(d + size.height, 0), lattice);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BackPainter old) => false;
}

/// A card that turns over in 3D (perspective 0.0012): back, then [kind].
class ChathabFlipCard extends StatelessWidget {
  const ChathabFlipCard({
    required this.kind,
    required this.animate,
    this.width = 56,
    this.delay = Duration.zero,
    super.key,
  });

  final String kind;
  final bool animate;
  final double width;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    if (!animate) return ChathabCard(kind: kind, width: width);
    final total = const Duration(milliseconds: 560) + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      builder: (_, t, _) {
        final p = Curves.easeInOut.transform(
          ((t - start) / (1 - start)).clamp(0.0, 1.0),
        );
        final angle = p * math.pi;
        final up = angle > math.pi / 2;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(up ? angle - math.pi : angle),
          child: up
              ? ChathabCard(kind: kind, width: width)
              : ChathabCardBack(width: width),
        );
      },
    );
  }
}

/// The odds of a sweet next glass (v4 HUD): round(100·(1 − 1/(6 − drunk))).
int chathabSafetyOdds(int drunk) {
  final left = ChathabGlassTray.glasses - drunk.clamp(0, 5);
  return (100 * (1 - 1 / left)).round();
}

/// «صينية الاستكانات»: six little tea glasses, the [drunk] ones empty.
/// [out] marks the last drunk one as the sour glass, unless the player [left]
/// (walked out or was retired: out without a drink, no glass is sour).
class ChathabGlassTray extends StatelessWidget {
  const ChathabGlassTray({
    required this.drunk,
    this.out = false,
    this.left = false,
    this.size = 12,
    super.key,
  });

  final int drunk;
  final bool out;
  final bool left;
  final double size;

  static const glasses = 6;

  @override
  Widget build(BuildContext context) => Semantics(
    label: out && left
        ? 'طلع من اللعبة، شرب $drunk من $glasses'
        : out
        ? 'طلع بالاستكان الحامض'
        : 'شرب $drunk من $glasses',
    child: CustomPaint(
      size: Size(glasses * size * 0.72 + size * 0.2, size * 1.12),
      painter: _TrayPainter(drunk.clamp(0, glasses), out && !left, size),
    ),
  );
}

class _TrayPainter extends CustomPainter {
  const _TrayPainter(this.drunk, this.out, this.size);

  final int drunk;
  final bool out;
  final double size;

  @override
  void paint(Canvas canvas, Size box) {
    final w = size * 0.58, h = size;
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, size * 0.07)
      ..color = chathabCream.withValues(alpha: 0.85);
    // The brass tray under the glasses.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, h * 0.96, box.width, h * 0.14),
        Radius.circular(h * 0.07),
      ),
      Paint()..color = dominoGold,
    );
    for (var i = 0; i < ChathabGlassTray.glasses; i++) {
      final x = size * 0.1 + i * size * 0.72;
      // The waisted shape of an استكان, from the rim down.
      final glass = Path()
        ..moveTo(x, 0)
        ..lineTo(x + w, 0)
        ..quadraticBezierTo(x + w * 0.62, h * 0.5, x + w * 0.9, h * 0.92)
        ..lineTo(x + w * 0.1, h * 0.92)
        ..quadraticBezierTo(x + w * 0.38, h * 0.5, x, 0)
        ..close();
      final empty = i < drunk;
      final sour = out && i == drunk - 1;
      canvas.drawPath(
        glass,
        Paint()
          ..color = sour
              ? const Color(0xFFC9D63A)
              : empty
              ? const Color(0x22FFFFFF)
              : const Color(0xFFB5471B),
      );
      canvas.drawPath(glass, rim);
    }
  }

  @override
  bool shouldRepaint(_TrayPainter old) =>
      old.drunk != drunk || old.out != out || old.size != size;
}

/// Older screens' row of [lives] full glasses out of [total].
class ChathabLives extends StatelessWidget {
  const ChathabLives({
    required this.lives,
    this.total = 6,
    this.size = 14,
    super.key,
  });

  final int lives;
  final int total;
  final double size;

  @override
  Widget build(BuildContext context) => ChathabGlassTray(
    drunk: (total - lives).clamp(0, 6),
    out: lives <= 0,
    size: size,
  );
}

/// The owner's first-person hands (docs/chathab_spec.md v4), 3×2 cells of
/// 512×512; cell 0 holds a fan with both hands.
const chathabHandsSheet =
    'assets/games/chathab/scene3d/first_person_hands_sheet.webp';
const _handsSheetPx = 1536, _handsSheetDecodePx = 1152;

/// The viewer's wrists and sleeves (cell 0, rows [fromY]..[toY] of 512),
/// drawn behind the real cards of the hand. Pure art: no semantics.
class ChathabWrists extends StatelessWidget {
  const ChathabWrists({
    required this.width,
    this.fromY = 200,
    this.toY = 420,
    super.key,
  });

  final double width;
  final double fromY;
  final double toY;

  /// Height of the visible strip for [width].
  static double heightFor(
    double width, {
    double fromY = 200,
    double toY = 420,
  }) => width * (toY - fromY) / 512;

  @override
  Widget build(BuildContext context) {
    final s = width / 512;
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: heightFor(width, fromY: fromY, toY: toY),
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: 0,
                top: -fromY * s,
                width: _handsSheetPx * s,
                height: 1024 * s,
                child: Image(
                  image: chathabArtImage(chathabHandsSheet),
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
