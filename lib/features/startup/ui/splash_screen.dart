import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../../core/i18n/app_localizations_context.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/maslaki_brand_mark.dart';
import '../../../core/widgets/maslaki_wordmark.dart';

class MaslakiSplashScreen extends StatefulWidget {
  final String statusTitle;
  final String statusMessage;
  final String? errorDetails;
  final int attempts;
  final bool waiting;
  final VoidCallback? onRetry;

  const MaslakiSplashScreen({
    super.key,
    required this.statusTitle,
    required this.statusMessage,
    required this.attempts,
    required this.waiting,
    this.errorDetails,
    this.onRetry,
  });

  @override
  State<MaslakiSplashScreen> createState() => _MaslakiSplashScreenState();
}

class _MaslakiSplashScreenState extends State<MaslakiSplashScreen>
    with TickerProviderStateMixin {
  static const _featureSwitchEvery = Duration(milliseconds: 1800);

  late final AnimationController _introController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..forward();

  late final AnimationController _ambientController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 9000),
  )..repeat();

  Timer? _featureTimer;
  int _featureIndex = 0;

  static const List<_ServiceIconDatum> _serviceIcons = [
    _ServiceIconDatum(
      icon: Icons.shopping_bag_rounded,
      color: Color(0xFFB88A2D),
      angleDeg: -94,
      label: _SplashServiceLabel.shopping,
    ),
    _ServiceIconDatum(
      icon: Icons.storefront_rounded,
      color: Color(0xFF2F5D46),
      angleDeg: -22,
      label: _SplashServiceLabel.openMarket,
    ),
    _ServiceIconDatum(
      icon: Icons.local_taxi_rounded,
      color: Color(0xFFC69B3C),
      angleDeg: 48,
      label: _SplashServiceLabel.taxi,
    ),
    _ServiceIconDatum(
      icon: Icons.home_repair_service_rounded,
      color: Color(0xFF2F7D4E),
      angleDeg: 124,
      label: _SplashServiceLabel.services,
    ),
  ];

  static const List<_SplashFeatureDatum> _features = [
    _SplashFeatureDatum(
      icon: Icons.shopping_bag_outlined,
      color: Color(0xFFB88A2D),
      kind: _SplashFeatureKind.shopping,
    ),
    _SplashFeatureDatum(
      icon: Icons.storefront_rounded,
      color: Color(0xFF2F5D46),
      kind: _SplashFeatureKind.openMarket,
    ),
    _SplashFeatureDatum(
      icon: Icons.local_taxi_rounded,
      color: Color(0xFFC69B3C),
      kind: _SplashFeatureKind.taxi,
    ),
    _SplashFeatureDatum(
      icon: Icons.home_repair_service_rounded,
      color: Color(0xFF2F7D4E),
      kind: _SplashFeatureKind.services,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _featureTimer = Timer.periodic(_featureSwitchEvery, (_) {
      if (!mounted) return;
      setState(() {
        _featureIndex = (_featureIndex + 1) % _features.length;
      });
    });
  }

  @override
  void dispose() {
    _featureTimer?.cancel();
    _introController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  double _stage(double start, double end, double value) {
    if (value <= start) return 0;
    if (value >= end) return 1;
    return (value - start) / (end - start);
  }

  String _serviceLabel(BuildContext context, _SplashServiceLabel label) {
    final l10n = context.l10n;
    switch (label) {
      case _SplashServiceLabel.shopping:
        return l10n.splashServiceShopping;
      case _SplashServiceLabel.openMarket:
        return Localizations.localeOf(context).languageCode == 'ar'
            ? 'السوق المفتوح'
            : 'Open market';
      case _SplashServiceLabel.taxi:
        return l10n.splashServiceTaxi;
      case _SplashServiceLabel.services:
        return Localizations.localeOf(context).languageCode == 'ar'
            ? 'الخدمات'
            : 'Services';
    }
  }

  (String, String) _featureCopy(BuildContext context, _SplashFeatureKind kind) {
    final l10n = context.l10n;
    switch (kind) {
      case _SplashFeatureKind.shopping:
        return (
          l10n.onboardingShoppingTitle,
          l10n.onboardingShoppingDescription,
        );
      case _SplashFeatureKind.taxi:
        return (l10n.onboardingTaxiTitle, l10n.onboardingTaxiDescription);
      case _SplashFeatureKind.openMarket:
        return (
          Localizations.localeOf(context).languageCode == 'ar'
              ? 'سوق بسماية المفتوح'
              : 'Bismayah Open Market',
          Localizations.localeOf(context).languageCode == 'ar'
              ? 'بيع واشتري بسهولة من أهل منطقتك.'
              : 'Buy and sell easily in your neighborhood.',
        );
      case _SplashFeatureKind.services:
        return (
          Localizations.localeOf(context).languageCode == 'ar'
              ? 'خدمات مسلكي'
              : 'Maslaki Services',
          Localizations.localeOf(context).languageCode == 'ar'
              ? 'احجز الخدمة التي تحتاجها بخطوات واضحة.'
              : 'Book the service you need in clear steps.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final visual = context.visualTheme;
    return Scaffold(
      body: AnimatedBuilder(
        animation: Listenable.merge([_introController, _ambientController]),
        builder: (context, _) {
          final reveal = _introController.value;
          final ambient = _ambientController.value;
          final orbitDraw = Curves.easeOutCubic.transform(
            _stage(0.00, 0.22, reveal),
          );
          final orbitTravel = reveal < 0.68
              ? Curves.easeInOut.transform(_stage(0.14, 0.60, reveal))
              : ambient;
          final logoReveal = Curves.easeOutExpo.transform(
            _stage(0.14, 0.48, reveal),
          );
          final pinReveal = Curves.easeOutBack.transform(
            _stage(0.40, 0.64, reveal),
          );
          final iconsMerge = Curves.easeInOutCubic.transform(
            _stage(0.62, 0.92, reveal),
          );
          final contentReveal = Curves.easeOutCubic.transform(
            _stage(0.40, 0.82, reveal),
          );
          final contentLift = lerpDouble(18, 0, contentReveal)!;
          final ambientWave = math.sin(ambient * math.pi * 2);
          final zoom = lerpDouble(
            1.08,
            1.00,
            Curves.easeOutCubic.transform(reveal),
          )!;

          return LayoutBuilder(
            builder: (context, constraints) {
              final maxStageSize = math.min(
                constraints.maxWidth * 0.82,
                constraints.maxHeight * 0.42,
              );
              final stageSize = maxStageSize.clamp(240.0, 360.0);

              return Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          tokens.backgroundPrimary,
                          tokens.backgroundSecondary,
                          tokens.backgroundTertiary,
                        ],
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.26,
                        child: Lottie.asset(
                          'assets/lottie/splash_particles.json',
                          fit: BoxFit.cover,
                          repeat: true,
                          animate: true,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(
                              lerpDouble(-0.48, 0.12, ambient)!,
                              lerpDouble(-0.56, -0.10, reveal)!,
                            ),
                            radius: 0.95,
                            colors: [
                              visual.accentGold.withValues(alpha: 0.10),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(
                              lerpDouble(0.55, -0.18, reveal)!,
                              lerpDouble(0.50, 0.16, ambient)!,
                            ),
                            radius: 0.92,
                            colors: [
                              tokens.primaryAccent.withValues(alpha: 0.08),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                      child: Column(
                        children: [
                          Transform.translate(
                            offset: Offset(0, contentLift),
                            child: Opacity(
                              opacity: contentReveal,
                              child: const Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: _BrandPill(),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Transform.scale(
                                scale: zoom,
                                child: SizedBox(
                                  width: stageSize,
                                  height: stageSize,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Positioned.fill(
                                        child: CustomPaint(
                                          painter: _OrbitRoadPainter(
                                            drawProgress: orbitDraw,
                                            travelProgress: orbitTravel,
                                            glowPulse: ambient,
                                          ),
                                        ),
                                      ),
                                      ..._buildServiceIcons(
                                        context: context,
                                        stageSize: stageSize,
                                        progress: reveal,
                                        mergeProgress: iconsMerge,
                                        ambientWave: ambientWave,
                                      ),
                                      Center(
                                        child: Opacity(
                                          opacity: logoReveal,
                                          child: Transform.translate(
                                            offset: Offset(
                                              0,
                                              lerpDouble(18, 0, logoReveal)!,
                                            ),
                                            child: SizedBox(
                                              width: stageSize * 0.58,
                                              height: stageSize * 0.58,
                                              child: MaslakiBrandMark(
                                                size: stageSize * 0.58,
                                                shape: MaslakiBrandShape.circle,
                                                revealProgress: logoReveal,
                                                dashPhase: ambient * 1.8,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: stageSize * 0.08,
                                        left: 0,
                                        right: 0,
                                        child: Transform.scale(
                                          scale: pinReveal.clamp(0.0, 1.0),
                                          child: Opacity(
                                            opacity: pinReveal.clamp(0.0, 1.0),
                                            child: Center(
                                              child: Container(
                                                width: 46,
                                                height: 46,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  gradient: LinearGradient(
                                                    begin: Alignment.topLeft,
                                                    end: Alignment.bottomRight,
                                                    colors: [
                                                      Colors.white.withValues(
                                                        alpha: 0.24,
                                                      ),
                                                      Colors.white.withValues(
                                                        alpha: 0.08,
                                                      ),
                                                    ],
                                                  ),
                                                  border: Border.all(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.62,
                                                        ),
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      blurRadius: 24,
                                                      color: visual.accentGold
                                                          .withValues(
                                                            alpha: 0.18,
                                                          ),
                                                    ),
                                                  ],
                                                ),
                                                child: const Icon(
                                                  Icons.location_on_rounded,
                                                  color: Colors.white,
                                                  size: 25,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Transform.translate(
                            offset: Offset(0, contentLift),
                            child: Opacity(
                              opacity: contentReveal,
                              child: _SplashBottomPanel(
                                feature: _features[_featureIndex],
                                copy: _featureCopy(
                                  context,
                                  _features[_featureIndex].kind,
                                ),
                                featureCount: _features.length,
                                featureIndex: _featureIndex,
                                waiting: widget.waiting,
                                statusTitle: widget.statusTitle,
                                statusMessage: widget.statusMessage,
                                errorDetails: widget.errorDetails,
                                attempts: widget.attempts,
                                onRetry: widget.onRetry,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  List<Widget> _buildServiceIcons({
    required BuildContext context,
    required double stageSize,
    required double progress,
    required double mergeProgress,
    required double ambientWave,
  }) {
    final baseRadius = stageSize * 0.44;
    final center = stageSize / 2;
    final out = <Widget>[];
    for (var index = 0; index < _serviceIcons.length; index++) {
      final item = _serviceIcons[index];
      final appear = Curves.easeOutBack.transform(
        _stage(0.46 + index * 0.05, 0.62 + index * 0.05, progress),
      );
      if (appear <= 0) continue;
      final angle = item.angleDeg * math.pi / 180;
      final radius = lerpDouble(baseRadius, stageSize * 0.11, mergeProgress)!;
      final bob = math.sin((ambientWave + index) * 1.4) * 4;
      final x = center + math.cos(angle) * radius;
      final y = center + math.sin(angle) * radius + bob;
      final size = lerpDouble(18, 52, appear)!;
      final opacity = (appear * (1 - mergeProgress * 0.82)).clamp(0.0, 1.0);
      final labelOpacity = (opacity * (1 - mergeProgress * 0.88)).clamp(
        0.0,
        1.0,
      );

      out.add(
        Positioned(
          left: x - size / 2,
          top: y - size / 2,
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: lerpDouble(0.40, 1.0, appear)!,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          item.color.withValues(alpha: 0.95),
                          item.color.withValues(alpha: 0.56),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          blurRadius: 18,
                          color: item.color.withValues(alpha: 0.34),
                        ),
                      ],
                    ),
                    child: SizedBox(
                      width: size,
                      height: size,
                      child: Icon(
                        item.icon,
                        color: Colors.white,
                        size: size * 0.50,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Opacity(
                    opacity: labelOpacity,
                    child: Text(
                      _serviceLabel(context, item.label),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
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
    return out;
  }
}

enum _SplashServiceLabel { shopping, openMarket, taxi, services }

enum _SplashFeatureKind { shopping, openMarket, taxi, services }

class _ServiceIconDatum {
  final IconData icon;
  final Color color;
  final double angleDeg;
  final _SplashServiceLabel label;

  const _ServiceIconDatum({
    required this.icon,
    required this.color,
    required this.angleDeg,
    required this.label,
  });
}

class _SplashFeatureDatum {
  final IconData icon;
  final Color color;
  final _SplashFeatureKind kind;

  const _SplashFeatureDatum({
    required this.icon,
    required this.color,
    required this.kind,
  });
}

class _BrandPill extends StatelessWidget {
  const _BrandPill();

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: tokens.surfacePrimary.withValues(alpha: 0.88),
        border: Border.all(color: tokens.borderSubtle.withValues(alpha: 0.72)),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MaslakiBrandMark(size: 30, borderRadius: 10),
            SizedBox(width: 10),
            MaslakiWordmark(
              arabicSize: 18,
              latinSize: 7.8,
              latinLetterSpacing: 3.0,
            ),
          ],
        ),
      ),
    );
  }
}

class _SplashBottomPanel extends StatelessWidget {
  final _SplashFeatureDatum feature;
  final (String, String) copy;
  final int featureCount;
  final int featureIndex;
  final bool waiting;
  final String statusTitle;
  final String statusMessage;
  final String? errorDetails;
  final int attempts;
  final VoidCallback? onRetry;

  const _SplashBottomPanel({
    required this.feature,
    required this.copy,
    required this.featureCount,
    required this.featureIndex,
    required this.waiting,
    required this.statusTitle,
    required this.statusMessage,
    required this.errorDetails,
    required this.attempts,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final (title, description) = copy;
    final tokens = context.maslakiTokens;
    final visual = context.visualTheme;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 700),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              tokens.surfacePrimary.withValues(alpha: 0.94),
              tokens.cardElevated.withValues(alpha: 0.88),
            ],
          ),
          border: Border.all(
            color: tokens.borderSubtle.withValues(alpha: 0.80),
          ),
          boxShadow: [
            BoxShadow(
              blurRadius: 28,
              color: tokens.textPrimary.withValues(alpha: 0.10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MaslakiWordmark(
                arabicSize: 34,
                latinSize: 12,
                latinLetterSpacing: 5.0,
                arabicColor: Color(0xFF0D1B2A),
                latinColor: Color(0xFFB88A2D),
                crossAxisAlignment: CrossAxisAlignment.center,
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.splashTagline,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.05, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: Container(
                  key: ValueKey(feature.kind),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    color: tokens.surfaceSecondary.withValues(alpha: 0.68),
                    border: Border.all(
                      color: feature.color.withValues(alpha: 0.24),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: feature.color.withValues(alpha: 0.18),
                          border: Border.all(
                            color: feature.color.withValues(alpha: 0.34),
                          ),
                        ),
                        child: Icon(
                          feature.icon,
                          color: feature.color,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12.8,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(featureCount, (index) {
                  final active = index == featureIndex;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: active ? 20 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: active
                          ? visual.accentGold
                          : tokens.borderSubtle.withValues(alpha: 0.72),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  statusTitle,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  statusMessage,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 13.2,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (waiting) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: const LinearProgressIndicator(minHeight: 5),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    context.l10n.startupIntroAttempts(attempts),
                    style: TextStyle(
                      color: tokens.textMuted,
                      fontSize: 12.3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ] else ...[
                if (errorDetails?.trim().isNotEmpty == true) ...[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      errorDetails!,
                      style: TextStyle(
                        color: const Color(0xFFFFC8C8).withValues(alpha: 0.92),
                        fontSize: 12.4,
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(context.l10n.commonRetry),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OrbitRoadPainter extends CustomPainter {
  final double drawProgress;
  final double travelProgress;
  final double glowPulse;

  const _OrbitRoadPainter({
    required this.drawProgress,
    required this.travelProgress,
    required this.glowPulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.44;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final basePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..color = const Color(0xFF2F5D46).withValues(alpha: 0.18);
    canvas.drawCircle(center, radius, basePaint);

    final glowAlpha = lerpDouble(
      0.16,
      0.28,
      (math.sin(glowPulse * math.pi) + 1) / 2,
    )!;
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFB88A2D).withValues(alpha: glowAlpha);

    final roadPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        colors: [Color(0xFFB88A2D), Color(0xFF2F5D46), Color(0xFF17324A)],
      ).createShader(rect);

    final effectiveDraw = drawProgress.clamp(0.0, 1.0);
    if (effectiveDraw > 0) {
      final sweep = math.pi * 2 * effectiveDraw;
      canvas.drawArc(rect, -math.pi / 2, sweep, false, glowPaint);
      canvas.drawArc(rect, -math.pi / 2, sweep, false, roadPaint);
    }

    if (travelProgress > 0) {
      final angle = -math.pi / 2 + math.pi * 2 * travelProgress;
      final point = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );
      final dotGlow = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xFFB88A2D).withValues(alpha: 0.35);
      final dot = Paint()..color = const Color(0xFFC69B3C);
      canvas.drawCircle(point, 11.5, dotGlow);
      canvas.drawCircle(point, 4.5, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitRoadPainter oldDelegate) {
    return oldDelegate.drawProgress != drawProgress ||
        oldDelegate.travelProgress != travelProgress ||
        oldDelegate.glowPulse != glowPulse;
  }
}
