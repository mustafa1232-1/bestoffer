import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/pricing.dart';
import '../../../core/utils/product_offer_pricing.dart';
import '../../products/models/product_model.dart';
import '../models/cart_item_model.dart';

enum CartAddStatus { added, storeLimitExceeded }

enum RecipeCartStatus {
  added,
  storeLimitExceeded,
  stockUnavailable,
  invalidSelection,
}

final cartControllerProvider = StateNotifierProvider<CartController, CartState>(
  (ref) {
    return CartController();
  },
);

class CartStoreSection {
  final int merchantId;
  final String merchantName;
  final List<CartItemModel> items;

  const CartStoreSection({
    required this.merchantId,
    required this.merchantName,
    required this.items,
  });

  double get grossSubtotal {
    return items.fold(0, (sum, item) {
      final pricing = computeProductOfferPricing(
        item.product,
        quantity: item.quantity,
        unitPriceOverride: variantSelectionUnitPriceOverride(
          item.product,
          variantId: item.selectedVariantId,
          selections: item.selectedVariantSelections,
        ),
      );
      return sum + pricing.grossLineTotal;
    });
  }

  double get productDiscountTotal {
    return items.fold(0, (sum, item) {
      final pricing = computeProductOfferPricing(
        item.product,
        quantity: item.quantity,
        unitPriceOverride: variantSelectionUnitPriceOverride(
          item.product,
          variantId: item.selectedVariantId,
          selections: item.selectedVariantSelections,
        ),
      );
      return sum + pricing.lineDiscountTotal;
    });
  }

  double get subtotal {
    return items.fold(0, (sum, item) {
      final pricing = computeProductOfferPricing(
        item.product,
        quantity: item.quantity,
        unitPriceOverride: variantSelectionUnitPriceOverride(
          item.product,
          variantId: item.selectedVariantId,
          selections: item.selectedVariantSelections,
        ),
      );
      return sum + pricing.lineTotal;
    });
  }

  double get serviceFee => calcEstimatedServiceFee(subtotal);

  double get deliveryFee {
    if (items.isEmpty) return 0;
    final hasFreeDelivery = items.any((item) => item.product.freeDelivery);
    if (hasFreeDelivery) return 0;
    return deliveryFeeIqd.toDouble();
  }

  double get total => subtotal + serviceFee + deliveryFee;
}

class CartState {
  final List<CartItemModel> items;
  final String? draftNote;
  final List<String> recipeSelectionIds;

  const CartState({
    this.items = const [],
    this.draftNote,
    this.recipeSelectionIds = const [],
  });

  Set<int> get storeIds => items.map((item) => item.merchantId).toSet();

  int get storesCount => storeIds.length;

  bool get isMultiStore => storesCount > 1;

  bool get reachedMaxStores => storesCount >= 6;

  int? get merchantId => storesCount == 1 ? items.first.merchantId : null;

  String? get merchantName =>
      storesCount == 1 ? items.first.merchantName : null;

  List<CartStoreSection> get storeSections {
    final grouped = <int, List<CartItemModel>>{};
    final names = <int, String>{};
    for (final item in items) {
      grouped.putIfAbsent(item.merchantId, () => <CartItemModel>[]).add(item);
      names[item.merchantId] = item.merchantName;
    }
    final sections = grouped.entries
        .map(
          (entry) => CartStoreSection(
            merchantId: entry.key,
            merchantName: names[entry.key] ?? 'متجر',
            items: entry.value,
          ),
        )
        .toList();
    sections.sort((a, b) => a.merchantName.compareTo(b.merchantName));
    return sections;
  }

  double get grossSubtotal {
    return storeSections.fold(0, (sum, section) => sum + section.grossSubtotal);
  }

  double get productDiscountTotal {
    return storeSections.fold(
      0,
      (sum, section) => sum + section.productDiscountTotal,
    );
  }

  double get subtotal {
    return storeSections.fold(0, (sum, section) => sum + section.subtotal);
  }

  double get serviceFee {
    return storeSections.fold(0, (sum, section) => sum + section.serviceFee);
  }

  double get deliveryFee {
    return calcGroupedDeliveryFee(
      storeSections.map((section) => section.deliveryFee),
    );
  }

  double get total => subtotal + serviceFee + deliveryFee;

  int get totalItems => items.fold(0, (sum, item) => sum + item.quantity);

