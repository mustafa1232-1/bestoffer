import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Flat page background painted once under the navigator.
///
/// A single solid colour (iOS grouped-background style) instead of layered
/// gradients: cheaper to raster during scrolls and route transitions, and it
/// follows the light/dark tokens automatically.
class AppBackdrop extends StatelessWidget {
  final Widget child;
  final bool animationsEnabled;
  final bool weatherEffectsEnabled;

  const AppBackdrop({
    super.key,
    required this.child,
    this.animationsEnabled = true,
    this.weatherEffectsEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    Widget result = ColoredBox(
      color: context.maslakiTokens.backgroundPrimary,
      child: child,
    );

    // Keep the app preference and the operating-system accessibility setting
    // in one place. Widgets that use MediaQuery.disableAnimationsOf(context)
    // now honour both, including route transitions and loading placeholders.
    final media = MediaQuery.maybeOf(context);
    if (media != null && (!animationsEnabled || media.disableAnimations)) {
      result = MediaQuery(
        data: media.copyWith(disableAnimations: true),
        child: result,
      );
    }
    return result;
  }
}
