import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/budget_recipes/budget_recipes_api.dart';
import 'package:maslaki/features/budget_recipes/budget_screen.dart';
import 'package:maslaki/features/budget_recipes/recipe_screens.dart';
import 'package:maslaki/features/orders/models/cart_item_model.dart';
import 'package:maslaki/features/orders/state/cart_controller.dart';
import 'package:maslaki/features/products/models/product_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProductModel product(int p, int m, {int? stock}) => ProductModel.fromJson({
  'id': p,
  'merchantId': m,
  'name': 'مادة $p',
  'price': 2000,
  'freeDelivery': false,
  'isAvailable': true,
  'sortOrder': 0,
  'trackStock': stock != null,
  'stockQuantity': stock,
});
CartItemModel line(int p, int m, int qty, {int? stock}) => CartItemModel(
  product: product(p, m, stock: stock),
  quantity: qty,
  merchantId: m,
  merchantName: 'سوق $m',
);

class FakeApi extends BudgetRecipesApi {
  FakeApi() : super(Dio());
  Map<String, dynamic>? saved;
  @override
  Future<Map<String, dynamic>> saveBudget(Map<String, dynamic> body) async {
    saved = body;
    return {};
  }

  @override
  Future<List<Map<String, dynamic>>> recipes({
    bool admin = false,
    String mode = 'all',
    String? status,
    int offset = 0,
    int limit = 25,
  }) async => [
    {
      'id': 1,
      'title': 'دجاج كاري',
      'servings': 4,
      'minutes': 30,
      'animation': 'fire',
      'completedCount': 2,
      'rating': 4.5,
      'authorName': 'مسلكي',
    },
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'recipe batch is atomic and survives restart without duplicating the token',
    () async {
      SharedPreferences.setMockInitialValues({});
      final c = CartController();
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(
        c.addRecipeItems([
          line(1, 1, 1, stock: 2),
          line(2, 2, 1, stock: 0),
        ], 'bad'),
        RecipeCartStatus.stockUnavailable,
      );
      expect(c.state.items, isEmpty);
      expect(
        c.addRecipeItems([
          line(1, 1, 2, stock: 2),
          line(2, 2, 1),
        ], 'recipe-selection'),
        RecipeCartStatus.added,
      );
      expect(c.state.totalItems, 3);
      expect(
        c.addRecipeItems([line(1, 1, 1, stock: 3)], 'recipe-selection'),
        RecipeCartStatus.invalidSelection,
      );
      expect(c.state.totalItems, 3);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      c.dispose();
      final next = CartController();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(next.state.recipeSelectionIds, ['recipe-selection']);
      expect(next.state.totalItems, 3);
      next.clear();
      expect(next.state.recipeSelectionIds, isEmpty);
      next.dispose();
    },
  );
  test('recipe line with a picked option enters the cart with that option', () async {
    SharedPreferences.setMockInitialValues({});
    final c = CartController();
    await Future<void>.delayed(const Duration(milliseconds: 25));
    CartItemModel weighed(int variantId, String code, int qty) => CartItemModel(
      product: product(9, 3, stock: 5),
      quantity: qty,
      merchantId: 3,
      merchantName: 'علوة',
      selectedVariantId: variantId,
      selectedVariantSelections: [
        {'groupCode': 'size', 'groupLabel': 'المقاس', 'optionCode': code, 'optionLabel': code},
      ],
    );
    expect(
      c.addRecipeItems([weighed(12, 'كيلو', 2), line(1, 3, 1)], 'recipe-a'),
      RecipeCartStatus.added,
    );
    final kilo = c.state.items.firstWhere((i) => i.product.id == 9);
    expect(kilo.selectedVariantId, 12);
    expect(kilo.selectedVariantPayload?['variantId'], 12);
    expect(kilo.variantSelectionsLabel, 'المقاس: كيلو');
    // Same option merges; another option of the same product stays separate.
    expect(
      c.addRecipeItems([weighed(12, 'كيلو', 1), weighed(11, 'نص_كيلو', 1)], 'recipe-b'),
      RecipeCartStatus.added,
    );
    expect(c.state.items.where((i) => i.product.id == 9).length, 2);
    expect(
      c.state.items.firstWhere((i) => i.selectedVariantId == 12).quantity,
      3,
    );
    // The option's own stock still caps what a recipe may add.
    expect(
      c.addRecipeItems([weighed(12, 'كيلو', 3)], 'recipe-c'),
      RecipeCartStatus.stockUnavailable,
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    c.dispose();
    final next = CartController();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      next.state.items.firstWhere((i) => i.product.id == 9 && i.quantity == 3).selectedVariantId,
      12,
    );
    next.dispose();
  });
  test(
    'whole recipe rejects more than six stores without affecting cart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final c = CartController();
      await Future<void>.delayed(const Duration(milliseconds: 25));
      for (var i = 1; i <= 5; i++) {
        c.addItem(product: product(i, i), merchantId: i, merchantName: 'سوق');
      }
      expect(
        c.addRecipeItems([line(7, 7, 1), line(8, 8, 1)], 'recipe'),
        RecipeCartStatus.storeLimitExceeded,
      );
      expect(c.state.storesCount, 5);
      expect(c.state.totalItems, 5);
      c.dispose();
    },
  );
  testWidgets(
    'budget editor uses understandable fields and disclosure, no extra consent gate',
    (tester) async {
      final api = FakeApi();
      bool saved = false;
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [budgetRecipesApiProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: Scaffold(
              body: BudgetEditor(
                month: '2026-12',
                budget: const {},
                onSaved: () => saved = true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('دخلك الشهري'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '٦٠٠٠٠٠');
      await tester.scrollUntilVisible(
        find.text('احفظ ميزانيتي'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('بإنشاء ميزانيتك'), findsOneWidget);
      await tester.tap(find.text('احفظ ميزانيتي'));
      await tester.pumpAndSettle();
      expect(saved, true);
      expect(api.saved!['monthlyIncomeIqd'], 600000);
    },
  );
  testWidgets('home cards display recipe and plain-language budget entries', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [budgetRecipesApiProvider.overrideWithValue(api)],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(children: [RecipeHomeFeature(), BudgetHomeShortcut()]),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('وصفات اليوم'), findsOneWidget);
    expect(find.text('دجاج كاري'), findsOneWidget);
    expect(find.text('مصروفي'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
