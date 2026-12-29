import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/auth/app_permission_matrix.dart';
import 'package:maslaki/core/platform/ios_store_policy.dart';
import 'package:maslaki/core/sections/section_availability_models.dart';
import 'package:maslaki/core/sections/section_availability_registry.dart';
import 'package:maslaki/features/open_market/data/open_market_catalog.dart';

void main() {
  tearDown(() {
    debugIosStorePolicyOverride = null;
    debugSwitchedOffFeaturesOverride = null;
  });

  group('tobacco filter', () {
    test(
      'shows tobacco inside Maslaki Markets on iOS only within its catalog',
      () {
        debugIosStorePolicyOverride = true;
        final items = [
          {'id': 1, 'name': 'Cigarettes', 'catalog_type': 'smoking'},
          {'id': 2, 'name': 'Medicine', 'requiresPrescription': true},
        ];
        for (final section in ['products', 'categories']) {
          final out = applyIosStoreResponsePolicy(
            method: 'GET',
            path: '/api/merchants/265/$section',
            data: {'items': items},
          );
          expect(out['items'], [items.first]);
        }
        expect(
          applyIosStoreResponsePolicy(
            method: 'GET',
            path: '/api/merchants/266/products',
            data: items,
          ),
          isEmpty,
        );
      },
    );
    test('drops tobacco stores, categories and products on iOS', () {
      debugIosStorePolicyOverride = true;
      final payload = <String, dynamic>{
        'items': [
          {'id': 1, 'name': 'ماركت الغدير', 'activityType': 'supermarket'},
          {'id': 2, 'name': 'دخان بسماية', 'activityType': 'smoking_supplies'},
          {'id': 3, 'name': 'سكائر مارلبورو', 'price': 3000},
          {'id': 4, 'name': 'أركيلة كاملة', 'price': 25000},
          {'id': 5, 'name': 'Vape pod', 'price': 20000},
          {'id': 6, 'name': 'شيش طاووق', 'price': 6000},
          {'id': 7, 'name': 'Cigarettes', 'catalog_type': 'smoking'},
          {'code': 'vapes', 'labelAr': 'فيبات', 'activityType': 'x'},
          {'id': 8, 'name': 'والمعسل', 'price': 1},
        ],
      };
      final out = applyIosStoreResponsePolicy(
        method: 'GET',
        path: '/api/merchants/discovery',
        data: payload,
      );
      final ids = (out['items'] as List).map((e) => (e as Map)['id']).toList();
      expect(ids, [1, 6]);
    });

    test('leaves Android and order history untouched', () {
      final payload = [
        {'id': 2, 'name': 'سكائر', 'activityType': 'smoking_supplies'},
      ];
      debugIosStorePolicyOverride = false;
      expect(
        applyIosStoreResponsePolicy(
          method: 'GET',
          path: '/api/merchants',
          data: payload,
        ),
        same(payload),
      );
      debugIosStorePolicyOverride = true;
      expect(
        applyIosStoreResponsePolicy(
          method: 'GET',
          path: '/api/orders/my',
          data: payload,
        ),
        same(payload),
      );
    });
  });

  group('pharmacy filter', () {
    test('drops pharmacy stores and prescription products on iOS', () {
      debugIosStorePolicyOverride = true;
      final payload = [
        {'id': 1, 'name': 'صيدلية الشفاء', 'activityType': 'pharmacy'},
        {'id': 2, 'name': 'Store', 'supportsPharmacyWorkflow': true},
        {'id': 3, 'name': 'Amoxicillin', 'requiresPrescription': true},
        {'id': 4, 'name': 'شامبو', 'requiresPrescription': false},
        {'id': 5, 'name': 'ماركت', 'pharmacy': false},
      ];
      final out = applyIosStoreResponsePolicy(
        method: 'GET',
        path: '/api/merchants/1/products',
        data: payload,
      );
      expect((out as List).map((e) => (e as Map)['id']).toList(), [4, 5]);
      expect(
        SectionAvailabilityRegistry.getOrDefault('pharmacy').isOpen,
        isFalse,
      );
    });
  });

  group('sections and capabilities', () {
    test('social, jobs, real estate and cars are off on every platform', () {
      for (final ios in [true, false]) {
        debugIosStorePolicyOverride = ios;
        for (final key in ['community', 'jobs', 'real_estate', 'cars']) {
          final entry = SectionAvailabilityRegistry.getOrDefault(key);
          expect(entry.isVisible, isFalse, reason: '$key ios=$ios');
          expect(entry.isOpen, isFalse, reason: '$key ios=$ios');
        }
        expect(
          SectionAvailabilityRegistry.getOrDefault('shopping').isOpen,
          isTrue,
        );
        expect(
          SectionAvailabilityRegistry.getOrDefault('services').isOpen,
          isTrue,
        );
        expect(
          applySectionStorePolicy(fallbackOpenSectionEntry('community')).isOpen,
          isFalse,
        );
      }
    });

    test('pharmacy and online payments are hidden on iOS only', () {
      debugIosStorePolicyOverride = true;
      expect(pharmacyHidden, isTrue);
      expect(onlinePaymentsHidden, isTrue);
      expect(providerSignupHidden, isTrue);
      expect(medicalServicesHidden, isTrue);
      debugIosStorePolicyOverride = false;
      expect(pharmacyHidden, isFalse);
      expect(onlinePaymentsHidden, isFalse);
      expect(providerSignupHidden, isFalse);
      expect(medicalServicesHidden, isFalse);
      expect(
        SectionAvailabilityRegistry.getOrDefault('pharmacy').isOpen,
        isTrue,
      );
    });

    test(
      'social feed, cars, real estate and paid upgrades are off; chats stay',
      () {
        const customer = AppPermissionMatrix(
          isAuthed: true,
          role: 'user',
          isSuperAdmin: false,
        );
        for (final ios in [true, false]) {
          debugIosStorePolicyOverride = ios;
          expect(customer.can(AppCapability.socialFeed), isFalse);
          expect(customer.can(AppCapability.customerPaidUpgrades), isFalse);
          expect(customer.can(AppCapability.customerCars), isFalse);
          expect(customer.can(AppCapability.customerRealEstate), isFalse);
          expect(customer.can(AppCapability.socialChats), isTrue);
        }
      },
    );

    test('open market promotion and car listings are removed', () {
      debugIosStorePolicyOverride = false;
      expect(openMarketPromotionHidden, isTrue);
      expect(homeCategoryRailHidden, isTrue);
      expect(isOpenMarketSubcategoryHidden('cars'), isTrue);
      expect(isOpenMarketSubcategoryHidden('motorcycles'), isTrue);
      expect(isOpenMarketSubcategoryHidden('spare_parts'), isFalse);
      final vehicles = openMarketCatalog.firstWhere(
        (c) => c.code == 'vehicles',
      );
      expect(vehicles.subcategories.map((s) => s.code), ['spare_parts']);
    });
  });
}
