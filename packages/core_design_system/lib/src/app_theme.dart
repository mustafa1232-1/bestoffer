import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'system_ui_styles.dart';
import 'theme_preset.dart';

@immutable
class MaslakiThemeTokens extends ThemeExtension<MaslakiThemeTokens> {
  final Color backgroundPrimary;
  final Color backgroundSecondary;
  final Color backgroundTertiary;
  final Color surfacePrimary;
  final Color surfaceSecondary;
  final Color cardPrimary;
  final Color cardElevated;
  final Color primaryAccent;
  final Color secondaryAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color borderSubtle;
  final Color success;
  final Color warning;
  final Color danger;
  final Color glowPrimary;
  final Color glowSecondary;

  const MaslakiThemeTokens({
    required this.backgroundPrimary,
    required this.backgroundSecondary,
    required this.backgroundTertiary,
    required this.surfacePrimary,
    required this.surfaceSecondary,
    required this.cardPrimary,
    required this.cardElevated,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.borderSubtle,
    required this.success,
    required this.warning,
    required this.danger,
    required this.glowPrimary,
    required this.glowSecondary,
  });

  /// Light base palette: warm neutral grouped background, white cards,
  /// a calm emerald accent and muted gold used only for highlights.
  const MaslakiThemeTokens.darkPremium()
    : this(
        backgroundPrimary: const Color(0xFFF5F4F0),
        backgroundSecondary: const Color(0xFFEFEDE7),
        backgroundTertiary: const Color(0xFFE9E7E0),
        surfacePrimary: const Color(0xFFFFFFFF),
        surfaceSecondary: const Color(0xFFF3F2EE),
        cardPrimary: const Color(0xFFFFFFFF),
        cardElevated: const Color(0xFFFAF9F6),
        primaryAccent: const Color(0xFF2E6A51),
        secondaryAccent: const Color(0xFF9A7434),
        textPrimary: const Color(0xFF121815),
        textSecondary: const Color(0xFF3F4A45),
        textMuted: const Color(0xFF66706B),
        borderSubtle: const Color(0xFFE2E0D9),
        success: const Color(0xFF2E7D4F),
        warning: const Color(0xFFA86A12),
        danger: const Color(0xFFB42318),
        glowPrimary: const Color(0x1F2E6A51),
        glowSecondary: const Color(0x1F9A7434),
      );

  /// «مسلكي الأصلي» — الاتجاه الرسمي (= darkPremium، الاسم للتوافق فقط).
  const MaslakiThemeTokens.maslakiOriginal() : this.darkPremium();

  /// «شفق مسلكي» — أخضر مائل للأزرق مع ذهبي أهدأ.
  const MaslakiThemeTokens.maslakiTwilight()
    : this(
        backgroundPrimary: const Color(0xFFF3F5F4),
        backgroundSecondary: const Color(0xFFECEFEE),
        backgroundTertiary: const Color(0xFFE6EAE9),
        surfacePrimary: const Color(0xFFFFFFFF),
        surfaceSecondary: const Color(0xFFF1F4F3),
        cardPrimary: const Color(0xFFFFFFFF),
        cardElevated: const Color(0xFFF8FAF9),
        primaryAccent: const Color(0xFF2B6463),
        secondaryAccent: const Color(0xFF8A6D3B),
        textPrimary: const Color(0xFF111817),
        textSecondary: const Color(0xFF3C4948),
        textMuted: const Color(0xFF636F6E),
        borderSubtle: const Color(0xFFDDE2E1),
        success: const Color(0xFF2E7D4F),
        warning: const Color(0xFFA86A12),
        danger: const Color(0xFFB42318),
        glowPrimary: const Color(0x1F2B6463),
        glowSecondary: const Color(0x1F8A6D3B),
      );

  /// «مسلكي المرجاني» — عاجي دافئ مع لمسة مرجانية.
  const MaslakiThemeTokens.maslakiCoral()
    : this(
        backgroundPrimary: const Color(0xFFF7F3EE),
        backgroundSecondary: const Color(0xFFF1EBE4),
        backgroundTertiary: const Color(0xFFEBE4DC),
        surfacePrimary: const Color(0xFFFFFFFF),
        surfaceSecondary: const Color(0xFFF6F1EC),
        cardPrimary: const Color(0xFFFFFFFF),
        cardElevated: const Color(0xFFFCF9F6),
        primaryAccent: const Color(0xFF34604E),
        secondaryAccent: const Color(0xFFB0573F),
        textPrimary: const Color(0xFF17130F),
        textSecondary: const Color(0xFF4A423B),
        textMuted: const Color(0xFF6F6760),
        borderSubtle: const Color(0xFFE6DED5),
        success: const Color(0xFF2E7D4F),
        warning: const Color(0xFFA86A12),
        danger: const Color(0xFFB42318),
        glowPrimary: const Color(0x1F2E6A51),
        glowSecondary: const Color(0x1FB0573F),
      );

