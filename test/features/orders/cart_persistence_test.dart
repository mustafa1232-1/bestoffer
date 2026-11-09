import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/orders/state/cart_controller.dart';
import 'package:maslaki/features/products/models/product_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cart survives controller and app recreation', () async {
    SharedPreferences.setMockInitialValues({});
    final product = ProductModel.fromJson({
      'id': 41,
      'merchantId': 7,
      'name': 'ماء',
      'price': 1000,
      'discountedPrice': 750,
      'freeDelivery': false,
      'isAvailable': true,
      'sortOrder': 0,
    });

    final first = CartController();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    first.addItem(
      product: product,
      merchantId: 7,
      merchantName: 'ماركت الغدير',
      quantity: 2,
    );
    first.setDraftNote('بدون أكياس');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    first.dispose();

    final restored = CartController();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(restored.state.items, hasLength(1));
    expect(restored.state.items.single.product.id, 41);
    expect(restored.state.items.single.quantity, 2);
    expect(restored.state.items.single.product.discountedPrice, 750);
    expect(restored.state.draftNote, 'بدون أكياس');
    restored.dispose();
  });
}
