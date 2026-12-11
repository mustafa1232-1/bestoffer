import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/media_url.dart';
import '../../../core/platform/ios_store_policy.dart';
import '../../../core/utils/parsers.dart';
import '../../auth/state/auth_controller.dart';

/// Kinds of live suggestions returned by `/api/catalog-search/suggest`.
enum CatalogSuggestionKind { product, category, store, popular }

CatalogSuggestionKind _parseKind(dynamic raw) {
  switch ('${raw ?? ''}'.trim().toLowerCase()) {
    case 'category':
      return CatalogSuggestionKind.category;
    case 'store':
      return CatalogSuggestionKind.store;
    case 'popular':
      return CatalogSuggestionKind.popular;
    default:
      return CatalogSuggestionKind.product;
  }
}

class CatalogSuggestion {
  final CatalogSuggestionKind kind;
  final String text;
  final int storesCount;
  final double? minPrice;
  final String? imageUrl;
  final String? merchantName;
  final int? merchantId;

  const CatalogSuggestion({
    required this.kind,
    required this.text,
    this.storesCount = 0,
    this.minPrice,
    this.imageUrl,
    this.merchantName,
    this.merchantId,
  });

  factory CatalogSuggestion.fromJson(Map<String, dynamic> j) {
    return CatalogSuggestion(
      kind: _parseKind(j['kind']),
      text: parseString(j['text']).trim(),
      storesCount: parseInt(j['storesCount'] ?? j['stores_count']),
      minPrice: tryParseLocalizedDouble(j['minPrice'] ?? j['min_price']),
      imageUrl: resolveMediaUrl(
        parseNullableString(j['imageUrl'] ?? j['image_url']),
      ),
      merchantName: parseNullableString(
        j['merchantName'] ?? j['merchant_name'],
      ),
      merchantId: parseNullableInt(j['merchantId'] ?? j['merchant_id']),
    );
  }
}

class CatalogSearchStore {
  final int id;
  final String name;
  final String? imageUrl;
  final String? logoUrl;
  final bool isOpen;
  final String? activityType;

  const CatalogSearchStore({
    required this.id,
    required this.name,
    this.imageUrl,
    this.logoUrl,
    this.isOpen = true,
    this.activityType,
  });

  factory CatalogSearchStore.fromJson(Map<String, dynamic> j) {
    return CatalogSearchStore(
      id: parseInt(j['id']),
      name: parseString(j['name']).trim(),
      imageUrl: resolveMediaUrl(
        parseNullableString(j['imageUrl'] ?? j['image_url']),
      ),
      logoUrl: resolveMediaUrl(
        parseNullableString(j['logoUrl'] ?? j['logo_url']),
      ),
      isOpen: parseBool(j['isOpen'] ?? j['is_open'], fallback: true),
      activityType: parseNullableString(
        j['activityType'] ?? j['activity_type'],
      ),
    );
  }

  String? get displayImageUrl =>
      (logoUrl ?? '').isNotEmpty ? logoUrl : imageUrl;
}

class CatalogSearchPage {
  final String query;
  final String? correctedQuery;
  final String? didYouMean;
  final List<CatalogSearchStore> stores;

  /// Raw product items (`mapSearchProductResultRow` shape + top-level merchant
  /// fields). Kept as maps so they feed `ProductModel.fromJson` directly.
  final List<Map<String, dynamic>> items;
  final int limit;
  final int offset;
  final int? nextOffset;
  final int? total;

  const CatalogSearchPage({
    required this.query,
    this.correctedQuery,
    this.didYouMean,
    this.stores = const <CatalogSearchStore>[],
    this.items = const <Map<String, dynamic>>[],
    this.limit = 24,
    this.offset = 0,
    this.nextOffset,
    this.total,
  });

  factory CatalogSearchPage.fromJson(Map<String, dynamic> j) {
    final pagination = j['pagination'] is Map
        ? Map<String, dynamic>.from(j['pagination'] as Map)
        : const <String, dynamic>{};
    final rawItems = j['items'] is List ? j['items'] as List : const [];
    final rawStores = j['stores'] is List ? j['stores'] as List : const [];
    String? cleanText(dynamic raw) {
      final value = parseNullableString(raw)?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    return CatalogSearchPage(
      query: parseString(j['query']),
      correctedQuery: cleanText(j['correctedQuery']),
      didYouMean: cleanText(j['didYouMean']),
      stores: rawStores
          .whereType<Map>()
          .map((e) => CatalogSearchStore.fromJson(Map<String, dynamic>.from(e)))
          .where((store) => store.id > 0 && store.name.isNotEmpty)
          .toList(growable: false),
      items: rawItems
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false),
      limit: parseInt(pagination['limit'], fallback: 24),
      offset: parseInt(pagination['offset']),
      nextOffset: parseNullableInt(pagination['nextOffset']),
      total: parseNullableInt(pagination['total']),
    );
  }
}

