import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/local_image_file.dart';
import '../../auth/state/auth_controller.dart';

/// «توصيل الأغراض» (backend `modules/parcels/parcels.js`): customers send an
/// item to someone, couriers carry it. Flat 1000 + 500 IQD, cash.
const parcelDeliveryFee = 1000;
const parcelServiceFee = 500;
const parcelTotal = parcelDeliveryFee + parcelServiceFee;

final parcelsApiProvider = Provider<ParcelsApi>(
  (ref) => ParcelsApi(ref.read(dioClientProvider).dio),
);

class ParcelsApi {
  const ParcelsApi(this._dio);

  final Dio _dio;

  // ---- customers

  Future<Map<String, dynamic>> create(
    Map<String, String> body, {
    LocalImageFile? image,
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/parcels',
      data: FormData.fromMap({
        ...body,
        if (image != null) 'imageFile': await image.toMultipartFile(),
      }),
    );
    return _parcel(response.data);
  }

  Future<List<Map<String, dynamic>>> mine() async =>
      _rows((await _dio.get<dynamic>('/api/parcels')).data, 'parcels');

  Future<Map<String, dynamic>> detail(int id) async =>
      _parcel((await _dio.get<dynamic>('/api/parcels/$id')).data);

  Future<Map<String, dynamic>> cancel(int id) async =>
      _parcel((await _dio.post<dynamic>('/api/parcels/$id/cancel')).data);

  // ---- couriers

  /// `{open: [...], mine: [...]}`
  Future<({List<Map<String, dynamic>> open, List<Map<String, dynamic>> mine})>
  board() async {
    final data = (await _dio.get<dynamic>('/api/delivery/parcels')).data;
    return (open: _rows(data, 'open'), mine: _rows(data, 'mine'));
  }

  Future<List<Map<String, dynamic>>> history() async => _rows(
    (await _dio.get<dynamic>('/api/delivery/parcels/history')).data,
    'parcels',
  );

  /// [step]: `accept`, `picked-up` or `delivered`.
  Future<Map<String, dynamic>> step(int id, String step) async => _parcel(
    (await _dio.post<dynamic>('/api/delivery/parcels/$id/$step')).data,
  );

  // ---- back office

  Future<List<Map<String, dynamic>>> adminList({
    String? status,
    String? search,
  }) async => _rows(
    (await _dio.get<dynamic>(
      '/api/admin/parcels',
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status,
        if (search != null && search.trim().isNotEmpty) 'search': search,
      },
    )).data,
    'parcels',
  );

  Future<List<Map<String, dynamic>>> adminCouriers() async => _rows(
    (await _dio.get<dynamic>('/api/admin/parcels/couriers')).data,
    'couriers',
  );

  Future<Map<String, dynamic>> adminAssign(
    int parcelId,
    int courierUserId,
  ) async => _parcel(
    (await _dio.post<dynamic>(
      '/api/admin/parcels/$parcelId/assign',
      data: {'courierUserId': courierUserId},
    )).data,
  );

  Future<Map<String, dynamic>> adminCancel(
    int parcelId, {
    String? reason,
  }) async => _parcel(
    (await _dio.post<dynamic>(
      '/api/admin/parcels/$parcelId/cancel',
      data: {'reason': reason?.trim() ?? ''},
    )).data,
  );

  static Map<String, dynamic> _parcel(dynamic data) {
    final map = data is Map ? data : const {};
    final parcel = map['parcel'];
    return parcel is Map ? Map<String, dynamic>.from(parcel) : {};
  }

  static List<Map<String, dynamic>> _rows(dynamic data, String key) {
    final map = data is Map ? data : const {};
    final list = map[key];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
}

/// Arabic text for the backend error codes of this feature.
String parcelErrorText(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    final code = data is Map ? '${data['message'] ?? data['code'] ?? ''}' : '';
    final field = data is Map && data['details'] is Map
        ? '${(data['details'] as Map)['field'] ?? ''}'
        : '';
    switch (code) {
      case 'PARCEL_TOO_MANY_OPEN':
        return 'عندك 3 طلبات توصيل مفتوحة. انتظر حتى يكتمل واحد منها.';
      case 'PARCEL_ALREADY_TAKEN':
        return 'هذا الطلب أخذه مندوب آخر.';
      case 'PARCEL_COURIER_BUSY':
        return 'عندك 3 أغراض بالطريق. وصّلها أولاً.';
      case 'PARCEL_COURIER_NOT_AVAILABLE':
        return 'هذا المندوب غير متاح الآن أو لديه الحد الأعلى من الطلبات.';
      case 'PARCEL_ASSIGNMENT_LOCKED':
        return 'لا يمكن تغيير المندوب بعد استلام الغرض.';
      case 'PARCEL_CANNOT_CANCEL':
        return 'المندوب قبل الطلب، ما يمكن إلغاؤه الآن.';
      case 'PARCEL_NOT_FOUND':
        return 'الطلب غير موجود.';
      case 'VALIDATION_ERROR':
        return switch (field) {
          'recipientPhone' ||
          'pickupPhone' => 'اكتب رقم موبايل عراقي صحيح (مثل 07701234567).',
          'itemName' => 'اكتب اسم الغرض.',
          'pickupAddress' => 'اكتب عنوان الاستلام.',
          'dropoffAddress' => 'اكتب عنوان التوصيل.',
          'recipientName' => 'اكتب اسم المستلم.',
          _ => 'تأكد من المعلومات وحاول مرة ثانية.',
        };
    }
    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout) {
      return 'تعذر الاتصال. تأكد من الإنترنت وحاول مرة ثانية.';
    }
  }
  return 'صار خطأ، حاول مرة ثانية.';
}

/// The four steps a parcel shows to the customer.
const parcelSteps = [
  ('pending', 'بانتظار مندوب'),
  ('accepted', 'المندوب بالطريق إليك'),
  ('picked_up', 'الغرض بالطريق للمستلم'),
  ('delivered', 'تم التوصيل'),
];

int parcelStepIndex(String status) =>
    parcelSteps.indexWhere((s) => s.$1 == status);

String parcelMoney(Object? value) {
  final n = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '$b د.ع';
}