  /// Dark base palette: near-black background, layered grey surfaces and a
  /// lighter emerald/gold so text and accents keep WCAG AA contrast.
  const MaslakiThemeTokens.night()
    : this(
        backgroundPrimary: const Color(0xFF0B0D0C),
        backgroundSecondary: const Color(0xFF111413),
        backgroundTertiary: const Color(0xFF151917),
        surfacePrimary: const Color(0xFF171B19),
        surfaceSecondary: const Color(0xFF1F2421),
        cardPrimary: const Color(0xFF171B19),
        cardElevated: const Color(0xFF1F2421),
        primaryAccent: const Color(0xFF6CBF97),
        secondaryAccent: const Color(0xFFD4B06A),
        textPrimary: const Color(0xFFF1F3F2),
        textSecondary: const Color(0xFFC3CAC6),
        textMuted: const Color(0xFF959E9A),
        borderSubtle: const Color(0xFF2B312E),
        success: const Color(0xFF5CC08A),
        warning: const Color(0xFFE0A84A),
        danger: const Color(0xFFF07167),
        glowPrimary: const Color(0x266CBF97),
        glowSecondary: const Color(0x26D4B06A),
      );

  const MaslakiThemeTokens.nightTwilight()
    : this(
        backgroundPrimary: const Color(0xFF0A0D0D),
        backgroundSecondary: const Color(0xFF101414),
        backgroundTertiary: const Color(0xFF141919),
        surfacePrimary: const Color(0xFF161B1B),
        surfaceSecondary: const Color(0xFF1E2424),
        cardPrimary: const Color(0xFF161B1B),
        cardElevated: const Color(0xFF1E2424),
        primaryAccent: const Color(0xFF6BBDBB),
        secondaryAccent: const Color(0xFFCDB07A),
        textPrimary: const Color(0xFFF0F3F3),
        textSecondary: const Color(0xFFC1CACA),
        textMuted: const Color(0xFF939E9D),
        borderSubtle: const Color(0xFF2A3131),
        success: const Color(0xFF5CC08A),
        warning: const Color(0xFFE0A84A),
        danger: const Color(0xFFF07167),
        glowPrimary: const Color(0x266BBDBB),
        glowSecondary: const Color(0x26CDB07A),
      );

  const MaslakiThemeTokens.nightCoral()
    : this(
        backgroundPrimary: const Color(0xFF0D0B0A),
        backgroundSecondary: const Color(0xFF141110),
        backgroundTertiary: const Color(0xFF191514),
        surfacePrimary: const Color(0xFF1B1716),
        surfaceSecondary: const Color(0xFF241F1D),
        cardPrimary: const Color(0xFF1B1716),
        cardElevated: const Color(0xFF241F1D),
        primaryAccent: const Color(0xFF79BD9C),
        secondaryAccent: const Color(0xFFE8927C),
        textPrimary: const Color(0xFFF4F1EF),
        textSecondary: const Color(0xFFCBC3BE),
        textMuted: const Color(0xFF9F9792),
        borderSubtle: const Color(0xFF332C29),
        success: const Color(0xFF5CC08A),
        warning: const Color(0xFFE0A84A),
        danger: const Color(0xFFF07167),
        glowPrimary: const Color(0x266CBF97),
        glowSecondary: const Color(0x26E8927C),
      );

  bool get isDark => backgroundPrimary.computeLuminance() < 0.2;

  @override
  MaslakiThemeTokens copyWith({
    Color? backgroundPrimary,
    Color? backgroundSecondary,
    Color? backgroundTertiary,
    Color? surfacePrimary,
    Color? surfaceSecondary,
    Color? cardPrimary,
    Color? cardElevated,
    Color? primaryAccent,
    Color? secondaryAccent,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? borderSubtle,
    Color? success,
    Color? warning,
    Color? danger,
    Color? glowPrimary,
    Color? glowSecondary,
  }) {
    return MaslakiThemeTokens(
      backgroundPrimary: backgroundPrimary ?? this.backgroundPrimary,
      backgroundSecondary: backgroundSecondary ?? this.backgroundSecondary,
      backgroundTertiary: backgroundTertiary ?? this.backgroundTertiary,
      surfacePrimary: surfacePrimary ?? this.surfacePrimary,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      cardPrimary: cardPrimary ?? this.cardPrimary,
      cardElevated: cardElevated ?? this.cardElevated,
      primaryAccent: primaryAccent ?? this.primaryAccent,
      secondaryAccent: secondaryAccent ?? this.secondaryAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      glowPrimary: glowPrimary ?? this.glowPrimary,
      glowSecondary: glowSecondary ?? this.glowSecondary,
    );
  }

