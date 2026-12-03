import 'package:flutter/material.dart';

import '../i18n/locale_text.dart';

/// Shown in place of a feature the store policy switches off (social
/// network, jobs, real estate, cars, paid upgrades, pharmacy on iOS).
class StorePolicyUnavailableScreen extends StatelessWidget {
  const StorePolicyUnavailableScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 48,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                context.lt(
                  ar: 'هذه الميزة غير متاحة حاليًا.',
                  en: 'This feature is not available right now.',
                ),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
