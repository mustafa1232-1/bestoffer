import '../../../core/config/app_feature_flags.dart';
import '../../budget_recipes/admin_budget_recipes_screen.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/app_localizations_context.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_user_drawer.dart';
import '../../../core/widgets/desktop_dashboard_frame.dart';
import '../../auth/state/auth_controller.dart';
import '../../notifications/ui/notifications_bell.dart';
import '../../notifications/ui/notifications_screen.dart';
import '../../parcels/ui/admin_parcels_screen.dart';
import '../models/admin_financial_kpi_model.dart';
import '../models/admin_orders_overview_model.dart';
import '../state/admin_controller.dart';
import 'admin_advanced_tools_hub_screen.dart';
import 'admin_ai_chat_review_screen.dart';
import 'employee_self_portal_screen.dart';
import 'admin_influencer_referrals_screen.dart';
import 'admin_referral_coupons_screen.dart';
import 'admin_audit_security_center_screen.dart';
import 'admin_approvals_hub_screen.dart';
import 'admin_ad_board_screen.dart';
import 'admin_audit_log_screen.dart';
import 'admin_employee_activity_screen.dart';
import 'admin_emergency_requests_screen.dart';
import 'admin_support_settings_screen.dart';
import 'admin_attendance_screen.dart';
import 'admin_employees_screen.dart';
import 'admin_payroll_screen.dart';
import 'admin_live_carts_screen.dart';
import 'command_center_screen.dart';
import '../../settings/ui/pages/settings_account_screen.dart';
import '../../guides/ui/app_guide_screen.dart';
import 'admin_companies_screen.dart';
import 'admin_competitions_screen.dart';
import 'admin_crash_error_center_screen.dart';
import 'admin_customer_profiles_screen.dart';
import 'admin_customer_reliability_policy_screen.dart';
import 'admin_device_reliability_screen.dart';
import 'admin_feature_flags_center_screen.dart';
import 'admin_financial_reports_hub_screen.dart';
import 'admin_courier_reconciliation_screen.dart';
import 'admin_maintenance_screen.dart';
import 'admin_merchant_approvals_screen.dart';
import 'admin_merchant_state_management_screen.dart';
import 'admin_notification_center_screen.dart';
import 'admin_open_market_screen.dart';
import 'admin_notifications_operations_screen.dart';
import 'admin_marketing_notifications_screen.dart';
import 'admin_orders_overview_screen.dart';
import 'admin_mimo_dashboard_screen.dart';
import 'admin_permissions_matrix_screen.dart';
import 'admin_rbac_management_screen.dart';
import 'admin_receivables_screen.dart';
import 'admin_residence_change_requests_screen.dart';
import 'admin_service_provider_applications_screen.dart';
import 'admin_services_hub_screen.dart';
import 'admin_social_reports_screen.dart';
import 'admin_social_restrictions_screen.dart';
import 'admin_social_users_screen.dart';
import 'admin_section_availability_screen.dart';
import 'admin_support_tickets_screen.dart';
import 'admin_taxi_captain_requests_screen.dart';
import 'admin_taxi_cash_payments_screen.dart';
import 'admin_taxi_governance_screen.dart';
import 'admin_home_widgets.dart';
import 'monitoring_operations_list_screen.dart';
import 'monitoring_taxi_rides_screen.dart';
import '../../paid_upgrades/ui/admin_paid_upgrade_requests_screen.dart';
import '../../coupons/ui/coupon_management_screen.dart';
import '../../real_estate/ui/admin_real_estate_pending_screen.dart';
import '../../ai_dev_support/screens/ai_dev_support_dashboard_screen.dart';
import '../../games/ui/admin_chathab_events_screen.dart';
import '../../games/ui/admin_domino_events_screen.dart';
import '../../games/ui/admin_games_monitor_knowledge.dart';
import '../../games/ui/admin_games_monitor_screen.dart';
import '../../games/ui/admin_team_code_screen.dart';
import '../../games/ui/home_banner_screens.dart';

