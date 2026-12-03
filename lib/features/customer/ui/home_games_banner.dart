import 'package:flutter/material.dart';

import '../../games/data/home_banner_api.dart';

/// Home promotion that opens Maslaki Games. The admin sets its texts, date,
/// colour and target game ([HomeGamesBannerConfig]); the artwork is bundled
/// so it shows without a network request.
class HomeGamesBanner extends StatelessWidget {
  const HomeGamesBanner({
    super.key,
    required this.onTap,
    this.config = const HomeGamesBannerConfig(),
    this.onEdit,
  });

  final VoidCallback onTap;
  final HomeGamesBannerConfig config;

  /// Shown as a small pencil for admins who may edit the banner.
  final VoidCallback? onEdit;

  static const asset = 'assets/images/home/games_tournament_20261130.png';
  static const gold = Color(0xFFFFD584);

  @override
  Widget build(BuildContext context) {
    final tint = config.tint;
    final date = config.displayDate;
    final label = [
      config.title,
      config.subtitle,
      if (date != null) '${config.badge} $date',
    ].where((s) => s.trim().isNotEmpty).join('، ');
    return LayoutBuilder(
      builder: (context, constraints) {
        // The artwork keeps its props at both ends; cover-cropping a wide
        // banner only trims its plain top and bottom.
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        final height = (width / 3.6).clamp(100.0, 150.0);
        return SizedBox(
          height: height,
          child: Semantics(
            button: true,
            label: label,
            child: Material(
              color: tint,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              elevation: 2,
              shadowColor: Colors.black26,
              child: InkWell(
                onTap: onTap,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Image.asset(
                        asset,
                        fit: BoxFit.cover,
                        cacheWidth: 1200,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                    // The admin's colour as a band behind the texts; the
                    // props at both ends keep their own colours.
                    if (config.color != 'emerald')
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                tint.withValues(alpha: 0),
                                tint.withValues(alpha: 0.94),
                                tint.withValues(alpha: 0.94),
                                tint.withValues(alpha: 0),
                              ],
                              stops: const [0.14, 0.33, 0.67, 0.86],
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        // The artwork is not mirrored, so lay out physically.
                        textDirection: TextDirection.ltr,
                        children: [
                          SizedBox(width: width * 0.2),
                          Expanded(
                            child: ExcludeSemantics(
                              child: _Texts(config: config, date: date),
                            ),
                          ),
                          SizedBox(width: width * 0.1),
                          _Chevron(color: tint),
                        ],
                      ),
                    ),
                    if (onEdit != null)
                      PositionedDirectional(
                        top: 4,
                        end: 4,
                        child: Material(
                          color: Colors.black38,
                          shape: const CircleBorder(),
                          child: IconButton(
                            key: const ValueKey('home-games-banner-edit'),
                            tooltip: 'تعديل لوحة الألعاب',
                            visualDensity: VisualDensity.compact,
                            iconSize: 16,
                            color: Colors.white,
                            onPressed: onEdit,
                            icon: const Icon(Icons.edit_rounded),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Texts extends StatelessWidget {
  const _Texts({required this.config, required this.date});

  final HomeGamesBannerConfig config;
  final String? date;

  @override
  Widget build(BuildContext context) {
    // The last word of the title is gold, like «ألعاب مسلكي».
    final title = config.title.trim();
    final cut = title.lastIndexOf(' ');
    final head = cut > 0 ? '${title.substring(0, cut)} ' : '';
    final tail = cut > 0 ? title.substring(cut + 1) : title;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                if (head.isNotEmpty) TextSpan(text: head),
                TextSpan(
                  text: tail,
                  style: const TextStyle(color: HomeGamesBanner.gold),
                ),
              ],
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              height: 1.15,
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: Colors.black38, blurRadius: 6)],
            ),
          ),
          if (config.subtitle.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              config.subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (date != null) ...[
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: HomeGamesBanner.gold.withValues(alpha: 0.7),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (config.badge.trim().isNotEmpty) ...[
                    Text(config.badge, style: _pillStyle),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    date!,
                    textDirection: TextDirection.ltr,
                    style: _pillStyle,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _pillStyle = TextStyle(
    color: HomeGamesBanner.gold,
    fontSize: 12,
    fontWeight: FontWeight.w800,
    height: 1.3,
  );
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: 15,
      backgroundColor: Colors.white,
      child: Icon(Icons.chevron_right_rounded, color: color),
    );
  }
}
