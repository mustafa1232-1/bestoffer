import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/constants/pricing.dart';

void main() {
  test('delivery is 1000 for the first store', () {
    expect(calcGroupedDeliveryFee([1000]), 1000);
  });

  test('delivery is 1500 for two stores', () {
    expect(calcGroupedDeliveryFee([1000, 1000]), 1500);
  });

  test('delivery caps at 2000 from the third through sixth store', () {
    for (var stores = 3; stores <= 6; stores++) {
      expect(calcGroupedDeliveryFee(List.filled(stores, 1000)), 2000);
    }
  });
}
