abstract final class AppFeatureFlags {
  // Opt-in on test builds; activate only after the backend migration is verified.
  static const bool budgetRecipes = bool.fromEnvironment(
    'BUDGET_RECIPES',
    defaultValue: false,
  );

  /// Electronic checkout stays available to explicit development/QA builds,
  /// but production bundles can compile it out with:
  /// `--dart-define=ENABLE_ELECTRONIC_PAYMENTS=false`.
  static const bool electronicPayments = bool.fromEnvironment(
    'ENABLE_ELECTRONIC_PAYMENTS',
    defaultValue: true,
  );
}
