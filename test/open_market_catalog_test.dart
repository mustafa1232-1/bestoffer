import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/open_market/data/open_market_catalog.dart';

void main() {
  test('market cards expose type-specific primary specifications', () {
    expect(marketCardFieldCodes('electronics', 'phones'), [
      'storage',
      'ram',
      'batteryHealth',
    ]);
    expect(marketCardFieldCodes('appliances', 'cookers'), [
      'burnerCount',
      'fuelType',
      'ovenType',
    ]);
    expect(marketCardFieldCodes('clothes', 'women'), [
      'clothingType',
      'size',
      'color',
    ]);
    expect(marketCardFieldCodes('vehicles', 'cars'), [
      'modelYear',
      'mileage',
      'transmission',
    ]);
  });

  test('catalog keeps each product type independent', () {
    expect(
      marketSubcategory('electronics', 'phones')?.fields,
      contains('batteryHealth'),
    );
    expect(
      marketSubcategory('clothes', 'women')?.fields,
      isNot(contains('batteryHealth')),
    );
    expect(
      marketSubcategory('appliances', 'cookers')?.fields,
      contains('burnerCount'),
    );
  });
}