  @override
  MaslakiThemeTokens lerp(ThemeExtension<MaslakiThemeTokens>? other, double t) {
    if (other is! MaslakiThemeTokens) return this;
    return MaslakiThemeTokens(
      backgroundPrimary: Color.lerp(
        backgroundPrimary,
        other.backgroundPrimary,
        t,
      )!,
      backgroundSecondary: Color.lerp(
        backgroundSecondary,
        other.backgroundSecondary,
        t,
      )!,
      backgroundTertiary: Color.lerp(
        backgroundTertiary,
        other.backgroundTertiary,
        t,
      )!,
      surfacePrimary: Color.lerp(surfacePrimary, other.surfacePrimary, t)!,
      surfaceSecondary: Color.lerp(
        surfaceSecondary,
        other.surfaceSecondary,
        t,
      )!,
      cardPrimary: Color.lerp(cardPrimary, other.cardPrimary, t)!,
      cardElevated: Color.lerp(cardElevated, other.cardElevated, t)!,
      primaryAccent: Color.lerp(primaryAccent, other.primaryAccent, t)!,
      secondaryAccent: Color.lerp(secondaryAccent, other.secondaryAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      glowPrimary: Color.lerp(glowPrimary, other.glowPrimary, t)!,
      glowSecondary: Color.lerp(glowSecondary, other.glowSecondary, t)!,
    );
  }
}

typedef MaslakiLuxuryTokens = MaslakiThemeTokens;

@immutable
class MaslakiTypographyTokens extends ThemeExtension<MaslakiTypographyTokens> {
  final String displayFamily;
  final String bodyFamily;
  final double displayLarge;
  final double pageTitle;
  final double sectionTitle;
  final double cardTitle;
  final double body;
  final double caption;
  final double micro;

  const MaslakiTypographyTokens({
    required this.displayFamily,
    required this.bodyFamily,
    required this.displayLarge,
    required this.pageTitle,
    required this.sectionTitle,
    required this.cardTitle,
    required this.body,
    required this.caption,
    required this.micro,
  });

  const MaslakiTypographyTokens.luxury()
    : this(
        displayFamily: 'TajawalLocal',
        bodyFamily: 'TajawalLocal',
        displayLarge: 34,
        pageTitle: 26,
        sectionTitle: 20,
        cardTitle: 17,
        body: 14,
        caption: 12,
        micro: 10,
      );

  @override
  MaslakiTypographyTokens copyWith({
    String? displayFamily,
    String? bodyFamily,
    double? displayLarge,
    double? pageTitle,
    double? sectionTitle,
    double? cardTitle,
    double? body,
    double? caption,
    double? micro,
  }) {
    return MaslakiTypographyTokens(
      displayFamily: displayFamily ?? this.displayFamily,
      bodyFamily: bodyFamily ?? this.bodyFamily,
      displayLarge: displayLarge ?? this.displayLarge,
      pageTitle: pageTitle ?? this.pageTitle,
      sectionTitle: sectionTitle ?? this.sectionTitle,
      cardTitle: cardTitle ?? this.cardTitle,
      body: body ?? this.body,
      caption: caption ?? this.caption,
      micro: micro ?? this.micro,
    );
  }

  @override
  MaslakiTypographyTokens lerp(
    ThemeExtension<MaslakiTypographyTokens>? other,
    double t,
  ) {
    if (other is! MaslakiTypographyTokens) return this;
    return MaslakiTypographyTokens(
      displayFamily: t < 0.5 ? displayFamily : other.displayFamily,
      bodyFamily: t < 0.5 ? bodyFamily : other.bodyFamily,
      displayLarge: lerpDouble(displayLarge, other.displayLarge, t)!,
      pageTitle: lerpDouble(pageTitle, other.pageTitle, t)!,
      sectionTitle: lerpDouble(sectionTitle, other.sectionTitle, t)!,
      cardTitle: lerpDouble(cardTitle, other.cardTitle, t)!,
      body: lerpDouble(body, other.body, t)!,
      caption: lerpDouble(caption, other.caption, t)!,
      micro: lerpDouble(micro, other.micro, t)!,
    );
  }
}

@immutable
class MaslakiMotionTokens extends ThemeExtension<MaslakiMotionTokens> {
  final Duration fast;
  final Duration normal;
  final Duration slow;
  final Curve emphasizedCurve;
  final Curve exitCurve;

  const MaslakiMotionTokens({
    required this.fast,
    required this.normal,
    required this.slow,
    required this.emphasizedCurve,
    required this.exitCurve,
  });

  const MaslakiMotionTokens.luxury()
    : this(
        fast: const Duration(milliseconds: 120),
        normal: const Duration(milliseconds: 220),
        slow: const Duration(milliseconds: 360),
        emphasizedCurve: Curves.easeOutCubic,
        exitCurve: Curves.easeInCubic,
      );

