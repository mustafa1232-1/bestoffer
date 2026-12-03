import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/local_image_file.dart';
import '../../auth/state/auth_controller.dart';
import 'open_market_catalog.dart';

final openMarketApiProvider = Provider<OpenMarketApi>(
  (ref) => OpenMarketApi(ref.read(dioClientProvider).dio),
);

class OpenMarketApi {
  const OpenMarketApi(this._dio);
  final Dio _dio;

  Future<List<Map<String, dynamic>>> list({
    String? category,
    String? subcategory,
    String? brand,
    String? search,
    String sort = 'recommended',
    int limit = 20,
    int offset = 0,
  }) async {
    final response = await _dio.get(
      '/api/open-market/listings',
      queryParameters: {
        if (category != null && category != 'all') 'category': category,
        if (subcategory != null && subcategory.isNotEmpty)
          'subcategory': subcategory,
        if (brand != null && brand.isNotEmpty) 'brand': brand,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        'sort': sort,
        'limit': limit,
        'offset': offset,
      },
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    return (data['listings'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where(
          (e) => !isOpenMarketSubcategoryHidden(e['subcategory']?.toString()),
        )
        .toList();
  }

  Future<Map<String, dynamic>> detail(int id) async {
    final response = await _dio.get('/api/open-market/listings/$id');
    return Map<String, dynamic>.from((response.data as Map)['listing'] as Map);
  }

  Future<Map<String, dynamic>> create(
    Map<String, dynamic> body,
    List<LocalImageFile> images,
  ) async {
    final files = <MultipartFile>[];
    for (final image in images) {
      files.add(await image.toMultipartFile());
    }
    final response = await _dio.post(
      '/api/open-market/listings',
      data: FormData.fromMap({...body, 'imageFiles': files}),
    );
    return Map<String, dynamic>.from((response.data as Map)['listing'] as Map);
  }

  Future<List<Map<String, dynamic>>> mine() async {
    final response = await _dio.get('/api/open-market/mine');
    return ((response.data as Map)['listings'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>> update(
    int id,
    Map<String, dynamic> body,
    List<LocalImageFile> images,
  ) async {
    final files = <MultipartFile>[];
    for (final image in images) {
      files.add(await image.toMultipartFile());
    }
    final response = await _dio.patch(
      '/api/open-market/listings/$id',
      data: FormData.fromMap({
        ...body,
        if (files.isNotEmpty) 'imageFiles': files,
      }),
    );
    return Map<String, dynamic>.from((response.data as Map)['listing'] as Map);
  }

  Future<void> favorite(int id, bool value) => _dio.put(
    '/api/open-market/listings/$id/favorite',
    data: {'favorite': value},
  );

  Future<Map<String, dynamic>> contact(int id, String channel) async {
    final response = await _dio.post(
      '/api/open-market/listings/$id/contact',
      data: {'channel': channel},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> setStatus(int id, String status) => _dio.patch(
    '/api/open-market/listings/$id/status',
    data: {'status': status},
  );

  Future<void> requestPromotion(int id) => _dio.post(
    '/api/open-market/listings/$id/promotion-requests',
    data: {'requestedDays': 7},
  );
}

final openMarketCategories = <(String, String, IconData)>[
  ('all', 'الكل', Icons.grid_view_rounded),
  ...openMarketCatalog.map((e) => (e.code, e.label, e.icon)),
  ('other', 'أخرى', Icons.more_horiz_rounded),
];
