import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/files/local_image_file.dart';
import '../../core/utils/currency.dart';
import '../auth/state/auth_controller.dart';

final budgetRecipesApiProvider = Provider<BudgetRecipesApi>((ref) {
  return BudgetRecipesApi(ref.watch(dioClientProvider).dio);
});

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Map<String, dynamic>> asRows(Object? value) =>
    value is List ? value.whereType<Map>().map(asMap).toList() : [];
int intValue(Object? v) => int.tryParse('$v') ?? 0;
double moneyValue(Object? v) => double.tryParse('$v') ?? 0;
String iqd(Object? v) => '${formatIqd(moneyValue(v), withCode: false)} د.ع';
String textValue(Object? v) => v?.toString() ?? '';
String dateValue(DateTime v) =>
    '${v.year.toString().padLeft(4, '0')}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';
DateTime baghdadNow() => DateTime.now().toUtc().add(const Duration(hours: 3));
String monthValue(DateTime v) => dateValue(v).substring(0, 7);
String expenseKey() =>
    '${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32)}';

class BudgetRecipesApi {
  BudgetRecipesApi(this.dio);
  final Dio dio;

  static const adminRoot = '/api/admin/budget-recipes';
  static const budgetRoot = '/api/budget';
  static const recipesRoot = '/api/recipes';
  Future<Map<String, dynamic>> get(
    String path, [
    Map<String, dynamic>? query,
  ]) async => asMap((await dio.get(path, queryParameters: query)).data);
  Future<Map<String, dynamic>> budget(String month, {int? customerId}) => get(
    customerId == null ? '$budgetRoot/me' : '$adminRoot/budgets/$customerId',
    {'month': month},
  );
  Future<Map<String, dynamic>> saveBudget(Map<String, dynamic> body) async =>
      asMap((await dio.put('$budgetRoot/me', data: body)).data);
  Future<void> addExpense(Map<String, dynamic> body) async =>
      dio.post('$budgetRoot/expenses', data: body);
  Future<void> removeExpense(int id) async =>
      dio.delete('$budgetRoot/expenses/$id');
  Future<void> removeBudget(String month) async =>
      dio.delete('$budgetRoot/me', queryParameters: {'month': month});
  Future<void> setRecommendations(
    String month,
    bool enabled, {
    int? customerId,
  }) async => dio.patch(
    customerId == null
        ? "$budgetRoot/recommendations"
        : "$adminRoot/budgets/$customerId/recommendations",
    data: {"month": month, "enabled": enabled},
  );
  Future<Map<String, dynamic>> recommendations(String month) =>
      get('$budgetRoot/recommendations', {'month': month});
  Future<List<Map<String, dynamic>>> recipes({
    bool admin = false,
    String mode = 'all',
    String? status,
    int offset = 0,
    int limit = 25,
  }) async {
    final path = admin
        ? '$adminRoot/recipes'
        : mode == 'saved'
        ? '$recipesRoot/saved'
        : recipesRoot;
    return asRows(
      (await get(path, {
        'mode': mode,
        'offset': offset,
        'limit': limit,
        'status': ?status,
      }))['recipes'],
    );
  }

  Future<Map<String, dynamic>> recipe(
    int id, {
    bool admin = false,
    bool authenticated = false,
  }) => get(
    admin
        ? '$adminRoot/recipes/$id'
        : '$recipesRoot/$id${authenticated ? '/me' : ''}',
    // This app can put a product option (كيلو / نص كيلو) into the cart, so
    // the quote may include weighed produce and meat with a chosen option.
    admin ? null : const {'variants': '1'},
  );
  Future<Map<String, dynamic>> prepare(
    int id,
    List<int> excluded, {
    bool acceptMissing = false,
  }) async => asMap(
    (await dio.post(
      '$recipesRoot/$id/prepare',
      data: {
        'excludedIngredientIds': excluded,
        'acceptMissing': acceptMissing,
        'variants': true,
      },
    )).data,
  );
  Future<void> react(int id, bool liked, bool saved) async => dio.put(
    '$recipesRoot/$id/reaction',
    data: {'liked': liked, 'saved': saved},
  );
  Future<void> review(int id, int rating, String comment) async => dio.put(
    '$recipesRoot/$id/review',
    data: {'rating': rating, 'comment': comment},
  );
  Future<List<Map<String, dynamic>>> searchProducts(
    String query, {
    bool admin = false,
  }) async => asRows(
    (await get(
      '${admin ? '$adminRoot/recipes' : recipesRoot}/products/search',
      {'q': query},
    ))['products'],
  );
  Future<Map<String, dynamic>> createRecipe(
    Map<String, dynamic> data, {
    bool admin = false,
  }) async => asMap(
    (await dio.post(
      admin ? '$adminRoot/recipes' : recipesRoot,
      data: data,
    )).data,
  );
  Future<String> uploadRecipeImage(
    LocalImageFile file, {
    bool admin = false,
  }) async {
    final form = FormData.fromMap({'imageFile': await file.toMultipartFile()});
    return textValue(
      asMap(
        (await dio.post(
          '${admin ? '$adminRoot/recipes' : recipesRoot}/image',
          data: form,
        )).data,
      )['url'],
    );
  }

  Future<void> moderateRecipe(int id, Map<String, dynamic> body) async =>
      dio.patch('$adminRoot/recipes/$id', data: body);
  Future<List<Map<String, dynamic>>> adminBudgets(
    String month, {
    int offset = 0,
  }) async => asRows(
    (await get('$adminRoot/budgets', {
      'month': month,
      'offset': offset,
      'limit': 50,
    }))['customers'],
  );
}