  @override
  MaslakiMotionTokens copyWith({
    Duration? fast,
    Duration? normal,
    Duration? slow,
    Curve? emphasizedCurve,
    Curve? exitCurve,
  }) {
    return MaslakiMotionTokens(
      fast: fast ?? this.fast,
      normal: normal ?? this.normal,
      slow: slow ?? this.slow,
      emphasizedCurve: emphasizedCurve ?? this.emphasizedCurve,
      exitCurve: exitCurve ?? this.exitCurve,
    );
  }

  @override
  MaslakiMotionTokens lerp(
    ThemeExtension<MaslakiMotionTokens>? other,
    double t,
  ) {
    if (other is! MaslakiMotionTokens) return this;
    return MaslakiMotionTokens(
      fast: Duration(
        milliseconds: lerpDouble(
          fast.inMilliseconds.toDouble(),
          other.fast.inMilliseconds.toDouble(),
          t,
        )!.round(),
      ),
      normal: Duration(
        milliseconds: lerpDouble(
          normal.inMilliseconds.toDouble(),
          other.normal.inMilliseconds.toDouble(),
          t,
        )!.round(),
      ),
      slow: Duration(
        milliseconds: lerpDouble(
          slow.inMilliseconds.toDouble(),
          other.slow.inMilliseconds.toDouble(),
          t,
        )!.round(),
      ),
      emphasizedCurve: t < 0.5 ? emphasizedCurve : other.emphasizedCurve,
      exitCurve: t < 0.5 ? exitCurve : other.exitCurve,
    );
  }
}

@immutable
class MaslakiShellTokens extends ThemeExtension<MaslakiShellTokens> {
  final double screenRadius;
  final double cardRadius;
  final double chipRadius;
  final double fieldRadius;
  final double navRadius;
  final double borderWidth;
  final double outerPadding;
  final double contentSpacing;
  final double bottomNavHeight;

  const MaslakiShellTokens({
    required this.screenRadius,
    required this.cardRadius,
    required this.chipRadius,
    required this.fieldRadius,
    required this.navRadius,
    required this.borderWidth,
    required this.outerPadding,
    required this.contentSpacing,
    required this.bottomNavHeight,
  });

  const MaslakiShellTokens.luxury()
    : this(
        screenRadius: 28,
        cardRadius: 24,
        chipRadius: 18,
        fieldRadius: 20,
        navRadius: 26,
        borderWidth: 1.0,
        outerPadding: 20,
        contentSpacing: 20,
        bottomNavHeight: 82,
      );

  @override
  MaslakiShellTokens copyWith({
    double? screenRadius,
    double? cardRadius,
    double? chipRadius,
    double? fieldRadius,
    double? navRadius,
    double? borderWidth,
    double? outerPadding,
    double? contentSpacing,
    double? bottomNavHeight,
  }) {
    return MaslakiShellTokens(
      screenRadius: screenRadius ?? this.screenRadius,
      cardRadius: cardRadius ?? this.cardRadius,
      chipRadius: chipRadius ?? this.chipRadius,
      fieldRadius: fieldRadius ?? this.fieldRadius,
      navRadius: navRadius ?? this.navRadius,
      borderWidth: borderWidth ?? this.borderWidth,
      outerPadding: outerPadding ?? this.outerPadding,
      contentSpacing: contentSpacing ?? this.contentSpacing,
      bottomNavHeight: bottomNavHeight ?? this.bottomNavHeight,
    );
  }

  @override
  MaslakiShellTokens lerp(ThemeExtension<MaslakiShellTokens>? other, double t) {
    if (other is! MaslakiShellTokens) return this;
    return MaslakiShellTokens(
      screenRadius: lerpDouble(screenRadius, other.screenRadius, t)!,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      chipRadius: lerpDouble(chipRadius, other.chipRadius, t)!,
      fieldRadius: lerpDouble(fieldRadius, other.fieldRadius, t)!,
      navRadius: lerpDouble(navRadius, other.navRadius, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
      outerPadding: lerpDouble(outerPadding, other.outerPadding, t)!,
      contentSpacing: lerpDouble(contentSpacing, other.contentSpacing, t)!,
      bottomNavHeight: lerpDouble(bottomNavHeight, other.bottomNavHeight, t)!,
    );
  }
}

@immutable
class AppVisualTheme extends ThemeExtension<AppVisualTheme> {
  final Color bgStart;
  final Color bgMiddle;
  final Color bgEnd;
  final Color glassBase;
  final Color glassStrong;
  final Color heroTop;
  final Color heroBottom;
  final Color accentBlue;
  final Color accentViolet;
  final Color accentCyan;
  final Color accentGold;