/// Ù„ÙˆØ­Ø© Ø§Ù„Ø£Ø¯Ù…Ù† Ø§Ù„Ø±Ø¦ÙŠØ³ÙŠØ© Ø§Ù„ØªÙŠ ØªØ¬Ù…Ø¹ KPIs ÙˆØ§Ù„Ù…ÙˆØ§ÙÙ‚Ø§Øª ÙˆØ§Ù„ØªÙ†Ù‚Ù„ Ø¥Ù„Ù‰ Ø§Ù„Ø£Ø¯ÙˆØ§Øª
/// Ø§Ù„Ø«Ø§Ù†ÙˆÙŠØ© Ù…Ù† Ù†Ù‚Ø·Ø© Ø¯Ø®ÙˆÙ„ ÙˆØ§Ø­Ø¯Ø©.
class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  static const AdminOrdersOverviewSummary _emptyOrdersSummary =
      AdminOrdersOverviewSummary(
        totalOrders: 0,
        completedOrders: 0,
        cancelledOrders: 0,
        inProgressOrders: 0,
      );

  bool _headlineLoading = true;
  bool _periodLoading = true;
  String? _headlineError;
  String? _periodError;
  String _period = 'day';
  DateTimeRange? _customRange;
  AdminOrdersOverviewSummary _allTimeOrders = _emptyOrdersSummary;
  AdminOrdersOverviewSummary _periodOrders = _emptyOrdersSummary;
  AdminFinancialKpiModel _periodFinancial = const AdminFinancialKpiModel(
    window: AdminFinancialKpiWindow(period: 'day'),
    totals: AdminFinancialKpiTotals(
      totalSales: 0,
      totalCommission: 0,
      totalServiceFees: 0,
      totalAppDeliveryFees: 0,
      totalStoreDeliveryFees: 0,
      totalAppDue: 0,
      totalStoreNetSales: 0,
      totalCollected: 0,
      netReceivables: 0,
      outstandingToCollect: 0,
      totalSalesOrders: 0,
      totalCollectionOperations: 0,
      currency: 'IQD',
    ),
  );
  Set<String> _effectiveAdminPermissions = const <String>{};
  bool _effectiveAdminWildcard = false;
  Map<String, int> _dashboardCounts = const <String, int>{};
  AdminFinancialKpiModel? _headlineFinancial;
  Map<String, dynamic> _taxiCounters = const <String, dynamic>{};
  Map<String, dynamic> _serviceCounters = const <String, dynamic>{};
  bool _servicesLoading = true;
  bool _servicesAvailable = true;

  Future<void> _loadServiceCounters() async {
    try {
      final data = await ref.read(adminApiProvider).monitoringServiceCounters();
      if (!mounted) return;
      setState(() {
        _serviceCounters = data;
        _servicesAvailable = true;
        _servicesLoading = false;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.response?.statusCode == 403) _servicesAvailable = false;
        _servicesLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _servicesLoading = false);
    }
  }

  bool _taxiLoading = true;
  bool _taxiAvailable = true;

  Future<void> _loadTaxiCounters() async {
    try {
      final data = await ref.read(adminApiProvider).monitoringTaxiCounters();
      if (!mounted) return;
      setState(() {
        _taxiCounters = data;
        _taxiAvailable = true;
        _taxiLoading = false;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        // 403: this account cannot see taxi rides; hide the section.
        if (error.response?.statusCode == 403) _taxiAvailable = false;
        _taxiLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _taxiLoading = false);
    }
  }

  /// ÙŠØ­Ù…Ù„ snapshot Ø§Ù„Ø¨Ø¯Ø§ÙŠØ© Ù…Ù† `AdminController` Ø«Ù… ÙŠØ·Ù„Ø¨ summaries Ø§Ù„Ø¥Ø¶Ø§ÙÙŠØ©
  /// Ø§Ù„Ø®Ø§ØµØ© Ø¨Ø§Ù„Ø¹Ù†Ø§ÙˆÙŠÙ† Ø§Ù„Ø¹Ù„ÙŠØ§ ÙˆØ§Ù„ÙØªØ±Ø© Ø§Ù„Ù…Ø®ØªØ§Ø±Ø©.
  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  /// bootstrap Ø§Ù„Ù…ÙˆØ­Ø¯ Ù„Ù„Ø´Ø§Ø´Ø©. ÙŠÙØµÙ„ Ø¨ÙŠÙ† state Ø§Ù„Ø£Ø¯Ù…Ù† Ø§Ù„Ø¹Ø§Ù…Ø© ÙˆØ¨ÙŠÙ† summaries
  /// Ø§Ù„Ù…Ø­Ù„ÙŠØ© Ø§Ù„Ù…Ø¹ØªÙ…Ø¯Ø© Ø¹Ù„Ù‰ ÙÙ„Ø§ØªØ± Ø§Ù„ÙØªØ±Ø©.
  Future<void> _bootstrap() async {
    await Future.wait([
      _loadMyPermissions(),
      _loadTaxiCounters(),
      _loadServiceCounters(),
      _loadDashboardCounts(),
      _loadHeadlineSummary(),
      _loadPeriodSummary(),
    ]);
  }

  Future<void> _loadDashboardCounts() async {
    try {
      final api = ref.read(adminApiProvider);
      final auth = ref.read(authControllerProvider);
      final results = await Future.wait<dynamic>([
        api.approvalInbox(limit: 1),
        if (auth.isAdmin)
          api.listPendingServiceProviders(limit: 1, offset: 0)
        else
          Future.value(const <String, dynamic>{'total': 0}),
        api.listPendingServiceOfferings(limit: 1, offset: 0),
      ]);
      final approval = _asMap(results[0]);
      final rawCounts = _asMap(approval['counts']);
      final counts = <String, int>{
        for (final entry in rawCounts.entries)
          entry.key: int.tryParse('${entry.value}') ?? 0,
        'serviceProviders':
            int.tryParse('${_asMap(results[1])['total'] ?? 0}') ?? 0,
        'serviceOfferings':
            int.tryParse('${_asMap(results[2])['total'] ?? 0}') ?? 0,
      };
      if (!mounted) return;
      setState(() => _dashboardCounts = counts);
    } catch (_) {
      // Counts are enhancements; the dashboard remains usable if one module
      // is unavailable or the current employee lacks its permission.
    }
  }

  int _dashboardCount(String key, int fallback) =>
      _dashboardCounts[key] ?? fallback;

  Future<void> _loadMyPermissions() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final raw = await ref.read(adminApiProvider).myPermissions();
        final permissions =
            List<dynamic>.from(raw['permissions'] as List? ?? const [])
                .whereType<Map>()
                .map((item) => '${item['key'] ?? ''}'.trim())
                .where((item) => item.isNotEmpty)
                .toSet();
        if (!mounted) return;
        setState(() {
          _effectiveAdminWildcard = raw['wildcard'] == true;
          _effectiveAdminPermissions = permissions;
        });
        return;
      } on DioException catch (error) {
        if (attempt < 2 && _isTransientSummaryError(error)) {
          await Future<void>.delayed(
            Duration(milliseconds: 300 * (attempt + 1)),
          );
          continue;
        }
        break;
      } catch (_) {
        break;
      }
    }
    if (!mounted) return;
    setState(() {
      _effectiveAdminWildcard = false;
      _effectiveAdminPermissions = const <String>{};
    });
  }

  bool _isTransientSummaryError(Object error) {
    if (error is! DioException) return false;
    final statusCode = error.response?.statusCode;
    // Authentication refreshes can briefly surface as 401, while 408 is
    // retryable. A 403 is a stable permission decision and retrying it only
    // delays limited-role staff dashboards on slow connections.
    if (statusCode == 401 || statusCode == 408) {
      return true;
    }
    final data = error.response?.data;
    if (data is Map) {
      final message = '${data['message'] ?? data['error'] ?? ''}'
          .trim()
          .toUpperCase();
      return message.contains('INVALID_TOKEN') ||
          message.contains('TOKEN_EXPIRED') ||
          message.contains('UNAUTHORIZED');
    }
    return false;
  }

  Future<Map<String, dynamic>?> _loadOrdersOverviewSnapshot({
    required String status,
    required String period,
    String? from,
    String? to,
  }) async {
    final api = ref.read(adminApiProvider);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await api.ordersSummary(
          status: status,
          period: period,
          from: from,
          to: to,
        );
      } on DioException catch (error) {
        if (attempt == 0 && _isTransientSummaryError(error)) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          continue;
        }
        return null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _loadFinancialSnapshot({
    required String period,
    String? from,
    String? to,
  }) async {
    final api = ref.read(adminApiProvider);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await api.adminFinancialKpis(period: period, from: from, to: to);
      } on DioException catch (error) {
        if (attempt == 0 && _isTransientSummaryError(error)) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          continue;
        }
        return null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _loadMyPermissions(),
      _loadTaxiCounters(),
      _loadServiceCounters(),
      _loadDashboardCounts(),
      _loadHeadlineSummary(),
      _loadPeriodSummary(),
    ]);
  }

  /// ÙŠØ­Ù…Ù„ Ù…Ø¤Ø´Ø±Ø§Øª all-time Ø§Ù„Ø³Ø±ÙŠØ¹Ø© Ø§Ù„ØªÙŠ ØªØ¸Ù‡Ø± ÙÙŠ Ø£Ø¹Ù„Ù‰ Ø§Ù„Ø´Ø§Ø´Ø©.
  Future<void> _loadHeadlineSummary() async {
    if (!mounted) return;
    setState(() {
      _headlineLoading = true;
      _headlineError = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _loadOrdersOverviewSnapshot(status: 'all', period: 'all'),
        _loadFinancialSnapshot(period: 'all'),
      ]);
      final raw = results[0] as Map<String, dynamic>?;
      final financialRaw = results[1] as Map<String, dynamic>?;
      final summary = raw == null
          ? _emptyOrdersSummary
          : AdminOrdersOverviewSummary.fromJson(_asMap(raw['summary']));
      final financial = financialRaw == null
          ? _headlineFinancial
          : AdminFinancialKpiModel.fromJson(financialRaw);
      if (!mounted) return;
      setState(() {
        _allTimeOrders = summary;
        _headlineFinancial = financial;
        _headlineLoading = false;
        _headlineError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _headlineLoading = false;
        _allTimeOrders = _emptyOrdersSummary;
        _headlineError = null;
      });
    }
  }

  /// ÙŠØ­Ù…Ù„ Ù…Ø¤Ø´Ø±Ø§Øª Ø§Ù„ÙØªØ±Ø© Ø§Ù„Ø­Ø§Ù„ÙŠØ© Ø¨Ù…Ø§ ÙÙŠÙ‡Ø§ Ø§Ù„Ø£ÙˆØ§Ù…Ø± ÙˆØ§Ù„Ù…Ø§Ù„ÙŠØ§Øª.
  ///
  /// Maintenance notes:
  /// - Ø¹Ù†Ø¯ Ø§Ø®ØªÙ„Ø§Ù Ø£Ø±Ù‚Ø§Ù… period cards Ø¹Ù† Ø§Ù„ØªÙ‚Ø§Ø±ÙŠØ±ØŒ Ø§Ø¨Ø¯Ø£ Ù…Ù† Ù‡Ø°Ù‡ Ø§Ù„Ø¯Ø§Ù„Ø© Ø«Ù…
  ///   Ø±Ø§Ø¬Ø¹ endpointÙŠ `ordersOverview` Ùˆ`adminFinancialKpis`.
  Future<void> _loadPeriodSummary() async {
    if (!mounted) return;
    setState(() {
      _periodLoading = true;
      _periodError = null;
    });
    try {
      final from = _customRange?.start.toIso8601String();
      final to = _customRange?.end.toIso8601String();
      final results = await Future.wait<dynamic>([
        _loadOrdersOverviewSnapshot(
          status: 'all',
          period: _period,
          from: from,
          to: to,
        ),
        _loadFinancialSnapshot(period: _period, from: from, to: to),
      ]);
      final orderSummary = results[0] == null
          ? _periodOrders
          : AdminOrdersOverviewSummary.fromJson(
              _asMap(_asMap(results[0])['summary']),
            );
      final financial = results[1] == null
          ? _periodFinancial
          : AdminFinancialKpiModel.fromJson(_asMap(results[1]));
      if (!mounted) return;
      setState(() {
        _periodOrders = orderSummary;
        _periodFinancial = financial;
        _periodLoading = false;
        _periodError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _periodLoading = false;
        _periodError = null;
      });
    }
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map(
        (key, value) => MapEntry<String, dynamic>(key.toString(), value),
      );
    }
    return const <String, dynamic>{};
  }

  AdminFinancialKpiModel _allTimeFinancial(AdminState state) {
    if (_headlineFinancial != null) return _headlineFinancial!;
    final raw = _asMap(state.adminFinancialKpisV3);
    if (raw.isNotEmpty) {
      return AdminFinancialKpiModel.fromJson(raw);
    }
    return const AdminFinancialKpiModel(
      window: AdminFinancialKpiWindow(period: 'all'),
      totals: AdminFinancialKpiTotals(
        totalSales: 0,
        totalCommission: 0,
        totalServiceFees: 0,
        totalAppDeliveryFees: 0,
        totalStoreDeliveryFees: 0,
        totalAppDue: 0,
        totalStoreNetSales: 0,
        totalCollected: 0,
        netReceivables: 0,
        outstandingToCollect: 0,
        totalSalesOrders: 0,
        totalCollectionOperations: 0,
        currency: 'IQD',
      ),
    );
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _customRange,
    );
    if (range == null) return;
    setState(() {
      _period = 'custom';
      _customRange = range;
    });
    await _loadPeriodSummary();
  }

  Future<void> _setPeriod(String value) async {
    setState(() {
      _period = value;
      if (value != 'custom') {
        _customRange = null;
      }
    });
    await _loadPeriodSummary();
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _openOrders(String status, {String? title}) async {
    await _openPage(
      AdminOrdersOverviewScreen(initialStatus: status, initialTitle: title),
    );
  }

  String _count(int value) {
    final digits = value.abs().toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      out.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) {
        out.write(',');
      }
    }
    return value < 0 ? '-${out.toString()}' : out.toString();
  }

  String _periodLabel() {
    final l10n = context.l10n;
    switch (_period) {
      case 'day':
        return l10n.adminDashboardToday;
      case 'week':
        return l10n.adminDashboardThisWeek;
      case 'month':
        return l10n.adminDashboardThisMonth;
      case 'year':
        return l10n.adminDashboardThisYear;
      case 'custom':
        if (_customRange == null) {
          return l10n.adminDashboardCustomRange;
        }
        return '${_customRange!.start.year}/${_customRange!.start.month}/${_customRange!.start.day} - ${_customRange!.end.year}/${_customRange!.end.month}/${_customRange!.end.day}';
      default:
        return l10n.adminDashboardCurrentWindow;
    }
  }

  @override
  /// ÙŠØ¨Ù†ÙŠ shell Ù„ÙˆØ­Ø© Ø§Ù„Ø£Ø¯Ù…Ù† ÙˆÙŠØµÙ„ drawer/cards/actions Ø¨Ø­Ø§Ù„Ø© Ø§Ù„Ø£Ø¯Ù…Ù† Ø§Ù„Ø­Ø§Ù„ÙŠØ©.
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(adminControllerProvider);
    final auth = ref.watch(authControllerProvider);
    bool canPermission(String permission) {
      return auth.isSuperAdmin ||
          _effectiveAdminWildcard ||
          _effectiveAdminPermissions.contains(permission);
    }

    bool canAny(List<String> permissions) => permissions.any(canPermission);

    final canManagePermissions = canPermission('employees.permissions.manage');
    final useDesktop = DesktopDashboardFrame.shouldUse(context);
    final allTimeFinancial = _allTimeFinancial(state);
    final isArabic = Localizations.localeOf(context).languageCode
        .toLowerCase()
        .startsWith('ar');
    String navText({required String ar, required String en}) =>
        isArabic ? ar : en;
    // Navigation groups, most used first. Rarely used tools start folded.
    final groupDaily = navText(ar: 'التشغيل اليومي', en: 'Daily operations');
    final groupApprovalsNav = navText(ar: 'الموافقات', en: 'Approvals');
    final groupCatalog = navText(
      ar: 'المتاجر والخدمات والعملاء',
      en: 'Stores, services & customers',
    );
    final groupMoney = navText(
      ar: 'المالية والتقارير',
      en: 'Finance & reports',
    );
    final groupTeam = navText(ar: 'الفريق', en: 'Team');
    final groupGrowth = navText(
      ar: 'التسويق والألعاب',
      en: 'Marketing & games',
    );
    final groupSystemNav = navText(
      ar: 'النظام والأمان',
      en: 'System & security',
    );
    final groupMine = navText(ar: 'حسابي', en: 'My account');

    ref.listen<AdminState>(adminControllerProvider, (previous, next) {
      if (!mounted) return;
      if (next.error != null && next.error != previous?.error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(next.error!)));
      }
      if (next.success != null && next.success != previous?.success) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(next.success!)));
      }
    });

    final drawer = AppUserDrawer(
      embedded: useDesktop,
      title: l10n.adminDashboardControlPanelTitle,
      subtitle: auth.user?.fullName,
      showCommunitySection: false,
      enableItemSearch: true,
      enableGroupCollapse: true,
      groupOrder: [
        groupDaily,
        groupApprovalsNav,
        groupCatalog,
        groupMoney,
        groupTeam,
        groupGrowth,
        groupSystemNav,
        groupMine,
      ],
      initiallyCollapsedGroups: {
        groupCatalog,
        groupTeam,
        groupGrowth,
        groupSystemNav,
        groupMine,
      },
      searchHintText: navText(
        ar: 'ابحث في لوحة الإدارة',
        en: 'Search admin navigation',
      ),
      items: [
        if (auth.isAdmin)
          AppUserDrawerItem(
            icon: Icons.campaign_rounded,
            label: navText(ar: 'إرسال الإشعارات', en: 'Send notifications'),
            subtitle: navText(
              ar: 'إرسال فوري أو مجدول وفتح صفحة محددة للمستخدم',
              en: 'Send now or schedule with an exact in-app destination',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminMarketingNotificationsScreen()),
          ),
        // أمان الحساب متاح لكل موظف/أدمن لتغيير رمزه الشخصي (PIN) دون صلاحية خاصة.
        AppUserDrawerItem(
          icon: Icons.lock_reset_rounded,
          label: navText(ar: 'أمان الحساب', en: 'Account security'),
          subtitle: navText(
            ar: 'تغيير رمز الدخول (PIN) ورقم الهاتف',
            en: 'Change your login PIN and phone',
          ),
          group: groupMine,
          onTap: (_) => _openPage(const SettingsAccountScreen()),
        ),
        if (auth.isStaff)
          AppUserDrawerItem(
            icon: Icons.badge_rounded,
            label: navText(ar: 'بوابتي', en: 'My portal'),
            subtitle: navText(
              ar: 'راتبك وحضورك والمكتسب حتى الآن',
              en: 'Your salary, attendance and earnings',
            ),
            group: groupMine,
            onTap: (_) => _openPage(const EmployeeSelfPortalScreen()),
          ),
        if (canPermission('dashboard.command_center.view'))
          AppUserDrawerItem(
            icon: Icons.dashboard_customize_rounded,
            label: navText(ar: 'لوحة المتابعة', en: 'Command center'),
            subtitle: navText(
              ar: 'متابعة تشغيلية موحدة حسب صلاحياتك',
              en: 'Unified operational monitoring by your permissions',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(const CommandCenterScreen()),
          ),
        if (auth.isSuperAdmin)
          AppUserDrawerItem(
            icon: Icons.psychology_alt_rounded,
            label: navText(
              ar: 'مراجعة محادثات الذكاء الاصطناعي',
              en: 'AI chat review',
            ),
            subtitle: navText(
              ar: 'مشاهدة جلسات المساعد الذكي وتحسين ردوده',
              en: 'Review assistant sessions and improve answers',
            ),
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminAiChatReviewScreen()),
          ),
        if (canPermission('taxi.rides.read'))
          AppUserDrawerItem(
            icon: Icons.local_taxi_rounded,
            label: navText(ar: 'متابعة الرحلات', en: 'Rides monitoring'),
            subtitle: navText(
              ar: 'شاشة خاصة لمتابعة رحلات التكسي وحالاتها المباشرة',
              en: 'Dedicated live taxi rides monitoring screen',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(const MonitoringTaxiRidesScreen()),
          ),
        if (canPermission('services.read'))
          AppUserDrawerItem(
            icon: Icons.event_available_rounded,
            label: navText(ar: 'حجوزات الخدمات', en: 'Service bookings'),
            subtitle: navText(
              ar: 'من طلب خدمة وحالة كل حجز حتى يكتمل',
              en: 'Who booked a service and each booking status',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(
              const MonitoringOperationsListScreen(
                mode: MonitoringOperationsMode.services,
              ),
            ),
          ),
        if (canPermission('orders.modify'))
          AppUserDrawerItem(
            icon: Icons.storefront_rounded,
            label: navText(
              ar: 'إدارة المتاجر والموافقة على الطلبات',
              en: 'Store management and order approvals',
            ),
            subtitle: navText(
              ar: 'قبول الطلبات وتوفر المواد وتعيين الدلفري ومتابعة التنفيذ',
              en: 'Approve orders, manage item availability, assign couriers, and follow fulfilment',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(
              const AdminOrdersOverviewScreen(
                initialStatus: 'in_progress',
                initialTitle: 'إدارة المتاجر والموافقة على الطلبات',
              ),
            ),
          ),
        if (auth.isSuperAdmin && AppFeatureFlags.budgetRecipes) ...[
          AppUserDrawerItem(
            icon: Icons.account_balance_wallet_outlined,
            label: navText(ar: 'ميزانيات العملاء', en: 'Customer budgets'),
            group: groupMoney,
            onTap: (_) => _openPage(const AdminCustomerBudgetsScreen()),
          ),
          AppUserDrawerItem(
            icon: Icons.restaurant_menu,
            label: navText(ar: 'وصفات اليوم', en: 'Recipes'),
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminRecipesScreen()),
          ),
        ],
        if (canPermission('orders.live_carts.read'))
          AppUserDrawerItem(
            icon: Icons.shopping_cart_checkout_rounded,
            label: navText(ar: 'السلات المباشرة', en: 'Live carts'),
            subtitle: navText(
              ar: 'ما يضيفه الزبائن إلى السلة الآن قبل إرسال الطلب',
              en: 'What customers are adding right now, before ordering',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(const AdminLiveCartsScreen()),
          ),
        if (canPermission('orders.read'))
          AppUserDrawerItem(
            icon: Icons.receipt_long_rounded,
            label: navText(ar: 'متابعة الطلبات', en: 'Orders monitoring'),
            subtitle: navText(
              ar: 'شاشة تشغيلية خاصة للطلبات وحالاتها ومشاكلها',
              en: 'Dedicated operational order status screen',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(
              MonitoringOperationsListScreen(
                mode: MonitoringOperationsMode.orders,
                canManageParcels: canPermission('orders.modify'),
              ),
            ),
          ),
        if (canPermission('orders.read'))
          AppUserDrawerItem(
            icon: Icons.local_shipping_rounded,
            label: navText(
              ar: 'متابعة طلبات توصيل الزبائن',
              en: 'Customer parcel delivery',
            ),
            subtitle: navText(
              ar: 'متابعة أغراض الزبائن من الاستلام حتى التسليم',
              en: 'Track customer parcels from pickup to delivery',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(
              AdminParcelsScreen(canManage: canPermission('orders.modify')),
            ),
          ),
        if (canPermission('delivery.couriers.read'))
          AppUserDrawerItem(
            icon: Icons.delivery_dining_rounded,
            label: navText(ar: 'متابعة الدلفري', en: 'Delivery monitoring'),
            subtitle: navText(
              ar: 'شاشة خاصة للدلفري: الاتصال، الانشغال، والطلبات الجارية',
              en: 'Dedicated courier availability and active delivery screen',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(
              const MonitoringOperationsListScreen(
                mode: MonitoringOperationsMode.delivery,
              ),
            ),
          ),
        if (canPermission('employees.read') ||
            canPermission('employees.create'))
          AppUserDrawerItem(
            icon: Icons.badge_rounded,
            label: navText(ar: 'إدارة الموظفين', en: 'Employees'),
            subtitle: navText(
              ar: 'الموظفون والأقسام والرواتب والصلاحيات',
              en: 'Staff, departments, salaries and permissions',
            ),
            group: groupTeam,
            onTap: (_) => _openPage(const AdminEmployeesScreen()),
          ),
        if (canPermission('attendance.read'))
          AppUserDrawerItem(
            icon: Icons.fact_check_rounded,
            label: navText(ar: 'جدول الحضور', en: 'Attendance'),
            subtitle: navText(
              ar: 'حضور وانصراف موظفي مسلكي',
              en: 'Maslaki employee check-ins and check-outs',
            ),
            group: groupTeam,
            onTap: (_) => _openPage(const AdminAttendanceScreen()),
          ),
        if (canPermission('coupons.agents.manage'))
          AppUserDrawerItem(
            icon: Icons.badge_outlined,
            label: navText(ar: 'كوبونات الموظفين', en: 'Employee coupons'),
            subtitle: navText(
              ar: 'مراقبة كوبونات الإحالة حسب الموظفين وتعديل الخصم',
              en: 'Track referral coupons per employee and edit discounts',
            ),
            group: groupTeam,
            onTap: (_) => _openPage(const AdminReferralCouponsScreen()),
          ),
        if (canPermission('coupons.agents.manage'))
          AppUserDrawerItem(
            icon: Icons.campaign_rounded,
            label: navText(ar: 'المؤثرون والمشاهير', en: 'Influencers'),
            subtitle: navText(
              ar: 'إنشاء الأكواد ومراجعة الإحالات المؤهلة والاستحقاقات',
              en: 'Create codes and review qualified referrals and payouts',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminInfluencerReferralsScreen()),
          ),
        if (canAny(const [
          'payroll.prepare',
          'payroll.review',
          'payroll.approve',
          'payroll.release',
          'payroll.mark_paid',
        ]))
          AppUserDrawerItem(
            icon: Icons.payments_rounded,
            label: navText(ar: 'الرواتب', en: 'Payroll'),
            subtitle: navText(
              ar: 'دورات الرواتب: احتساب ومراجعة واعتماد وتسديد',
              en: 'Payroll runs: calculate, review, approve, pay',
            ),
            group: groupTeam,
            onTap: (_) => _openPage(const AdminPayrollScreen()),
          ),
        if (auth.isSuperAdmin)
          AppUserDrawerItem(
            icon: Icons.space_dashboard_rounded,
            label: l10n.adminDashboardHome,
            subtitle: l10n.adminDashboardHomeDescription,
            group: groupDaily,
            onTap: (_) async {},
          ),
        if (auth.isSuperAdmin)
          AppUserDrawerItem(
            icon: Icons.emergency_rounded,
            label: 'طلبات الطوارئ',
            subtitle: 'الموقع الحي والمحادثة والاستجابة لنداءات SOS',
            group: groupDaily,
            onTap: (_) => _openPage(const AdminEmergencyRequestsScreen()),
          ),
        AppUserDrawerItem(
          icon: Icons.refresh_rounded,
          label: l10n.adminDashboardRefreshData,
          subtitle: l10n.adminDashboardRefreshDataDescription,
          group: groupDaily,
          onTap: (_) => _refreshAll(),
        ),
        if (canPermission('orders.read'))
          AppUserDrawerItem(
            icon: Icons.receipt_long_rounded,
            label: l10n.adminOrdersOverviewTitleAllOrders,
            subtitle: l10n.adminDashboardAllOrdersHint,
            group: groupDaily,
            onTap: (_) => _openPage(const AdminOrdersOverviewScreen()),
          ),
        if (canAny(const [
          'merchants.approve',
          'taxi.captains.approve',
          'services.read',
        ]))
          AppUserDrawerItem(
            icon: Icons.verified_user_outlined,
            label: l10n.adminDashboardApprovalsHub,
            subtitle: l10n.adminDashboardApprovalsHubDescription,
            badgeCount:
                _dashboardCount('merchants', state.pendingMerchants.length) +
                _dashboardCount(
                  'deliveryAccounts',
                  state.pendingDeliveryAccounts.length,
                ) +
                _dashboardCount(
                  'taxiCaptainAccounts',
                  state.pendingTaxiCaptainAccounts.length,
                ) +
                _dashboardCount(
                  'taxiProfileEdits',
                  state.pendingTaxiProfileEditRequests.length,
                ) +
                _dashboardCount(
                  'taxiCashPayments',
                  state.pendingTaxiCashPayments.length,
                ) +
                _dashboardCount(
                  'serviceProviders',
                  state.pendingServiceProviderApplications.length,
                ) +
                _dashboardCount(
                  'serviceOfferings',
                  state.pendingServiceOfferings.length,
                ),
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminApprovalsHubScreen()),
          ),
        if (canPermission('merchants.approve'))
          AppUserDrawerItem(
            icon: Icons.storefront_outlined,
            label: l10n.adminDashboardMerchantApprovals,
            subtitle: l10n.adminDashboardMerchantApprovalsDescription,
            badgeCount: _dashboardCount(
              'merchants',
              state.pendingMerchants.length,
            ),
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminMerchantApprovalsScreen()),
          ),
        if (canPermission('residence.requests.manage'))
          AppUserDrawerItem(
            icon: Icons.home_work_outlined,
            label: l10n.adminDashboardResidenceChangeRequests,
            subtitle: l10n.adminDashboardResidenceChangeRequestsDescription,
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminResidenceChangeRequestsScreen()),
          ),
        if (canPermission('services.read'))
          AppUserDrawerItem(
            icon: Icons.home_repair_service_outlined,
            label: 'إدارة الخدمات',
            subtitle: 'مراجعة مقدمي الخدمة والخدمات والتقارير والإعدادات',
            badgeCount: _dashboardCount(
              'serviceOfferings',
              state.pendingServiceOfferings.length,
            ),
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminServicesHubScreen()),
          ),
        if (canPermission('services.read'))
          AppUserDrawerItem(
            icon: Icons.home_repair_service_outlined,
            label: 'اشتراكات أصحاب الخدمة',
            subtitle: 'تسعير الاشتراك وتأكيد الاستلام النقدي',
            badgeCount: _dashboardCount(
              'serviceProviders',
              state.pendingServiceProviderApplications.length,
            ),
            group: groupCatalog,
            onTap: (_) =>
                _openPage(const AdminServiceProviderApplicationsScreen()),
          ),
        if (canPermission('taxi.captains.approve'))
          AppUserDrawerItem(
            icon: Icons.local_taxi_outlined,
            label: l10n.adminDashboardTaxiCaptainRequests,
            subtitle: l10n.adminDashboardTaxiCaptainRequestsDescription,
            badgeCount:
                _dashboardCount(
                  'taxiCaptainAccounts',
                  state.pendingTaxiCaptainAccounts.length,
                ) +
                _dashboardCount(
                  'taxiProfileEdits',
                  state.pendingTaxiProfileEditRequests.length,
                ),
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminTaxiCaptainRequestsScreen()),
          ),
        if (canAny(const ['taxi.rides.read', 'taxi.captains.approve']))
          AppUserDrawerItem(
            icon: Icons.payments_outlined,
            label: l10n.adminDashboardCaptainSubscriptionPayments,
            subtitle: l10n.adminDashboardCaptainSubscriptionPaymentsDescription,
            badgeCount: _dashboardCount(
              'taxiCashPayments',
              state.pendingTaxiCashPayments.length,
            ),
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminTaxiCashPaymentsScreen()),
          ),
        if (canPermission('taxi.rides.read'))
          AppUserDrawerItem(
            icon: Icons.local_taxi_outlined,
            label: l10n.adminTaxiGovernanceTitle,
            subtitle: l10n.adminTaxiGovernanceSubtitle,
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminTaxiGovernanceScreen()),
          ),
        if (canPermission('paid_upgrades.manage'))
          AppUserDrawerItem(
            icon: Icons.workspace_premium_outlined,
            label: l10n.adminDashboardPaidUpgradeRequests,
            subtitle: l10n.adminDashboardPaidUpgradeRequestsDescription,
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminPaidUpgradeRequestsScreen()),
          ),
        if (canPermission('paid_upgrades.manage'))
          AppUserDrawerItem(
            icon: Icons.storefront_rounded,
            label: 'سوق بسماية المفتوح',
            subtitle: 'مراجعة طلبات ترقية الإعلانات',
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminOpenMarketScreen()),
          ),
        if (canAny(const ['real_estate.moderate', 'real_estate.read']))
          AppUserDrawerItem(
            icon: Icons.apartment_outlined,
            label: l10n.adminDashboardRealEstateModeration,
            subtitle: l10n.adminDashboardRealEstateModerationDescription,
            group: groupApprovalsNav,
            onTap: (_) => _openPage(const AdminRealEstatePendingScreen()),
          ),
        if (canPermission('companies.manage'))
          AppUserDrawerItem(
            icon: Icons.business_outlined,
            label: l10n.adminCompaniesScreenTitle,
            subtitle: navText(
              ar: 'Companies, branches, and link requests',
              en: 'Companies, branches, and link requests',
            ),
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminCompaniesScreen()),
          ),
        if (canPermission('merchants.approve'))
          AppUserDrawerItem(
            icon: Icons.manage_accounts_outlined,
            label: l10n.adminDashboardMerchantStatusManagement,
            subtitle: l10n.adminDashboardMerchantStatusManagementDescription,
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminMerchantStateManagementScreen()),
          ),
        if (canAny(const ['community.users.read', 'accounts.suspend']))
          AppUserDrawerItem(
            icon: Icons.people_alt_outlined,
            label: l10n.adminDashboardCustomerProfiles,
            subtitle: l10n.adminDashboardCustomerProfilesDescription,
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminCustomerProfilesScreen()),
          ),
        if (canPermission('sections.availability.manage'))
          AppUserDrawerItem(
            icon: Icons.toggle_off_outlined,
            label: 'إغلاق التطبيق وإدارة الأقسام',
            subtitle: 'الصيانة العامة وجدولة التسوق والتكسي ورسائل الإتاحة',
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminSectionAvailabilityScreen()),
          ),
        if (auth.isSuperAdmin || auth.isAdmin)
          AppUserDrawerItem(
            icon: Icons.smart_toy_rounded,
            label: navText(ar: 'لوحة ميمو', en: 'Mimo dashboard'),
            subtitle: navText(
              ar: 'استخدام ميمو وكلفته وجودته وشنو تعلم وتذاكره',
              en: "Mimo's usage, cost, quality, learning and tickets",
            ),
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminMimoDashboardScreen()),
          ),
        if (canPermission('support.tickets.read'))
          AppUserDrawerItem(
            icon: Icons.support_agent_rounded,
            label: navText(ar: 'طلبات الدعم', en: 'Support requests'),
            subtitle: navText(
              ar: 'متابعة الشكاوى وتعديل الطلبات المرتبطة',
              en: 'Handle complaints and linked order amendments',
            ),
            group: groupDaily,
            onTap: (_) => _openPage(const AdminSupportTicketsScreen()),
          ),
        AppUserDrawerItem(
          icon: Icons.menu_book_rounded,
          label: navText(ar: 'دليل الاستخدام', en: 'Usage guide'),
          subtitle: navText(
            ar: 'دليل الإدارة حسب صلاحياتك',
            en: 'Admin guide filtered by your permissions',
          ),
          group: groupMine,
          onTap: (_) => _openPage(const AppGuideScreen(appScope: 'admin')),
        ),
        if (canPermission('settings.support_phone.update'))
          AppUserDrawerItem(
            icon: Icons.support_agent_rounded,
            label: navText(
              ar: 'رقم الدعم المركزي',
              en: 'Central support number',
            ),
            subtitle: navText(
              ar: 'رقم دعم واحد يصل كل التطبيقات دون تحديث',
              en: 'One support number reaching all apps without an update',
            ),
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminSupportSettingsScreen()),
          ),
        if (canPermission('audit.read'))
          AppUserDrawerItem(
            icon: Icons.rule_folder_outlined,
            label: l10n.adminDashboardAuditLog,
            subtitle: l10n.adminDashboardAuditLogDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminAuditLogScreen()),
          ),
        if (auth.isSuperAdmin)
          AppUserDrawerItem(
            icon: Icons.manage_history_rounded,
            label: 'نشاط الموظفين',
            subtitle: 'كل إجراءات موظفي المتابعة ونشاطهم التشغيلي',
            group: groupTeam,
            onTap: (_) => _openPage(const AdminEmployeeActivityScreen()),
          ),
        if (canAny(const ['system.notifications.view', 'ops.alerts.read']))
          AppUserDrawerItem(
            icon: Icons.notifications_active_outlined,
            label: l10n.adminOpsNotificationCenterTitle,
            subtitle: l10n.adminOpsNotificationCenterDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminNotificationCenterScreen()),
          ),
        if (canPermission('settings.guides.manage'))
          AppUserDrawerItem(
            icon: Icons.settings_input_antenna_outlined,
            label: l10n.adminOpsNotificationsOperationsTitle,
            subtitle: l10n.adminOpsNotificationsOperationsDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminNotificationsOperationsScreen()),
          ),
        if (canPermission('system.device_reliability.view'))
          AppUserDrawerItem(
            icon: Icons.devices_other_outlined,
            label: l10n.adminOpsDeviceReliabilityTitle,
            subtitle: l10n.adminOpsDeviceReliabilityDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminDeviceReliabilityScreen()),
          ),
        if (canPermission('system.crash_center.view'))
          AppUserDrawerItem(
            icon: Icons.bug_report_outlined,
            label: l10n.adminOpsCrashCenterTitle,
            subtitle: l10n.adminOpsCrashCenterDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminCrashErrorCenterScreen()),
          ),
        if (canPermission('audit.read'))
          AppUserDrawerItem(
            icon: Icons.shield_outlined,
            label: l10n.adminOpsAuditSecurityTitle,
            subtitle: l10n.adminOpsAuditSecurityDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminAuditSecurityCenterScreen()),
          ),
        if (canPermission('system.feature_flags.manage'))
          AppUserDrawerItem(
            icon: Icons.toggle_on_outlined,
            label: l10n.adminOpsFeatureFlagsTitle,
            subtitle: l10n.adminOpsFeatureFlagsDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminFeatureFlagsCenterScreen()),
          ),
        if (canManagePermissions)
          AppUserDrawerItem(
            icon: Icons.fact_check_outlined,
            label: l10n.adminOpsPermissionsMatrixTitle,
            subtitle: l10n.adminOpsPermissionsMatrixDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminPermissionsMatrixScreen()),
          ),
        if (canManagePermissions)
          AppUserDrawerItem(
            icon: Icons.admin_panel_settings_outlined,
            label: navText(
              ar: 'إدارة الأدوار والصلاحيات',
              en: 'Roles & permissions',
            ),
            subtitle: navText(
              ar: 'أدوار مخصصة، صلاحيات فردية، وسجل تغييرات الصلاحيات',
              en: 'Custom roles, individual permissions, and change log',
            ),
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminRbacManagementScreen()),
          ),
        if (auth.isSuperAdmin)
          AppUserDrawerItem(
            icon: Icons.memory_rounded,
            label: navText(ar: 'دعم الذكاء التشغيلي', en: 'AI DEV SUPPORT'),
            subtitle: navText(
              ar: 'الحوادث وطلبات الإصلاح والمراقبة',
              en: 'Incidents, approvals, code-fix requests, and observability',
            ),
            group: groupSystemNav,
            onTap: (_) => _openPage(const AiDevSupportDashboardScreen()),
          ),
        if (canPermission('reports.export'))
          AppUserDrawerItem(
            icon: Icons.account_balance_wallet_outlined,
            label: l10n.adminDashboardMerchantReceivables,
            subtitle: l10n.adminDashboardMerchantReceivablesDescription,
            badgeCount: _dashboardCount(
              'settlements',
              state.pendingSettlements.length,
            ),
            group: groupMoney,
            onTap: (_) => _openPage(const AdminReceivablesScreen()),
          ),
        if (canPermission('reports.export'))
          AppUserDrawerItem(
            icon: Icons.insert_chart_outlined_rounded,
            label: l10n.adminDashboardFinancialReports,
            subtitle: l10n.adminDashboardFinancialReportsDescription,
            group: groupMoney,
            onTap: (_) => _openPage(const AdminFinancialReportsHubScreen()),
          ),
        if (canPermission('reports.export'))
          AppUserDrawerItem(
            icon: Icons.delivery_dining_outlined,
            label: navText(ar: 'تسويات الدلفري', en: 'Courier reconciliation'),
            subtitle: navText(
              ar: 'فروقات الشراء والتحصيل ورسوم الخدمة والمرفقات',
              en: 'Purchase, collection, service fee, and receipt audit',
            ),
            group: groupMoney,
            onTap: (_) => _openPage(const AdminCourierReconciliationScreen()),
          ),
        if (canPermission('customer_reliability.manage'))
          AppUserDrawerItem(
            icon: Icons.verified_user_outlined,
            label: navText(
              ar: 'Customer reliability policy',
              en: 'Customer reliability policy',
            ),
            subtitle: navText(
              ar: 'Tune reliability risk scoring and warning thresholds',
              en: 'Tune reliability risk scoring and warning thresholds',
            ),
            group: groupSystemNav,
            onTap: (_) =>
                _openPage(const AdminCustomerReliabilityPolicyScreen()),
          ),
        if (canPermission('competitions.manage'))
          AppUserDrawerItem(
            icon: Icons.emoji_events_outlined,
            label: l10n.adminDashboardCourierCompetitions,
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminCompetitionsScreen()),
          ),
        if (canPermission('competitions.manage'))
          AppUserDrawerItem(
            icon: Icons.vpn_key_rounded,
            label: navText(ar: 'إدارة ألعاب مسلكي', en: 'Maslaki Games'),
            subtitle: navText(
              ar: 'تشغيل حملة شفرة الفريق ومتابعة الجلسات والمكافآت التجريبية',
              en: 'Control Team Code and monitor test sessions and rewards',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminTeamCodeScreen()),
          ),
        if (canPermission('competitions.manage'))
          AppUserDrawerItem(
            icon: Icons.view_carousel_rounded,
            label: navText(
              ar: 'لوحة الألعاب في الرئيسية',
              en: 'Home games banner',
            ),
            subtitle: navText(
              ar: 'العنوان والتاريخ واللون واللعبة اللي تفتحها اللوحة',
              en: 'Title, date, colour and the game it opens',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminHomeBannerScreen()),
          ),
        if (canPermission('competitions.manage'))
          AppUserDrawerItem(
            icon: Icons.emoji_events_rounded,
            label: navText(ar: 'بطولات الدومينو', en: 'Domino tournaments'),
            subtitle: navText(
              ar: 'جدولة بطولة، إعلان للجميع، متابعة الشجرة',
              en: 'Schedule, announce and follow tournaments',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminDominoEventsScreen()),
          ),
        if (canPermission('competitions.manage'))
          AppUserDrawerItem(
            icon: Icons.style_rounded,
            label: navText(
              ar: 'بطولات چاي وچذب',
              en: 'Chai & Chathab tournaments',
            ),
            subtitle: navText(
              ar: 'جدولة بطولة چاي وچذب، إعلان للجميع، متابعة الطاولات',
              en: 'Schedule, announce and follow Chai & Chathab tournaments',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminChathabEventsScreen()),
          ),
        if (canPermission('games.monitor'))
          AppUserDrawerItem(
            icon: Icons.live_tv_rounded,
            label: navText(ar: 'مراقبة الألعاب', en: 'Games monitor'),
            subtitle: navText(
              ar: 'البطولات والطاولات المباشرة، الدردشة والبلاغات والاستماع',
              en: 'Live tables, chat, reports and listen-only voice',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminGamesMonitorScreen()),
          ),
        if (canPermission('competitions.manage'))
          AppUserDrawerItem(
            icon: Icons.emoji_events_rounded,
            label: navText(ar: 'منظّمو البطولات', en: 'Tournament hosts'),
            subtitle: navText(
              ar: 'من يگدر يسوي بطولات ويدعو الناس، وكل البطولات المنظّمة',
              en: 'Who may host tournaments, and every hosted tournament',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminTournamentHostsScreen()),
          ),
        if (canPermission('community.posts.read'))
          AppUserDrawerItem(
            icon: Icons.report_gmailerrorred_outlined,
            label: l10n.adminDashboardReports,
            subtitle: l10n.adminDashboardReportsDescription,
            group: groupMoney,
            onTap: (_) => _openPage(const AdminSocialReportsScreen()),
          ),
        if (canAny(const [
          'community.users.read',
          'accounts.suspend',
          'accounts.restrict',
        ]))
          AppUserDrawerItem(
            icon: Icons.manage_accounts_outlined,
            label: navText(
              ar: 'Social users moderation',
              en: 'Social users moderation',
            ),
            subtitle: navText(
              ar: 'Search, restrict, and disable user accounts',
              en: 'Search, restrict, and disable user accounts',
            ),
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminSocialUsersScreen()),
          ),
        if (canPermission('accounts.restrict'))
          AppUserDrawerItem(
            icon: Icons.gpp_bad_outlined,
            label: l10n.adminDashboardSocialRestrictions,
            subtitle: l10n.adminDashboardSocialRestrictionsDescription,
            group: groupCatalog,
            onTap: (_) => _openPage(const AdminSocialRestrictionsScreen()),
          ),
        if (canPermission('ads.manage'))
          AppUserDrawerItem(
            icon: Icons.campaign_outlined,
            label: navText(ar: 'Ad board', en: 'Ad board'),
            subtitle: navText(
              ar: 'Manage in-app ad campaigns and placements',
              en: 'Manage in-app ad campaigns and placements',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(const AdminAdBoardScreen()),
          ),
        if (canPermission('coupons.manage'))
          AppUserDrawerItem(
            icon: Icons.confirmation_number_outlined,
            label: navText(ar: 'Coupons', en: 'Coupons'),
            subtitle: navText(
              ar: 'Create and manage platform coupons',
              en: 'Create and manage platform coupons',
            ),
            group: groupGrowth,
            onTap: (_) => _openPage(
              const CouponManagementScreen(mode: CouponManagerMode.superAdmin),
            ),
          ),
        if (canPermission('system.maintenance.manage'))
          AppUserDrawerItem(
            icon: Icons.home_repair_service_outlined,
            label: l10n.adminDashboardMaintenanceCenter,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminMaintenanceScreen()),
          ),
        if (auth.isSuperAdmin)
          AppUserDrawerItem(
            icon: Icons.hub_outlined,
            label: l10n.adminDashboardAdvancedHub,
            subtitle: l10n.adminDashboardAdvancedHubDescription,
            group: groupSystemNav,
            onTap: (_) => _openPage(const AdminAdvancedToolsHubScreen()),
          ),
      ],
    );

    final dashboardBody = _AdminDashboardBody(
      headlineLoading: _headlineLoading,
      headlineError: _headlineError,
      allTimeOrders: _allTimeOrders,
      allTimeFinancial: allTimeFinancial,
      periodLoading: _periodLoading,
      periodError: _periodError,
      periodOrders: _periodOrders,
      periodFinancial: _periodFinancial,
      period: _period,
      periodLabel: _periodLabel(),
      customRange: _customRange,
      pendingMerchantCount: _dashboardCount(
        'merchants',
        state.pendingMerchants.length,
      ),
      pendingTaxiApprovalsCount: _dashboardCount(
        'taxiCaptainAccounts',
        state.pendingTaxiCaptainAccounts.length,
      ),
      pendingTaxiEditsCount: _dashboardCount(
        'taxiProfileEdits',
        state.pendingTaxiProfileEditRequests.length,
      ),
      pendingFinancialActionsCount:
          _dashboardCount('settlements', state.pendingSettlements.length) +
          _dashboardCount(
            'taxiCashPayments',
            state.pendingTaxiCashPayments.length,
          ),
      countFormatter: _count,
      onRefresh: _refreshAll,
      onSelectPeriod: _setPeriod,
      onPickCustomRange: _pickCustomRange,
      onOpenAllOrders: () =>
          _openOrders('all', title: l10n.adminDashboardAllOrders),
      onOpenCompletedOrders: () =>
          _openOrders('completed', title: l10n.companyDashboardCompleted),
      onOpenCancelledOrders: () =>
          _openOrders('cancelled', title: l10n.companyDashboardCancelled),
      onOpenInProgressOrders: () => _openOrders(
        'in_progress',
        title: l10n.adminDashboardInProgressOrders,
      ),
      onOpenMerchantApprovals: () =>
          _openPage(const AdminMerchantApprovalsScreen()),
      onOpenTaxiApprovals: () =>
          _openPage(const AdminTaxiCaptainRequestsScreen(initialTabIndex: 0)),
      onOpenTaxiEdits: () =>
          _openPage(const AdminTaxiCaptainRequestsScreen(initialTabIndex: 1)),
      onOpenFinancialActions: () => _openPage(const AdminReceivablesScreen()),
      onOpenReceivables: () => _openPage(const AdminReceivablesScreen()),
      onOpenFinancialReports: () =>
          _openPage(const AdminFinancialReportsHubScreen()),
      onOpenNotifications: () => _openPage(const NotificationsScreen()),
      canOrders: canPermission('orders.read'),
      canFinance: canPermission('reports.export'),
      canMerchantApprovals: canPermission('merchants.approve'),
      canTaxiApprovals: canPermission('taxi.captains.approve'),
      canTaxiRides: _taxiAvailable && canPermission('taxi.rides.read'),
      taxiLoading: _taxiLoading,
      taxiCounters: _taxiCounters,
      canServices: _servicesAvailable && canPermission('services.read'),
      servicesLoading: _servicesLoading,
      serviceCounters: _serviceCounters,
      onOpenServiceBookings: () => _openPage(
        const MonitoringOperationsListScreen(
          mode: MonitoringOperationsMode.services,
        ),
      ),
      onOpenTaxiRides: (status) =>
          _openPage(MonitoringTaxiRidesScreen(initialStatus: status)),
      userName: auth.user?.fullName,
      quickActions: [
        if (auth.isSuperAdmin && AppFeatureFlags.budgetRecipes) ...[
          AdminQuickAction(
            icon: Icons.account_balance_wallet_outlined,
            label: navText(ar: 'ميزانيات العملاء', en: 'Customer budgets'),
            color: const Color(0xFF6366F1),
            onTap: () => _openPage(const AdminCustomerBudgetsScreen()),
          ),
          AdminQuickAction(
            icon: Icons.restaurant_menu,
            label: navText(ar: 'وصفات اليوم', en: 'Recipes'),
            color: const Color(0xFFF59E0B),
            onTap: () => _openPage(const AdminRecipesScreen()),
          ),
        ],
        if (canPermission('orders.read'))
          AdminQuickAction(
            icon: Icons.receipt_long_rounded,
            label: navText(ar: 'متابعة الطلبات', en: 'Orders'),
            color: const Color(0xFF6366F1),
            onTap: () => _openPage(
              MonitoringOperationsListScreen(
                mode: MonitoringOperationsMode.orders,
                canManageParcels: canPermission('orders.modify'),
              ),
            ),
          ),
        if (canPermission('orders.read'))
          AdminQuickAction(
            icon: Icons.local_shipping_rounded,
            label: navText(ar: 'توصيل الزبائن', en: 'Parcels'),
            color: const Color(0xFF14B8A6),
            onTap: () => _openPage(
              AdminParcelsScreen(canManage: canPermission('orders.modify')),
            ),
          ),
        if (canPermission('taxi.rides.read'))
          AdminQuickAction(
            icon: Icons.local_taxi_rounded,
            label: navText(ar: 'رحلات التكسي', en: 'Taxi rides'),
            color: const Color(0xFFF59E0B),
            onTap: () => _openPage(const MonitoringTaxiRidesScreen()),
          ),
        if (canPermission('services.read'))
          AdminQuickAction(
            icon: Icons.event_available_rounded,
            label: navText(ar: 'حجوزات الخدمات', en: 'Service bookings'),
            color: const Color(0xFF0EA5E9),
            onTap: () => _openPage(
              const MonitoringOperationsListScreen(
                mode: MonitoringOperationsMode.services,
              ),
            ),
          ),
        if (canPermission('delivery.couriers.read'))
          AdminQuickAction(
            icon: Icons.delivery_dining_rounded,
            label: navText(ar: 'الدلفري', en: 'Couriers'),
            color: const Color(0xFF06B6D4),
            onTap: () => _openPage(
              const MonitoringOperationsListScreen(
                mode: MonitoringOperationsMode.delivery,
              ),
            ),
          ),
        if (canPermission('orders.modify'))
          AdminQuickAction(
            icon: Icons.storefront_rounded,
            label: navText(ar: 'إدارة الطلبات', en: 'Manage orders'),
            color: const Color(0xFF8B5CF6),
            onTap: () => _openPage(
              const AdminOrdersOverviewScreen(
                initialStatus: 'in_progress',
                initialTitle: 'إدارة المتاجر والموافقة على الطلبات',
              ),
            ),
          ),
        if (canAny(const [
          'merchants.approve',
          'taxi.captains.approve',
          'services.read',
        ]))
          AdminQuickAction(
            icon: Icons.verified_user_rounded,
            label: navText(ar: 'الموافقات', en: 'Approvals'),
            color: const Color(0xFF10B981),
            onTap: () => _openPage(const AdminApprovalsHubScreen()),
          ),
        if (auth.isAdmin)
          AdminQuickAction(
            icon: Icons.campaign_rounded,
            label: navText(ar: 'إرسال إشعار', en: 'Send notification'),
            color: const Color(0xFFEC4899),
            onTap: () => _openPage(const AdminMarketingNotificationsScreen()),
          ),
        if (canPermission('reports.export'))
          AdminQuickAction(
            icon: Icons.insert_chart_rounded,
            label: navText(ar: 'التقارير المالية', en: 'Finance reports'),
            color: const Color(0xFF3B82F6),
            onTap: () => _openPage(const AdminFinancialReportsHubScreen()),
          ),
        if (canPermission('reports.export'))
          AdminQuickAction(
            icon: Icons.account_balance_wallet_rounded,
            label: navText(ar: 'المستحقات', en: 'Receivables'),
            color: const Color(0xFF14B8A6),
            onTap: () => _openPage(const AdminReceivablesScreen()),
          ),
      ],
    );

    if (useDesktop) {
      return Scaffold(
        body: _AdminShellBackground(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: DesktopDashboardFrame(
                title: l10n.adminDashboardTitle,
                subtitle: l10n.adminDashboardDesktopSubtitle,
                statusLabel: l10n.adminDashboardLiveWorkspace,
                sidebar: drawer,
                quickActions: [
                  DesktopQuickActionButton(
                    icon: Icons.refresh_rounded,
                    label: l10n.commonRefresh,
                    onPressed: _refreshAll,
                  ),
                  if (canAny(const [
                    'merchants.approve',
                    'taxi.captains.approve',
                    'services.read',
                  ]))
                    DesktopQuickActionButton(
                      icon: Icons.verified_user_outlined,
                      label: l10n.adminDashboardApprovalsHub,
                      onPressed: () =>
                          _openPage(const AdminApprovalsHubScreen()),
                    ),
                  if (canPermission('reports.export'))
                    DesktopQuickActionButton(
                      icon: Icons.account_balance_wallet_outlined,
                      label: l10n.adminDashboardMerchantReceivables,
                      onPressed: () =>
                          _openPage(const AdminReceivablesScreen()),
                    ),
                  DesktopQuickActionButton(
                    icon: Icons.notifications_active_outlined,
                    label: l10n.notificationsTitle,
                    onPressed: () => _openPage(const NotificationsScreen()),
                  ),
                ],
                child: dashboardBody,
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      drawer: Drawer(child: drawer),
      appBar: AppBar(
        title: Text(l10n.adminDashboardTitle),
        actions: [
          const NotificationsBellButton(),
          IconButton(
            tooltip: l10n.commonRefresh,
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _AdminShellBackground(child: dashboardBody),
      ),
    );
  }
}

class _AdminShellBackground extends StatelessWidget {
  final Widget child;

  const _AdminShellBackground({required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.surface,
            scheme.surfaceContainerHighest.withValues(alpha: 0.82),
            scheme.surface,
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -120,
            right: -80,
            child: _GlowOrb(
              size: 260,
              color: scheme.primary.withValues(alpha: 0.18),
            ),
          ),
          Positioned(
            bottom: -140,
            left: -90,
            child: _GlowOrb(
              size: 280,
              color: scheme.tertiary.withValues(alpha: 0.14),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _AdminDashboardBody extends StatelessWidget {
  final bool headlineLoading;
  final String? headlineError;
  final AdminOrdersOverviewSummary allTimeOrders;
  final AdminFinancialKpiModel allTimeFinancial;
  final bool periodLoading;
  final String? periodError;
  final AdminOrdersOverviewSummary periodOrders;
  final AdminFinancialKpiModel periodFinancial;
  final String period;
  final String periodLabel;
  final DateTimeRange? customRange;
  final int pendingMerchantCount;
  final int pendingTaxiApprovalsCount;
  final int pendingTaxiEditsCount;
  final int pendingFinancialActionsCount;
  final String Function(int value) countFormatter;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String period) onSelectPeriod;
  final Future<void> Function() onPickCustomRange;
  final VoidCallback onOpenAllOrders;
  final VoidCallback onOpenCompletedOrders;
  final VoidCallback onOpenCancelledOrders;
  final VoidCallback onOpenInProgressOrders;
  final VoidCallback onOpenMerchantApprovals;
  final VoidCallback onOpenTaxiApprovals;
  final VoidCallback onOpenTaxiEdits;
  final VoidCallback onOpenFinancialActions;
  final VoidCallback onOpenReceivables;
  final VoidCallback onOpenFinancialReports;
  final VoidCallback onOpenNotifications;
  // Permission gates — landing sections show only what the admin may act on.
  final bool canOrders;
  final bool canFinance;
  final bool canMerchantApprovals;
  final bool canTaxiApprovals;
  final bool canTaxiRides;
  final bool taxiLoading;
  final Map<String, dynamic> taxiCounters;
  final bool canServices;
  final bool servicesLoading;
  final Map<String, dynamic> serviceCounters;
  final VoidCallback onOpenServiceBookings;
  final void Function(String? status) onOpenTaxiRides;
  final String? userName;
  final List<AdminQuickAction> quickActions;

  const _AdminDashboardBody({
    required this.headlineLoading,
    required this.headlineError,
    required this.allTimeOrders,
    required this.allTimeFinancial,
    required this.periodLoading,
    required this.periodError,
    required this.periodOrders,
    required this.periodFinancial,
    required this.period,
    required this.periodLabel,
    required this.customRange,
    required this.pendingMerchantCount,
    required this.pendingTaxiApprovalsCount,
    required this.pendingTaxiEditsCount,
    required this.pendingFinancialActionsCount,
    required this.countFormatter,
    required this.onRefresh,
    required this.onSelectPeriod,
    required this.onPickCustomRange,
    required this.onOpenAllOrders,
    required this.onOpenCompletedOrders,
    required this.onOpenCancelledOrders,
    required this.onOpenInProgressOrders,
    required this.onOpenMerchantApprovals,
    required this.onOpenTaxiApprovals,
    required this.onOpenTaxiEdits,
    required this.onOpenFinancialActions,
    required this.onOpenReceivables,
    required this.onOpenFinancialReports,
    required this.onOpenNotifications,
    required this.canOrders,
    required this.canFinance,
    required this.canMerchantApprovals,
    required this.canTaxiApprovals,
    required this.canTaxiRides,
    required this.taxiLoading,
    required this.taxiCounters,
    required this.canServices,
    required this.servicesLoading,
    required this.serviceCounters,
    required this.onOpenServiceBookings,
    required this.onOpenTaxiRides,
    required this.userName,
    required this.quickActions,
  });

  int _taxi(String key) => (taxiCounters[key] as num?)?.toInt() ?? 0;
  int _svc(String key) => (serviceCounters[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          AdminWelcomeHero(
            userName: userName,
            stats: [
              if (canTaxiRides)
                AdminHeroStat(
                  icon: Icons.local_taxi_rounded,
                  label: Localizations.localeOf(context).languageCode == 'ar'
                      ? 'رحلات نشطة'
                      : 'Active rides',
                  value: taxiLoading
                      ? '...'
                      : countFormatter(_taxi('active') + _taxi('searching')),
                  onTap: () => onOpenTaxiRides('active'),
                ),
              if (canOrders)
                AdminHeroStat(
                  icon: Icons.delivery_dining_rounded,
                  label: l10n.adminDashboardInProgress,
                  value: headlineLoading
                      ? '...'
                      : countFormatter(allTimeOrders.inProgressOrders),
                  onTap: onOpenInProgressOrders,
                ),
              if (canMerchantApprovals || canTaxiApprovals)
                AdminHeroStat(
                  icon: Icons.pending_actions_rounded,
                  label: Localizations.localeOf(context).languageCode == 'ar'
                      ? 'الموافقات'
                      : 'Pending approvals',
                  value: countFormatter(
                    (canMerchantApprovals ? pendingMerchantCount : 0) +
                        (canTaxiApprovals
                            ? pendingTaxiApprovalsCount + pendingTaxiEditsCount
                            : 0),
                  ),
                  onTap: onOpenMerchantApprovals,
                ),
            ],
          ),
          if (quickActions.isNotEmpty) ...[
            const SizedBox(height: 18),
            AdminQuickActionsGrid(actions: quickActions),
          ],
          const SizedBox(height: 18),
          _SectionHeader(
            title: l10n.adminDashboardOrdersPulse,
            subtitle: l10n.adminDashboardOrdersPulseDescription,
          ),
          const SizedBox(height: 12),
          if (headlineError != null)
            _StateBanner(message: headlineError!, isError: true)
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final children = [
                  _ActionMetricCard(
                    icon: Icons.receipt_long_rounded,
                    title: l10n.adminDashboardAllOrders,
                    value: headlineLoading
                        ? '...'
                        : countFormatter(allTimeOrders.totalOrders),
                    hint: l10n.adminDashboardAllOrdersHint,
                    color: scheme.primary,
                    onTap: onOpenAllOrders,
                  ),
                  _ActionMetricCard(
                    icon: Icons.check_circle_outline_rounded,
                    title: l10n.companyDashboardCompleted,
                    value: headlineLoading
                        ? '...'
                        : countFormatter(allTimeOrders.completedOrders),
                    hint: l10n.adminDashboardCompletedOrdersHint,
                    color: const Color(0xFF34D399),
                    onTap: onOpenCompletedOrders,
                  ),
                  _ActionMetricCard(
                    icon: Icons.cancel_outlined,
                    title: l10n.companyDashboardCancelled,
                    value: headlineLoading
                        ? '...'
                        : countFormatter(allTimeOrders.cancelledOrders),
                    hint: l10n.adminDashboardCancelledOrdersHint,
                    color: const Color(0xFFFB7185),
                    onTap: onOpenCancelledOrders,
                  ),
                  _ActionMetricCard(
                    icon: Icons.delivery_dining_rounded,
                    title: l10n.adminDashboardInProgress,
                    value: headlineLoading
                        ? '...'
                        : countFormatter(allTimeOrders.inProgressOrders),
                    hint: l10n.adminDashboardInProgressHint,
                    color: const Color(0xFFFBBF24),
                    onTap: onOpenInProgressOrders,
                  ),
                ];
                return _dashboardCardGrid(children, constraints.maxWidth);
              },
            ),
          if (canTaxiRides) ...[
            const SizedBox(height: 22),
            _SectionHeader(
              title: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'نبض التكسي'
                  : 'Taxi pulse',
              subtitle: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'الرحلات الجارية الآن وأرقام اليوم'
                  : 'Rides running now and today\'s numbers',
              actionLabel: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'لوحة الرحلات'
                  : 'Rides board',
              onAction: () => onOpenTaxiRides('active'),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final ar = Localizations.localeOf(context).languageCode == 'ar';
                String v(int n) => taxiLoading ? '...' : countFormatter(n);
                final children = [
                  _ActionMetricCard(
                    icon: Icons.local_taxi_rounded,
                    title: ar ? 'رحلات نشطة' : 'Active rides',
                    value: v(_taxi('active')),
                    hint: ar
                        ? 'مع كابتن: مقبولة أو في الطريق أو جارية'
                        : 'With a captain: accepted, en route or started',
                    color: const Color(0xFF3B82F6),
                    onTap: () => onOpenTaxiRides('in_trip'),
                  ),
                  _ActionMetricCard(
                    icon: Icons.radar_rounded,
                    title: ar ? 'بانتظار كابتن' : 'Waiting for captain',
                    value: v(_taxi('searching')),
                    hint: ar
                        ? 'طلبات تبحث عن كابتن الآن'
                        : 'Requests searching for a captain',
                    color: const Color(0xFFF59E0B),
                    onTap: () => onOpenTaxiRides('waiting'),
                  ),
                  _ActionMetricCard(
                    icon: Icons.check_circle_outline_rounded,
                    title: ar ? 'مكتملة اليوم' : 'Completed today',
                    value: v(_taxi('completedToday')),
                    hint: ar
                        ? 'من أصل ${v(_taxi('requestedToday'))} طلب اليوم'
                        : 'Out of ${v(_taxi('requestedToday'))} requested today',
                    color: const Color(0xFF34D399),
                    onTap: () => onOpenTaxiRides('completed'),
                  ),
                  _ActionMetricCard(
                    icon: Icons.payments_outlined,
                    title: ar ? 'إيراد اليوم' : 'Revenue today',
                    value: taxiLoading
                        ? '...'
                        : formatIqd(_taxi('revenueTodayIqd'), withCode: false),
                    hint: ar
                        ? 'مجموع أجرة الرحلات المكتملة اليوم (د.ع)'
                        : 'Fares of rides completed today (IQD)',
                    color: const Color(0xFF8B5CF6),
                    onTap: () => onOpenTaxiRides('completed'),
                  ),
                  _ActionMetricCard(
                    icon: Icons.cancel_outlined,
                    title: ar ? 'ملغاة اليوم' : 'Cancelled today',
                    value: v(_taxi('cancelledToday')),
                    hint: ar
                        ? 'الرحلات الملغاة اليوم'
                        : 'Rides cancelled today',
                    color: const Color(0xFFFB7185),
                    onTap: () => onOpenTaxiRides('cancelled'),
                  ),
                  _ActionMetricCard(
                    icon: Icons.sos_rounded,
                    title: ar ? 'بلاغات طوارئ' : 'Emergencies',
                    value: v(_taxi('openEmergencies')),
                    hint: ar
                        ? 'بلاغات مفتوحة تحتاج متابعة'
                        : 'Open reports that need follow-up',
                    color: const Color(0xFFDC2626),
                    onTap: () => onOpenTaxiRides('active'),
                  ),
                ];
                return _dashboardCardGrid(children, constraints.maxWidth);
              },
            ),
          ],
          if (canServices) ...[
            const SizedBox(height: 22),
            _SectionHeader(
              title: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'حجوزات الخدمات'
                  : 'Service bookings',
              subtitle: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'من طلب خدمة، وما يحتاج متابعة الآن'
                  : 'Who booked a service, and what needs follow-up',
              actionLabel: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'كل الحجوزات'
                  : 'All bookings',
              onAction: onOpenServiceBookings,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final ar = Localizations.localeOf(context).languageCode == 'ar';
                String v(int n) => servicesLoading ? '...' : countFormatter(n);
                final children = [
                  _ActionMetricCard(
                    icon: Icons.event_note_rounded,
                    title: ar ? 'حجوزات جارية' : 'Open bookings',
                    value: v(_svc('active')),
                    hint: ar
                        ? 'طلبات خدمة لم تكتمل بعد'
                        : 'Service requests not finished yet',
                    color: const Color(0xFF0EA5E9),
                    onTap: onOpenServiceBookings,
                  ),
                  _ActionMetricCard(
                    icon: Icons.notification_important_rounded,
                    title: ar ? 'تحتاج متابعة' : 'Need attention',
                    value: v(_svc('needsAttention')),
                    hint: ar
                        ? 'بانتظار رد مقدم الخدمة أو عليها بلاغ'
                        : 'Waiting for the provider, or reported',
                    color: const Color(0xFFF59E0B),
                    onTap: onOpenServiceBookings,
                  ),
                  _ActionMetricCard(
                    icon: Icons.schedule_rounded,
                    title: ar ? 'متأخرة' : 'Delayed',
                    value: v(_svc('delayed')),
                    hint: ar
                        ? 'تجاوزت موعدها ولم تُنجز'
                        : 'Past their time and not done',
                    color: const Color(0xFFFB7185),
                    onTap: onOpenServiceBookings,
                  ),
                  _ActionMetricCard(
                    icon: Icons.task_alt_rounded,
                    title: ar ? 'مكتملة اليوم' : 'Completed today',
                    value: v(_svc('completedToday')),
                    hint: ar
                        ? 'ملغاة اليوم: ${v(_svc('cancelledToday'))}'
                        : 'Cancelled today: ${v(_svc('cancelledToday'))}',
                    color: const Color(0xFF34D399),
                    onTap: onOpenServiceBookings,
                  ),
                ];
                return _dashboardCardGrid(children, constraints.maxWidth);
              },
            ),
          ],
          if (canMerchantApprovals || canTaxiApprovals) ...[
            const SizedBox(height: 22),
            _SectionHeader(
              title: l10n.adminDashboardCriticalApprovals,
              subtitle: l10n.adminDashboardCriticalApprovalsDescription,
              actionLabel: l10n.adminDashboardOpenApprovalsHub,
              onAction: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AdminApprovalsHubScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final items = [
                if (canMerchantApprovals)
                  _ApprovalCard(
                    icon: Icons.storefront_outlined,
                    title: l10n.adminDashboardPendingMerchants,
                    count: pendingMerchantCount,
                    description: l10n.adminDashboardPendingMerchantsDescription,
                    color: const Color(0xFFA78BFA),
                    onTap: onOpenMerchantApprovals,
                  ),
                if (canTaxiApprovals)
                  _ApprovalCard(
                    icon: Icons.local_taxi_outlined,
                    title: l10n.adminDashboardCaptainApprovals,
                    count: pendingTaxiApprovalsCount,
                    description: l10n.adminDashboardCaptainApprovalsDescription,
                    color: const Color(0xFF60A5FA),
                    onTap: onOpenTaxiApprovals,
                  ),
                if (canTaxiApprovals)
                  _ApprovalCard(
                    icon: Icons.edit_note_outlined,
                    title: l10n.adminDashboardProfileEdits,
                    count: pendingTaxiEditsCount,
                    description: l10n.adminDashboardProfileEditsDescription,
                    color: const Color(0xFF38BDF8),
                    onTap: onOpenTaxiEdits,
                  ),
                if (canMerchantApprovals || canTaxiApprovals)
                  _ApprovalCard(
                    icon: Icons.payments_outlined,
                    title: l10n.adminDashboardFinancialActions,
                    count: pendingFinancialActionsCount,
                    description: l10n.adminDashboardFinancialActionsDescription,
                    color: const Color(0xFFF59E0B),
                    onTap: onOpenFinancialActions,
                  ),
              ];
              return _dashboardCardGrid(items, constraints.maxWidth);
            },
          ),
          const SizedBox(height: 22),
          _SectionHeader(
            title: l10n.adminDashboardPeriodSummary,
            subtitle: l10n.adminDashboardPeriodSummaryDescription,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in [
                        ('day', l10n.adminDashboardDay),
                        ('week', l10n.adminDashboardWeek),
                        ('month', l10n.adminDashboardMonth),
                        ('year', l10n.adminDashboardYear),
                      ])
                        ChoiceChip(
                          label: Text(option.$2),
                          selected: period == option.$1,
                          onSelected: (_) => onSelectPeriod(option.$1),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.date_range_rounded, size: 18),
                        label: Text(
                          customRange == null
                              ? l10n.adminDashboardCustomRange
                              : periodLabel,
                        ),
                        onPressed: onPickCustomRange,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    l10n.adminDashboardSelectedWindow(periodLabel),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (periodError != null)
                    _StateBanner(message: periodError!, isError: true)
                  else if (periodLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 30),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cards = [
                          _PeriodMetricCard(
                            icon: Icons.percent_rounded,
                            title: l10n.adminDashboardCommissions,
                            value: formatIqd(
                              periodFinancial.totals.totalCommission,
                            ),
                            note: l10n.adminDashboardCommissionsDescription,
                            color: scheme.primary,
                          ),
                          _PeriodMetricCard(
                            icon: Icons.receipt_rounded,
                            title: l10n.companyDashboardServiceFees,
                            value: formatIqd(
                              periodFinancial.totals.totalServiceFees,
                            ),
                            note: l10n.adminDashboardServiceFeesDescription,
                            color: const Color(0xFF8B5CF6),
                          ),
                          _PeriodMetricCard(
                            icon: Icons.local_shipping_outlined,
                            title: l10n.adminDashboardDelivery,
                            value: formatIqd(
                              periodFinancial.totals.totalAppDeliveryFees,
                            ),
                            note: l10n.adminDashboardDeliveryDescription,
                            color: const Color(0xFF22D3EE),
                          ),
                          _PeriodMetricCard(
                            icon: Icons.check_circle_outline_rounded,
                            title: l10n.companyDashboardCompleted,
                            value: countFormatter(periodOrders.completedOrders),
                            note: l10n.adminDashboardCompletedOrdersDescription,
                            color: const Color(0xFF34D399),
                          ),
                          _PeriodMetricCard(
                            icon: Icons.cancel_outlined,
                            title: l10n.companyDashboardCancelled,
                            value: countFormatter(periodOrders.cancelledOrders),
                            note: l10n.adminDashboardCancelledOrdersDescription,
                            color: const Color(0xFFFB7185),
                          ),
                          _PeriodMetricCard(
                            icon: Icons.timelapse_rounded,
                            title: l10n.adminDashboardInProgressOrders,
                            value: countFormatter(
                              periodOrders.inProgressOrders,
                            ),
                            note:
                                l10n.adminDashboardInProgressOrdersDescription,
                            color: const Color(0xFFFBBF24),
                          ),
                        ];
                        return _dashboardCardGrid(cards, constraints.maxWidth);
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _SectionHeader({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

class _ActionMetricCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String hint;
  final Color color;
  final VoidCallback onTap;

  const _ActionMetricCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.hint,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color.withValues(alpha: 0.22)),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                color.withValues(alpha: 0.16),
                scheme.surfaceContainerHighest.withValues(alpha: 0.32),
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w900, color: color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                hint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant, height: 1.3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays cards out in an aligned, equal-height responsive grid: 2 columns on
/// phones, 3 on small tablets, 4 on wide screens.
Widget _dashboardCardGrid(List<Widget> children, double maxWidth) {
  if (children.isEmpty) return const SizedBox.shrink();
  final columns = maxWidth >= 900 ? 4 : (maxWidth >= 600 ? 3 : 2);
  final rows = <Widget>[];
  for (var i = 0; i < children.length; i += columns) {
    final cells = <Widget>[];
    for (var j = 0; j < columns; j++) {
      final index = i + j;
      cells.add(
        Expanded(
          child: index < children.length ? children[index] : const SizedBox(),
        ),
      );
      if (j < columns - 1) cells.add(const SizedBox(width: 10));
    }
    if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
    rows.add(
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: cells,
        ),
      ),
    );
  }
  return Column(children: rows);
}

class _ApprovalCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final int count;
  final String description;
  final Color color;
  final VoidCallback onTap;

  const _ApprovalCard({
    required this.icon,
    required this.title,
    required this.count,
    required this.description,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasItems = count > 0;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (hasItems
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.outline)
                              .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: hasItems
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.outline,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeriodMetricCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String note;
  final Color color;

  const _PeriodMetricCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.note,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: 0.38),
        border: Border.all(color: color.withValues(alpha: 0.20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w900, color: color),
          ),
          const SizedBox(height: 4),
          Text(
            note,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _StateBanner extends StatelessWidget {
  final String message;
  final bool isError;

  const _StateBanner({required this.message, this.isError = false});

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: color.withValues(alpha: 0.14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Text(
        message,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}
