import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// A single precomposed culinary photograph plus a bounded real-time effects
/// layer. The animation only repaints the artwork, never the text or the home.
class RecipeKitchenBackdrop extends StatelessWidget {
  const RecipeKitchenBackdrop({super.key, this.fit = BoxFit.cover});
  final BoxFit fit;
  static const asset = 'assets/images/home/recipe_kitchen.webp';

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    fit: fit,
    alignment: Alignment.centerLeft,
    excludeFromSemantics: true,
  );
}

class RecipeCinematicMotion extends StatefulWidget {
  const RecipeCinematicMotion({
    super.key,
    required this.effect,
    this.enabled = true,
  });
  final String effect;
  final bool enabled;

  /// Recipe motion is switched off app-wide: the effect loop kept a ticker
  /// repainting on every frame and made the app feel heavy on modest phones.
  /// Cards show the static photograph only. Flip this to bring effects back.
  static const motionEnabled = false;

  @override
  State<RecipeCinematicMotion> createState() => _RecipeCinematicMotionState();
}

class _RecipeCinematicMotionState extends State<RecipeCinematicMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion;
  ScrollableState? _scrollable;
  ScrollPosition? _position;
  bool _visible = true, _scheduled = false, _foreground = true;
  bool _tickerEnabled = true, _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6400),
      value: .32,
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.of(context);
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable?.position != _position) {
      _position?.removeListener(_measureLater);
      _scrollable = scrollable;
      _position = scrollable?.position;
      _position?.addListener(_measureLater);
    }
    _measureLater();
    _sync();
  }

  @override
  void didUpdateWidget(covariant RecipeCinematicMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _measureLater() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final panel = context.findRenderObject();
      final viewport = _scrollable?.context.findRenderObject();
      if (panel is RenderBox &&
          panel.hasSize &&
          viewport is RenderBox &&
          viewport.hasSize) {
        final panelRect = panel.localToGlobal(Offset.zero) & panel.size;
        final viewportRect =
            viewport.localToGlobal(Offset.zero) & viewport.size;
        final visibleArea = panelRect.intersect(viewportRect);
        _visible =
            !visibleArea.isEmpty &&
            visibleArea.height >= math.min(35.0, panelRect.height * .35);
      } else {
        _visible = true;
      }
      _sync();
    });
  }

  void _sync() {
    final enabled =
        RecipeCinematicMotion.motionEnabled &&
        widget.enabled &&
        _foreground &&
        _visible &&
        _tickerEnabled &&
        !_reducedMotion &&
        const {'fire', 'ice', 'steam'}.contains(widget.effect);
    if (enabled && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!enabled && _motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_measureLater);
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!RecipeCinematicMotion.motionEnabled ||
        !const {'fire', 'ice', 'steam'}.contains(widget.effect)) {
      return const SizedBox.expand();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _CinematicPainter(effect: widget.effect, clock: _motion),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Cinematic, layered effects with deterministic continuous phase. Very small
/// particle count, no physics allocation or full-screen backdrops/video.
class _CinematicPainter extends CustomPainter {
  _CinematicPainter({required this.effect, required this.clock})
    : super(repaint: clock);
  final String effect;
  final Animation<double> clock;
  static const _tau = 2 * math.pi;

  double _noise(int i) => (math.sin(i * 12.9898 + 4.14) * 43758.5453).abs() % 1;
  double _wave(double x) => math.sin(x * _tau);
  Color _alpha(Color color, double alpha) =>
      color.withValues(alpha: alpha.clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Paint in an aspect-independent local coordinate system.
    canvas.scale(size.width / 200, size.height / 200);
    final t = clock.value;
    switch (effect) {
      case 'fire':
        _fire(canvas, t);
        _steam(canvas, t, opacity: .38, warm: true);
      case 'ice':
        _ice(canvas, t);
      case 'steam':
        _steam(canvas, t, opacity: 1);
    }
    canvas.restore();
  }

  void _steam(
    Canvas canvas,
    double t, {
    required double opacity,
    bool warm = false,
  }) {
    final vapor = warm ? const Color(0xFFFFDEA8) : const Color(0xFFE9F7EE);
    // Long overlapping tapered ribbons. Each drifts and dissolves smoothly
    // at both ends, so the 6.4-second loop has no hard reset.
    for (var i = 0; i < 10; i++) {
      final p = (t + i * .173) % 1;
      final fade = math.sin(math.pi * p) * opacity;
      final baseX = 30.0 + 113 * _noise(i + 3);
      final y = 143 - p * 120;
      final x = baseX + 10 * _wave(p + i * .21) + 13 * p;
      final w = 4.0 + 15 * p;
      final lift = 28 + p * 37;
      final ribbon = Path()
        ..moveTo(x - w * .35, y + 9)
        ..cubicTo(
          x - w * 1.7,
          y - lift * .2,
          x + w * 1.9,
          y - lift * .71,
          x + w * .22,
          y - lift,
        )
        ..cubicTo(
          x + w * 1.7,
          y - lift * .60,
          x - w * .2,
          y - lift * .17,
          x + w * .18,
          y + 10,
        )
        ..close();
      final bounds = ribbon.getBounds();
      final gradient = ui.Gradient.linear(
        Offset(x, y + 10),
        Offset(x, y - lift),
        [
          _alpha(vapor, .00),
          _alpha(vapor, .24 * fade),
          _alpha(vapor, .15 * fade),
          _alpha(vapor, 0),
        ],
        [0, .21, .60, 1],
      );
      canvas.drawPath(
        ribbon,
        Paint()
          ..shader = gradient
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.4 + p * 3),
      );
      canvas.drawPath(
        ribbon,
        Paint()
          ..shader = gradient
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1),
      );
      if (bounds.isEmpty) continue;
    }
  }

  void _fire(Canvas canvas, double t) {
    // Warm practical-light glow behind the physically shaped flame ribbons.
    canvas.drawRect(
      const Rect.fromLTWH(0, 76, 200, 124),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(54, 190),
          118,
          [
            const Color(0x55F36A21),
            const Color(0x18F19B38),
            Colors.transparent,
          ],
          [0, .48, 1],
        ),
    );
    for (var i = 0; i < 7; i++) {
      final x = 6.0 + i * 20;
      final oscillation = .5 + .5 * _wave(t * (i.isEven ? 2 : 3) + i * .17);
      final high = 25 + _noise(i + 25) * 34 + oscillation * 27;
      final base = 205.0;
      final lean = 10 * _wave(t * 2 + i * .28) + 10;
      final width = 10 + _noise(i + 7) * 11;
      final tip = Offset(x + lean, base - high);
      final flame = Path()
        ..moveTo(x - width, base)
        ..cubicTo(
          x - width * 1.1,
          base - high * .40,
          tip.dx + width,
          base - high * .70,
          tip.dx,
          tip.dy,
        )
        ..cubicTo(
          tip.dx + width * .12,
          base - high * .51,
          x + width * 1.3,
          base - high * .42,
          x + width,
          base,
        )
        ..close();
      final shader = ui.Gradient.linear(
        Offset(x, base),
        tip,
        [
          const Color(0xD9FFCE68),
          const Color(0xD9FC6B27),
          const Color(0x7CF64C16),
          const Color(0x00E64B11),
        ],
        [0, .25, .62, 1],
      );
      canvas.drawPath(
        flame,
        Paint()
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
      );
      canvas.drawPath(
        flame,
        Paint()
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.25),
      );
      final core = Path()
        ..moveTo(x - width * .48, base)
        ..quadraticBezierTo(
          x + lean * .7,
          base - high * .23,
          x + lean * .4,
          base - high * .60,
        )
        ..quadraticBezierTo(
          x + width * .66,
          base - high * .2,
          x + width * .37,
          base,
        )
        ..close();
      canvas.drawPath(
        core,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x, base),
            Offset(x, base - high * .6),
            [
              const Color(0xD9FFF3C1),
              const Color(0xB4FFB547),
              Colors.transparent,
            ],
            [0, .42, 1],
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8),
      );
    }
    for (var i = 0; i < 18; i++) {
      final p = (t + _noise(i + 42)) % 1;
      final fade = math.pow(math.sin(math.pi * p), 1.6).toDouble();
      final x = 10 + _noise(i + 100) * 125 + 21 * p + 5 * _wave(p * 2 + i);
      final y = 196 - p * (126 + 48 * _noise(i + 5));
      final r = .65 + 1.9 * _noise(i + 24);
      final center = Offset(x, y);
      canvas.drawCircle(
        center,
        r * 4,
        Paint()
          ..shader = ui.Gradient.radial(center, r * 4, [
            _alpha(const Color(0xFFFE7C2B), fade * .50),
            Colors.transparent,
          ]),
      );
      canvas.drawCircle(
        center,
        r * .69,
        Paint()..color = _alpha(const Color(0xFFFFD799), fade * .92),
      );
    }
  }

  void _ice(Canvas canvas, double t) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 200, 200),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(55, 100),
          126,
          [
            const Color(0x3069D7F6),
            const Color(0x087EDCFA),
            Colors.transparent,
          ],
          [0, .6, 1],
        ),
    );
    for (var i = 0; i < 17; i++) {
      final p = (t + _noise(i + 21)) % 1;
      final fade = math.sin(math.pi * p);
      final x = 10 + _noise(i + 60) * 158 + 9 * _wave(p + i * .21);
      final y = -8 + p * 210;
      final radius = 2 + _noise(i + 90) * 5.5;
      final center = Offset(x, y);
      final rotation = t * _tau + i * 1.17;
      final color = _alpha(const Color(0xFFE3FAFF), fade * .87);
      canvas.drawCircle(
        center,
        radius * 2.7,
        Paint()
          ..shader = ui.Gradient.radial(center, radius * 2.7, [
            _alpha(const Color(0xFF8DDAF8), fade * .26),
            Colors.transparent,
          ]),
      );
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rotation);
      final lines = Paint()
        ..strokeWidth = .85
        ..color = color
        ..strokeCap = StrokeCap.round;
      for (var j = 0; j < 6; j++) {
        final a = j * math.pi / 3;
        final d = Offset(math.cos(a), math.sin(a));
        final perpendicular = Offset(-d.dy, d.dx);
        canvas.drawLine(Offset.zero, d * radius, lines);
        final fork = d * radius * .57;
        canvas.drawLine(
          fork,
          d * radius * .76 + perpendicular * radius * .25,
          lines,
        );
        canvas.drawLine(
          fork,
          d * radius * .76 - perpendicular * radius * .25,
          lines,
        );
      }
      canvas.restore();
    }
    // Delicate crystal rim, deliberately confined to the photograph.
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 200, 200),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          const Offset(24, 28),
          [const Color(0x547CD7F4), Colors.transparent],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _CinematicPainter oldDelegate) =>
      oldDelegate.effect != effect || oldDelegate.clock != clock;
}