  CartState copyWith({
    List<CartItemModel>? items,
    String? draftNote,
    List<String>? recipeSelectionIds,
  }) {
    return CartState(
      items: items ?? this.items,
      draftNote: draftNote ?? this.draftNote,
      recipeSelectionIds: (items ?? this.items).isEmpty
          ? const []
          : recipeSelectionIds ?? this.recipeSelectionIds,
    );
  }
}

class CartController extends StateNotifier<CartState> {
  CartController() : super(const CartState()) {
    unawaited(_restore());
  }

  static const _storageKey = 'maslaki.customer.cart.v2';
  Timer? _persistTimer;
  bool _restoring = true;
  bool _changedBeforeRestore = false;
  bool _hasUserChanges = false;

  /// False while the cart is only what was restored from disk.
  bool get hasUserChanges => _hasUserChanges;

  void _setState(CartState value) {
    _hasUserChanges = true;
    state = value;
    if (_restoring) _changedBeforeRestore = true;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 180), _persist);
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty || _changedBeforeRestore) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);
      final items = List<dynamic>.from(map['items'] as List? ?? const [])
          .whereType<Map>()
          .map((entry) => _itemFromJson(Map<String, dynamic>.from(entry)))
          .whereType<CartItemModel>()
          .where((item) => item.quantity > 0 && item.product.id > 0)
          .toList(growable: false);
      if (items.map((item) => item.merchantId).toSet().length > 6) return;
      state = CartState(
        items: items,
        draftNote: map['draftNote']?.toString(),
        recipeSelectionIds: items.isEmpty
            ? const []
            : (map['recipeSelectionIds'] as List? ?? const [])
                  .whereType<String>()
                  .take(12)
                  .toList(),
      );
    } catch (_) {
      // A stale/corrupt cache must never prevent the app from opening.
    } finally {
      _restoring = false;
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (state.items.isEmpty && (state.draftNote ?? '').isEmpty) {
        await prefs.remove(_storageKey);
        return;
      }
      await prefs.setString(
        _storageKey,
        jsonEncode({
          'version': 2,
          'savedAt': DateTime.now().toUtc().toIso8601String(),
          'draftNote': state.draftNote,
          if (state.recipeSelectionIds.isNotEmpty)
            'recipeSelectionIds': state.recipeSelectionIds,
          'items': state.items.map(_itemToJson).toList(growable: false),
        }),
      );
    } catch (_) {
      // Persistence is a convenience; the live cart remains authoritative.
    }
  }

  @override
  void dispose() {
    _persistTimer?.cancel();
    unawaited(_persist());
    super.dispose();
  }

  /// Applies fresh catalog prices to the cart and drops items that can no
  /// longer be ordered. Variant/modifier lines keep their own pricing (the
  /// checkout review re-prices them). Returns what changed, for the UI.
  CartRefreshOutcome applyCatalogRefresh({
    required Map<int, Map<String, dynamic>> fresh,
    required Set<int> unavailableIds,
  }) {
    final removed = <String>[];
    final repriced = <String>[];
    final next = <CartItemModel>[];
    for (final item in state.items) {
      final id = item.product.id;
      if (unavailableIds.contains(id)) {
        removed.add(item.product.name);
        continue;
      }
      final f = fresh[id];
      if (f == null || item.hasVariantSelections) {
        next.add(item);
        continue;
      }
      final price = double.tryParse('${f['price'] ?? ''}');
      final discounted = f['discountedPrice'] == null
          ? null
          : double.tryParse('${f['discountedPrice']}');
      if (price == null || price <= 0) {
        next.add(item);
        continue;
      }
      final samePrice =
          (price - item.product.price).abs() < 0.01 &&
          ((discounted ?? -1) - (item.product.discountedPrice ?? -1)).abs() <
              0.01;
      if (samePrice) {
        next.add(item);
        continue;
      }
      final json = _productToJson(item.product)
        ..['price'] = price
        ..['discountedPrice'] = discounted
        ..['offerLabel'] = f['offerLabel']
        ..['activeOfferId'] = f['activeOfferId']
        ..['activeOfferType'] = f['activeOfferType']
        ..['activeOfferTitle'] = f['activeOfferTitle']
        ..['activeOfferDiscountValue'] = f['activeOfferDiscountValue']
        ..['activeOfferBuyQuantity'] = f['activeOfferBuyQuantity']
        ..['activeOfferGetQuantity'] = f['activeOfferGetQuantity'];
      repriced.add(item.product.name);
      next.add(
        CartItemModel(
          product: ProductModel.fromJson(json),
          quantity: item.quantity,
          merchantId: item.merchantId,
          merchantName: item.merchantName,
          selectedModifiers: item.selectedModifiers,
          selectedVariantId: item.selectedVariantId,
          selectedVariantSelections: item.selectedVariantSelections,
        ),
      );
    }
    if (removed.isNotEmpty || repriced.isNotEmpty) {
      _setState(state.copyWith(items: next));
    }
    return CartRefreshOutcome(removed: removed, repriced: repriced);
  }

  CartAddStatus addItem({
    required ProductModel product,
    required int merchantId,
    required String merchantName,
    int quantity = 1,
    List<Map<String, dynamic>> selectedModifiers = const [],
    int? selectedVariantId,
    List<Map<String, dynamic>> selectedVariantSelections = const [],
  }) {
    final safeQuantity = quantity < 1 ? 1 : quantity;
    final storeIds = state.storeIds;
    final addingNewStore = !storeIds.contains(merchantId);
    if (addingNewStore && storeIds.length >= 6) {
      return CartAddStatus.storeLimitExceeded;
    }

    final keyModifiers = _normalizeModifiers(selectedModifiers);
    final keyVariant = _normalizeModifiers(selectedVariantSelections);
    final normalizedVariantId =
        selectedVariantId != null && selectedVariantId > 0
        ? selectedVariantId
        : null;
    final nextItems = [...state.items];
    final variantIndex = nextItems.indexWhere(
      (i) =>
          i.product.id == product.id &&
          i.merchantId == merchantId &&
          _modifierKey(i.selectedModifiers) == _modifierKey(keyModifiers) &&
          i.selectedVariantId == normalizedVariantId &&
          _modifierKey(i.selectedVariantSelections) == _modifierKey(keyVariant),
    );

    if (variantIndex >= 0) {
      final current = nextItems[variantIndex];
      nextItems[variantIndex] = current.copyWith(
        quantity: current.quantity + safeQuantity,
      );
    } else {
      nextItems.add(
        CartItemModel(
          product: product,
          quantity: safeQuantity,
          merchantId: merchantId,
          merchantName: merchantName,
          selectedModifiers: keyModifiers,
          selectedVariantId: normalizedVariantId,
          selectedVariantSelections: keyVariant,
        ),
      );
    }

    _setState(state.copyWith(items: nextItems));
    return CartAddStatus.added;
  }

  /// Adds the checked recipe as one operation: no partial cart changes on
  /// unavailable stock or the existing six-store limit. Checkout remains authoritative.
  static String _recipeVariantKey(CartItemModel item) =>
      item.selectedVariantSelections
          .map(
            (s) =>
                '${'${s['groupCode'] ?? ''}'.trim().toLowerCase()}:'
                '${'${s['optionCode'] ?? ''}'.trim().toLowerCase()}',
          )
          .join('|');

  RecipeCartStatus addRecipeItems(
    List<CartItemModel> items,
    String selectionId,
  ) {
    if (items.isEmpty ||
        selectionId.isEmpty ||
        state.recipeSelectionIds.contains(selectionId) ||
        state.recipeSelectionIds.length >= 12) {
      return RecipeCartStatus.invalidSelection;
    }
    final stores = {...state.storeIds, ...items.map((i) => i.merchantId)};
    if (stores.length > 6) return RecipeCartStatus.storeLimitExceeded;
    final next = [...state.items];
    for (final item in items) {
      if (!item.product.isAvailable ||
          item.quantity < 1 ||
          item.product.id < 1 ||
          item.merchantId != item.product.merchantId ||
          item.product.hasVariants ||
          item.selectedModifiers.isNotEmpty) {
        return RecipeCartStatus.stockUnavailable;
      }
      // A recipe line may carry the option the server picked (كيلو, نص كيلو);
      // it merges only with the same product in the same option.
      bool sameLine(CartItemModel i) =>
          i.product.id == item.product.id &&
          i.merchantId == item.merchantId &&
          i.selectedVariantId == item.selectedVariantId &&
          _recipeVariantKey(i) == _recipeVariantKey(item);
      final count = next
          .where(sameLine)
          .fold<int>(0, (sum, i) => sum + i.quantity);
      if (item.product.trackStock &&
          (item.product.stockQuantity == null ||
              count + item.quantity > item.product.stockQuantity!)) {
        return RecipeCartStatus.stockUnavailable;
      }
      final index = next.indexWhere(
        (i) => sameLine(i) && i.selectedModifiers.isEmpty,
      );
      if (index == -1) {
        next.add(item);
      } else {
        next[index] = next[index].copyWith(
          quantity: next[index].quantity + item.quantity,
        );
      }
    }
    _setState(
      state.copyWith(
        items: next,
        recipeSelectionIds: [...state.recipeSelectionIds, selectionId],
      ),
    );
    return RecipeCartStatus.added;
  }

  void decrementItem(
    int productId, {
    int? merchantId,
    List<Map<String, dynamic>> selectedModifiers = const [],
    int? selectedVariantId,
    List<Map<String, dynamic>> selectedVariantSelections = const [],
  }) {
    final keyModifiers = _normalizeModifiers(selectedModifiers);
    final keyVariant = _normalizeModifiers(selectedVariantSelections);
    final normalizedVariantId =
        selectedVariantId != null && selectedVariantId > 0
        ? selectedVariantId
        : null;
    final index = state.items.indexWhere(
      (i) =>
          i.product.id == productId &&
          (merchantId == null || i.merchantId == merchantId) &&
          _modifierKey(i.selectedModifiers) == _modifierKey(keyModifiers) &&
          i.selectedVariantId == normalizedVariantId &&
          _modifierKey(i.selectedVariantSelections) == _modifierKey(keyVariant),
    );
    if (index < 0) return;

    final nextItems = [...state.items];
    final current = nextItems[index];
    if (current.quantity <= 1) {
      nextItems.removeAt(index);
    } else {
      nextItems[index] = current.copyWith(quantity: current.quantity - 1);
    }

    if (nextItems.isEmpty) {
      _setState(const CartState());
    } else {
      _setState(state.copyWith(items: nextItems));
    }
  }

  void removeItem(
    int productId, {
    int? merchantId,
    List<Map<String, dynamic>> selectedModifiers = const [],
    int? selectedVariantId,
    List<Map<String, dynamic>> selectedVariantSelections = const [],
  }) {
    final keyModifiers = _normalizeModifiers(selectedModifiers);
    final keyVariant = _normalizeModifiers(selectedVariantSelections);
    final normalizedVariantId =
        selectedVariantId != null && selectedVariantId > 0
        ? selectedVariantId
        : null;
    final nextItems = state.items
        .where(
          (i) =>
              !(i.product.id == productId &&
                  (merchantId == null || i.merchantId == merchantId) &&
                  _modifierKey(i.selectedModifiers) ==
                      _modifierKey(keyModifiers) &&
                  i.selectedVariantId == normalizedVariantId &&
                  _modifierKey(i.selectedVariantSelections) ==
                      _modifierKey(keyVariant)),
        )
        .toList();
    if (nextItems.isEmpty) {
      _setState(const CartState());
    } else {
      _setState(state.copyWith(items: nextItems));
    }
  }

  void removeStore(int merchantId) {
    final nextItems = state.items
        .where((i) => i.merchantId != merchantId)
        .toList();
    if (nextItems.isEmpty) {
      _setState(const CartState());
    } else {
      _setState(state.copyWith(items: nextItems));
    }
  }

  void clear() {
    _setState(const CartState());
  }

  void setDraftNote(String value) {
    final normalized = value.trim().isEmpty ? null : value;
    if ((state.draftNote ?? "") == (normalized ?? "")) return;
    _setState(state.copyWith(draftNote: normalized));
  }

  List<Map<String, dynamic>> _normalizeModifiers(
    List<Map<String, dynamic>> modifiers,
  ) {
    return modifiers
        .map((entry) => Map<String, dynamic>.from(entry))
        .where((entry) => entry.isNotEmpty)
        .toList();
  }

  String _modifierKey(List<Map<String, dynamic>> modifiers) {
    if (modifiers.isEmpty) return "";
    final normalized = modifiers.map((modifier) {
      final sorted = modifier.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return sorted.map((entry) => '${entry.key}:${entry.value}').join('|');
    }).toList()..sort();
    return normalized.join('||');
  }
}