  const AppVisualTheme({
    required this.bgStart,
    required this.bgMiddle,
    required this.bgEnd,
    required this.glassBase,
    required this.glassStrong,
    required this.heroTop,
    required this.heroBottom,
    required this.accentBlue,
    required this.accentViolet,
    required this.accentCyan,
    required this.accentGold,
  });

  const AppVisualTheme.premium()
    : this(
        bgStart: const Color(0xFFF5F4F0),
        bgMiddle: const Color(0xFFF5F4F0),
        bgEnd: const Color(0xFFF5F4F0),
        glassBase: const Color(0xFFFFFFFF),
        glassStrong: const Color(0xFFFFFFFF),
        heroTop: const Color(0xFF2E6A51),
        heroBottom: const Color(0xFF1D4A38),
        accentBlue: const Color(0xFF2F4A63),
        accentViolet: const Color(0xFFDCE6DF),
        accentCyan: const Color(0xFF2E6A51),
        accentGold: const Color(0xFF9A7434),
      );

  const AppVisualTheme.premiumLight() : this.premium();

  const AppVisualTheme.night()
    : this(
        bgStart: const Color(0xFF0B0D0C),
        bgMiddle: const Color(0xFF0B0D0C),
        bgEnd: const Color(0xFF0B0D0C),
        glassBase: const Color(0xFF171B19),
        glassStrong: const Color(0xFF1F2421),
        heroTop: const Color(0xFF1D3F31),
        heroBottom: const Color(0xFF122A20),
        accentBlue: const Color(0xFF8FB3D9),
        accentViolet: const Color(0xFF26302B),
        accentCyan: const Color(0xFF6CBF97),
        accentGold: const Color(0xFFD4B06A),
      );

  @override
  AppVisualTheme copyWith({
    Color? bgStart,
    Color? bgMiddle,
    Color? bgEnd,
    Color? glassBase,
    Color? glassStrong,
    Color? heroTop,
    Color? heroBottom,
    Color? accentBlue,
    Color? accentViolet,
    Color? accentCyan,
    Color? accentGold,
  }) {
    return AppVisualTheme(
      bgStart: bgStart ?? this.bgStart,
      bgMiddle: bgMiddle ?? this.bgMiddle,
      bgEnd: bgEnd ?? this.bgEnd,
      glassBase: glassBase ?? this.glassBase,
      glassStrong: glassStrong ?? this.glassStrong,
      heroTop: heroTop ?? this.heroTop,
      heroBottom: heroBottom ?? this.heroBottom,
      accentBlue: accentBlue ?? this.accentBlue,
      accentViolet: accentViolet ?? this.accentViolet,
      accentCyan: accentCyan ?? this.accentCyan,
      accentGold: accentGold ?? this.accentGold,
    );
  }

  @override
  AppVisualTheme lerp(ThemeExtension<AppVisualTheme>? other, double t) {
    if (other is! AppVisualTheme) return this;
    return AppVisualTheme(
      bgStart: Color.lerp(bgStart, other.bgStart, t)!,
      bgMiddle: Color.lerp(bgMiddle, other.bgMiddle, t)!,
      bgEnd: Color.lerp(bgEnd, other.bgEnd, t)!,
      glassBase: Color.lerp(glassBase, other.glassBase, t)!,
      glassStrong: Color.lerp(glassStrong, other.glassStrong, t)!,
      heroTop: Color.lerp(heroTop, other.heroTop, t)!,
      heroBottom: Color.lerp(heroBottom, other.heroBottom, t)!,
      accentBlue: Color.lerp(accentBlue, other.accentBlue, t)!,
      accentViolet: Color.lerp(accentViolet, other.accentViolet, t)!,
      accentCyan: Color.lerp(accentCyan, other.accentCyan, t)!,
      accentGold: Color.lerp(accentGold, other.accentGold, t)!,
    );
  }
}

extension AppVisualThemeContextX on BuildContext {
  AppVisualTheme get visualTheme =>
      Theme.of(this).extension<AppVisualTheme>() ??
      const AppVisualTheme.premium();

  MaslakiThemeTokens get maslakiTokens =>
      Theme.of(this).extension<MaslakiThemeTokens>() ??
      const MaslakiThemeTokens.darkPremium();

  MaslakiLuxuryTokens get luxuryTokens => maslakiTokens;

  MaslakiTypographyTokens get maslakiTypography =>
      Theme.of(this).extension<MaslakiTypographyTokens>() ??
      const MaslakiTypographyTokens.luxury();

  MaslakiMotionTokens get maslakiMotion =>
      Theme.of(this).extension<MaslakiMotionTokens>() ??
      const MaslakiMotionTokens.luxury();

