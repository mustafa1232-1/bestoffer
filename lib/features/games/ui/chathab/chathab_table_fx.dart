import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../domino/domino_common.dart';
import 'chathab_cards.dart';

/// The turned-over play after «چذّاب!»: the cards flip in 3D, then the verdict.
class ChathabReveal extends StatelessWidget {
  const ChathabReveal({
    required this.cards,
    required this.symbol,
    required this.lie,
    required this.callerName,
    required this.liarName,
    required this.drinkerName,
    super.key,
  });

  final List<String> cards;
  final String symbol;
  final bool lie;
  final String callerName;
  final String liarName;
  final String drinkerName;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final verdict = lie ? 'طلع چذّاب! 🤥' : 'طلع صادق! 😇';
    final detail = lie
        ? '$callerName كشف $liarName'
        : '$liarName ما چذب، و$callerName ظلمه';
    final drink = '$drinkerName يشرب استكان من صينيته 🫖';
    // Shrinks, never overflows, on a short phone with big text and banners.
    return Semantics(
      liveRegion: true,
      label: '$verdict. $detail. $drink',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: _panel(still, verdict, detail, drink),
      ),
    );
  }

  Widget _panel(
    bool still,
    String verdict,
    String detail,
    String drink,
  ) => Container(
    key: const ValueKey('chathab-reveal'),
    constraints: const BoxConstraints(maxWidth: 300),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: chathabRoast.withValues(alpha: 0.93),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: lie ? chathabRed : AppColors.brandGreen,
        width: 2,
      ),
      boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 8)],
    ),
    child: ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (var i = 0; i < cards.length; i++)
                ChathabFlipCard(
                  kind: cards[i],
                  animate: !still,
                  width: 46,
                  delay: Duration(milliseconds: 180 * i),
                ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              verdict,
              style: TextStyle(
                color: lie ? const Color(0xFFFF8A7A) : const Color(0xFF9BE3B4),
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: chathabCream, fontSize: 12),
          ),
          Text(
            drink,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: dominoGold,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            'ورقة الطاولة چانت ${chathabKindName(symbol)} (${chathabKindLetters[symbol] ?? ''})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}

/// The tea-glass roulette in scene pixels: a glass lifts from the table to
/// [to] (the penalised character), then «حلو 😮‍💨» or «حامض! 😖».
class ChathabDrinkFx extends StatelessWidget {
  const ChathabDrinkFx({
    required this.from,
    required this.to,
    required this.sour,
    super.key,
  });

  final Offset from;
  final Offset to;
  final bool sour;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final label = Text(
      sour ? 'حامض! 😖' : 'حلو 😮‍💨',
      key: ValueKey(sour ? 'chathab-sour' : 'chathab-sweet'),
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: Colors.white,
        fontSize: sour ? 52 : 38,
        fontWeight: FontWeight.w900,
        shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 6)],
      ),
    );
    Widget pill(double pop) => Transform.scale(
      scale: pop,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        decoration: BoxDecoration(
          color: sour ? chathabRed : const Color(0xFF2E9D5B),
          borderRadius: BorderRadius.circular(40),
          border: Border.all(color: chathabCream, width: 3),
        ),
        child: label,
      ),
    );
    Widget at(Offset p, Widget child) => Positioned(
      left: p.dx - 200,
      top: p.dy - 60,
      width: 400,
      height: 120,
      child: Center(child: child),
    );
    if (still) {
      return IgnorePointer(child: Stack(children: [at(to, pill(1))]));
    }
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 2600),
        builder: (_, t, _) {
          // 0.25..0.6 the glass flies in an arc; then the face says it.
          final fly = Curves.easeInOut.transform(
            ((t - 0.25) / 0.35).clamp(0.0, 1.0),
          );
          final p =
              Offset.lerp(from, to, fly)! +
              Offset(0, -math.sin(fly * math.pi) * 120);
          final pop = Curves.elasticOut.transform(
            ((t - 0.6) / 0.3).clamp(0.0, 1.0),
          );
          return Stack(
            children: [
              if (t < 0.66)
                Positioned(
                  left: p.dx - 24,
                  top: p.dy - 34,
                  child: Transform.rotate(
                    angle: fly * -0.6,
                    child: const CustomPaint(
                      size: Size(48, 68),
                      painter: _BigGlass(),
                    ),
                  ),
                ),
              if (t >= 0.6) at(to, pill(pop)),
            ],
          );
        },
      ),
    );
  }
}

/// One full استكان on its saucer, for the flight.
class _BigGlass extends CustomPainter {
  const _BigGlass();