Map<String, dynamic> _itemToJson(CartItemModel item) => {
  'product': _productToJson(item.product),
  'quantity': item.quantity,
  'merchantId': item.merchantId,
  'merchantName': item.merchantName,
  'selectedModifiers': item.selectedModifiers,
  'selectedVariantId': item.selectedVariantId,
  'selectedVariantSelections': item.selectedVariantSelections,
};

CartItemModel? _itemFromJson(Map<String, dynamic> json) {
  try {
    final productJson = json['product'];
    if (productJson is! Map) return null;
    return CartItemModel(
      product: ProductModel.fromJson(Map<String, dynamic>.from(productJson)),
      quantity: int.tryParse('${json['quantity']}') ?? 1,
      merchantId: int.tryParse('${json['merchantId']}') ?? 0,
      merchantName: '${json['merchantName'] ?? ''}'.trim(),
      selectedModifiers: _mapList(json['selectedModifiers']),
      selectedVariantId: int.tryParse('${json['selectedVariantId'] ?? ''}'),
      selectedVariantSelections: _mapList(json['selectedVariantSelections']),
    );
  } catch (_) {
    return null;
  }
}

List<Map<String, dynamic>> _mapList(Object? value) =>
    List<dynamic>.from(value as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);

Map<String, dynamic> _productToJson(ProductModel product) => {
  'id': product.id,
  'merchantId': product.merchantId,
  'categoryId': product.categoryId,
  'categoryName': product.categoryName,
  'categorySortOrder': product.categorySortOrder,
  'name': product.name,
  'description': product.description,
  'price': product.price,
  'discountedPrice': product.discountedPrice,
  'imageUrl': product.imageUrl,
  'freeDelivery': product.freeDelivery,
  'offerLabel': product.offerLabel,
  'requiresPrescription': product.requiresPrescription,
  'requiresReview': product.requiresReview,
  'activeOfferId': product.activeOfferId,
  'activeOfferType': product.activeOfferType,
  'activeOfferTitle': product.activeOfferTitle,
  'activeOfferDiscountValue': product.activeOfferDiscountValue,
  'activeOfferBuyQuantity': product.activeOfferBuyQuantity,
  'activeOfferGetQuantity': product.activeOfferGetQuantity,
  'isAvailable': product.isAvailable,
  'unavailableReason': product.unavailableReason,
  'unavailableUntil': product.unavailableUntil?.toIso8601String(),
  'trackStock': product.trackStock,
  'stockMode': product.stockMode,
  'sortOrder': product.sortOrder,
  'metadata': product.metadata,
  'hasVariants': product.hasVariants,
  'stockQuantity': product.stockQuantity,
  'variantGroups': product.variantGroups
      .map(
        (group) => {
          'groupId': group.groupId,
          'code': group.code,
          'labelAr': group.labelAr,
          'labelEn': group.labelEn,
          'displayMode': group.displayMode,
          'selectionMode': group.selectionMode,
          'required': group.required,
          'sortOrder': group.sortOrder,
          'metadata': group.metadata,
          'options': group.options
              .map(
                (option) => {
                  'optionId': option.optionId,
                  'code': option.code,
                  'labelAr': option.labelAr,
                  'labelEn': option.labelEn,
                  'swatchHex': option.swatchHex,
                  'priceDelta': option.priceDelta,
                  'priceOverride': option.priceOverride,
                  'imageUrl': option.imageUrl,
                  'isAvailable': option.isAvailable,
                  'sortOrder': option.sortOrder,
                  'metadata': option.metadata,
                },
              )
              .toList(growable: false),
        },
      )
      .toList(growable: false),
  'variants': product.variants
      .map(
        (variant) => {
          'id': variant.id,
          'signature': variant.signature,
          'selections': variant.selections,
          'sku': variant.sku,
          'barcode': variant.barcode,
          'material': variant.material,
          'priceOverride': variant.priceOverride,
          'discountedPriceOverride': variant.discountedPriceOverride,
          'stockQuantity': variant.stockQuantity,
          'imageUrl': variant.imageUrl,
          'isAvailable': variant.isAvailable,
          'unavailableReason': variant.unavailableReason,
          'unavailableUntil': variant.unavailableUntil?.toIso8601String(),
          'sortOrder': variant.sortOrder,
          'metadata': variant.metadata,
        },
      )
      .toList(growable: false),
};

class CartRefreshOutcome {
  const CartRefreshOutcome({required this.removed, required this.repriced});

  final List<String> removed;
  final List<String> repriced;

  bool get changed => removed.isNotEmpty || repriced.isNotEmpty;
}