  MaslakiShellTokens get maslakiShell =>
      Theme.of(this).extension<MaslakiShellTokens>() ??
      const MaslakiShellTokens.luxury();
}

class AppTheme {
  static const MaslakiThemeTokens _tokens = MaslakiThemeTokens.darkPremium();
  static const MaslakiTypographyTokens _type = MaslakiTypographyTokens.luxury();
  static const MaslakiMotionTokens _motion = MaslakiMotionTokens.luxury();
  static const MaslakiShellTokens _shell = MaslakiShellTokens.luxury();

  /// Bundled Tajawal (assets/fonts). Shipping the font avoids the runtime
  /// google_fonts download, so first launch renders final text immediately
  /// and every Arabic glyph is available offline.
  static const String fontFamily = 'TajawalLocal';

  /// يختار لوحة الألوان حسب الثيم الرسمي والوضع (فاتح/داكن).
  static MaslakiThemeTokens tokensForTheme(
    MaslakiTheme theme, {
    Brightness brightness = Brightness.light,
  }) {
    final dark = brightness == Brightness.dark;
    switch (theme) {
      case MaslakiTheme.twilight:
        return dark
            ? const MaslakiThemeTokens.nightTwilight()
            : const MaslakiThemeTokens.maslakiTwilight();
      case MaslakiTheme.coral:
        return dark
            ? const MaslakiThemeTokens.nightCoral()
            : const MaslakiThemeTokens.maslakiCoral();
      case MaslakiTheme.original:
        return dark
            ? const MaslakiThemeTokens.night()
            : const MaslakiThemeTokens.maslakiOriginal();
    }
  }

  /// يبني ThemeData لأحد الثيمات الثلاثة بالوضع المطلوب.
  static ThemeData themed(
    MaslakiTheme theme, {
    Brightness brightness = Brightness.light,
  }) {
    return build(tokensForTheme(theme, brightness: brightness));
  }

  static ThemeData light({
    AppThemePreset preset = AppThemePreset.midnightBlue,
    MaslakiThemeTokens? tokens,
  }) {
    return build(tokens ?? _tokens);
  }

  static ThemeData dark({
    AppThemePreset preset = AppThemePreset.midnightBlue,
    MaslakiThemeTokens? tokens,
  }) {
    return build(tokens ?? const MaslakiThemeTokens.night());
  }

  static ThemeData build(MaslakiThemeTokens t) {
    final isDark = t.isDark;
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final visual = isDark
        ? const AppVisualTheme.night()
        : const AppVisualTheme.premium();
    final onAccent = isDark ? const Color(0xFF0B1F16) : Colors.white;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: t.primaryAccent,
      onPrimary: onAccent,
      secondary: t.secondaryAccent,
      onSecondary: isDark ? const Color(0xFF1F1606) : Colors.white,
      tertiary: t.success,
      onTertiary: onAccent,
      error: t.danger,
      onError: isDark ? const Color(0xFF2A0705) : Colors.white,
      surface: t.surfacePrimary,
      onSurface: t.textPrimary,
      onSurfaceVariant: t.textSecondary,
      surfaceContainerLowest: t.backgroundPrimary,
      surfaceContainerLow: t.backgroundSecondary,
      surfaceContainer: t.surfaceSecondary,
      surfaceContainerHigh: t.cardElevated,
      surfaceContainerHighest: t.surfaceSecondary,
      primaryContainer: t.primaryAccent.withValues(alpha: isDark ? 0.22 : 0.12),
      onPrimaryContainer: t.textPrimary,
      secondaryContainer: t.secondaryAccent.withValues(
        alpha: isDark ? 0.22 : 0.14,
      ),
      onSecondaryContainer: t.textPrimary,
      tertiaryContainer: t.backgroundSecondary,
      onTertiaryContainer: t.textPrimary,
      outline: t.borderSubtle,
      outlineVariant: t.borderSubtle.withValues(alpha: 0.7),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: t.textPrimary,
      onInverseSurface: t.surfacePrimary,
      inversePrimary: t.primaryAccent.withValues(alpha: 0.48),
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      fontFamily: fontFamily,
      extensions: <ThemeExtension<dynamic>>[t, visual, _type, _motion, _shell],
    );

    final textTheme = _buildTextTheme(base.textTheme, t);

