import 'package:core_design_system/core_design_system.dart'
    show MaslakiSystemUiStyles, AppVisualThemeContextX;
import 'package:flutter/material.dart';

/// Community palette, derived from the app tokens so it follows the user's
/// light/dark setting. The names are kept from the original fixed palette:
/// `indigo` is the community accent and `ink` the primary text colour.
abstract final class SocialDesignTheme {
  /// Camera / reel composer surfaces stay dark in both modes.
  static const dark = Color(0xFF080B10);
  static const motion = Duration(milliseconds: 200);
  static const motionCurve = Curves.easeOutCubic;

  static Duration motionDuration(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true
      ? Duration.zero
      : motion;

  static Color background(BuildContext context) =>
      context.maslakiTokens.backgroundPrimary;

  static Color surface(BuildContext context) =>
      context.maslakiTokens.cardPrimary;

  static Color indigo(BuildContext context) =>
      context.maslakiTokens.primaryAccent;

  static Color gold(BuildContext context) =>
      context.maslakiTokens.secondaryAccent;

  static Color ink(BuildContext context) => context.maslakiTokens.textPrimary;

  static Color muted(BuildContext context) => context.maslakiTokens.textMuted;

  static ThemeData of(BuildContext context) {
    final base = Theme.of(context);
    final t = context.maslakiTokens;
    final isDark = base.brightness == Brightness.dark;
    return base.copyWith(
      scaffoldBackgroundColor: t.backgroundPrimary,
      cardTheme: CardThemeData(
        color: t.cardPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: t.borderSubtle),
        ),
      ),
      dividerTheme: DividerThemeData(color: t.borderSubtle, thickness: 1),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: t.surfaceSecondary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: t.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: t.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: t.primaryAccent, width: 1.5),
        ),
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: t.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: t.surfacePrimary,
        modalElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.cardElevated,
        contentTextStyle: base.textTheme.bodyMedium?.copyWith(
          color: t.textPrimary,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.primaryAccent,
        linearTrackColor: t.borderSubtle,
        circularTrackColor: t.borderSubtle,
      ),
      appBarTheme: base.appBarTheme.copyWith(
        systemOverlayStyle: isDark
            ? MaslakiSystemUiStyles.lightIcons
            : MaslakiSystemUiStyles.darkIcons,
        backgroundColor: t.backgroundPrimary,
        foregroundColor: t.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.primaryAccent,
        foregroundColor: base.colorScheme.onPrimary,
        shape: const CircleBorder(),
      ),
      iconTheme: IconThemeData(color: t.textPrimary),
    );
  }
}
