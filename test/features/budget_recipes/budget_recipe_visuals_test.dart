import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/theme/app_theme.dart';
import 'package:maslaki/features/budget_recipes/budget_recipes_api.dart';
import 'package:maslaki/features/budget_recipes/budget_screen.dart';
import 'package:maslaki/features/budget_recipes/recipe_screens.dart';

import 'budget_recipes_test.dart' show FakeApi;

const sample = <String, dynamic>{
  'income': 900000,
  'remaining': 560000,
  'spent': 310000,
  'reserved': 30000,
  'savings': 100000,
  'unallocated': 75000,
  'lines': [
    {
      'label': 'الطعام',
      'planned': 200000,
      'spent': 145000,
      'reserved': 25000,
      'remaining': 30000,
      'alert': 'near',
    },
    {
      'label': 'الأسواق والتسوق',
      'planned': 130000,
      'spent': 65000,
      'reserved': 5000,
      'remaining': 60000,
      'alert': 'ok',
    },
  ],
};
const recipe = <String, dynamic>{
  'id': 1,
  'title': 'دجاج كاري وي تمن أصفر',
  'servings': 4,
  'minutes': 35,
  'animation': 'fire',
  'rating': 4.8,
  'completedCount': 12,
  'authorName': 'مسلكي',
};
Widget app(
  Widget body, {
  bool dark = false,
  bool reduced = false,
  double scale = 1,
}) => ProviderScope(
  overrides: [budgetRecipesApiProvider.overrideWithValue(FakeApi())],
  child: MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reduced,
        textScaler: TextScaler.linear(scale),
      ),
      child: AppBackdrop(child: child!),
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('مسلكي')),
      body: body,
    ),
  ),
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader(AppTheme.fontFamily)
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
    await loader.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for (final dark in [false, true]) {
    testWidgets('RTL compact and large text surfaces, dark=$dark', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        app(
          ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const BudgetRecipesHomeCards(),
              const BudgetOverview(budget: sample),
              RecipeListCard(recipe: recipe, onTap: () {}),
            ],
          ),
          dark: dark,
          reduced: true,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('وصفات اليوم'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('دجاج كاري وي تمن أصفر'), 250);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('animation pauses under reduced motion and none', (tester) async {
    await tester.pumpWidget(
      app(
        const RecipeVisual(
          recipe: recipe,
          width: 130,
          height: 130,
          animated: true,
        ),
        reduced: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(
      app(
        const RecipeVisual(
          recipe: {'animation': 'none'},
          width: 130,
          height: 130,
          animated: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });
  testWidgets('all three decorations animate and dispose safely', (
    tester,
  ) async {
    for (final effect in ['fire', 'ice', 'steam']) {
      await tester.pumpWidget(
        app(
          RecipeVisual(
            recipe: {'animation': effect},
            width: 120,
            height: 120,
            animated: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });
  testWidgets('actual Flutter visual preview (synthetic data)', (tester) async {
    // Only write a preview on an explicit local opt-in; not a golden baseline.
    final directory = Platform.environment['MASLAKI_UI_PREVIEW_DIR'];
    if (directory == null) return;
    final key = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: app(
            ListView(
              padding: const EdgeInsets.all(12),
              children: const [
                BudgetRecipesHomeCards(),
                SizedBox(height: 14),
                BudgetOverview(budget: sample),
              ],
            ),
            dark: dark,
            reduced: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$directory/maslaki-${dark ? 'night' : 'light'}.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