    return base.copyWith(
      textTheme: textTheme,
      // Pages sit on the flat AppBackdrop colour painted under the navigator.
      scaffoldBackgroundColor: Colors.transparent,
      // Legacy DropdownButton routes use canvasColor as their menu surface.
      // Keep it opaque so menu options never blend into the form underneath.
      canvasColor: t.surfacePrimary,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        // Color-free overlay: the M3 AppBar default sets a transparent
        // statusBarColor, which routes to deprecated Window APIs.
        systemOverlayStyle: isDark
            ? MaslakiSystemUiStyles.lightIcons
            : MaslakiSystemUiStyles.darkIcons,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        toolbarHeight: 58,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: t.textPrimary,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: t.textPrimary),
        iconTheme: IconThemeData(color: t.primaryAccent, size: 24),
        actionsIconTheme: IconThemeData(color: t.primaryAccent, size: 24),
      ),
      iconTheme: IconThemeData(color: t.textSecondary, size: 24),
      drawerTheme: DrawerThemeData(
        backgroundColor: t.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(
            right: Radius.circular(_shell.screenRadius),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: t.cardPrimary,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.4 : 0.06),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_shell.cardRadius),
          side: BorderSide(
            color: isDark ? t.borderSubtle : Colors.transparent,
            width: 0.6,
          ),
        ),
      ),
      dividerColor: t.borderSubtle,
      dividerTheme: DividerThemeData(
        color: t.borderSubtle,
        thickness: 0.6,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.surfaceSecondary,
        errorMaxLines: 3,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        errorStyle: textTheme.bodySmall?.copyWith(
          color: t.danger,
          fontWeight: FontWeight.w700,
        ),
        border: _fieldBorder(_shell.fieldRadius),
        enabledBorder: _fieldBorder(_shell.fieldRadius),
        disabledBorder: _fieldBorder(_shell.fieldRadius),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(_shell.fieldRadius),
          borderSide: BorderSide(color: t.primaryAccent, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(_shell.fieldRadius),
          borderSide: BorderSide(color: t.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(_shell.fieldRadius),
          borderSide: BorderSide(color: t.danger, width: 1.4),
        ),
        labelStyle: textTheme.bodyMedium?.copyWith(color: t.textSecondary),
        floatingLabelStyle: textTheme.bodyMedium?.copyWith(
          color: t.primaryAccent,
          fontWeight: FontWeight.w700,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: t.textMuted),
        prefixIconColor: t.textMuted,
        suffixIconColor: t.textMuted,
      ),
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(t.surfaceSecondary),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        textStyle: WidgetStatePropertyAll(
          textTheme.bodyLarge?.copyWith(color: t.textPrimary),
        ),
        hintStyle: WidgetStatePropertyAll(
          textTheme.bodyMedium?.copyWith(color: t.textMuted),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsetsDirectional.symmetric(horizontal: 16),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_shell.fieldRadius),
            side: BorderSide(color: t.borderSubtle),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: textTheme.bodyLarge?.copyWith(color: t.textPrimary),
        menuStyle: _menuStyle(t),
      ),
      menuTheme: MenuThemeData(style: _menuStyle(t)),
      popupMenuTheme: PopupMenuThemeData(
        color: t.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: 0.2),
        elevation: 8,
        position: PopupMenuPosition.under,
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: t.borderSubtle),
        ),
        textStyle: textTheme.bodyLarge?.copyWith(color: t.textPrimary),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return textTheme.bodyLarge?.copyWith(
            color: states.contains(WidgetState.disabled)
                ? t.textMuted
                : t.textPrimary,
          );
        }),
        iconColor: t.primaryAccent,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 52),
          elevation: 0,
          backgroundColor: t.primaryAccent,
          foregroundColor: onAccent,
          disabledBackgroundColor: t.surfaceSecondary,
          disabledForegroundColor: t.textMuted,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_shell.fieldRadius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: textTheme.labelLarge?.copyWith(fontSize: 16),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          backgroundColor: t.primaryAccent,
          foregroundColor: onAccent,
          disabledBackgroundColor: t.surfaceSecondary,
          disabledForegroundColor: t.textMuted,
          textStyle: textTheme.labelLarge?.copyWith(fontSize: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_shell.fieldRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          foregroundColor: t.textPrimary,
          side: BorderSide(color: t.borderSubtle, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_shell.fieldRadius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: t.primaryAccent,
          minimumSize: const Size(44, 44),
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.primaryAccent,
        foregroundColor: onAccent,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        extendedTextStyle: textTheme.labelLarge?.copyWith(fontSize: 15),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: t.primaryAccent,
        unselectedLabelColor: t.textMuted,
        indicatorColor: t.primaryAccent,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: t.borderSubtle,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w400,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: WidgetStatePropertyAll(BorderSide(color: t.borderSubtle)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? t.primaryAccent : null,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? onAccent : t.textPrimary,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 66,
        backgroundColor: t.surfacePrimary.withValues(alpha: 0.94),
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            color: selected ? t.primaryAccent : t.textMuted,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? t.primaryAccent : t.textMuted,
            size: 25,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: t.surfacePrimary,
        indicatorColor: t.primaryAccent.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(color: t.primaryAccent),
        unselectedIconTheme: IconThemeData(color: t.textMuted),
        selectedLabelTextStyle: textTheme.labelLarge?.copyWith(
          color: t.primaryAccent,
        ),
        unselectedLabelTextStyle: textTheme.labelLarge?.copyWith(
          color: t.textMuted,
          fontWeight: FontWeight.w400,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: t.surfaceSecondary,
        selectedColor: t.primaryAccent.withValues(alpha: isDark ? 0.24 : 0.14),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        showCheckmark: false,
        labelStyle: textTheme.labelMedium?.copyWith(color: t.textPrimary),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: t.primaryAccent,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: t.primaryAccent,
        textColor: t.textPrimary,
        minVerticalPadding: 10,
        titleTextStyle: textTheme.titleSmall?.copyWith(color: t.textPrimary),
        subtitleTextStyle: textTheme.bodySmall?.copyWith(
          color: t.textSecondary,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? t.success : t.surfaceSecondary,
        ),
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackOutlineColor: WidgetStatePropertyAll(t.borderSubtle),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? const Color(0xFF2A302D)
            : const Color(0xFF1C211E),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
        actionTextColor: isDark ? t.secondaryAccent : const Color(0xFFE2C27F),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        showDuration: const Duration(seconds: 3),
        preferBelow: true,
        textStyle: textTheme.bodySmall?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
        decoration: BoxDecoration(
          color: const Color(0xEE1C211E),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(3),
        radius: const Radius.circular(99),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.dragged)
              ? t.primaryAccent
              : t.textMuted.withValues(alpha: 0.42);
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.primaryAccent,
        linearTrackColor: t.surfaceSecondary,
        circularTrackColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.surfacePrimary,
        modalBackgroundColor: t.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: t.borderSubtle,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(_shell.screenRadius),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_shell.cardRadius),
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: t.danger,
        textColor: Colors.white,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          // Preserve each platform's navigation language. iOS keeps the edge
          // swipe-back gesture; Android uses its Material forward transition.
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }

  static OutlineInputBorder _fieldBorder(double radius) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide.none,
    );
  }

  static MenuStyle _menuStyle(MaslakiThemeTokens t) {
    return MenuStyle(
      backgroundColor: WidgetStatePropertyAll(t.surfacePrimary),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      shadowColor: WidgetStatePropertyAll(Colors.black.withValues(alpha: 0.2)),
      elevation: const WidgetStatePropertyAll(8),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
      side: WidgetStatePropertyAll(BorderSide(color: t.borderSubtle)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  /// HIG-like hierarchy (Large Title / Title / Headline / Body / Footnote).
  /// Tajawal ships in Regular and Bold, so weights collapse to those two.
  static TextTheme _buildTextTheme(TextTheme base, MaslakiThemeTokens t) {
    TextStyle? s(
      TextStyle? x,
      double size,
      double height,
      FontWeight w,
      Color c,
    ) => x?.copyWith(
      fontFamily: fontFamily,
      fontSize: size,
      height: height,
      fontWeight: w,
      color: c,
      letterSpacing: 0,
    );
    const b = FontWeight.w700;
    const r = FontWeight.w400;
    return base.copyWith(
      displayLarge: s(base.displayLarge, 36, 1.1, b, t.textPrimary),
      displayMedium: s(base.displayMedium, 31, 1.12, b, t.textPrimary),
      displaySmall: s(base.displaySmall, 28, 1.15, b, t.textPrimary),
      headlineLarge: s(base.headlineLarge, 28, 1.18, b, t.textPrimary),
      headlineMedium: s(base.headlineMedium, 24, 1.2, b, t.textPrimary),
      headlineSmall: s(base.headlineSmall, 21, 1.24, b, t.textPrimary),
      titleLarge: s(base.titleLarge, 19, 1.26, b, t.textPrimary),
      titleMedium: s(base.titleMedium, 16.5, 1.3, b, t.textPrimary),
      titleSmall: s(base.titleSmall, 15, 1.3, b, t.textPrimary),
      bodyLarge: s(base.bodyLarge, 16, 1.5, r, t.textPrimary),
      bodyMedium: s(base.bodyMedium, 14.5, 1.5, r, t.textSecondary),
      bodySmall: s(base.bodySmall, 13, 1.45, r, t.textMuted),
      labelLarge: s(base.labelLarge, 15, 1.2, b, t.textPrimary),
      labelMedium: s(base.labelMedium, 13, 1.2, b, t.textSecondary),
      labelSmall: s(base.labelSmall, 11.5, 1.15, b, t.textMuted),
    );
  }
}

abstract final class MaslakiSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 40;
}

abstract final class MaslakiRadius {
  static const Radius sm = Radius.circular(12);
  static const Radius md = Radius.circular(16);
  static const Radius lg = Radius.circular(20);
  static const Radius xl = Radius.circular(24);
  static const Radius xxl = Radius.circular(28);
}
