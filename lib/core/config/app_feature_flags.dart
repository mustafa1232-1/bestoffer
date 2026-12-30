abstract final class AppFeatureFlags {
  // Release builds display recipes and budgets. QA may override the flag.
  static const bool budgetRecipes = bool.fromEnvironment(
    'BUDGET_RECIPES',
    defaultValue: true,
  );

  /// Electronic checkout stays available to explicit development/QA builds,
  /// but production bundles can compile it out with:
  /// `--dart-define=ENABLE_ELECTRONIC_PAYMENTS=false`.
  static const bool electronicPayments = bool.fromEnvironment(
    'ENABLE_ELECTRONIC_PAYMENTS',
    defaultValue: true,
  );
}
