import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/files/local_image_file.dart';
import '../../orders/models/order_revision_model.dart';

class AdminApi {
  final Dio dio;

  AdminApi(this.dio);

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  Map<String, dynamic> _buildFinancialWindowQuery({
    required String period,
    String? from,
    String? to,
  }) {
    final normalized = period.trim().toLowerCase();
    final safeFrom = (from ?? '').trim();
    final safeTo = (to ?? '').trim();
    if (normalized == 'all') {
      return <String, dynamic>{
        'period': 'custom',
        'from': safeFrom.isNotEmpty ? safeFrom : '1970-01-01T00:00:00.000Z',
        'to': safeTo.isNotEmpty
            ? safeTo
            : DateTime.now().toUtc().toIso8601String(),
      };
    }
    final query = <String, dynamic>{'period': normalized};
    if (safeFrom.isNotEmpty) query['from'] = safeFrom;
    if (safeTo.isNotEmpty) query['to'] = safeTo;
    return query;
  }

  Future<Map<String, dynamic>> analytics() async {
    try {
      final response = await dio.get('/api/admin/analytics');
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      return const {'day': {}, 'month': {}, 'year': {}};
    }
  }

  Future<Map<String, dynamic>> courierReconciliation({
    String? reviewStatus,
    int limit = 200,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/courier-reconciliation',
      queryParameters: {
        if (reviewStatus != null && reviewStatus.trim().isNotEmpty)
          'reviewStatus': reviewStatus.trim(),
        'limit': limit,
        'offset': offset,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> reviewCourierReconciliation(
    int orderId, {
    required bool approved,
    String? reviewNote,
  }) async {
    final response = await dio.patch(
      '/api/admin/courier-reconciliation/$orderId/review',
      data: {
        'approved': approved,
        if (reviewNote != null && reviewNote.trim().isNotEmpty)
          'reviewNote': reviewNote.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> approvalInbox({int limit = 60}) async {
    try {
      final response = await dio.get(
        '/api/admin/approval-inbox',
        queryParameters: {'limit': limit},
      );
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      return {
        'items': const <dynamic>[],
        'total': 0,
        'counts': const <String, dynamic>{},
        'limit': limit,
      };
    }
  }

  Future<Map<String, dynamic>> auditFeed({
    int limit = 40,
    int? beforeId,
  }) async {
    final queryParameters = <String, dynamic>{'limit': limit};
    if (beforeId != null) {
      queryParameters['beforeId'] = beforeId;
    }

    try {
      final response = await dio.get(
        '/api/admin/audit-feed',
        queryParameters: queryParameters,
      );
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      return {
        'items': const <dynamic>[],
        'total': 0,
        'limit': limit,
        'beforeId': beforeId,
      };
    }
  }

  /// لوحة المتابعة الموحدة: البطاقات حسب صلاحيات الموظف + عدّادات فورية.
  Future<Map<String, dynamic>> aiChatReviewUsers({
    String? search,
    int limit = 40,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/ai/chat-users',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> aiChatReviewUserSessions({
    required int customerUserId,
    int limit = 40,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/ai/chat-users/$customerUserId/sessions',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> aiChatReviewSessions({
    String? search,
    int limit = 40,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/ai/chat-sessions',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> aiChatReviewMessages({
    required int sessionId,
    int limit = 160,
    int? beforeId,
  }) async {
    final response = await dio.get(
      '/api/admin/ai/chat-sessions/$sessionId/messages',
      queryParameters: {'limit': limit, 'beforeId': ?beforeId},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringOverview() async {
    final response = await dio.get('/api/admin/monitoring/overview');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// عدّادات حجوزات الخدمات (الجارية، اليوم، المتأخرة، تحتاج متابعة).
  Future<Map<String, dynamic>> monitoringServiceCounters() async {
    final response = await dio.get('/api/admin/monitoring/services/counters');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// عدّادات رحلات التكسي (نشطة، بانتظار كابتن، اليوم، الإيراد).
  Future<Map<String, dynamic>> monitoringTaxiCounters() async {
    final response = await dio.get('/api/admin/monitoring/taxi/counters');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// إلغاء رحلة تكسي من الإدارة مع ذكر السبب.
  Future<Map<String, dynamic>> cancelTaxiRide(
    int rideId, {
    required String reasonText,
  }) async {
    final response = await dio.post(
      '/api/admin/taxi/rides/$rideId/emergency-cancel',
      data: {'reasonText': reasonText},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// تعديل أجرة رحلة جارية أو منح خصم عليها.
  Future<Map<String, dynamic>> changeTaxiRideFare(
    int rideId, {
    int? fareIqd,
    int? discountIqd,
    String? reasonText,
  }) async {
    final response = await dio.patch(
      '/api/admin/taxi/rides/$rideId/fare',
      data: {
        'fareIqd': ?fareIqd,
        'discountIqd': ?discountIqd,
        if ((reasonText ?? '').trim().isNotEmpty)
          'reasonText': reasonText!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// قائمة الرحلات المُصفّحة خادمياً للوحة المتابعة.
  Future<Map<String, dynamic>> monitoringTaxiRides({
    String? status,
    String? from,
    String? to,
    int limit = 25,
    int offset = 0,
  }) async {
    final queryParameters = <String, dynamic>{'limit': limit, 'offset': offset};
    if (status != null && status.trim().isNotEmpty) {
      queryParameters['status'] = status.trim();
    }
    if (from != null && from.trim().isNotEmpty) queryParameters['from'] = from;
    if (to != null && to.trim().isNotEmpty) queryParameters['to'] = to;

    final response = await dio.get(
      '/api/admin/monitoring/taxi/rides',
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringOrders({
    String? status,
    String? search,
    String? from,
    String? to,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/orders',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        if ((from ?? '').trim().isNotEmpty) 'from': from!.trim(),
        if ((to ?? '').trim().isNotEmpty) 'to': to!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> liveCarts({
    String scope = 'active',
    String? stage,
    int limit = 50,
  }) async {
    final response = await dio.get(
      '/api/admin/live-carts',
      queryParameters: {'scope': scope, 'stage': ?stage, 'limit': limit},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> liveCart(int cartId) async {
    final response = await dio.get('/api/admin/live-carts/$cartId');
    return Map<String, dynamic>.from((response.data as Map)['cart'] as Map);
  }

  Future<Map<String, dynamic>> setLiveCartHandling(
    int cartId, {
    required bool handled,
  }) async {
    final response = await dio.post(
      '/api/admin/live-carts/$cartId/handling',
      data: {'handled': handled},
    );
    return Map<String, dynamic>.from((response.data as Map)['cart'] as Map);
  }

  Future<Map<String, dynamic>> liveCartStats({int days = 14}) async {
    final response = await dio.get(
      '/api/admin/live-carts/stats',
      queryParameters: {'days': days},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringDeliveryCouriers({
    String? status,
    String? search,
    String? region,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/delivery/couriers',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        if ((region ?? '').trim().isNotEmpty) 'region': region!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// الصلاحيات الفعّالة للموظف الحالي (لبناء القائمة). الفرض دائماً في الخادم.
  Future<Map<String, dynamic>> monitoringServiceRequests({
    String? status,
    String? search,
    String? region,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/services/requests',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        if ((region ?? '').trim().isNotEmpty) 'region': region!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringRealEstateListings({
    String? status,
    String? search,
    String? region,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/real-estate/listings',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        if ((region ?? '').trim().isNotEmpty) 'region': region!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringCarListings({
    String? status,
    String? search,
    String? region,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/cars/listings',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        if ((region ?? '').trim().isNotEmpty) 'region': region!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringJobs({
    String? status,
    String? search,
    String? region,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/jobs',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        if ((region ?? '').trim().isNotEmpty) 'region': region!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringCommunityUsers({
    String? status,
    String? search,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/community/users',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringTaxiRideDetail(
    int rideId, {
    bool includeLive = false,
    bool includeMessages = false,
    String? reason,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/taxi/rides/$rideId',
      queryParameters: {
        if (includeLive) 'includeLive': true,
        if (includeMessages) 'includeMessages': true,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringOrderDetail(
    int orderId, {
    bool includePhone = false,
    String? reason,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/orders/$orderId',
      queryParameters: {
        if (includePhone) 'includePhone': true,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> assignMonitoringOrderCourier(
    int orderId, {
    int? courierUserId,
    bool allowBusyCourier = false,
    String? note,
  }) async {
    final response = await dio.post(
      '/api/admin/monitoring/orders/$orderId/assign-courier',
      data: {
        'courierUserId': courierUserId,
        'allowBusyCourier': allowBusyCourier,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringDeliveryCourierDetail(
    int courierId, {
    bool includePhone = false,
    String? reason,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/delivery/couriers/$courierId',
      queryParameters: {
        if (includePhone) 'includePhone': true,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> reviewServiceBooking(
    int requestId, {
    required String decision,
    required int expectedVersion,
    required String note,
  }) async {
    await dio.post(
      '/api/admin/services/requests/$requestId/review',
      data: {
        'decision': decision,
        'expectedVersion': expectedVersion,
        'note': note,
      },
    );
  }

  Future<Map<String, dynamic>> monitoringServiceRequestDetail(
    int requestId, {
    bool includeMessages = false,
    String? reason,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/services/requests/$requestId',
      queryParameters: {
        if (includeMessages) 'includeMessages': true,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringRealEstateListingDetail(
    int listingId, {
    bool includeContact = false,
    String? reason,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/real-estate/listings/$listingId',
      queryParameters: {
        if (includeContact) 'includeContact': true,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringCarListingDetail(
    int listingId, {
    bool includeContact = false,
    String? reason,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/cars/listings/$listingId',
      queryParameters: {
        if (includeContact) 'includeContact': true,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringJobDetail(int jobId) async {
    final response = await dio.get('/api/admin/monitoring/jobs/$jobId');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringJobApplications(
    int jobId, {
    String? status,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/jobs/$jobId/applications',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringJobApplicationDetail(
    int applicationId,
  ) async {
    final response = await dio.get(
      '/api/admin/monitoring/jobs/applications/$applicationId',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringCommunityUserDetail(int userId) async {
    final response = await dio.get(
      '/api/admin/monitoring/community/users/$userId',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringCommunityUserContent(
    int userId, {
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/community/users/$userId/content',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> monitoringCommunityUserReports(
    int userId, {
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/monitoring/community/users/$userId/reports',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> myPermissions() async {
    final response = await dio.get('/api/admin/me/permissions');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> employeeActivity({
    int limit = 100,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/audit/employee-activity',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> rbacCatalog() async {
    final response = await dio.get('/api/admin/rbac/catalog');
    return Map<String, dynamic>.from(response.data as Map);
  }

  // ---------- إدارة موظفي الشركة ----------

  Future<Map<String, dynamic>> listEmployees({
    String? department,
    String? status,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/employees',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((department ?? '').trim().isNotEmpty)
          'department': department!.trim(),
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getEmployee(int userId) async {
    final response = await dio.get('/api/admin/employees/$userId');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// بحث عن مستخدمين لإضافتهم كموظفين (بالاسم/الهاتف).
  Future<List<Map<String, dynamic>>> lookupUsersForEmployee(
    String query,
  ) async {
    final response = await dio.get(
      '/api/admin/employees/lookup-users',
      queryParameters: {'q': query},
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    return ((data['items'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> saveEmployee(Map<String, dynamic> body) async {
    final response = await dio.post('/api/admin/employees', data: body);
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// Employee self-service: record own check-in / check-out (attendance).
  Future<void> staffCheckIn({String? note}) async {
    await dio.post(
      '/api/staff/attendance/check-in',
      data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
    );
  }

  Future<void> staffCheckOut({String? note}) async {
    await dio.post(
      '/api/staff/attendance/check-out',
      data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
    );
  }

  /// The signed-in employee's own dashboard (profile, salary, attendance).
  /// Returns null when the caller has no employee profile.
  Future<Map<String, dynamic>?> myEmployeeDashboard() async {
    final response = await dio.get('/api/admin/employees/me/dashboard');
    final map = Map<String, dynamic>.from(response.data as Map);
    final d = map['dashboard'];
    return d == null ? null : Map<String, dynamic>.from(d as Map);
  }

  /// The signed-in employee's own referral-coupon earnings ("كوبوني"):
  /// their coupon code(s), redemptions, company commission, and their share.
  Future<Map<String, dynamic>> myCouponEarnings() async {
    final response = await dio.get('/api/staff/coupon/earnings');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// Creates a standalone employee account (staff role, phone+PIN, job role +
  /// explained permission overrides).
  Future<Map<String, dynamic>> createEmployeeAccount(
    Map<String, dynamic> body,
  ) async {
    final response = await dio.post(
      '/api/admin/employees/create-account',
      data: body,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateEmployee(
    int userId,
    Map<String, dynamic> body,
  ) async {
    final response = await dio.put('/api/admin/employees/$userId', data: body);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getEmployeeSalary(int userId) async {
    final response = await dio.get('/api/admin/employees/$userId/salary');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateEmployeeSalary(
    int userId, {
    required int baseSalaryIqd,
    String? effectiveFrom,
    String? reason,
  }) async {
    final response = await dio.put(
      '/api/admin/employees/$userId/salary',
      data: {
        'baseSalaryIqd': baseSalaryIqd,
        if ((effectiveFrom ?? '').trim().isNotEmpty)
          'effectiveFrom': effectiveFrom!.trim(),
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  // ---------- الحضور والمصاريف ----------

  Future<Map<String, dynamic>> listAttendance({
    int? userId,
    int limit = 50,
  }) async {
    final response = await dio.get(
      '/api/admin/attendance',
      queryParameters: {
        'limit': limit,
        if (userId != null && userId > 0) 'userId': userId,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> listExpenses({
    String? status,
    int limit = 100,
  }) async {
    final response = await dio.get(
      '/api/admin/expenses',
      queryParameters: {
        'limit': limit,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> reviewExpense(
    int expenseId,
    String status,
  ) async {
    final response = await dio.post(
      '/api/admin/expenses/$expenseId/review',
      data: {'status': status},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  // ---------- دورة الرواتب ----------

  Future<Map<String, dynamic>> payrollRuns({int limit = 24}) async {
    final response = await dio.get(
      '/api/admin/payroll/runs',
      queryParameters: {'limit': limit},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createPayrollRun(
    String periodMonth, {
    String? notes,
  }) async {
    final response = await dio.post(
      '/api/admin/payroll/runs',
      data: {
        'periodMonth': periodMonth,
        if ((notes ?? '').trim().isNotEmpty) 'notes': notes!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> payrollRun(int runId) async {
    final response = await dio.get('/api/admin/payroll/runs/$runId');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> calculatePayrollRun(int runId) async {
    final response = await dio.post('/api/admin/payroll/runs/$runId/calculate');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// action: submit | approve | release | acknowledge | archive
  Future<Map<String, dynamic>> payrollRunAction(
    int runId,
    String action,
  ) async {
    final response = await dio.post('/api/admin/payroll/runs/$runId/$action');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> markPayrollRunPaid(
    int runId, {
    required String paymentMethod,
    String? paymentReference,
  }) async {
    final response = await dio.post(
      '/api/admin/payroll/runs/$runId/mark-paid',
      data: {
        'paymentMethod': paymentMethod,
        if ((paymentReference ?? '').trim().isNotEmpty)
          'paymentReference': paymentReference!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> rbacRoles({
    bool includeArchived = false,
    String? search,
  }) async {
    final response = await dio.get(
      '/api/admin/rbac/roles',
      queryParameters: {
        'includeArchived': includeArchived,
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createRbacRole({
    required String roleKey,
    required String displayName,
    String? description,
    String category = 'custom',
    List<Map<String, dynamic>> permissions = const <Map<String, dynamic>>[],
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/rbac/roles',
      data: {
        'roleKey': roleKey,
        'displayName': displayName,
        if ((description ?? '').trim().isNotEmpty)
          'description': description!.trim(),
        'category': category,
        'permissions': permissions,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateRbacRole({
    required String roleKey,
    required String displayName,
    String? description,
    String category = 'custom',
    List<Map<String, dynamic>>? permissions,
    String? reason,
  }) async {
    final response = await dio.put(
      '/api/admin/rbac/roles/$roleKey',
      data: {
        'displayName': displayName,
        if ((description ?? '').trim().isNotEmpty)
          'description': description!.trim(),
        'category': category,
        ...permissions == null
            ? const <String, dynamic>{}
            : {'permissions': permissions},
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> copyRbacRole({
    required String sourceRoleKey,
    required String roleKey,
    required String displayName,
    String? description,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/rbac/roles/$sourceRoleKey/copy',
      data: {
        'roleKey': roleKey,
        'displayName': displayName,
        if ((description ?? '').trim().isNotEmpty)
          'description': description!.trim(),
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> archiveRbacRole({
    required String roleKey,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/rbac/roles/$roleKey/archive',
      data: {if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim()},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> rbacUserPermissions(int userId) async {
    final response = await dio.get('/api/admin/rbac/users/$userId/permissions');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> upsertRbacUserPermission({
    required int userId,
    required String permissionKey,
    required String effect,
    String scope = 'all',
    String? expiresAt,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/rbac/users/$userId/permissions',
      data: {
        'permissionKey': permissionKey,
        'effect': effect,
        'scope': scope,
        if ((expiresAt ?? '').trim().isNotEmpty) 'expiresAt': expiresAt!.trim(),
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> assignRbacUserRole({
    required int userId,
    String? roleKey,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/rbac/users/$userId/role',
      data: {
        'roleKey': roleKey,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> rbacChangeLog({int limit = 80}) async {
    final response = await dio.get(
      '/api/admin/rbac/change-log',
      queryParameters: {'limit': limit},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// دليل الاستخدام حسب نطاق التطبيق (scope-aware؛ يُصفّى حسب صلاحيات الموظف).
  Future<Map<String, dynamic>> fetchGuide(String appScope) async {
    final response = await dio.get(
      '/api/guides',
      queryParameters: {'appScope': appScope},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// إعدادات رقم الدعم المركزي (عرض إداري).
  Future<Map<String, dynamic>> getSupportContact() async {
    final response = await dio.get('/api/admin/settings/support');
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// تحديث رقم الدعم المركزي (يتطلب صلاحية settings.support_phone.update).
  Future<Map<String, dynamic>> updateSupportContact(
    Map<String, dynamic> body,
  ) async {
    final response = await dio.put('/api/admin/settings/support', data: body);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportTickets({
    String? status,
    String? domain,
    String? search,
    int limit = 25,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/support/tickets',
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
        if ((domain ?? '').trim().isNotEmpty) 'domain': domain!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createSupportTicketForCustomer({
    int? customerUserId,
    String? customerPhone,
    required String domain,
    required String type,
    String priority = 'normal',
    required String subject,
    String? description,
    String channel = 'phone',
    String? callOutcome,
    String? internalNote,
    bool assignToSelf = true,
  }) async {
    final response = await dio.post(
      '/api/admin/support/tickets',
      data: {
        if (customerUserId != null && customerUserId > 0)
          'customerUserId': customerUserId,
        if ((customerPhone ?? '').trim().isNotEmpty)
          'customerPhone': customerPhone!.trim(),
        'domain': domain,
        'type': type,
        'priority': priority,
        'subject': subject,
        if ((description ?? '').trim().isNotEmpty)
          'description': description!.trim(),
        'channel': channel,
        if ((callOutcome ?? '').trim().isNotEmpty)
          'callOutcome': callOutcome!.trim(),
        if ((internalNote ?? '').trim().isNotEmpty)
          'internalNote': internalNote!.trim(),
        'assignToSelf': assignToSelf,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportPresence({
    String? team,
    String? status,
    int limit = 100,
  }) async {
    final response = await dio.get(
      '/api/admin/support/presence',
      queryParameters: {
        'limit': limit,
        if ((team ?? '').trim().isNotEmpty) 'team': team!.trim(),
        if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportSupervisorOverview() async {
    final response = await dio.get('/api/admin/support/supervisor/overview');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportKpis({
    String? from,
    String? to,
    String? team,
  }) async {
    final response = await dio.get(
      '/api/admin/support/reports/kpis',
      queryParameters: {
        if ((from ?? '').trim().isNotEmpty) 'from': from!.trim(),
        if ((to ?? '').trim().isNotEmpty) 'to': to!.trim(),
        if ((team ?? '').trim().isNotEmpty) 'team': team!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportCannedResponses({
    String? domain,
    String? type,
  }) async {
    final response = await dio.get(
      '/api/admin/support/canned-responses',
      queryParameters: {
        if ((domain ?? '').trim().isNotEmpty) 'domain': domain!.trim(),
        if ((type ?? '').trim().isNotEmpty) 'type': type!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportKnowledgeArticles({
    String? domain,
    String? search,
  }) async {
    final response = await dio.get(
      '/api/admin/support/knowledge',
      queryParameters: {
        if ((domain ?? '').trim().isNotEmpty) 'domain': domain!.trim(),
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> mySupportPresence() async {
    final response = await dio.get('/api/admin/support/presence/me');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateMySupportPresence({
    required String status,
    String? team,
    List<String> skillDomains = const [],
    int? currentTicketId,
  }) async {
    final response = await dio.put(
      '/api/admin/support/presence/me',
      data: {
        'status': status,
        if ((team ?? '').trim().isNotEmpty) 'team': team!.trim(),
        if (skillDomains.isNotEmpty) 'skillDomains': skillDomains,
        if (currentTicketId != null && currentTicketId > 0)
          'currentTicketId': currentTicketId,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportTicketDetails(int ticketId) async {
    final response = await dio.get('/api/admin/support/tickets/$ticketId');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportTicketCallbacks(int ticketId) async {
    final response = await dio.get(
      '/api/admin/support/tickets/$ticketId/callbacks',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createSupportTicketCallback(
    int ticketId, {
    required DateTime scheduledAt,
    String? phone,
    String? notes,
    int? assignedUserId,
  }) async {
    final response = await dio.post(
      '/api/admin/support/tickets/$ticketId/callbacks',
      data: {
        'scheduledAt': scheduledAt.toUtc().toIso8601String(),
        if ((phone ?? '').trim().isNotEmpty) 'phone': phone!.trim(),
        if ((notes ?? '').trim().isNotEmpty) 'notes': notes!.trim(),
        if (assignedUserId != null && assignedUserId > 0)
          'assignedUserId': assignedUserId,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateSupportCallback(
    int callbackId, {
    required String status,
    String? notes,
  }) async {
    final response = await dio.put(
      '/api/admin/support/callbacks/$callbackId',
      data: {
        'status': status,
        if ((notes ?? '').trim().isNotEmpty) 'notes': notes!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> supportTicketOrderContext(int ticketId) async {
    final response = await dio.get(
      '/api/admin/support/tickets/$ticketId/order-context',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// يقترح أحدث طلبات/رحلات صاحب التذكرة لربطها.
  Future<Map<String, dynamic>> supportTicketLinkSuggestions(
    int ticketId,
  ) async {
    final response = await dio.get(
      '/api/admin/support/tickets/$ticketId/link-suggestions',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// يربط عنصراً (طلب/رحلة/…) بالتذكرة بعد تأكيد الموظف.
  Future<Map<String, dynamic>> linkSupportTicketEntity(
    int ticketId, {
    required String entityType,
    required int entityId,
    String? label,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/support/tickets/$ticketId/link',
      data: {
        'entityType': entityType,
        'entityId': entityId,
        if ((label ?? '').trim().isNotEmpty) 'label': label!.trim(),
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// يرفع صورة/ملف لمحادثة الدعم ويعيد بيانات المرفق لإرفاقها برسالة.
  Future<Map<String, dynamic>> uploadSupportAttachment(
    LocalImageFile file, {
    String visibility = 'customer',
  }) async {
    final data = FormData.fromMap({'file': await file.toMultipartFile()});
    final response = await dio.post('/api/support/attachments', data: data);
    final map = Map<String, dynamic>.from(response.data as Map);
    final attachment = Map<String, dynamic>.from(map['attachment'] as Map);
    attachment['visibility'] = visibility;
    return attachment;
  }

  /// لوحة ميمو: الاستخدام والكلفة التقديرية والجودة والطلب غير المغطى.
  Future<Map<String, dynamic>> mimoDashboard({int days = 30}) async {
    final response = await dio.get(
      '/api/mimo/admin/dashboard',
      queryParameters: {'days': days},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// ما تعلّمه ميمو (مؤكد/محلي/مرفوض) مع بحث.
  Future<List<Map<String, dynamic>>> mimoKnowledge({
    String? status,
    String? query,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/mimo/admin/knowledge',
      queryParameters: {'status': ?status, 'q': ?query, 'offset': offset},
    );
    final raw = (response.data as Map)['items'];
    return [
      for (final e in (raw is List ? raw : const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  Future<void> updateMimoKnowledge(
    int id, {
    String? status,
    String? answer,
  }) async {
    await dio.patch(
      '/api/mimo/admin/knowledge/$id',
      data: {'status': ?status, 'answer': ?answer},
    );
  }

  Future<void> deleteMimoKnowledge(int id) async {
    await dio.delete('/api/mimo/admin/knowledge/$id');
  }

  /// ذاكرة الأجوبة التي ولدها ميمو أو استرجعها، بعد تنقيح البيانات الحساسة.
  Future<List<Map<String, dynamic>>> mimoAnswerMemory({
    String? status,
    String? source,
    String? query,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/mimo/admin/answer-memory',
      queryParameters: {
        'status': ?status,
        'source': ?source,
        'q': ?query,
        'offset': offset,
      },
    );
    final raw = (response.data as Map)['items'];
    return [
      for (final e in (raw is List ? raw : const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  Future<Map<String, dynamic>> reviewMimoAnswerMemory(
    int id, {
    String? status,
    String? answer,
  }) async {
    final response = await dio.patch(
      '/api/mimo/admin/answer-memory/$id',
      data: {'status': ?status, 'answer': ?answer},
    );
    return Map<String, dynamic>.from((response.data as Map)['item'] as Map);
  }

  Future<void> deleteMimoAnswerMemory(int id) async {
    await dio.delete('/api/mimo/admin/answer-memory/$id');
  }

  /// الأسئلة المتكررة التي لم يجد ميمو لها جواباً موثوقاً بعد.
  Future<List<Map<String, dynamic>>> mimoKnowledgeGaps({
    String? status,
    String? query,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/mimo/admin/knowledge-gaps',
      queryParameters: {'status': ?status, 'q': ?query, 'offset': offset},
    );
    final raw = (response.data as Map)['items'];
    return [
      for (final e in (raw is List ? raw : const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  Future<Map<String, dynamic>> reviewMimoKnowledgeGap(
    int id, {
    required String status,
    String? answer,
  }) async {
    final response = await dio.patch(
      '/api/mimo/admin/knowledge-gaps/$id',
      data: {'status': status, 'answer': ?answer},
    );
    return Map<String, dynamic>.from((response.data as Map)['item'] as Map);
  }

  /// يعلّم ميمو حل مشكلة تذكرة رفعها هو، ليحلها بنفسه في المرات القادمة.
  Future<Map<String, dynamic>> teachMimoFromTicket(
    int ticketId, {
    required String solution,
  }) async {
    final response = await dio.post(
      '/api/mimo/admin/tickets/$ticketId/teach',
      data: {'solution': solution},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// ردّ الموظف على تذكرة (أو ملاحظة داخلية) مع مرفقات اختيارية.
  Future<Map<String, dynamic>> replySupportTicket(
    int ticketId, {
    required String body,
    bool isInternal = false,
    List<Map<String, dynamic>> attachments = const [],
  }) async {
    final response = await dio.post(
      '/api/admin/support/tickets/$ticketId/messages',
      data: {
        'body': body,
        'isInternal': isInternal,
        if (attachments.isNotEmpty) 'attachments': attachments,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> assignSupportTicket(
    int ticketId, {
    int? assigneeUserId,
    String? team,
  }) async {
    final data = <String, dynamic>{};
    if (assigneeUserId != null) data['assigneeUserId'] = assigneeUserId;
    if ((team ?? '').trim().isNotEmpty) data['team'] = team!.trim();
    final response = await dio.post(
      '/api/admin/support/tickets/$ticketId/assign',
      data: data,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> resolveSupportTicket(
    int ticketId, {
    required String summary,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/support/tickets/$ticketId/resolve',
      data: {
        'summary': summary,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<OrderRevisionBundle> createOrderRevisionFromTicket({
    required int ticketId,
    required int orderId,
    required String reason,
    required List<Map<String, dynamic>> items,
    String? note,
  }) async {
    final response = await dio.post(
      '/api/admin/support/tickets/$ticketId/order-revisions',
      data: {
        'orderId': orderId,
        'reason': reason,
        'items': items,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return OrderRevisionBundle.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  Future<OrderRevisionBundle> patchOrderRevision({
    required int orderId,
    required int revisionId,
    required String reason,
    required List<Map<String, dynamic>> items,
    String? note,
  }) async {
    final response = await dio.patch(
      '/api/admin/orders/$orderId/revisions/$revisionId',
      data: {
        'reason': reason,
        'items': items,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return OrderRevisionBundle.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  Future<OrderRevisionBundle> submitOrderRevision({
    required int orderId,
    required int revisionId,
  }) async {
    final response = await dio.post(
      '/api/admin/orders/$orderId/revisions/$revisionId/submit',
    );
    return OrderRevisionBundle.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  Future<OrderRevisionBundle> applyOrderRevision({
    required int orderId,
    required int revisionId,
  }) async {
    final response = await dio.post(
      '/api/admin/orders/$orderId/revisions/$revisionId/apply',
    );
    return OrderRevisionBundle.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  Future<List<dynamic>> ordersPrintReport({required String period}) async {
    final response = await dio.get(
      '/api/admin/orders/print-report',
      queryParameters: {'period': period},
    );
    return List<dynamic>.from(response.data as List);
  }

  Future<Map<String, dynamic>> ordersOverview({
    String status = 'all',
    String period = 'all',
    String? from,
    String? to,
    String? search,
    int limit = 60,
    int offset = 0,
  }) async {
    final query = {
      'status': status,
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      'limit': limit,
      'offset': offset,
    };
    try {
      final response = await dio.get(
        '/api/admin/orders/overview',
        queryParameters: query,
      );
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      // A permission failure must stay visible. Falling back after a 403 used
      // to issue another protected request and made the admin screen slower.
      if (code != 404) rethrow;
      return _fallbackOrdersOverview(
        status: status,
        period: period,
        from: from,
        to: to,
        limit: limit,
        offset: offset,
      );
    }
  }

  Future<Map<String, dynamic>> ordersSummary({
    String status = 'all',
    String period = 'all',
    String? from,
    String? to,
  }) async {
    final response = await dio.get(
      '/api/admin/orders/overview',
      queryParameters: {
        'status': status,
        ..._buildFinancialWindowQuery(period: period, from: from, to: to),
        'summaryOnly': true,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> merchantOrdersOverview(
    int merchantId, {
    String status = 'all',
    String period = 'all',
    String? from,
    String? to,
    int limit = 80,
    int offset = 0,
  }) async {
    try {
      final response = await dio.get(
        '/api/admin/orders/overview/$merchantId',
        queryParameters: {
          'status': status,
          ..._buildFinancialWindowQuery(period: period, from: from, to: to),
          'limit': limit,
          'offset': offset,
        },
      );
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404) rethrow;
      return {
        'merchantId': merchantId,
        'items': const <dynamic>[],
        'summary': const <String, dynamic>{},
        'total': 0,
        'limit': limit,
        'offset': offset,
      };
    }
  }

  Future<void> updateMerchantOrderStatus({
    required int merchantId,
    required int orderId,
    required String status,
    int? estimatedPrepMinutes,
    int? estimatedDeliveryMinutes,
  }) async {
    final data = <String, dynamic>{'status': status};
    if (estimatedPrepMinutes != null) {
      data['estimatedPrepMinutes'] = estimatedPrepMinutes;
    }
    if (estimatedDeliveryMinutes != null) {
      data['estimatedDeliveryMinutes'] = estimatedDeliveryMinutes;
    }
    await dio.patch(
      '/api/admin/orders/overview/$merchantId/$orderId/status',
      data: data,
    );
  }

  Future<void> updateOrderedProductAvailability({
    required int merchantId,
    required int orderId,
    required int productId,
    required bool isAvailable,
  }) async {
    await dio.patch(
      '/api/admin/orders/overview/$merchantId/$orderId/items/$productId/availability',
      data: {'isAvailable': isAvailable},
    );
  }

  Future<List<dynamic>> pendingMerchants() async {
    try {
      final response = await dio.get('/api/admin/merchants/pending');
      return List<dynamic>.from(response.data as List);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      return const <dynamic>[];
    }
  }

  Future<List<dynamic>> merchants() async {
    try {
      final response = await dio.get('/api/admin/merchants');
      return List<dynamic>.from(response.data as List);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      return const <dynamic>[];
    }
  }

  Future<Map<String, dynamic>> updateMerchantProfile({
    required int merchantId,
    String? name,
    String? phone,
    String? description,
    String? type,
    String? activityType,
    String? storeDepartment,
    String? discoverySubcategory,
    List<String>? discoverySubcategories,
    bool? discoverySelectAll,
  }) async {
    final response = await dio.patch(
      '/api/admin/merchants/$merchantId/profile',
      data: {
        'name': name,
        'phone': phone,
        'description': description,
        'type': type,
        'activityType': activityType,
        'storeDepartment': storeDepartment,
        'discoverySubcategory': discoverySubcategory,
        'discoverySubcategories': discoverySubcategories,
        'discoverySelectAll': discoverySelectAll,
      }..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  /// خيارات القسم الفرعي (discovery subcategory) لنوع نشاط متجر معيّن.
  Future<List<Map<String, dynamic>>> activityDiscoveryOptions(
    String activityType,
  ) async {
    final response = await dio.get(
      '/api/merchants/discovery/options',
      queryParameters: {'activityType': activityType},
    );
    final data = response.data;
    final list = data is Map ? (data['items'] as List?) : (data as List?);
    return (list ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);
  }

  Future<List<dynamic>> adminStoreActivities() async {
    final response = await dio.get('/api/admin/store-activities');
    final data = response.data;
    if (data is Map && data['items'] is List) {
      return List<dynamic>.from(data['items'] as List);
    }
    if (data is List) return List<dynamic>.from(data);
    return const <dynamic>[];
  }

  Future<Map<String, dynamic>> upsertStoreActivity({
    required String activityType,
    required String baseType,
    required String displayNameAr,
    required String displayNameEn,
    bool hasDiscoverySubcategories = false,
    bool supportsChat = false,
    bool supportsAttachments = false,
    bool supportsPharmacyWorkflow = false,
    bool isActive = true,
  }) async {
    final response = await dio.post(
      '/api/admin/store-activities',
      data: {
        'activityType': activityType,
        'baseType': baseType,
        'displayNameAr': displayNameAr,
        'displayNameEn': displayNameEn,
        'hasDiscoverySubcategories': hasDiscoverySubcategories,
        'supportsChat': supportsChat,
        'supportsAttachments': supportsAttachments,
        'supportsPharmacyWorkflow': supportsPharmacyWorkflow,
        'isActive': isActive,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<List<dynamic>> adminStoreCatalogTemplates(String activityType) async {
    final response = await dio.get(
      '/api/admin/store-activities/$activityType/catalog-templates',
    );
    final data = response.data;
    if (data is Map && data['items'] is List) {
      return List<dynamic>.from(data['items'] as List);
    }
    if (data is List) return List<dynamic>.from(data);
    return const <dynamic>[];
  }

  Future<Map<String, dynamic>> upsertStoreCatalogTemplate({
    required String activityType,
    required String code,
    required String nameAr,
    required String nameEn,
    required String catalogType,
    String? icon,
    int orderIndex = 0,
    bool isActive = true,
  }) async {
    final response = await dio.post(
      '/api/admin/store-activities/$activityType/catalog-templates',
      data: {
        'code': code,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'catalogType': catalogType,
        'icon': icon,
        'orderIndex': orderIndex,
        'isActive': isActive,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> updateStoreCatalogTemplate({
    required int templateId,
    required String code,
    required String nameAr,
    required String nameEn,
    required String catalogType,
    String? icon,
    required int orderIndex,
    required bool isActive,
  }) async {
    final response = await dio.patch(
      '/api/admin/store-catalog-templates/$templateId',
      data: {
        'code': code,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'catalogType': catalogType,
        'icon': icon,
        'orderIndex': orderIndex,
        'isActive': isActive,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<void> deleteStoreCatalogTemplate(int templateId) async {
    await dio.delete('/api/admin/store-catalog-templates/$templateId');
  }

  Future<void> approveMerchant(
    int merchantId, {
    Map<String, dynamic>? body,
  }) async {
    await dio.patch('/api/admin/merchants/$merchantId/approve', data: body);
  }

  Future<void> toggleMerchantDisabled({
    required int merchantId,
    required bool isDisabled,
  }) async {
    await dio.patch(
      '/api/admin/merchants/$merchantId/disabled',
      data: {'isDisabled': isDisabled},
    );
  }

  Future<List<dynamic>> pendingSettlements() async {
    try {
      final response = await dio.get('/api/admin/settlements/pending');
      return List<dynamic>.from(response.data as List);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      return const <dynamic>[];
    }
  }

  Future<List<dynamic>> pendingDeliveryAccounts() async {
    final response = await dio.get('/api/admin/delivery/pending');
    return List<dynamic>.from(response.data as List);
  }

  Future<List<dynamic>> pendingTaxiCaptainAccounts() async {
    final response = await dio.get('/api/admin/taxi-captains/pending');
    return List<dynamic>.from(response.data as List);
  }

  Future<void> approveDeliveryAccount(int deliveryUserId) async {
    await dio.patch('/api/admin/delivery/$deliveryUserId/approve');
  }

  Future<void> approveTaxiCaptainAccount(int captainUserId) async {
    await dio.patch('/api/admin/taxi-captains/$captainUserId/approve');
  }

  Future<Map<String, dynamic>> updateDeliveryDriverProfile({
    required int deliveryUserId,
    required String driverType,
    int? merchantId,
  }) async {
    final response = await dio.patch(
      '/api/admin/delivery/$deliveryUserId/profile',
      data: {'driverType': driverType, 'merchantId': merchantId},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<dynamic>> pendingTaxiCaptainCashPayments({
    int limit = 100,
  }) async {
    try {
      final response = await dio.get(
        '/api/admin/taxi-captains/subscription/pending-payments',
        queryParameters: {'limit': limit},
      );
      final data = response.data;
      if (data is Map && data['items'] is List) {
        return List<dynamic>.from(data['items'] as List);
      }
      if (data is List) return List<dynamic>.from(data);
      return const [];
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const <dynamic>[];
    }
  }

  Future<void> confirmTaxiCaptainCashPayment(
    int captainUserId, {
    int cycleDays = 30,
  }) async {
    await dio.patch(
      '/api/admin/taxi-captains/$captainUserId/subscription/confirm-cash-payment',
      data: {'cycleDays': cycleDays},
    );
  }

  Future<void> setTaxiCaptainDiscount(
    int captainUserId, {
    required int discountPercent,
  }) async {
    await dio.patch(
      '/api/admin/taxi-captains/$captainUserId/subscription/discount',
      data: {'discountPercent': discountPercent},
    );
  }

  Future<List<dynamic>> listSectionAvailability({
    String surfaceScope = 'user',
  }) async {
    final response = await dio.get(
      '/api/admin/sections/availability',
      queryParameters: {'surfaceScope': surfaceScope},
    );
    final data = response.data;
    if (data is Map && data['items'] is List) {
      return List<dynamic>.from(data['items'] as List);
    }
    if (data is List) return List<dynamic>.from(data);
    return const <dynamic>[];
  }

  Future<List<dynamic>> listSectionAvailabilityAudit({
    String surfaceScope = 'user',
    String? sectionKey,
    int limit = 80,
  }) async {
    final response = await dio.get(
      '/api/admin/sections/availability/audit',
      queryParameters: {
        'surfaceScope': surfaceScope,
        if ((sectionKey ?? '').trim().isNotEmpty) 'sectionKey': sectionKey,
        'limit': limit,
      },
    );
    final data = response.data;
    if (data is Map && data['items'] is List) {
      return List<dynamic>.from(data['items'] as List);
    }
    if (data is List) return List<dynamic>.from(data);
    return const <dynamic>[];
  }

  Future<Map<String, dynamic>> updateSectionAvailability({
    required String sectionKey,
    required String displayName,
    required String status,
    required bool isVisible,
    String surfaceScope = 'user',
    String? parentSectionKey,
    String? userMessage,
    int sortOrder = 0,
    required bool allowExistingActiveAccess,
    Map<String, dynamic>? metadata,
  }) async {
    final response = await dio.patch(
      '/api/admin/sections/availability/$sectionKey',
      data: {
        'displayName': displayName.trim(),
        'status': status.trim(),
        'surfaceScope': surfaceScope,
        'isVisible': isVisible,
        'parentSectionKey': (parentSectionKey ?? '').trim().isEmpty
            ? null
            : parentSectionKey!.trim(),
        'userMessage': (userMessage ?? '').trim().isEmpty
            ? null
            : userMessage!.trim(),
        'sortOrder': sortOrder,
        'allowExistingActiveAccess': allowExistingActiveAccess,
        'metadata': metadata ?? const <String, dynamic>{},
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listPendingServiceProviders({
    String providerStatus = 'pending',
    int limit = 80,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/services/providers/pending',
      queryParameters: {
        'providerStatus': providerStatus,
        'limit': limit,
        'offset': offset,
      },
    );
    return _itemsEnvelopeResponse(response.data);
  }

  Future<Map<String, dynamic>> updateServiceProviderModeration({
    required int providerId,
    required String status,
    String? note,
  }) async {
    final response = await dio.patch(
      '/api/admin/services/providers/$providerId/status',
      data: {
        'status': status,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listPendingServiceOfferings({
    String offeringStatus = 'pending',
    int limit = 80,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/services/offerings/pending',
      queryParameters: {
        'offeringStatus': offeringStatus,
        'limit': limit,
        'offset': offset,
      },
    );
    return _itemsEnvelopeResponse(response.data);
  }

  Future<Map<String, dynamic>> listAllServiceOfferingsForAdmin() async {
    const pageSize = 100;
    const maximumItems = 5000;
    final items = <dynamic>[];
    var offset = 0;
    while (items.length < maximumItems) {
      final page = await listPendingServiceOfferings(
        offeringStatus: 'all',
        limit: pageSize,
        offset: offset,
      );
      final rows = page['items'] is List
          ? List<dynamic>.from(page['items'] as List)
          : const <dynamic>[];
      items.addAll(rows);
      if (rows.length < pageSize) break;
      offset += rows.length;
    }
    return <String, dynamic>{'items': items};
  }

  Future<Map<String, dynamic>> updateServiceOfferingModeration({
    required int offeringId,
    required String status,
    String? note,
  }) async {
    final response = await dio.patch(
      '/api/admin/services/offerings/$offeringId/status',
      data: {
        'status': status,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listServiceCategoriesForAdmin() async {
    final response = await dio.get('/api/admin/services/categories');
    return _itemsEnvelopeResponse(response.data);
  }

  Future<Map<String, dynamic>> updateServiceOfferingDetails({
    required int offeringId,
    required Map<String, dynamic> body,
  }) async {
    final response = await dio.patch(
      '/api/admin/services/offerings/$offeringId',
      data: body,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listServiceCategorySuggestions({
    String categorySuggestionStatus = 'pending',
    int limit = 80,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/services/categories/suggestions',
      queryParameters: {
        'categorySuggestionStatus': categorySuggestionStatus,
        'limit': limit,
        'offset': offset,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> reviewServiceCategorySuggestion({
    required int suggestionId,
    required String action,
    String? reviewNote,
  }) async {
    final response = await dio.patch(
      '/api/admin/services/categories/suggestions/$suggestionId/review',
      data: {
        'action': action,
        if ((reviewNote ?? '').trim().isNotEmpty)
          'reviewNote': reviewNote!.trim(),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listServiceReports({
    String status = 'pending',
    int limit = 80,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/services/reports',
      queryParameters: {'status': status, 'limit': limit, 'offset': offset},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> reviewServiceReport({
    required int reportId,
    required String status,
    String? reviewNote,
  }) async {
    final response = await dio.patch(
      '/api/admin/services/reports/$reportId/review',
      data: {
        'status': status,
        if ((reviewNote ?? '').trim().isNotEmpty)
          'reviewNote': reviewNote!.trim(),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listServiceAdminRequests({
    String? requestStatus,
    int limit = 80,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/services/requests',
      queryParameters: {
        if ((requestStatus ?? '').trim().isNotEmpty)
          'requestStatus': requestStatus,
        'limit': limit,
        'offset': offset,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> getServiceAdminStats() async {
    final response = await dio.get('/api/admin/services/stats');
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listEmergencyRequests({
    int limit = 80,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/services/emergencies',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> getEmergencyThread(int requestId) async {
    final response = await dio.get(
      '/api/admin/services/emergencies/$requestId',
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> sendEmergencyMessage({
    required int requestId,
    required String message,
  }) async {
    final response = await dio.post(
      '/api/admin/services/emergencies/$requestId/messages',
      data: {'message': message.trim()},
    );
    return _safeMapResponse(response.data);
  }

  Future<List<dynamic>> listServiceModuleSettings() async {
    final response = await dio.get('/api/admin/services/settings');
    final data = response.data;
    if (data is List) return List<dynamic>.from(data);
    if (data is Map && data['items'] is List) {
      return List<dynamic>.from(data['items'] as List);
    }
    return const <dynamic>[];
  }

  Future<Map<String, dynamic>> upsertServiceModuleSetting({
    required String key,
    required dynamic value,
  }) async {
    final response = await dio.put(
      '/api/admin/services/settings',
      data: {'key': key, 'value': value},
    );
    return _safeMapResponse(response.data);
  }

  Future<List<dynamic>> pendingTaxiCaptainProfileEditRequests({
    int limit = 100,
  }) async {
    try {
      final response = await dio.get(
        '/api/admin/taxi-captains/profile-edit-requests/pending',
        queryParameters: {'limit': limit},
      );
      final data = response.data;
      if (data is Map && data['items'] is List) {
        return List<dynamic>.from(data['items'] as List);
      }
      if (data is List) return List<dynamic>.from(data);
      return const [];
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const [];
    }
  }

  Future<void> approveTaxiCaptainProfileEditRequest(
    int requestId, {
    String? adminNote,
  }) async {
    await dio.patch(
      '/api/admin/taxi-captains/profile-edit-requests/$requestId/approve',
      data: {'adminNote': adminNote},
    );
  }

  Future<void> rejectTaxiCaptainProfileEditRequest(
    int requestId, {
    String? adminNote,
  }) async {
    await dio.patch(
      '/api/admin/taxi-captains/profile-edit-requests/$requestId/reject',
      data: {'adminNote': adminNote},
    );
  }

  Future<void> approveSettlement(int settlementId, {String? adminNote}) async {
    await dio.patch(
      '/api/admin/settlements/$settlementId/approve',
      data: {'adminNote': adminNote},
    );
  }

  Future<Map<String, dynamic>> socialPostReports({
    String status = 'open',
    int limit = 80,
    int? beforePostId,
  }) async {
    final query = <String, dynamic>{'status': status, 'limit': limit};
    if (beforePostId != null) query['beforePostId'] = beforePostId;
    final response = await dio.get(
      '/api/admin/social-reports/posts',
      queryParameters: query,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> socialStoryReports({
    String status = 'open',
    int limit = 80,
    int? beforeStoryId,
  }) async {
    final query = <String, dynamic>{'status': status, 'limit': limit};
    if (beforeStoryId != null) query['beforeStoryId'] = beforeStoryId;
    final response = await dio.get(
      '/api/admin/social-reports/stories',
      queryParameters: query,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> socialUserReports({
    int limit = 80,
    int? beforeId,
  }) async {
    final query = <String, dynamic>{'limit': limit};
    if (beforeId != null) query['beforeId'] = beforeId;
    final response = await dio.get(
      '/api/admin/social-reports/users',
      queryParameters: query,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> reviewSocialPostReport({
    required int postId,
    required String action,
    String? note,
  }) async {
    final response = await dio.post(
      '/api/admin/social-reports/posts/$postId/review',
      data: {
        'action': action,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> approveEditedSocialPost(int postId) async {
    final response = await dio.post(
      '/api/admin/social-reports/posts/$postId/approve-edit',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> reviewSocialStoryReport({
    required int storyId,
    required String action,
    String? note,
  }) async {
    final response = await dio.post(
      '/api/admin/social-reports/stories/$storyId/review',
      data: {
        'action': action,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> approveEditedSocialStory(int storyId) async {
    final response = await dio.post(
      '/api/admin/social-reports/stories/$storyId/approve-edit',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> residenceChangeRequests({
    String status = 'pending',
    int limit = 80,
    int? beforeId,
  }) async {
    final query = <String, dynamic>{'status': status, 'limit': limit};
    if (beforeId != null) query['beforeId'] = beforeId;
    final response = await dio.get(
      '/api/admin/residence-change-requests',
      queryParameters: query,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> approveResidenceChangeRequest(
    int requestId, {
    String? reviewNote,
  }) async {
    final response = await dio.patch(
      '/api/admin/residence-change-requests/$requestId/approve',
      data: {
        if ((reviewNote ?? '').trim().isNotEmpty)
          'reviewNote': reviewNote!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> rejectResidenceChangeRequest(
    int requestId, {
    String? reviewNote,
  }) async {
    final response = await dio.patch(
      '/api/admin/residence-change-requests/$requestId/reject',
      data: {
        if ((reviewNote ?? '').trim().isNotEmpty)
          'reviewNote': reviewNote!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> socialRestrictionsForUser(int userId) async {
    final response = await dio.get(
      '/api/admin/social-restrictions/users/$userId',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> socialUsersForModeration({
    String? search,
    int limit = 60,
    int? beforeId,
  }) async {
    final query = <String, dynamic>{'limit': limit};
    if ((search ?? '').trim().isNotEmpty) query['search'] = search!.trim();
    if (beforeId != null && beforeId > 0) query['beforeId'] = beforeId;
    final response = await dio.get(
      '/api/admin/social-users',
      queryParameters: query,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> setSocialUserAccountStatus({
    required int userId,
    required bool isDisabled,
    String? note,
  }) async {
    final response = await dio.patch(
      '/api/admin/social-users/$userId/account-status',
      data: {
        'isDisabled': isDisabled,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createSocialRestriction({
    required int userId,
    required String capabilityKey,
    String? reason,
    DateTime? startsAt,
    DateTime? endsAt,
  }) async {
    final response = await dio.post(
      '/api/admin/social-restrictions/users/$userId',
      data: {
        'capabilityKey': capabilityKey,
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
        if (startsAt != null) 'startsAt': startsAt.toUtc().toIso8601String(),
        if (endsAt != null) 'endsAt': endsAt.toUtc().toIso8601String(),
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> revokeSocialRestriction(
    int restrictionId,
  ) async {
    final response = await dio.post(
      '/api/admin/social-restrictions/$restrictionId/revoke',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createUser(
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
  }) async {
    final data = imageFile == null
        ? body
        : FormData.fromMap({
            ...body,
            'imageFile': await imageFile.toMultipartFile(),
          });
    final response = await dio.post('/api/admin/users', data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<dynamic>> pinResetRequests() async {
    final response = await dio.get('/api/admin/pin-reset-requests');
    return List<dynamic>.from(response.data as List);
  }

  Future<void> approvePinReset(int requestId) async {
    await dio.post('/api/admin/pin-reset-requests/$requestId/approve');
  }

  Future<void> rejectPinReset(int requestId, {String? reason}) async {
    await dio.post(
      '/api/admin/pin-reset-requests/$requestId/reject',
      data: {'reason': reason},
    );
  }

  Future<Map<String, dynamic>> createStoreAccount(
    Map<String, dynamic> body, {
    LocalImageFile? merchantImageFile,
  }) async {
    final data = merchantImageFile == null
        ? body
        : FormData.fromMap({
            ...body,
            if (body['financialTerms'] is Map)
              'financialTerms': jsonEncode(body['financialTerms']),
            if (body['merchantServiceFlags'] is Map)
              'merchantServiceFlags': jsonEncode(body['merchantServiceFlags']),
            if (body['merchantBadges'] is List)
              'merchantBadges': jsonEncode(body['merchantBadges']),
            if (body['merchantDiscoverySubcategories'] is List)
              'merchantDiscoverySubcategories': jsonEncode(
                body['merchantDiscoverySubcategories'],
              ),
            'merchantImageFile': await merchantImageFile.toMultipartFile(),
          });
    final response = await dio.post('/api/admin/accounts/store', data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createTaxiCaptainAccount(
    Map<String, dynamic> body, {
    LocalImageFile? profileImageFile,
    LocalImageFile? carImageFile,
  }) async {
    final hasFile = profileImageFile != null || carImageFile != null;
    final data = hasFile
        ? FormData.fromMap({
            ...body,
            if (profileImageFile != null)
              'profileImageFile': await profileImageFile.toMultipartFile(),
            if (carImageFile != null)
              'carImageFile': await carImageFile.toMultipartFile(),
          })
        : body;
    final response = await dio.post(
      '/api/admin/accounts/taxi-captain',
      data: data,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<dynamic>> availableOwners() async {
    final response = await dio.get('/api/admin/owners/available');
    return List<dynamic>.from(response.data as List);
  }

  Future<Map<String, dynamic>> customerInsights({
    String? search,
    int limit = 30,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/customers/insights',
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        'limit': limit,
        'offset': offset,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> customerInsightDetails(
    int customerUserId,
  ) async {
    final response = await dio.get(
      '/api/admin/customers/$customerUserId/insights',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<dynamic>> adBoardItems() async {
    final response = await dio.get('/api/admin/ad-board/items');
    return List<dynamic>.from(response.data as List);
  }

  Future<List<dynamic>> adBoardMerchantProducts(
    int merchantId, {
    int limit = 300,
  }) async {
    final response = await dio.get(
      '/api/admin/ad-board/merchants/$merchantId/products',
      queryParameters: {'limit': limit},
    );
    return List<dynamic>.from(response.data as List);
  }

  Future<Map<String, dynamic>> createAdBoardItem(
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
  }) async {
    final payload = imageFile == null
        ? body
        : FormData.fromMap({
            ...body,
            'imageFile': await imageFile.toMultipartFile(),
          });
    final response = await dio.post('/api/admin/ad-board/items', data: payload);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateAdBoardItem(
    int itemId,
    Map<String, dynamic> body, {
    LocalImageFile? imageFile,
  }) async {
    final payload = imageFile == null
        ? body
        : FormData.fromMap({
            ...body,
            'imageFile': await imageFile.toMultipartFile(),
          });
    final response = await dio.patch(
      '/api/admin/ad-board/items/$itemId',
      data: payload,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> deleteAdBoardItem(int itemId) async {
    await dio.delete('/api/admin/ad-board/items/$itemId');
  }

  Future<Map<String, dynamic>> merchantsReceivablesV2({
    String? status,
    int limit = 120,
    int offset = 0,
  }) async {
    try {
      final response = await dio.get(
        '/api/admin/merchants/receivables',
        queryParameters: {
          if (status != null && status.trim().isNotEmpty)
            'status': status.trim(),
          'limit': limit,
          'offset': offset,
        },
      );
      return _safeMapResponse(response.data);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const <String, dynamic>{'merchants': <dynamic>[]};
    }
  }

  Future<Map<String, dynamic>> merchantReceivablesDetailsV2(
    int merchantId,
  ) async {
    try {
      final response = await dio.get(
        '/api/admin/merchants/$merchantId/receivables',
      );
      return _safeMapResponse(response.data);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const <String, dynamic>{
        'merchant': null,
        'breakdown': <String, dynamic>{},
        'paymentRequests': <dynamic>[],
        'ledger': <dynamic>[],
      };
    }
  }

  Future<Map<String, dynamic>> patchMerchantBillingProfileV2({
    required int merchantId,
    String? commissionType,
    double? commissionValue,
    double? commissionRate,
    String? commissionModel,
    double? monthlySubscriptionAmount,
    String? serviceFeeType,
    String? serviceFeeMode,
    double? serviceFeeValue,
    String? deliveryFeeMode,
    double? appDeliveryFeeValue,
    double? storeDeliveryFeeValue,
    double? deliveryFeeValue,
    bool? appDeliveryEnabled,
    bool? merchantDeliveryEnabled,
    String? settlementCycle,
    String? distributionPolicy,
    int? gracePeriodDays,
    String? effectiveFrom,
  }) async {
    final response = await dio.patch(
      '/api/admin/merchants/$merchantId/billing-profile',
      data: {
        'commissionType': commissionType,
        'commissionValue': commissionValue,
        'commissionRate': commissionRate,
        'commissionModel': commissionModel,
        'monthlySubscriptionAmount': monthlySubscriptionAmount,
        'serviceFeeType': serviceFeeType,
        'serviceFeeMode': serviceFeeMode,
        'serviceFeeValue': serviceFeeValue,
        'deliveryFeeMode': deliveryFeeMode,
        'appDeliveryFeeValue': appDeliveryFeeValue,
        'storeDeliveryFeeValue': storeDeliveryFeeValue,
        'deliveryFeeValue': deliveryFeeValue,
        'appDeliveryEnabled': appDeliveryEnabled,
        'merchantDeliveryEnabled': merchantDeliveryEnabled,
        'settlementCycle': settlementCycle,
        'distributionPolicy': distributionPolicy,
        'gracePeriodDays': gracePeriodDays,
        'effectiveFrom': effectiveFrom,
      }..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> markPaymentRequestReceivedV2(
    int paymentRequestId, {
    String? reviewNote,
  }) async {
    final response = await dio.post(
      '/api/admin/payment-requests/$paymentRequestId/mark-received',
      data: {'note': reviewNote},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> approvePaymentRequestV2(
    int paymentRequestId, {
    String? reviewNote,
    String? internalAdminNote,
  }) async {
    final response = await dio.post(
      '/api/admin/payment-requests/$paymentRequestId/approve',
      data: {'reviewNote': reviewNote, 'internalAdminNote': internalAdminNote}
        ..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> assignPaymentRequestV2({
    required int paymentRequestId,
    int? assignedToUserId,
    String? assignedToName,
    String? reviewNote,
    String? internalAdminNote,
  }) async {
    final response = await dio.post(
      '/api/admin/payment-requests/$paymentRequestId/assign',
      data: {
        'assignedToUserId': assignedToUserId,
        'assignedToName': assignedToName,
        'reviewNote': reviewNote,
        'internalAdminNote': internalAdminNote,
      }..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> markPaymentRequestPaidV2({
    required int paymentRequestId,
    double? paidAmount,
    String? paymentMethod,
    String? paymentDate,
    String? referenceCode,
    String? paymentActorName,
    int? assignedToUserId,
    String? assignedToName,
    String? reviewNote,
    String? internalAdminNote,
  }) async {
    final response = await dio.post(
      '/api/admin/payment-requests/$paymentRequestId/mark-paid',
      data: {
        'paidAmount': paidAmount,
        'paymentMethod': paymentMethod,
        'paymentDate': paymentDate,
        'referenceCode': referenceCode,
        'paymentActorName': paymentActorName,
        'assignedToUserId': assignedToUserId,
        'assignedToName': assignedToName,
        'reviewNote': reviewNote,
        'internalAdminNote': internalAdminNote,
      }..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> returnPaymentRequestForRevisionV2(
    int paymentRequestId, {
    String? reviewNote,
    String? internalAdminNote,
  }) async {
    final response = await dio.post(
      '/api/admin/payment-requests/$paymentRequestId/return-for-revision',
      data: {'reviewNote': reviewNote, 'internalAdminNote': internalAdminNote}
        ..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> rejectPaymentRequestV2(
    int paymentRequestId, {
    String? reviewNote,
  }) async {
    final response = await dio.post(
      '/api/admin/payment-requests/$paymentRequestId/reject',
      data: {'note': reviewNote},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> createAppPayablesAdjustmentV2({
    required int merchantId,
    required double amount,
    required String direction,
    String entryType = 'adjustment',
    String? note,
    String? referenceCode,
    int? orderId,
  }) async {
    final response = await dio.post(
      '/api/admin/merchants/$merchantId/app-payables/adjustment',
      data: {
        'amount': amount,
        'direction': direction,
        'entryType': entryType,
        'note': note,
        'referenceCode': referenceCode,
        'orderId': orderId,
      }..removeWhere((_, value) => value == null),
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> competitionsV2({
    bool activeOnly = false,
    String? status,
  }) async {
    try {
      final query = <String, dynamic>{};
      if (activeOnly) query['activeOnly'] = true;
      if (status != null && status.trim().isNotEmpty) {
        query['status'] = status.trim().toLowerCase();
      }
      final response = await dio.get(
        '/api/admin/competitions',
        queryParameters: query,
      );
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const <String, dynamic>{'competitions': <dynamic>[]};
    }
  }

  Future<Map<String, dynamic>> createCompetitionV2(
    Map<String, dynamic> body,
  ) async {
    final response = await dio.post('/api/admin/competitions', data: body);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> patchCompetitionV2(
    int competitionId,
    Map<String, dynamic> body,
  ) async {
    final response = await dio.patch(
      '/api/admin/competitions/$competitionId',
      data: body,
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> competitionDetailsV2(int competitionId) async {
    final response = await dio.get('/api/admin/competitions/$competitionId');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> competitionWinnersV2(int competitionId) async {
    final response = await dio.get(
      '/api/admin/competitions/$competitionId/winners',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> endCompetitionV2(int competitionId) async {
    final response = await dio.post(
      '/api/admin/competitions/$competitionId/end',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> platformKpisV2({
    String period = 'day',
    String? from,
    String? to,
  }) async {
    final query = _buildFinancialWindowQuery(
      period: period,
      from: from,
      to: to,
    );
    try {
      final response = await dio.get(
        '/api/admin/platform-kpis',
        queryParameters: query,
      );
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const <String, dynamic>{'platform': <String, dynamic>{}};
    }
  }

  Map<String, dynamic> _safeMapResponse(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map(
        (key, value) => MapEntry<String, dynamic>(key.toString(), value),
      );
    }
    return const <String, dynamic>{};
  }

  Map<String, dynamic> _itemsEnvelopeResponse(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      final normalized = raw;
      final items = normalized['items'];
      if (items is List) {
        return normalized;
      }
      if (normalized['data'] is List) {
        return <String, dynamic>{
          ...normalized,
          'items': List<dynamic>.from(normalized['data'] as List),
          'total': _toInt(
            normalized['total'] ??
                normalized['count'] ??
                normalized['itemsCount'],
          ),
        };
      }
      return normalized;
    }
    if (raw is Map) {
      final normalized = raw.map(
        (key, value) => MapEntry<String, dynamic>(key.toString(), value),
      );
      final items = normalized['items'];
      if (items is List) {
        return normalized;
      }
      if (normalized['data'] is List) {
        return <String, dynamic>{
          ...normalized,
          'items': List<dynamic>.from(normalized['data'] as List),
          'total': _toInt(
            normalized['total'] ??
                normalized['count'] ??
                normalized['itemsCount'],
          ),
        };
      }
      return normalized;
    }
    if (raw is List) {
      return <String, dynamic>{
        'items': List<dynamic>.from(raw),
        'total': raw.length,
      };
    }
    return const <String, dynamic>{'items': <dynamic>[], 'total': 0};
  }

  Future<Map<String, dynamic>> adminFinancialKpis({
    String period = 'all',
    String? from,
    String? to,
  }) async {
    final query = _buildFinancialWindowQuery(
      period: period,
      from: from,
      to: to,
    );
    try {
      final response = await dio.get(
        '/api/admin/financial/kpis',
        queryParameters: query,
      );
      return _safeMapResponse(response.data);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      final platform = await platformKpisV2(period: period, from: from, to: to);
      final financial = _safeMapResponse(platform['financial']);
      return {
        'window': {
          'period': period,
          if (query['from'] != null) 'start': query['from'],
          if (query['to'] != null) 'end': query['to'],
        },
        'currency': financial['currency'] ?? 'IQD',
        'totals': financial,
      };
    }
  }

  Future<Map<String, dynamic>> _fallbackOrdersOverview({
    required String status,
    required String period,
    String? from,
    String? to,
    required int limit,
    required int offset,
  }) async {
    final platform = await platformKpisV2(period: period, from: from, to: to);
    final platformSummary = _safeMapResponse(platform['platform']);
    if (platformSummary.isNotEmpty) {
      final totalOrders = _toInt(platformSummary['totalOrders']);
      final completedOrders = _toInt(platformSummary['completedOrders']);
      final cancelledOrders = _toInt(platformSummary['cancelledOrders']);
      final inProgressOrders =
          totalOrders - completedOrders - cancelledOrders > 0
          ? totalOrders - completedOrders - cancelledOrders
          : 0;
      return {
        'summary': {
          'totalOrders': totalOrders,
          'completedOrders': completedOrders,
          'cancelledOrders': cancelledOrders,
          'inProgressOrders': inProgressOrders,
        },
        'items': const <dynamic>[],
        'total': 0,
        'limit': limit,
        'offset': offset,
        'status': status,
      };
    }

    final analyticsData = await analytics();
    final analyticsBucket = switch (period) {
      'day' => _safeMapResponse(analyticsData['day']),
      'month' => _safeMapResponse(analyticsData['month']),
      'year' => _safeMapResponse(analyticsData['year']),
      _ => const <String, dynamic>{},
    };
    final totalOrders = _toInt(analyticsBucket['orders_count']);
    final completedOrders = _toInt(analyticsBucket['delivered_orders_count']);
    final cancelledOrders = _toInt(analyticsBucket['cancelled_orders_count']);
    final inProgressOrders = totalOrders - completedOrders - cancelledOrders > 0
        ? totalOrders - completedOrders - cancelledOrders
        : 0;
    return {
      'summary': {
        'totalOrders': totalOrders,
        'completedOrders': completedOrders,
        'cancelledOrders': cancelledOrders,
        'inProgressOrders': inProgressOrders,
      },
      'items': const <dynamic>[],
      'total': 0,
      'limit': limit,
      'offset': offset,
      'status': status,
    };
  }

  Future<Map<String, dynamic>> adminSalesReport({
    String period = 'day',
    String? from,
    String? to,
    String? search,
    int limit = 120,
    int offset = 0,
  }) async {
    final query = <String, dynamic>{
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      'limit': limit,
      'offset': offset,
    };
    if ((search ?? '').trim().isNotEmpty) query['search'] = search!.trim();
    final response = await dio.get(
      '/api/admin/reports/sales',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> adminSalesMerchantDetails({
    required int merchantId,
    String period = 'day',
    String? from,
    String? to,
    int limit = 120,
    int offset = 0,
  }) async {
    final query = <String, dynamic>{
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      'limit': limit,
      'offset': offset,
    };
    final response = await dio.get(
      '/api/admin/reports/sales/$merchantId',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> adminCollectionsReport({
    String period = 'day',
    String? from,
    String? to,
    String? search,
    int limit = 120,
    int offset = 0,
  }) async {
    final query = <String, dynamic>{
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      'limit': limit,
      'offset': offset,
    };
    if ((search ?? '').trim().isNotEmpty) query['search'] = search!.trim();
    final response = await dio.get(
      '/api/admin/reports/collections',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> adminCollectionsMerchantDetails({
    required int merchantId,
    String period = 'day',
    String? from,
    String? to,
    int limit = 120,
    int offset = 0,
  }) async {
    final query = <String, dynamic>{
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      'limit': limit,
      'offset': offset,
    };
    final response = await dio.get(
      '/api/admin/reports/collections/$merchantId',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> adminReceivablesReport({
    String period = 'day',
    String? from,
    String? to,
    String? search,
    int limit = 120,
    int offset = 0,
  }) async {
    final query = <String, dynamic>{
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      'limit': limit,
      'offset': offset,
    };
    if ((search ?? '').trim().isNotEmpty) query['search'] = search!.trim();
    final response = await dio.get(
      '/api/admin/reports/receivables',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> adminReceivablesMerchantStatement({
    required int merchantId,
    String period = 'day',
    String? from,
    String? to,
    int limit = 120,
    int offset = 0,
  }) async {
    final query = <String, dynamic>{
      ..._buildFinancialWindowQuery(period: period, from: from, to: to),
      'limit': limit,
      'offset': offset,
    };
    final response = await dio.get(
      '/api/admin/reports/receivables/$merchantId/statement',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminCompanies({
    int limit = 100,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/company/admin/companies',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminCreateCompany(
    Map<String, dynamic> body,
  ) async {
    final response = await dio.post('/api/company/admin/companies', data: body);
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminUpdateCompany({
    required int companyId,
    required Map<String, dynamic> body,
  }) async {
    final response = await dio.patch(
      '/api/company/admin/companies/$companyId',
      data: body,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminDeleteCompany({
    required int companyId,
  }) async {
    final response = await dio.delete(
      '/api/company/admin/companies/$companyId',
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminLinkBranch({
    required int companyId,
    required int merchantId,
  }) async {
    final response = await dio.post(
      '/api/company/admin/companies/$companyId/branches/link',
      data: {'merchantId': merchantId},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminUnlinkBranch({
    required int companyId,
    required int merchantId,
  }) async {
    final response = await dio.delete(
      '/api/company/admin/companies/$companyId/branches/$merchantId',
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminPendingBranchRequests() async {
    final response = await dio.get('/api/company/admin/branch-requests');
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminApproveBranchRequest({
    required int requestId,
    Map<String, dynamic> body = const {},
  }) async {
    final response = await dio.post(
      '/api/company/admin/branch-requests/$requestId/approve',
      data: body,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> companyAdminRejectBranchRequest({
    required int requestId,
    Map<String, dynamic> body = const {},
  }) async {
    final response = await dio.post(
      '/api/company/admin/branch-requests/$requestId/reject',
      data: body,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> opsAlerts({
    String status = 'open',
    String severity = 'all',
    int limit = 80,
    int? beforeId,
  }) async {
    final query = <String, dynamic>{
      'status': status,
      'severity': severity,
      'limit': limit,
      ...?(beforeId == null ? null : {'beforeId': beforeId}),
    };
    final response = await dio.get(
      '/api/admin/ops/alerts',
      queryParameters: query,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> ackOpsAlert(
    int alertId, {
    String status = 'acknowledged',
    String? note,
    String? reason,
  }) async {
    final response = await dio.post(
      '/api/admin/ops/alerts/$alertId/ack',
      data: {
        'status': status,
        if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
        if ((reason ?? '').trim().isNotEmpty) 'reason': reason!.trim(),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> assignOpsAlert(
    int alertId, {
    required int assigneeUserId,
    required String reason,
  }) async {
    final response = await dio.post(
      '/api/admin/ops/alerts/$alertId/assign',
      data: {'assigneeUserId': assigneeUserId, 'reason': reason},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> resolveOpsAlert(
    int alertId, {
    required String reason,
  }) async {
    final response = await dio.post(
      '/api/admin/ops/alerts/$alertId/resolve',
      data: {'reason': reason},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> opsNotificationOverview({
    int windowHours = 24,
  }) async {
    final response = await dio.get(
      '/api/admin/ops/notifications/overview',
      queryParameters: {'windowHours': windowHours},
    );
    return _safeMapResponse(response.data);
  }

  Future<List<Map<String, dynamic>>> marketingNotificationCampaigns() async {
    final response = await dio.get('/api/notifications/admin/campaigns');
    final map = _safeMapResponse(response.data);
    return List<dynamic>.from(map['items'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createMarketingNotificationCampaign({
    required String title,
    required String body,
    required String target,
    required String cadence,
    required DateTime scheduledAt,
    int? merchantId,
    int? productId,
  }) async {
    final response = await dio.post(
      '/api/notifications/admin/campaigns',
      data: {
        'title': title,
        'body': body,
        'target': target,
        'cadence': cadence,
        'scheduledAt': scheduledAt.toUtc().toIso8601String(),
        'merchantId': ?merchantId,
        'productId': ?productId,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> updateMarketingNotificationCampaignStatus(
    int campaignId,
    String status,
  ) async {
    final response = await dio.patch(
      '/api/notifications/admin/campaigns/$campaignId/status',
      data: {'status': status},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> opsDevicePushHealth({
    String status = 'all',
    int limit = 120,
  }) async {
    final response = await dio.get(
      '/api/admin/ops/device-push-health',
      queryParameters: {'status': status, 'limit': limit},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> opsCrashEvents({
    String platform = 'all',
    int limit = 120,
    int? beforeId,
  }) async {
    final response = await dio.get(
      '/api/admin/ops/crashes',
      queryParameters: {
        'platform': platform,
        'limit': limit,
        ...?(beforeId == null ? null : {'beforeId': beforeId}),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> opsFeatureFlags() async {
    final response = await dio.get('/api/admin/ops/feature-flags');
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> upsertOpsFeatureFlag({
    required String flagKey,
    required bool isEnabled,
    int rolloutPercent = 0,
    String? description,
    List<String> targetRoles = const [],
    Map<String, dynamic> config = const {},
  }) async {
    final response = await dio.post(
      '/api/admin/ops/feature-flags',
      data: {
        'flagKey': flagKey,
        'isEnabled': isEnabled,
        'rolloutPercent': rolloutPercent,
        'description': description,
        'targetRoles': targetRoles,
        'config': config,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> opsPermissionsMatrix() async {
    final response = await dio.get('/api/admin/ops/permissions-matrix');
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> upsertOpsPermissionOverride({
    required String roleKey,
    required String capabilityKey,
    required bool isEnabled,
    String? notes,
  }) async {
    final response = await dio.post(
      '/api/admin/ops/permissions-matrix',
      data: {
        'roleKey': roleKey,
        'capabilityKey': capabilityKey,
        'isEnabled': isEnabled,
        'notes': notes,
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> customerReliabilityPolicy() async {
    try {
      final response = await dio.get('/api/admin/customer-reliability/policy');
      return _safeMapResponse(response.data);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 404 && code != 403) rethrow;
      return const <String, dynamic>{
        'policyKey': 'default',
        'config': {
          'windowDays': 180,
          'baseScore': 70,
          'weights': {
            'completed': 4,
            'cancelledByCustomer': -8,
            'failedDelivery': -10,
            'noAnswer': -9,
            'complaints': -12,
          },
          'thresholds': {'trustedMin': 80, 'needsAttentionMax': 45},
          'warningThreshold': 50,
        },
      };
    }
  }

  Future<Map<String, dynamic>> updateCustomerReliabilityPolicy({
    required Map<String, dynamic> config,
  }) async {
    final response = await dio.put(
      '/api/admin/customer-reliability/policy',
      data: {'config': config},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> reviewCourierCancelRequestV2({
    required int orderId,
    required String decision,
    String? note,
  }) async {
    final response = await dio.post(
      '/api/orders/$orderId/admin/review-cancel-request',
      data: {
        'decision': decision,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> getDeliveryDispatchPolicy() async {
    final response = await dio.get('/api/admin/delivery-dispatch/policy');
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> updateDeliveryDispatchPolicy({
    required Map<String, dynamic> policy,
  }) async {
    final response = await dio.put(
      '/api/admin/delivery-dispatch/policy',
      data: policy,
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> adminPaymentRequestInvoices(
    int paymentRequestId,
  ) async {
    final response = await dio.get(
      '/api/admin/payment-requests/$paymentRequestId/invoices',
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> listProfileCoreChangeRequests({
    String status = 'pending',
    int limit = 40,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/api/admin/profile-core-change-requests',
      queryParameters: {'status': status, 'limit': limit, 'offset': offset},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> approveProfileCoreChangeRequest({
    required int requestId,
    String? note,
  }) async {
    final response = await dio.patch(
      '/api/admin/profile-core-change-requests/$requestId/approve',
      data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
    );
    return _safeMapResponse(response.data);
  }

  Future<Map<String, dynamic>> rejectProfileCoreChangeRequest({
    required int requestId,
    required String reason,
  }) async {
    final response = await dio.patch(
      '/api/admin/profile-core-change-requests/$requestId/reject',
      data: {'reason': reason},
    );
    return _safeMapResponse(response.data);
  }
}
