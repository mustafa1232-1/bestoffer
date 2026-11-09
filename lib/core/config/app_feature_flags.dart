abstract final class AppFeatureFlags {
  /// Electronic checkout stays available to explicit development/QA builds,
  /// but production bundles can compile it out with:
  /// `--dart-define=ENABLE_ELECTRONIC_PAYMENTS=false`.
  static const bool electronicPayments = bool.fromEnvironment(
    'ENABLE_ELECTRONIC_PAYMENTS',
    defaultValue: true,
  );
}