/// Client for the public catalog search endpoints (guest-accessible).
class CatalogSearchApi {
  final Dio dio;

  CatalogSearchApi(this.dio);

  static final _publicOptions = Options(extra: {'skipAuth': true});

  /// `exclude=pharmacy` whenever the pharmacy section is hidden (iOS policy).
  static String? defaultExclude() => pharmacyHidden ? 'pharmacy' : null;

  Future<List<CatalogSuggestion>> suggest(
    String q, {
    int? limit,
    String? exclude,
    CancelToken? cancelToken,
  }) async {
    final effectiveExclude = exclude ?? defaultExclude();
    final response = await dio.get(
      '/api/catalog-search/suggest',
      queryParameters: {
        'q': q.trim(),
        'limit': ?limit,
        if (effectiveExclude != null && effectiveExclude.isNotEmpty)
          'exclude': effectiveExclude,
      },
      options: _publicOptions,
      cancelToken: cancelToken,
    );
    final data = response.data;
    final raw = data is Map && data['suggestions'] is List
        ? data['suggestions'] as List
        : const [];
    return raw
        .whereType<Map>()
        .map((e) => CatalogSuggestion.fromJson(Map<String, dynamic>.from(e)))
        .where((s) => s.text.isNotEmpty)
        // The iOS response filter only reads name fields; suggestion labels
        // live in `text`, so drop tobacco labels here (App Store 1.4.3).
        .where(
          (s) =>
              !iosStorePolicyActive ||
              !isTobaccoCatalogItem({
                'name': s.text,
                'merchantName': s.merchantName,
              }),
        )
        .toList(growable: false);
  }

  /// Current price/availability for products already in the cart.
  Future<CatalogLookupResult> lookup(List<int> productIds) async {
    final ids = productIds.toSet().take(60).toList(growable: false);
    if (ids.isEmpty) {
      return const CatalogLookupResult(items: {}, unavailableIds: {});
    }
    final response = await dio.get(
      '/api/catalog-search/lookup',
      queryParameters: {'ids': ids.join(',')},
      options: _publicOptions,
    );
    final data = response.data is Map ? response.data as Map : const {};
    final items = <int, Map<String, dynamic>>{};
    for (final raw in (data['items'] as List? ?? const []).whereType<Map>()) {
      final item = Map<String, dynamic>.from(raw);
      final id = int.tryParse('${item['productId'] ?? item['id'] ?? ''}');
      if (id != null) items[id] = item;
    }
    final unavailable = (data['unavailableIds'] as List? ?? const [])
        .map((v) => int.tryParse('$v'))
        .whereType<int>()
        .toSet();
    return CatalogLookupResult(items: items, unavailableIds: unavailable);
  }

  Future<CatalogSearchPage> searchProducts(
    String q, {
    int offset = 0,
    int? limit,
    String? exclude,
    String? merchantType,
    CancelToken? cancelToken,
  }) async {
    final effectiveExclude = exclude ?? defaultExclude();
    final response = await dio.get(
      '/api/catalog-search/products',
      queryParameters: {
        'q': q.trim(),
        'offset': offset,
        'limit': ?limit,
        if (effectiveExclude != null && effectiveExclude.isNotEmpty)
          'exclude': effectiveExclude,
        if (merchantType != null && merchantType.trim().isNotEmpty)
          'merchantType': merchantType.trim(),
      },
      options: _publicOptions,
      cancelToken: cancelToken,
    );
    final data = response.data;
    return CatalogSearchPage.fromJson(
      data is Map ? Map<String, dynamic>.from(data) : const {},
    );
  }
}

final catalogSearchApiProvider = Provider<CatalogSearchApi>((ref) {
  final dio = ref.read(dioClientProvider).dio;
  return CatalogSearchApi(dio);
});

class CatalogLookupResult {
  const CatalogLookupResult({
    required this.items,
    required this.unavailableIds,
  });

  final Map<int, Map<String, dynamic>> items;
  final Set<int> unavailableIds;
}
