import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../domino/domino_common.dart';

/// A player of «چاي وچذب»: the round portrait (or photo) with the Maslaki
/// cosmetics of [look] drawn on top: «إطار مسلكي», «طاقية مسلكي»,
/// «چفية مسلكي» and «تاج البطل». A player who is [out] fades to grey.
class ChathabAvatar extends StatelessWidget {
  const ChathabAvatar({
    this.person,
    this.imageUrl,
    this.look,
    this.radius = 22,
    this.out = false,
    super.key,
  });

  /// The portrait id; `look['person']` wins when both are given.
  final Object? person;
  final String? imageUrl;
  final Map<String, dynamic>? look;
  final double radius;
  final bool out;

  bool _has(String kind) {
    final id = '${look?[kind] ?? 'none'}';
    return id.isNotEmpty && id != 'none';
  }

  @override
  Widget build(BuildContext context) {
    final face = look?['person'] ?? person;
    final frame = _has('frame');
    final hat = _has('hat');
    final scarf = _has('scarf');
    final crown = _has('crown');
    final size = radius * 2;
    Widget portrait = DominoAvatar(
      person: face,
      imageUrl: imageUrl,
      radius: frame ? radius - math.max(2.5, radius * 0.12) : radius,
    );
    if (out) {
      portrait = Opacity(
        opacity: 0.55,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            0.33, 0.33, 0.33, 0, 0, //
            0.33, 0.33, 0.33, 0, 0,
            0.33, 0.33, 0.33, 0, 0,
            0, 0, 0, 1, 0,
          ]),
          child: portrait,
        ),
      );
    }
    // The cap and the crown stand above the circle; the box leaves room.
    final top = hat || crown ? radius * 0.42 : 0.0;
    return Semantics(
      image: true,
      label: out ? 'خرج من اللعب' : null,
      child: SizedBox(
        width: size,
        height: size + top,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: top,
              left: 0,
              width: size,
              height: size,
              child: Center(child: portrait),
            ),
            if (frame)
              Positioned(
                top: top,
                left: 0,
                width: size,
                height: size,
                child: const IgnorePointer(
                  child: CustomPaint(painter: _FramePainter()),
                ),
              ),
            if (scarf)
              Positioned(
                top: top,
                left: 0,
                width: size,
                height: size,
                child: const IgnorePointer(
                  child: CustomPaint(painter: _ScarfPainter()),
                ),
              ),
            if (hat)
              Positioned(
                top: 0,
                left: radius * 0.42,
                width: radius * 1.16,
                height: radius * 0.86,
                child: const CustomPaint(painter: _CapPainter()),
              ),
            if (crown)
              PositionedDirectional(
                top: hat ? -radius * 0.08 : radius * 0.02,
                end: -radius * 0.08,
                width: radius * 0.78,
                height: radius * 0.6,
                child: const CustomPaint(painter: _CrownPainter()),
              ),
          ],
        ),
      ),
    );
  }
}

/// «إطار مسلكي»: a green ring with a gold seam.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final w = math.max(2.5, r * 0.12);
    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c,
      r - w / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..shader = const SweepGradient(
          colors: [
            AppColors.brandGreen,
            AppColors.brandGold,
            AppColors.brandGreen,
            AppColors.brandGold,
            AppColors.brandGreen,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r - w - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = dominoGold.withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}

/// «چفية مسلكي»: a checked scarf around the bottom of the portrait.
class _ScarfPainter extends CustomPainter {
  const _ScarfPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final band = Path()
      ..moveTo(r * 0.28, r * 1.52)
      ..quadraticBezierTo(r, r * 2.1, r * 1.72, r * 1.52)
      ..lineTo(r * 1.84, r * 1.78)
      ..quadraticBezierTo(r, r * 2.42, r * 0.16, r * 1.78)
      ..close();
    canvas.save();
    canvas.clipPath(band);
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.brandIvory);
    final check = Paint()..color = AppColors.brandGreen.withValues(alpha: 0.85);
    final step = math.max(3.0, r * 0.18);
    for (var x = 0.0; x < size.width; x += step * 2) {
      for (var y = r * 1.4; y < size.height + step; y += step * 2) {
        canvas.drawRect(Rect.fromLTWH(x, y, step, step), check);
        canvas.drawRect(Rect.fromLTWH(x + step, y + step, step, step), check);
      }
    }
    canvas.restore();
    canvas.drawPath(
      band,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppColors.brandGreen,
    );
    // The knot, a little off centre like a real one.
    canvas.drawCircle(
      Offset(r * 1.3, r * 1.86),
      math.max(2, r * 0.12),
      Paint()..color = AppColors.brandGold,
    );
  }

  @override
  bool shouldRepaint(_ScarfPainter old) => false;
}

/// «طاقية مسلكي»: a navy cap with a gold band and a small visor.
class _CapPainter extends CustomPainter {
  const _CapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final dome = Path()
      ..moveTo(w * 0.06, h * 0.86)
      ..quadraticBezierTo(w * 0.04, h * 0.06, w * 0.5, h * 0.04)
      ..quadraticBezierTo(w * 0.96, h * 0.06, w * 0.94, h * 0.86)
      ..close();
    canvas.drawPath(dome, Paint()..color = AppColors.brandNavy);
    canvas.drawRect(
      Rect.fromLTWH(w * 0.06, h * 0.62, w * 0.88, h * 0.2),
      Paint()..color = AppColors.brandGold,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.5, h * 0.78, w * 0.5, h * 0.18),
        Radius.circular(h * 0.1),
      ),
      Paint()..color = AppColors.brandNavy,
    );
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.08),
      math.max(1.5, w * 0.05),
      Paint()..color = AppColors.brandGold,
    );
  }

  @override
  bool shouldRepaint(_CapPainter old) => false;
}

/// «تاج البطل»: a small gold crown.
class _CrownPainter extends CustomPainter {
  const _CrownPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final crown = Path()
      ..moveTo(0, h * 0.3)
      ..lineTo(w * 0.25, h * 0.55)
      ..lineTo(w * 0.5, h * 0.05)
      ..lineTo(w * 0.75, h * 0.55)
      ..lineTo(w, h * 0.3)
      ..lineTo(w * 0.88, h)
      ..lineTo(w * 0.12, h)
      ..close();
    canvas.drawPath(crown, Paint()..color = const Color(0xFFF2C14E));
    canvas.drawPath(
      crown,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF8A5A10),
    );
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.72),
      math.max(1.4, w * 0.08),
      Paint()..color = AppColors.brandGreen,
    );
  }

  @override
  bool shouldRepaint(_CrownPainter old) => false;
}
