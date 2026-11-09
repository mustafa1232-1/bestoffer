import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/app_localizations_context.dart';
import '../../../../core/i18n/locale_text.dart';
import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/performance/app_performance_profile.dart';

class SettingsAppearanceScreen extends ConsumerWidget {
  const SettingsAppearanceScreen({super.key});

  static bool _ar(BuildContext c) =>
      Localizations.localeOf(c).languageCode == 'ar';

  static String _themeName(BuildContext c, MaslakiTheme theme) {
    switch (theme) {
      case MaslakiTheme.original:
        return _ar(c) ? 'مسلكي الأصلي' : 'Maslaki Original';
      case MaslakiTheme.twilight:
        return _ar(c) ? 'شفق مسلكي' : 'Maslaki Twilight';
      case MaslakiTheme.coral:
        return _ar(c) ? 'مسلكي المرجاني' : 'Maslaki Coral';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsControllerProvider);
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsAppearance)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _ar(context) ? 'أداء التطبيق' : 'App performance',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _ar(context)
                          ? 'تم اقتراح الوضع الأنسب للجهاز تلقائياً، ويمكنك تغييره في أي وقت.'
                          : 'The best mode was suggested for this device. You can change it any time.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    for (final mode in AppPerformanceMode.values)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => ref
                            .read(appSettingsControllerProvider.notifier)
                            .setPerformanceMode(mode),
                        leading: Icon(switch (mode) {
                          AppPerformanceMode.lite =>
                            Icons.battery_saver_outlined,
                          AppPerformanceMode.balanced => Icons.tune_rounded,
                          AppPerformanceMode.full => Icons.auto_awesome_rounded,
                        }),
                        title: Text(switch (mode) {
                          AppPerformanceMode.lite =>
                            _ar(context) ? 'خفيف جداً' : 'Lite',
                          AppPerformanceMode.balanced =>
                            _ar(context) ? 'متوازن' : 'Balanced',
                          AppPerformanceMode.full =>
                            _ar(context) ? 'كامل' : 'Full',
                        }),
                        subtitle: Text(switch (mode) {
                          AppPerformanceMode.lite =>
                            _ar(context)
                                ? 'بدون حركات أو مؤثرات، ومناسب للأجهزة الضعيفة.'
                                : 'No motion or effects; best for low-end devices.',
                          AppPerformanceMode.balanced =>
                            _ar(context)
                                ? 'تجربة مسلكي الطبيعية مع تقليل المؤثرات غير الضرورية.'
                                : 'The normal experience with fewer decorative effects.',
                          AppPerformanceMode.full =>
                            _ar(context)
                                ? 'كل الحركات والمؤثرات للأجهزة القوية.'
                                : 'All motion and effects for capable devices.',
                        }),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (settings.recommendedPerformanceMode == mode)
                              Chip(
                                label: Text(
                                  _ar(context) ? 'مقترح' : 'Suggested',
                                ),
                              ),
                            Icon(
                              settings.performanceMode == mode
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              color: settings.performanceMode == mode
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: settings.effectiveAnimationsEnabled,
                    title: Text(l10n.settingsAnimation),
                    subtitle: Text(l10n.settingsAnimationHint),
                    onChanged:
                        settings.performanceMode == AppPerformanceMode.lite
                        ? null
                        : (value) {
                            ref
                                .read(appSettingsControllerProvider.notifier)
                                .setAnimationsEnabled(value);
                          },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    value: settings.mimoEnabled,
                    title: Text(
                      context.lt(ar: 'ميمو المساعد', en: 'Mimo assistant'),
                    ),
                    subtitle: Text(
                      context.lt(
                        ar: 'إظهار ميمو فوق شاشات التطبيق',
                        en: 'Show Mimo on top of the app screens',
                      ),
                    ),
                    onChanged: (value) {
                      ref
                          .read(appSettingsControllerProvider.notifier)
                          .setMimoEnabled(value);
                    },
                  ),
                  SwitchListTile(
                    value: settings.mimoProactive,
                    title: Text(
                      context.lt(ar: 'ميمو يبادر', en: 'Mimo speaks up'),
                    ),
                    subtitle: Text(
                      context.lt(
                        ar: 'يخبرك بحالة طلبك ويذكّرك بالكوبونات والسلة المنسية',
                        en: 'Order updates, expiring coupons and forgotten-cart tips',
                      ),
                    ),
                    onChanged: settings.mimoEnabled
                        ? (value) {
                            ref
                                .read(appSettingsControllerProvider.notifier)
                                .setMimoProactive(value);
                          }
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    value: settings.effectiveWeatherEffectsEnabled,
                    title: Text(l10n.settingsWeatherEffects),
                    subtitle: Text(l10n.settingsWeatherEffectsHint),
                    onChanged:
                        settings.performanceMode != AppPerformanceMode.full
                        ? null
                        : (value) {
                            ref
                                .read(appSettingsControllerProvider.notifier)
                                .setWeatherEffectsEnabled(value);
                          },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.restart_alt_rounded),
                    title: Text(l10n.settingsResetVisual),
                    subtitle: Text(l10n.settingsResetVisualHint),
                    onTap: () async {
                      await ref
                          .read(appSettingsControllerProvider.notifier)
                          .resetVisualDefaults();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Text(
                      l10n.settingsColorPresetTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      _ar(context)
                          ? 'اختر أحد ثيمات مسلكي الرسمية الثلاثة. الشعار ثابت في كل الثيمات.'
                          : 'Choose one of the three official Maslaki themes. The logo stays the same across all themes.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  for (final theme in MaslakiTheme.values)
                    _ThemeOption(
                      theme: theme,
                      label: _themeName(context, theme),
                      selected: settings.maslakiTheme == theme,
                      onTap: () => ref
                          .read(appSettingsControllerProvider.notifier)
                          .setMaslakiTheme(theme),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.theme,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final MaslakiTheme theme;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensForTheme(theme);
    return ListTile(
      onTap: onTap,
      leading: _Preview(tokens: tokens),
      title: Text(label),
      trailing: selected
          ? Icon(
              Icons.check_circle_rounded,
              color: Theme.of(context).colorScheme.primary,
            )
          : const Icon(Icons.circle_outlined),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.tokens});

  final MaslakiThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    Widget dot(Color c) => Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black26),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: tokens.backgroundPrimary,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          dot(tokens.primaryAccent),
          const SizedBox(width: 4),
          dot(tokens.secondaryAccent),
        ],
      ),
    );
  }
}