  @override
  void paint(Canvas canvas, Size s) {
    final glass = Path()
      ..moveTo(0, 0)
      ..lineTo(s.width, 0)
      ..quadraticBezierTo(
        s.width * 0.62,
        s.height * 0.5,
        s.width * 0.9,
        s.height * 0.9,
      )
      ..lineTo(s.width * 0.1, s.height * 0.9)
      ..quadraticBezierTo(s.width * 0.38, s.height * 0.5, 0, 0)
      ..close();
    canvas
      ..drawPath(glass, Paint()..color = const Color(0xFFB5471B))
      ..drawPath(
        glass,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = chathabCream,
      )
      ..drawOval(
        Rect.fromLTWH(
          -s.width * 0.15,
          s.height * 0.88,
          s.width * 1.3,
          s.height * 0.14,
        ),
        Paint()..color = dominoGold,
      );
  }

  @override
  bool shouldRepaint(_BigGlass old) => false;
}

/// The face-down pile on the felt, tilted like the table, with its count.
class ChathabPile extends StatelessWidget {
  const ChathabPile({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final shown = count.clamp(0, 6);
    return Semantics(
      label: 'الكومة $count ورقة',
      child: ExcludeSemantics(
        child: AnimatedSwitcher(
          duration: still ? Duration.zero : const Duration(milliseconds: 320),
          transitionBuilder: (child, a) => ScaleTransition(
            scale: Tween(begin: 1.2, end: 1.0).animate(a),
            child: FadeTransition(opacity: a, child: child),
          ),
          child: Stack(
            key: ValueKey(count),
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateX(0.55),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < shown; i++)
                      Transform.translate(
                        offset: Offset((i - shown / 2) * 10, -i * 3.0),
                        child: Transform.rotate(
                          angle: (i - shown / 2) * 0.14,
                          child: const ChathabCardBack(width: 92),
                        ),
                      ),
                  ],
                ),
              ),
              if (count > 0)
                Positioned(
                  bottom: -14,
                  right: -24,
                  child: Container(
                    key: const ValueKey('chathab-pile'),
                    width: 54,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: dominoGold,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$count',
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        color: chathabRoast,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big pill buttons of the owner's mockup: gold «العب», navy «چذّاب!».
class ChathabPillButton extends StatelessWidget {
  const ChathabPillButton({
    required this.label,
    required this.onPressed,
    this.navy = false,
    this.height = 54,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool navy;
  final double height;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    final colors = navy
        ? const [Color(0xFF2A3E6E), Color(0xFF14213D)]
        : const [Color(0xFFF7DA8E), Color(0xFFD9A441)];
    return Semantics(
      button: true,
      enabled: on,
      label: label,
      child: Opacity(
        opacity: on ? 1 : 0.45,
        child: Material(
          color: Colors.transparent,
          child: Ink(
            height: height,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: colors,
              ),
              borderRadius: BorderRadius.circular(height / 2),
              border: Border.all(
                color: navy ? dominoGold : const Color(0xFF8C5E1A),
                width: 2,
              ),
              boxShadow: on
                  ? const [
                      BoxShadow(
                        color: Color(0x88000000),
                        blurRadius: 6,
                        offset: Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(height / 2),
              onTap: onPressed,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ExcludeSemantics(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: navy ? chathabCream : const Color(0xFF3A2414),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A short burst of paper in the brand colours for the winner.
class ChathabConfetti extends StatefulWidget {
  const ChathabConfetti({super.key});

  @override
  State<ChathabConfetti> createState() => _ChathabConfettiState();
}

class _ChathabConfettiState extends State<ChathabConfetti>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..forward();
  final _bits = List.generate(46, (i) {
    final r = math.Random(i * 7919);
    return (r.nextDouble(), r.nextDouble(), r.nextDouble(), i % 4);
  });

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ConfettiPainter(_bits, _controller),
      ),
    ),
  );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.bits, this.t) : super(repaint: t);

  final List<(double, double, double, int)> bits;
  final Animation<double> t;

  static const _colors = [
    AppColors.brandGold,
    AppColors.brandGreen,
    dominoGold,
    Color(0xFFE07A2F),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = this.t.value;
    if (t >= 1) return;
    for (final (x, speed, spin, color) in bits) {
      final y = -20 + (size.height + 40) * (t * (0.6 + speed * 0.6));
      final dx = math.sin(t * 6 + spin * 6) * 18;
      canvas
        ..save()
        ..translate(x * size.width + dx, y)
        ..rotate(t * 10 * (spin - 0.5))
        ..drawRect(
          const Rect.fromLTWH(-4, -2.5, 8, 5),
          Paint()..color = _colors[color].withValues(alpha: 1 - t * 0.6),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}

/// A slim notice strip across the top of the table.
class ChathabBanner extends StatelessWidget {
  const ChathabBanner({
    required this.icon,
    required this.text,
    required this.color,
    super.key,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: color,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    child: Row(
      children: [
        Icon(icon, size: 16, color: chathabCream),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: chathabCream,
              fontSize: 12,
              height: 1.25,
            ),
          ),
        ),
      ],
    ),
  );
}
