import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:maslaki/features/taxi/data/taxi_route_service.dart';
import 'package:maslaki/features/taxi/domain/taxi_assignment_contract.dart';
import 'package:maslaki/features/taxi/domain/taxi_fare_policy.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/forms/form_error_banner.dart';
import '../../../core/forms/form_field_error_resolver.dart';
import '../../../core/forms/form_scroll_coordinator.dart';
import '../../../core/i18n/app_localizations_context.dart';
import '../../../core/i18n/locale_text.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/network/session_invalidation.dart';
import '../../../core/notifications/local_notification_service.dart';
import '../../../core/realtime/maslaki_realtime_service.dart';

import 'package:core_maps/core_maps.dart';
import 'package:core_design_system/core_design_system.dart'
    show showMaslakiBottomSheet;

import '../../../core/utils/parsers.dart';
import '../../../core/widgets/app_user_drawer.dart';
import '../../../core/widgets/desktop_dashboard_frame.dart';
import '../../auth/state/auth_controller.dart';
import '../../settings/ui/pages/settings_account_screen.dart';
import '../../support/ui/support_tickets_screen.dart';
import '../../tracking/tracking_map_utils.dart';
import '../data/taxi_api.dart';
import 'taxi_cancel_reason_sheet.dart';
import 'taxi_captain_competitions_screen.dart';
import 'taxi_captain_notifications_screen.dart';

import 'package:core_design_system/core_design_system.dart'
    show AppVisualThemeContextX;

final taxiCaptainApiProvider = Provider<TaxiApi>((ref) {
  final dio = ref.read(dioClientProvider).dio;
  return TaxiApi(dio, realtime: ref.read(maslakiRealtimeServiceProvider));
});

final taxiCaptainRouteServiceProvider = Provider<TaxiRouteService>((ref) {
  return TaxiRouteService();
});

// ignore: unused_element
const Map<String, String> _taxiCaptainBrokenArabicFallbacks = {
  'Connected in real-time': 'متصل لحظيًا',
  'Status: Available': 'الحالة: متاح',
  'Status: Unavailable': 'الحالة: غير متاح',
  'Map follows you': 'الخريطة تتبعك',
  'Map in free mode': 'الخريطة في وضع حر',
  'Rides': 'الرحلات',
  'Dashboard': 'اللوحة',
  'Profile': 'الملف الشخصي',
  'Disable Tracking': 'إيقاف التتبع',
  'Enable Tracking': 'تفعيل التتبع',
  'Live Refresh': 'تحديث حي',
  'Logout': 'تسجيل الخروج',
  'Send ride offer': 'إرسال عرض الرحلة',
  'Customer current fare': 'أجرة الزبون الحالية',
  'Cancel': 'إلغاء',
  'Send Offer': 'إرسال العرض',
  'Invalid fare': 'أجرة غير صالحة',
  'Offer sent successfully': 'تم إرسال العرض بنجاح',
  'Ride Chat': 'دردشة الرحلة',
  'You': 'أنت',
  'Customer': 'الزبون',
  'System': 'النظام',
  'Send': 'إرسال',
  'Profile Edit Request': 'طلب تعديل الملف الشخصي',
  'Name': 'الاسم',
  'Phone': 'الهاتف',
  'Car Make': 'نوع السيارة',
  'Car Model': 'موديل السيارة',
  'Submit': 'إرسال',
  'No changes to submit': 'لا توجد تغييرات للإرسال',
  'Taxi Captain Interface': 'واجهة كابتن التكسي',
  'New trips': 'الرحلات الجديدة',
  'Current trips': 'الرحلات الحالية',
  'Completed trips': 'الرحلات المكتملة',
  'Earnings': 'الأرباح',
  'Reports': 'التقارير',
  'Notifications': 'الإشعارات',
  'Account settings': 'إعدادات الحساب',
  'Support': 'الدعم',
  'Taxi Captain': 'كابتن التكسي',
  'Map Tracking': 'تتبع الخريطة',
  'Free Mode': 'وضع حر',
  'Refresh': 'تحديث',
  'Track': 'تتبع',
  'Free': 'حر',
  'Live update': 'تحديث حي',
  'Reconnecting': 'جارٍ إعادة الاتصال',
  'Last sync': 'آخر مزامنة',
  'Available for requests': 'متاح للطلبات',
  'Ride': 'رحلة',
  'Status': 'الحالة',
  'To': 'إلى',
  'Fare': 'الأجرة',
  'Open customer location': 'فتح موقع الزبون',
  'Open dropoff point': 'فتح موقع الوصول',
  'Chat': 'دردشة',
  'Head to customer': 'التوجّه إلى الزبون',
  'Start ride': 'بدء الرحلة',
  'End ride': 'إنهاء الرحلة',
  'New': 'جديد',
  'Your turn now': 'دورك الآن',
  'Waiting turn': 'بانتظار الدور',
  'Request': 'الطلب',
  'Customer fare': 'أجرة الزبون',
  'Your offer': 'عرضك',
  'Edit My Offer': 'تعديل عرضي',
  'Today': 'اليوم',
  'Week': 'الأسبوع',
  'Month': 'الشهر',
  'Total': 'الإجمالي',
  'All': 'الكل',
  'Ride history': 'سجل الرحلات',
  'Block': 'البلوك',
  'Building': 'البناية',
  'Apartment': 'الشقة',
  'Model': 'الموديل',
  'Year': 'السنة',
  'Plate': 'اللوحة',
  'Subscription active': 'الاشتراك فعال',
  'Remaining': 'المتبقي',
  'days': 'يوم',
  'Required amount': 'المبلغ المطلوب',
  'Discount': 'الخصم',
  'Searching for captain': 'جارٍ البحث عن كابتن',
  'Captain assigned': 'تم تعيين الكابتن',
  'On the way to customer': 'في الطريق إلى الزبون',
  'Ride in progress': 'الرحلة قيد التنفيذ',
  'Completed': 'مكتملة',
  'Cancelled': 'ملغاة',
  'Expired': 'منتهية',
  'Unknown': 'غير معروف',
};

String _repairTaxiCaptainArabicLabel(String ar, String en) {
  final normalized = ar.trim();
  if (normalized.isEmpty) return en;

  final hasArabicLetters = RegExp(r'[\u0600-\u06FF]').hasMatch(normalized);
  if (!hasArabicLetters) return en;

  final hasCommonMojibake = normalized.runes.any(
    (codePoint) =>
        codePoint == 0x00D8 ||
        codePoint == 0x00D9 ||
        codePoint == 0x00D0 ||
        codePoint == 0x00C3,
  );
  if (hasCommonMojibake) return en;

  return ar;
}

/// الشريط الجانبي المكتبي للكابتن، ويعرض الحالة اللحظية وأزرار التنقل السريع.
class _DesktopCaptainSidebar extends StatelessWidget {
  final String captainName;
  final bool online;
  final bool streamConnected;
  final bool followMe;
  final bool locked;
  final int activeTab;
  final ValueChanged<int> onSelectTab;
  final Future<void> Function()? onRefresh;
  final VoidCallback onToggleFollow;
  final VoidCallback onLogout;

  const _DesktopCaptainSidebar({
    required this.captainName,
    required this.online,
    required this.streamConnected,
    required this.followMe,
    required this.locked,
    required this.activeTab,
    required this.onSelectTab,
    required this.onRefresh,
    required this.onToggleFollow,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => context.localizedText(
      ar: _repairTaxiCaptainArabicLabel(ar, en),
      en: en,
    );
    final scheme = Theme.of(context).colorScheme;
    final statusText = locked
        ? t(
            'مقيد لحين تفعيل الاشتراك',
            'Restricted until subscription activation',
          )
        : streamConnected
        ? t('متصل لحظيًا', 'Connected in real-time')
        : t('بانتظار المزامنة المباشرة', 'Waiting for real-time sync');

    return Material(
      color: Colors.transparent,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              captainName,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              t('لوحة التحكم السريعة للكابتن', 'Captain quick control panel'),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurface.withValues(alpha: 0.72)),
            ),
            const SizedBox(height: 16),
            _DesktopCaptainInfoCard(
              icon: online ? Icons.radio_button_checked : Icons.pause_circle,
              title: online
                  ? t('الحالة: متاح', 'Status: Available')
                  : t('الحالة: غير متاح', 'Status: Unavailable'),
              subtitle: statusText,
            ),
            const SizedBox(height: 10),
            _DesktopCaptainInfoCard(
              icon: followMe ? Icons.gps_fixed : Icons.gps_not_fixed,
              title: followMe
                  ? t('الخريطة تتبعك', 'Map follows you')
                  : t('الخريطة في وضع حر', 'Map in free mode'),
              subtitle: t(
                'يمكنك تبديل التتبع المباشر بضغطة واحدة',
                'You can toggle live tracking with one tap',
              ),
            ),
            const SizedBox(height: 18),
            DesktopQuickActionButton(
              icon: Icons.local_taxi,
              label: t('الرحلات', 'Rides'),
              selected: activeTab == 0,
              onPressed: () => onSelectTab(0),
            ),
            const SizedBox(height: 10),
            DesktopQuickActionButton(
              icon: Icons.insights,
              label: t('اللوحة', 'Dashboard'),
              selected: activeTab == 1,
              onPressed: () => onSelectTab(1),
            ),
            const SizedBox(height: 10),
            DesktopQuickActionButton(
              icon: Icons.person,
              label: t('الملف الشخصي', 'Profile'),
              selected: activeTab == 2,
              onPressed: () => onSelectTab(2),
            ),
            const SizedBox(height: 18),
            DesktopQuickActionButton(
              icon: followMe ? Icons.gps_fixed : Icons.gps_not_fixed,
              label: followMe
                  ? t('إيقاف التتبع', 'Disable Tracking')
                  : t('تفعيل التتبع', 'Enable Tracking'),
              selected: followMe,
              onPressed: onToggleFollow,
            ),
            const SizedBox(height: 10),
            DesktopQuickActionButton(
              icon: Icons.refresh,
              label: t('تحديث حي', 'Live Refresh'),
              onPressed: onRefresh == null ? null : () => onRefresh!.call(),
            ),
            const SizedBox(height: 10),
            DesktopQuickActionButton(
              icon: Icons.logout,
              label: t('تسجيل الخروج', 'Logout'),
              onPressed: onLogout,
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopCaptainInfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _DesktopCaptainInfoCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.maslakiTokens.cardPrimary.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: context.maslakiTokens.secondaryAccent.withValues(alpha: 0.24),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: context.maslakiTokens.primaryAccent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: context.maslakiTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: context.maslakiTokens.textPrimary.withValues(
                      alpha: 0.68,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum TaxiCaptainDashboardTab { rides, dashboard, profile }

enum TaxiCaptainDashboardIntent {
  defaultHome,
  newTrips,
  currentTrips,
  completedTrips,
  cancelledTrips,
  earnings,
  reports,
  profile,
  tripDetails,
}

/// الشاشة الرئيسية لتجربة كابتن التاكسي، وتشمل الخريطة، الرحلات، اللوحة،
/// والملف الشخصي ضمن shell واحد.
class TaxiCaptainDashboardScreen extends ConsumerStatefulWidget {
  const TaxiCaptainDashboardScreen({
    super.key,
    this.initialTab = TaxiCaptainDashboardTab.rides,
    this.initialIntent = TaxiCaptainDashboardIntent.defaultHome,
    this.initialRideId,
  });

  final TaxiCaptainDashboardTab initialTab;
  final TaxiCaptainDashboardIntent initialIntent;
  final int? initialRideId;

  @override
  ConsumerState<TaxiCaptainDashboardScreen> createState() =>
      _TaxiCaptainDashboardScreenState();
}

class _TaxiCaptainDashboardScreenState
    extends ConsumerState<TaxiCaptainDashboardScreen>
    with WidgetsBindingObserver {
  static const _center = LatLng(33.19302, 44.62071);

  final _mapController = MapController();
  late final TaxiApi _api;
  late final TaxiRouteService _routeService;
  Timer? _ticker;
  StreamSubscription<TaxiLiveEvent>? _streamSub;
  StreamSubscription<Position>? _positionSubscription;
  Timer? _streamReconnectTimer;
  late final VoidCallback _sessionRecoveryListener;
  bool _recoveryResyncInFlight = false;
  bool _tickInFlight = false;
  bool _locationStreamStarting = false;
  bool _locationPublishInFlight = false;
  Position? _latestCaptainPosition;
  Position? _pendingCaptainPosition;
  Position? _lastPublishedCaptainPosition;
  DateTime? _lastCaptainLocationPublishAt;

  bool _loading = true;
  bool _sending = false;
  bool _online = true;
  bool _streamConnected = false;
  bool _followMe = true;
  bool _routeLoading = false;
  bool _lifecycleResumed = true;
  int _tab = 0;
  int _tickCounter = 0;
  int _streamReconnectAttempt = 0;
  int? _lastStreamEventId;
  String _period = 'day';
  String? _dashboardHistoryFilterStatus;
  int? _focusedRideId;
  Map<String, dynamic>? _focusedRideSnapshot;
  bool _focusedRideUnavailable = false;
  bool _initialIntentApplied = false;

  String? _error;
  DateTime? _lastSync;
  DateTime? _lastRouteAt;
  DateTime? _lastRealtimeRefreshAt;

  LatLng? _captainPoint;
  LatLng? _lastRouteFrom;
  LatLng? _lastRouteTo;
  List<LatLng> _routePoints = const [];
  Map<String, dynamic>? _currentRideEnvelope;
  List<Map<String, dynamic>> _nearby = const [];
  Map<String, dynamic>? _dashboard;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _subscription;
  String _t(String ar, String en) =>
      context.localizedText(ar: _repairTaxiCaptainArabicLabel(ar, en), en: en);

  void _setTab(int tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
  }

  String _intentTitle(TaxiCaptainDashboardIntent intent) {
    switch (intent) {
      case TaxiCaptainDashboardIntent.defaultHome:
        return _t('واجهة كابتن التكسي', 'Taxi Captain Interface');
      case TaxiCaptainDashboardIntent.newTrips:
        return _t('الرحلات الجديدة', 'New trips');
      case TaxiCaptainDashboardIntent.currentTrips:
        return _t('الرحلات الحالية', 'Current trips');
      case TaxiCaptainDashboardIntent.completedTrips:
        return _t('الرحلات المكتملة', 'Completed trips');
      case TaxiCaptainDashboardIntent.cancelledTrips:
        return _t('الرحلات الملغاة', 'Cancelled trips');
      case TaxiCaptainDashboardIntent.earnings:
        return _t('الأرباح', 'Earnings');
      case TaxiCaptainDashboardIntent.reports:
        return _t('التقارير', 'Reports');
      case TaxiCaptainDashboardIntent.profile:
        return _t('الملف الشخصي', 'Profile');
      case TaxiCaptainDashboardIntent.tripDetails:
        return _t('تفاصيل الرحلة', 'Trip details');
    }
  }

  String _intentSubtitle(TaxiCaptainDashboardIntent intent) {
    switch (intent) {
      case TaxiCaptainDashboardIntent.defaultHome:
        return _t(
          'إدارة الرحلات والمتابعة اللحظية',
          'Trips management and live tracking',
        );
      case TaxiCaptainDashboardIntent.newTrips:
        return _t(
          'طلبات جديدة بانتظار العرض أو الرفض.',
          'New requests waiting for offer or decline.',
        );
      case TaxiCaptainDashboardIntent.currentTrips:
        return _t(
          'رحلاتك النشطة وخط سير التنفيذ الحالي.',
          'Your active rides and current execution route.',
        );
      case TaxiCaptainDashboardIntent.completedTrips:
        return _t(
          'سجل الرحلات المكتملة ضمن الفترة المحددة.',
          'History of completed rides for the selected period.',
        );
      case TaxiCaptainDashboardIntent.cancelledTrips:
        return _t(
          'سجل الرحلات الملغاة وأسباب الإلغاء.',
          'History of cancelled rides and cancellation reasons.',
        );
      case TaxiCaptainDashboardIntent.earnings:
        return _t(
          'ملخص الأرباح اليومية والأسبوعية والشهرية.',
          'Daily, weekly, and monthly earnings summary.',
        );
      case TaxiCaptainDashboardIntent.reports:
        return _t(
          'تحليل الأداء وسجل الرحلات التفصيلي.',
          'Performance analytics and detailed ride history.',
        );
      case TaxiCaptainDashboardIntent.profile:
        return _t(
          'بيانات الحساب والمركبة وحالة الاشتراك.',
          'Account, vehicle details, and subscription status.',
        );
      case TaxiCaptainDashboardIntent.tripDetails:
        return _t(
          'فتح رحلة محددة مباشرة عبر معرف الرحلة.',
          'Open a specific ride directly by ride ID.',
        );
    }
  }

  String _pageTitle() {
    if (widget.initialIntent != TaxiCaptainDashboardIntent.defaultHome) {
      return _intentTitle(widget.initialIntent);
    }
    if (_tab == TaxiCaptainDashboardTab.rides.index) {
      return _intentTitle(TaxiCaptainDashboardIntent.currentTrips);
    }
    if (_tab == TaxiCaptainDashboardTab.dashboard.index) {
      return _intentTitle(TaxiCaptainDashboardIntent.reports);
    }
    return _intentTitle(TaxiCaptainDashboardIntent.profile);
  }

  String _pageSubtitle() {
    if (widget.initialIntent != TaxiCaptainDashboardIntent.defaultHome) {
      return _intentSubtitle(widget.initialIntent);
    }
    if (_tab == TaxiCaptainDashboardTab.rides.index) {
      return _intentSubtitle(TaxiCaptainDashboardIntent.currentTrips);
    }
    if (_tab == TaxiCaptainDashboardTab.dashboard.index) {
      return _intentSubtitle(TaxiCaptainDashboardIntent.reports);
    }
    return _intentSubtitle(TaxiCaptainDashboardIntent.profile);
  }

  Future<void> _replaceCaptainView(
    TaxiCaptainDashboardIntent intent, {
    int? rideId,
  }) async {
    final sameIntent = widget.initialIntent == intent;
    final sameRideId = (widget.initialRideId ?? 0) == (rideId ?? 0);
    if (sameIntent && sameRideId) {
      if (!mounted) return;
      setState(() => _applyIntentToState(intent));
      if (rideId != null && rideId > 0) {
        await _focusRideById(rideId, showUnavailableMessage: true);
      }
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => TaxiCaptainDashboardScreen(
          initialIntent: intent,
          initialRideId: rideId,
        ),
      ),
    );
  }

  Future<void> _switchDashboardPeriod(String period) async {
    final didChange = _period != period;
    if (_tab != 1 || didChange) {
      setState(() {
        _tab = 1;
        _period = period;
      });
    }
    if (didChange || _dashboard == null) {
      await _refreshMeta();
    }
  }

  void _applyIntentToState(TaxiCaptainDashboardIntent intent) {
    switch (intent) {
      case TaxiCaptainDashboardIntent.defaultHome:
        break;
      case TaxiCaptainDashboardIntent.newTrips:
      case TaxiCaptainDashboardIntent.currentTrips:
      case TaxiCaptainDashboardIntent.tripDetails:
        _tab = TaxiCaptainDashboardTab.rides.index;
        _dashboardHistoryFilterStatus = null;
        break;
      case TaxiCaptainDashboardIntent.completedTrips:
        _tab = TaxiCaptainDashboardTab.dashboard.index;
        _period = 'all';
        _dashboardHistoryFilterStatus = 'completed';
        break;
      case TaxiCaptainDashboardIntent.cancelledTrips:
        _tab = TaxiCaptainDashboardTab.dashboard.index;
        _period = 'all';
        _dashboardHistoryFilterStatus = 'cancelled';
        break;
      case TaxiCaptainDashboardIntent.earnings:
        _tab = TaxiCaptainDashboardTab.dashboard.index;
        _period = 'month';
        _dashboardHistoryFilterStatus = null;
        break;
      case TaxiCaptainDashboardIntent.reports:
        _tab = TaxiCaptainDashboardTab.dashboard.index;
        _period = 'all';
        _dashboardHistoryFilterStatus = null;
        break;
      case TaxiCaptainDashboardIntent.profile:
        _tab = TaxiCaptainDashboardTab.profile.index;
        _dashboardHistoryFilterStatus = null;
        break;
    }
  }

  void _applyIntentPreset() {
    _applyIntentToState(widget.initialIntent);
  }

  Future<void> _applyInitialIntent() async {
    if (_initialIntentApplied) return;
    _initialIntentApplied = true;
    final rideId = widget.initialRideId;
    final intent = widget.initialIntent;
    if (intent == TaxiCaptainDashboardIntent.tripDetails &&
        rideId != null &&
        rideId > 0) {
      await _focusRideById(rideId, showUnavailableMessage: true);
      return;
    }
    if (rideId != null && rideId > 0) {
      await _focusRideById(rideId, showUnavailableMessage: true);
    }
  }

  Future<void> _focusRideById(
    int rideId, {
    bool showUnavailableMessage = false,
  }) async {
    if (rideId <= 0) return;
    if (!mounted) return;
    setState(() {
      _tab = TaxiCaptainDashboardTab.rides.index;
      _focusedRideId = rideId;
      _focusedRideUnavailable = false;
    });

    final activeRideId = _asInt(_ride?['id']);
    if (activeRideId == rideId) {
      _moveMapToRide(_ride);
      setState(() => _focusedRideSnapshot = null);
      return;
    }

    final nearbyMatch = _nearby.where((item) => _asInt(item['id']) == rideId);
    if (nearbyMatch.isNotEmpty) {
      _moveMapToRide(nearbyMatch.first);
      setState(() => _focusedRideSnapshot = null);
      return;
    }

    try {
      final details = await _api.getRideDetails(rideId);
      final ride = details['ride'];
      if (ride is Map && mounted) {
        final parsedRide = Map<String, dynamic>.from(ride);
        _moveMapToRide(parsedRide);
        setState(() {
          _focusedRideSnapshot = parsedRide;
          _focusedRideUnavailable = false;
        });
        return;
      }
    } catch (_) {
      // Fallback below will re-check from fresh tick before showing not found.
    }

    await _tick(full: true);
    if (!mounted) return;
    final refreshedActiveRideId = _asInt(_ride?['id']);
    final refreshedNearbyFound = _nearby.any(
      (item) => _asInt(item['id']) == rideId,
    );
    if (refreshedActiveRideId == rideId || refreshedNearbyFound) {
      setState(() {
        _focusedRideSnapshot = null;
        _focusedRideUnavailable = false;
      });
      return;
    }

    setState(() {
      _focusedRideSnapshot = null;
      _focusedRideUnavailable = true;
    });
    if (showUnavailableMessage) {
      _snack(
        _t(
          'لم نتمكن من العثور على الرحلة المطلوبة حالياً. تم تحديث البيانات.',
          'Requested ride is not available right now. Data has been refreshed.',
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionRecoveryListener = _handleSessionRecovery;
    SessionRecoveryBus.instance.addListener(_sessionRecoveryListener);
    _applyIntentPreset();
    if (widget.initialIntent == TaxiCaptainDashboardIntent.defaultHome) {
      _tab = widget.initialTab.index;
    }
    final incomingRideId = widget.initialRideId;
    if (incomingRideId != null && incomingRideId > 0) {
      _focusedRideId = incomingRideId;
    }
    _api = ref.read(taxiCaptainApiProvider);
    _routeService = ref.read(taxiCaptainRouteServiceProvider);
    Future.microtask(_bootstrap);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SessionRecoveryBus.instance.removeListener(_sessionRecoveryListener);
    _ticker?.cancel();
    _streamSub?.cancel();
    _stopCaptainLocationStream();
    _streamReconnectTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleResumed = state == AppLifecycleState.resumed;
    if (_lifecycleResumed) {
      unawaited(_tick(full: true));
    } else {
      _stopCaptainLocationStream();
    }
  }

  /// Re-syncs the captain dashboard after a silent session recovery.
  ///
  /// Recovery is not a logout: the active ride, its offers, the route points
  /// and the presence ticker must all survive it. Clearing them used to drop
  /// the captain out of an in-progress ride and lose tracking, so this path
  /// only re-arms the stream and refreshes in place.
  void _handleSessionRecovery() {
    if (!mounted) return;
    // Duplicate recovery ticks must not stack streams or refresh bursts.
    if (_recoveryResyncInFlight) return;
    _recoveryResyncInFlight = true;
    // The periodic ticker keeps presence alive; only re-arm it if a previous
    // teardown left it cancelled.
    _ticker ??= Timer.periodic(const Duration(seconds: 10), (_) async {
      await _tick();
      _tickCounter++;
      if (_tickCounter % 6 == 0) await _refreshMeta();
    });
    _connectStream();
    unawaited(
      _tick(full: true).whenComplete(() => _recoveryResyncInFlight = false),
    );
  }

  /// يحمل بيانات الكابتن، الرحلات الحالية، والـ meta اللازمة لبناء اللوحة.
  Future<void> _bootstrap() async {
    if (!mounted) return;
    await _refreshMeta();
    if (!mounted) return;
    await _tick(full: true);
    if (!mounted) return;
    await _applyInitialIntent();
    if (!mounted) return;
    _connectStream();
    _ticker = Timer.periodic(const Duration(seconds: 10), (_) async {
      await _tick();
      _tickCounter++;
      if (_tickCounter % 6 == 0) await _refreshMeta();
    });
  }

  /// ينعش البيانات الخفيفة التي تتغير كثيراً بدون إعادة بناء كل الصفحة.
  Future<void> _refreshMeta() async {
    try {
      final result = await Future.wait([
        _api.getCaptainDashboard(period: _period, limit: 80),
        _api.getCaptainProfile(),
        _api.getCaptainSubscription(),
      ]);
      if (!mounted) return;
      setState(() {
        _dashboard = result[0];
        _profile = result[1];
        _subscription = result[2];
        _error = null;
        _lastSync = DateTime.now();
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _error = _err(e));
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = _t(
          'تعذر تحديث بيانات الكابتن',
          'Failed to refresh captain profile.',
        ),
      );
    }
  }

  Future<void> _tick({bool full = false}) async {
    if (!mounted || !_lifecycleResumed || _tickInFlight) return;
    _tickInFlight = true;
    if (_locked && !full) {
      setState(() {
        _loading = false;
        _routePoints = const [];
      });
      _tickInFlight = false;
      return;
    }

    try {
      final pos = _latestCaptainPosition ?? await _position();
      if (pos != null) _captainPoint = LatLng(pos.latitude, pos.longitude);

      if (_online && pos != null) {
        final p = await _api.upsertCaptainPresence(
          isOnline: true,
          latitude: pos.latitude,
          longitude: pos.longitude,
          headingDeg: _sanitizeHeading(pos.heading),
          speedKmh: _sanitizeSpeed(pos.speed),
          accuracyM: pos.accuracy,
          radiusM: 15000,
        );
        _nearby = _toMapList(p['nearbyRequests']);
      }

      _currentRideEnvelope = await _api.getCurrentRideForCaptain();
      unawaited(_refreshCaptainLocationStream());

      final focusedRideId = _focusedRideId;
      if (focusedRideId != null && focusedRideId > 0) {
        final activeRideId = _asInt(_ride?['id']);
        final nearbyHasFocused = _nearby.any(
          (item) => _asInt(item['id']) == focusedRideId,
        );
        if (activeRideId == focusedRideId || nearbyHasFocused) {
          _focusedRideSnapshot = null;
          _focusedRideUnavailable = false;
        }
      }

      if (_followMe && _captainPoint != null) {
        _mapController.move(_captainPoint!, 16.0);
      }

      await _refreshRoutePolyline();

      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
        _lastSync = DateTime.now();
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _err(e);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _t(
          'تعذر تحديث بيانات الرحلات',
          'Failed to refresh rides data',
        );
      });
    } finally {
      _tickInFlight = false;
    }
  }

  bool _shouldPublishCaptainPosition(Position position) {
    final previous = _lastPublishedCaptainPosition;
    if (previous == null) return true;
    final moved = trackingDistanceMeters(
      LatLng(previous.latitude, previous.longitude),
      LatLng(position.latitude, position.longitude),
    );
    final headingChanged = shortestTrackingHeadingDelta(
      previous.heading.isFinite ? previous.heading : 0,
      position.heading.isFinite ? position.heading : 0,
    ).abs();
    final heartbeatDue =
        _lastCaptainLocationPublishAt == null ||
        DateTime.now().difference(_lastCaptainLocationPublishAt!) >=
            const Duration(seconds: 10);
    return moved >= 4 || headingChanged >= 15 || heartbeatDue;
  }

  Future<void> _enqueueCaptainPosition(Position position) async {
    _latestCaptainPosition = position;
    _pendingCaptainPosition = position;
    if (_locationPublishInFlight) return;
    _locationPublishInFlight = true;
    try {
      while (_pendingCaptainPosition != null && mounted) {
        final next = _pendingCaptainPosition!;
        _pendingCaptainPosition = null;
        if (!_shouldPublishCaptainPosition(next)) continue;
        final rideId = _asInt(_ride?['id']);
        final rideStatus = '${_ride?['status'] ?? ''}';
        if (rideId == null ||
            !canPublishTaxiRideLocation(
              lifecycleResumed: _lifecycleResumed,
              permissionGranted: true,
              assigned: true,
              status: rideStatus,
            )) {
          break;
        }
        await _api.updateRideLocation(
          rideId: rideId,
          latitude: next.latitude,
          longitude: next.longitude,
          headingDeg: _sanitizeHeading(next.heading),
          speedKmh: _sanitizeSpeed(next.speed),
          accuracyM: next.accuracy,
        );
        _lastPublishedCaptainPosition = next;
        _lastCaptainLocationPublishAt = DateTime.now();
      }
    } catch (_) {
      // The dashboard/realtime stream remains available and the next sample
      // retries the latest location without stacking requests.
    } finally {
      _locationPublishInFlight = false;
      if (_pendingCaptainPosition != null && mounted) {
        unawaited(_enqueueCaptainPosition(_pendingCaptainPosition!));
      }
    }
  }

  Future<void> _refreshCaptainLocationStream() async {
    final rideId = _asInt(_ride?['id']);
    final rideStatus = '${_ride?['status'] ?? ''}';
    final shouldRun =
        mounted &&
        _lifecycleResumed &&
        _online &&
        rideId != null &&
        canPublishTaxiRideLocation(
          lifecycleResumed: _lifecycleResumed,
          permissionGranted: true,
          assigned: true,
          status: rideStatus,
        );
    if (!shouldRun) {
      _stopCaptainLocationStream();
      return;
    }
    if (_positionSubscription != null || _locationStreamStarting) return;
    _locationStreamStarting = true;
    try {
      final permissionService = ref.read(locationPermissionServiceProvider);
      var status = await permissionService.getStatus();
      if (!status.serviceEnabled) return;
      if (!status.isGranted) {
        status = await permissionService.requestPermission();
      }
      if (!status.isGranted || !_lifecycleResumed || !_online) return;
      _positionSubscription =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 3,
            ),
          ).listen(
            (position) {
              if (!mounted) return;
              final point = LatLng(position.latitude, position.longitude);
              if (_followMe) {
                try {
                  _mapController.move(point, 16);
                } catch (_) {
                  // The map can be detached while changing dashboard tabs.
                }
              }
              unawaited(_enqueueCaptainPosition(position));
            },
            onError: (_) {
              _positionSubscription?.cancel();
              _positionSubscription = null;
            },
          );
    } catch (_) {
      _stopCaptainLocationStream();
    } finally {
      _locationStreamStarting = false;
    }
  }

  void _stopCaptainLocationStream() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _pendingCaptainPosition = null;
  }

  /// يحدث polyline المسار الحالي بين نقاط الرحلة لتتبعها على الخريطة.
  Future<void> _refreshRoutePolyline({bool force = false}) async {
    final target = _resolveCaptainRouteTarget();
    if (target == null) {
      if (_routePoints.isNotEmpty && mounted) {
        setState(() => _routePoints = const []);
      }
      return;
    }

    final from = target.$1;
    final to = target.$2;
    final now = DateTime.now();

    if (!force &&
        _lastRouteFrom != null &&
        _lastRouteTo != null &&
        _lastRouteAt != null) {
      final movedFrom = _routeService.distanceMeters(_lastRouteFrom!, from);
      final movedTo = _routeService.distanceMeters(_lastRouteTo!, to);
      final age = now.difference(_lastRouteAt!);
      if (movedFrom < 45 && movedTo < 30 && age < const Duration(seconds: 16)) {
        return;
      }
    }

    if (!force && _routeLoading) return;

    if (mounted) {
      setState(() => _routeLoading = true);
    } else {
      _routeLoading = true;
    }

    try {
      final points = await _routeService.fetchDrivingRoute(from: from, to: to);
      if (!mounted) return;
      setState(() {
        _routePoints = points;
        _lastRouteFrom = from;
        _lastRouteTo = to;
        _lastRouteAt = now;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _routePoints = [from, to];
        _lastRouteFrom = from;
        _lastRouteTo = to;
        _lastRouteAt = now;
      });
    } finally {
      if (mounted) {
        setState(() => _routeLoading = false);
      } else {
        _routeLoading = false;
      }
    }
  }

  (LatLng, LatLng)? _resolveCaptainRouteTarget() {
    final ride = _ride ?? _focusedRideSnapshot;
    if (ride == null || _captainPoint == null) return null;

    final status = _str(ride['status']);
    final pickup = _latLng(ride['pickup']);
    final dropoff = _latLng(ride['dropoff']);

    if ((status == 'captain_assigned' || status == 'captain_arriving') &&
        pickup != null) {
      return (_captainPoint!, pickup);
    }
    if (status == 'ride_started' && dropoff != null) {
      return (_captainPoint!, dropoff);
    }
    if (_ride == null && pickup != null && dropoff != null) {
      return (pickup, dropoff);
    }
    return null;
  }

  void _moveMapToRide(Map<String, dynamic>? ride) {
    if (ride == null) return;
    final pickup = _latLng(ride['pickup']);
    final dropoff = _latLng(ride['dropoff']);
    final target = pickup ?? dropoff;
    if (target == null) return;
    try {
      _mapController.move(target, 16.2);
    } catch (_) {
      // Ignore map controller transient errors while first frame is mounting.
    }
  }

  Future<void> _openInWaze({
    required LatLng destination,
    required String targetLabel,
  }) async {
    try {
      await _routeService.openWazeNavigation(destination);
    } catch (_) {
      _snack(
        _t(
          'تعذر فتح تطبيق الخرائط لـ $targetLabel',
          'Unable to open maps app for $targetLabel',
        ),
      );
    }
  }

  void _connectStream() {
    _streamSub?.cancel();
    _streamReconnectTimer?.cancel();
    _streamSub = _api
        .streamEvents(lastEventId: _lastStreamEventId)
        .listen(
          (event) {
            if (!mounted) return;

            if (event.event == 'connected' || event.event == 'replayed') {
              _streamReconnectAttempt = 0;
              setState(() {
                _streamConnected = true;
                _lastSync = DateTime.now();
              });
              unawaited(_tick(full: true));
              unawaited(_refreshMeta());
              return;
            }

            if (event.event == 'resync_required') {
              _lastStreamEventId = _asInt(event.data['latestEventId']);
              setState(() {
                _streamConnected = true;
                _lastSync = DateTime.now();
              });
              _refreshFromRealtime(force: true);
              return;
            }

            if (event.event == 'heartbeat') {
              setState(() {
                _streamConnected = true;
                _lastSync = DateTime.now();
              });
              return;
            }

            if (!_acceptStreamEventId(event.eventId)) return;

            if (event.event == 'taxi_location_update') {
              _applyRealtimeLocation(event.data);
              return;
            }

            if (event.event == 'taxi_ride_requested' ||
                event.event == 'taxi_new_request') {
              unawaited(_showIncomingRideAlert(event));
              _snack(_t('وصل طلب تكسي جديد', 'New taxi request arrived'));
              _refreshFromRealtime(force: true);
              return;
            }

            if (event.event.startsWith('taxi_') &&
                event.event != 'taxi_location_update') {
              _refreshFromRealtime();
              return;
            }

            _refreshFromRealtime();
          },
          onError: (_) {
            if (!mounted) return;
            setState(() => _streamConnected = false);
            _scheduleStreamReconnect();
          },
          onDone: () {
            if (!mounted) return;
            setState(() => _streamConnected = false);
            _scheduleStreamReconnect();
          },
        );
  }

  bool _acceptStreamEventId(int? eventId) {
    if (eventId == null || eventId <= 0) return true;
    if (_lastStreamEventId != null && eventId <= _lastStreamEventId!) {
      return false;
    }
    _lastStreamEventId = eventId;
    return true;
  }

  Future<void> _showIncomingRideAlert(TaxiLiveEvent event) async {
    final rideId =
        _asInt(event.data['rideId']) ??
        _asInt((event.data['ride'] as Map?)?['id']);
    try {
      await ref
          .read(localNotificationsProvider)
          .showRaw(
            title: _t('طلب تكسي جديد', 'New taxi request'),
            body: _t(
              'يوجد طلب رحلة جديد بانتظارك',
              'A new ride request is waiting for you',
            ),
            rideId: rideId,
            notificationId: event.eventId,
            type: event.event,
            target: 'taxi_ride_requested',
            targetModule: 'taxi',
            roleScope: 'taxi_captain',
            requiresAction: true,
          );
    } catch (_) {
      // The in-app banner and realtime refresh remain available if local
      // notification permission is unavailable.
    }
  }

  void _refreshFromRealtime({bool force = false}) {
    final now = DateTime.now();
    if (!force && _lastRealtimeRefreshAt != null) {
      final elapsed = now.difference(_lastRealtimeRefreshAt!);
      if (elapsed < const Duration(milliseconds: 900)) {
        return;
      }
    }
    _lastRealtimeRefreshAt = now;
    unawaited(_tick(full: true));
    unawaited(_refreshMeta());
  }

  void _applyRealtimeLocation(Map<String, dynamic> data) {
    final rideId = _asInt(data['rideId']);
    final activeRideId = _asInt(_ride?['id']);
    if (activeRideId != null && rideId != null && activeRideId != rideId) {
      return;
    }

    final location = data['location'] is Map
        ? Map<String, dynamic>.from(data['location'] as Map)
        : null;
    final point = _latLng(location);
    if (point == null || !mounted) return;

    setState(() {
      _streamConnected = true;
      _lastSync = DateTime.now();
      _captainPoint = point;
      if (_currentRideEnvelope != null && location != null) {
        _currentRideEnvelope = {
          ..._currentRideEnvelope!,
          'latestLocation': location,
        };
      }
    });
    unawaited(_refreshRoutePolyline());
  }

  void _scheduleStreamReconnect() {
    if (!mounted) return;
    if (_streamReconnectTimer?.isActive == true) return;

    _streamReconnectAttempt = (_streamReconnectAttempt + 1).clamp(1, 6);
    final delaySeconds = switch (_streamReconnectAttempt) {
      1 => 2,
      2 => 4,
      3 => 8,
      4 => 12,
      5 => 20,
      _ => 30,
    };

    _streamReconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!mounted) return;
      _connectStream();
    });
  }

  Future<Position?> _position() async {
    if (!_lifecycleResumed) return null;
    final status = await ref
        .read(locationPermissionServiceProvider)
        .getStatus();
    if (!status.serviceEnabled) return null;
    final requested = await ref
        .read(locationPermissionServiceProvider)
        .requestPermission();
    if (!requested.isGranted) {
      return null;
    }
    return Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.bestForNavigation,
    );
  }

  Future<void> _setOnline(bool value) async {
    setState(() => _online = value);
    if (!value) {
      _stopCaptainLocationStream();
      final p = _captainPoint ?? _center;
      setState(() => _routePoints = const []);
      await _api.upsertCaptainPresence(
        isOnline: false,
        latitude: p.latitude,
        longitude: p.longitude,
        radiusM: 15000,
      );
    } else {
      await _tick(full: true);
      unawaited(_refreshCaptainLocationStream());
    }
  }

  Future<void> _advance(String action) async {
    if (_locked) {
      _snack(
        _t(
          'الاشتراك منتهي. اطلب تسديد الاشتراك.',
          'Subscription expired. Request payment first.',
        ),
      );
      return;
    }
    final rideId = _asInt(_ride?['id']);
    if (rideId == null) return;
    setState(() => _sending = true);
    try {
      if (action == 'arrive') await _api.markArrived(rideId);
      if (action == 'start') await _api.startRide(rideId);
      if (action == 'complete') {
        await _api.completeRide(rideId);
        if (mounted) {
          setState(() {
            _tab = TaxiCaptainDashboardTab.rides.index;
            _focusedRideId = null;
            _focusedRideSnapshot = null;
            _focusedRideUnavailable = false;
          });
        }
      }
      await _tick(full: true);
    } on DioException catch (e) {
      _snack(_err(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// إلغاء الكابتن للرحلة — مسموح فقط قبل التوجه إلى الزبون (captain_assigned).
  Future<void> _cancelAssignedRide() async {
    final rideId = _asInt(_ride?['id']);
    if (rideId == null || _sending) return;
    final reason = await showTaxiCancelReasonSheet(context, isCaptain: true);
    if (reason == null || !mounted) return;
    setState(() => _sending = true);
    try {
      await _api.cancelRideByCaptain(
        rideId,
        reasonCode: reason.code,
        reasonText: reason.text,
      );
      await _tick(full: true);
      if (mounted) _snack(_t('تم إلغاء الرحلة.', 'Ride cancelled.'));
    } on DioException catch (e) {
      _snack(_err(e));
      await _tick(full: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// مخرج السلامة للكابتن بعد التوجه — ينشئ تذكرة عاجلة دون إلغاء الرحلة.
  Future<void> _raiseCaptainEmergency() async {
    final rideId = _asInt(_ride?['id']);
    if (rideId == null || _sending) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(_t('مساعدة / حالة طارئة', 'Help / Emergency')),
          content: Text(
            _t(
              'سيتم فتح تذكرة عاجلة وإبلاغ الدعم فوراً. لن تُلغى الرحلة تلقائياً؛ سيتواصل معك فريق مسلكي.',
              'An urgent ticket will be opened and support notified immediately. The ride is not auto-cancelled; the Maslaki team will contact you.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(_t('تراجع', 'Back')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(_t('إرسال طلب المساعدة', 'Send help request')),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _sending = true);
    try {
      await _api.raiseRideEmergency(rideId);
      if (mounted) {
        _snack(
          _t('تم إرسال طلب المساعدة للدعم.', 'Help request sent to support.'),
        );
      }
    } on DioException catch (e) {
      _snack(_err(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _requestCashPayment() async {
    setState(() => _sending = true);
    try {
      await _api.requestCaptainCashPayment();
      await _refreshMeta();
      _snack(
        _t('تم إرسال طلب التسديد للإدارة', 'Payment request sent to admin'),
      );
    } on DioException catch (e) {
      _snack(_err(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _submitBid(Map<String, dynamic> ride) async {
    if (_locked) {
      _snack(
        _t(
          'الاشتراك منتهي. اطلب التسديد أولًا.',
          'Subscription expired. Request payment first.',
        ),
      );
      return;
    }
    final rideId = _asInt(ride['id']);
    if (rideId == null) return;

    final l10n = context.l10n;
    final nonAvailable = _t('غير متوفر', 'Not available');
    final baseFare = _asInt(ride['proposedFareIqd']);
    final fareCtrl = TextEditingController(
      text: baseFare != null && baseFare > 0 ? '$baseFare' : '',
    );
    final etaCtrl = TextEditingController(text: '8');
    final noteCtrl = TextEditingController();
    final scrollCoordinator = FormScrollCoordinator();

    try {
      final ok = await showMaslakiBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          final fieldErrors = <String, String>{};
          String? formError;
          var submitting = false;

          Future<void> submit(StateSetter setModalState) async {
            if (submitting) return;

            final fare = tryParseLocalizedInt(fareCtrl.text.trim());
            final etaText = etaCtrl.text.trim();
            final eta = etaText.isEmpty ? null : tryParseLocalizedInt(etaText);
            final nextErrors = <String, String>{};

            if (fare == null || fare <= 0) {
              nextErrors['offeredFareIqd'] = resolveFormFieldError(
                l10n: l10n,
                field: 'offeredFareIqd',
                code: 'INVALID_NUMBER',
                fieldLabel: l10n.mapPageSuggestedFareLabel,
              );
            }
            if (etaText.isNotEmpty && (eta == null || eta < 1 || eta > 180)) {
              nextErrors['etaMinutes'] = resolveFormFieldError(
                l10n: l10n,
                field: 'etaMinutes',
                code: 'INVALID_NUMBER',
                fieldLabel: l10n.taxiCaptainOfferEtaLabel,
              );
            }

            if (nextErrors.isNotEmpty) {
              setModalState(() {
                fieldErrors
                  ..clear()
                  ..addAll(nextErrors);
                formError = l10n.validationReviewRequiredFields;
              });
              await scrollCoordinator.focusFirstError(const [
                'offeredFareIqd',
                'etaMinutes',
              ]);
              return;
            }

            setModalState(() {
              submitting = true;
              fieldErrors.clear();
              formError = null;
            });

            try {
              await _api.createBid(
                rideId: rideId,
                offeredFareIqd: fare!,
                etaMinutes: eta,
                note: noteCtrl.text.trim(),
              );
              if (!sheetContext.mounted) return;
              Navigator.pop(sheetContext, true);
            } on DioException catch (e) {
              final parsed = parseBackendFieldErrors(e);
              final backendErrors = <String, String>{};
              if (parsed.hasAnyErrors) {
                for (final entry in parsed.fieldCodes.entries) {
                  if (entry.key == '_form') continue;
                  final fieldLabel = switch (entry.key) {
                    'offeredFareIqd' => l10n.mapPageSuggestedFareLabel,
                    'etaMinutes' => l10n.taxiCaptainOfferEtaLabel,
                    'note' => l10n.mapPageOptionalNote,
                    _ => null,
                  };
                  backendErrors[entry.key] = resolveFormFieldError(
                    l10n: l10n,
                    field: entry.key,
                    code: entry.value,
                    fieldLabel: fieldLabel,
                  );
                }
              }
              setModalState(() {
                submitting = false;
                if (backendErrors.isNotEmpty) {
                  fieldErrors
                    ..clear()
                    ..addAll(backendErrors);
                  formError = resolveFormLevelError(
                    l10n,
                    code: parsed.formCode,
                    fallback: l10n.validationReviewRequiredFields,
                  );
                } else {
                  formError = _err(e);
                }
              });
              if (backendErrors.isNotEmpty) {
                await scrollCoordinator.focusFirstError(const [
                  'offeredFareIqd',
                  'etaMinutes',
                  'note',
                ]);
              }
            } catch (_) {
              setModalState(() {
                submitting = false;
                formError = l10n.errorsServerFailure;
              });
            }
          }

          void applyQuickFare(StateSetter setModalState, int value) {
            fareCtrl.text = value.toString();
            setModalState(() {
              fieldErrors.remove('offeredFareIqd');
              formError = null;
            });
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.84,
            minChildSize: 0.58,
            maxChildSize: 0.98,
            builder: (context, scrollController) {
              return StatefulBuilder(
                builder: (context, setModalState) {
                  final currentFare =
                      tryParseLocalizedInt(fareCtrl.text.trim()) ??
                      baseFare ??
                      0;
                  final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
                  return Material(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: bottomInset),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: Row(
                              children: [
                                const Icon(Icons.local_offer_rounded),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.taxiCaptainOfferDialogTitle,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              controller: scrollController,
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: Directionality(
                                textDirection: context.appTextDirection,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    FormErrorBanner(message: formError),
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Colors.blue.withValues(
                                          alpha: 0.08,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        '${l10n.taxiCaptainCurrentFareLabel}: ${baseFare != null && baseFare > 0 ? _money(baseFare) : nonAvailable}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        _quickFareChip(
                                          label: _t('نفس السعر', 'Same price'),
                                          onPressed:
                                              baseFare == null || baseFare <= 0
                                              ? null
                                              : () => applyQuickFare(
                                                  setModalState,
                                                  baseFare,
                                                ),
                                        ),
                                        _quickFareChip(
                                          label: '+500',
                                          onPressed: () => applyQuickFare(
                                            setModalState,
                                            (currentFare + 500)
                                                .clamp(1, 5000000)
                                                .toInt(),
                                          ),
                                        ),
                                        _quickFareChip(
                                          label: '+1000',
                                          onPressed: () => applyQuickFare(
                                            setModalState,
                                            (currentFare + 1000)
                                                .clamp(1, 5000000)
                                                .toInt(),
                                          ),
                                        ),
                                        _quickFareChip(
                                          label: '+2000',
                                          onPressed: () => applyQuickFare(
                                            setModalState,
                                            (currentFare + 2000)
                                                .clamp(1, 5000000)
                                                .toInt(),
                                          ),
                                        ),
                                        _quickFareChip(
                                          label: _t('مخصص', 'Custom'),
                                          onPressed: () => scrollCoordinator
                                              .focusNodeFor('offeredFareIqd')
                                              .requestFocus(),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    scrollCoordinator.anchor(
                                      'offeredFareIqd',
                                      TextField(
                                        controller: fareCtrl,
                                        focusNode: scrollCoordinator
                                            .focusNodeFor('offeredFareIqd'),
                                        keyboardType: TextInputType.number,
                                        textInputAction: TextInputAction.next,
                                        onChanged: (_) {
                                          if (fieldErrors.containsKey(
                                                'offeredFareIqd',
                                              ) ||
                                              formError != null) {
                                            setModalState(() {
                                              fieldErrors.remove(
                                                'offeredFareIqd',
                                              );
                                              if (fieldErrors.isEmpty) {
                                                formError = null;
                                              }
                                            });
                                          }
                                        },
                                        decoration: InputDecoration(
                                          labelText:
                                              l10n.mapPageSuggestedFareLabel,
                                          prefixIcon: const Icon(
                                            Icons.price_change_rounded,
                                          ),
                                          errorText:
                                              fieldErrors['offeredFareIqd'],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    scrollCoordinator.anchor(
                                      'etaMinutes',
                                      TextField(
                                        controller: etaCtrl,
                                        focusNode: scrollCoordinator
                                            .focusNodeFor('etaMinutes'),
                                        keyboardType: TextInputType.number,
                                        textInputAction: TextInputAction.next,
                                        onChanged: (_) {
                                          if (fieldErrors.containsKey(
                                                'etaMinutes',
                                              ) ||
                                              formError != null) {
                                            setModalState(() {
                                              fieldErrors.remove('etaMinutes');
                                              if (fieldErrors.isEmpty) {
                                                formError = null;
                                              }
                                            });
                                          }
                                        },
                                        decoration: InputDecoration(
                                          labelText:
                                              l10n.taxiCaptainOfferEtaLabel,
                                          prefixIcon: const Icon(
                                            Icons.timer_outlined,
                                          ),
                                          errorText: fieldErrors['etaMinutes'],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    scrollCoordinator.anchor(
                                      'note',
                                      TextField(
                                        controller: noteCtrl,
                                        focusNode: scrollCoordinator
                                            .focusNodeFor('note'),
                                        textInputAction: TextInputAction.done,
                                        maxLines: 3,
                                        onChanged: (_) {
                                          if (fieldErrors.containsKey('note') ||
                                              formError != null) {
                                            setModalState(() {
                                              fieldErrors.remove('note');
                                              if (fieldErrors.isEmpty) {
                                                formError = null;
                                              }
                                            });
                                          }
                                        },
                                        decoration: InputDecoration(
                                          labelText: l10n.mapPageOptionalNote,
                                          prefixIcon: const Icon(
                                            Icons.chat_bubble_outline_rounded,
                                          ),
                                          helperText: _t(
                                            'أنا قريب منك، أصل خلال 4 دقائق',
                                            'I am close, arriving in 4 minutes',
                                          ),
                                          errorText: fieldErrors['note'],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: submitting
                                          ? null
                                          : () => Navigator.pop(context, false),
                                      child: Text(l10n.commonCancel),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: submitting
                                          ? null
                                          : () => submit(setModalState),
                                      icon: submitting
                                          ? const SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.send_rounded),
                                      label: Text(
                                        submitting
                                            ? _t('جارٍ الإرسال', 'Sending')
                                            : l10n.commonSend,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      );

      if (ok == true) {
        _snack(l10n.taxiCaptainOfferSent);
        await _tick(full: true);
      }
    } finally {
      scrollCoordinator.dispose();
      fareCtrl.dispose();
      etaCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Future<void> _declineRideRequest(Map<String, dynamic> ride) async {
    if (_locked) {
      _snack(
        _t(
          'الاشتراك منتهي. اطلب التسديد أولًا.',
          'Subscription expired. Request payment first.',
        ),
      );
      return;
    }

    final rideId = _asInt(ride['id']);
    if (rideId == null || _sending) return;

    setState(() => _sending = true);
    try {
      await _api.declineRideRequest(rideId: rideId);
      _snack(
        _t(
          'تم رفض الطلب ولن يظهر لك مرة أخرى.',
          'Request declined and hidden from your queue.',
        ),
      );
      await _tick(full: true);
    } on DioException catch (e) {
      _snack(_err(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _acceptCustomerFare(Map<String, dynamic> ride) async {
    if (_locked) {
      _snack(
        _t(
          'الاشتراك منتهي. اطلب التسديد أولًا.',
          'Subscription expired. Request payment first.',
        ),
      );
      return;
    }

    final rideId = _asInt(ride['id']);
    final proposedFare = _asInt(ride['proposedFareIqd']);
    if (rideId == null ||
        proposedFare == null ||
        proposedFare <= 0 ||
        _sending) {
      return;
    }

    setState(() => _sending = true);
    try {
      await _api.acceptCustomerFare(rideId: rideId);
      _snack(
        _t(
          'تم قبول السعر. الرحلة الآن نشطة بانتظار التحرك.',
          'Customer fare accepted. The ride is now active.',
        ),
      );
      await _tick(full: true);
    } on DioException catch (e) {
      _snack(_err(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _quickFareChip({
    required String label,
    required VoidCallback? onPressed,
  }) {
    return ActionChip(
      label: Text(label),
      avatar: const Icon(Icons.flash_on_rounded, size: 18),
      onPressed: onPressed,
    );
  }

  Future<void> _openRideChatBottomSheet(int rideId) async {
    final l10n = context.l10n;
    final textCtrl = TextEditingController();
    final scrollCoordinator = FormScrollCoordinator();
    List<Map<String, dynamic>> messages = const [];
    bool sending = false;
    String? localError;
    String? composerError;

    Future<void> refresh(StateSetter setModalState) async {
      try {
        final items = await _api.listRideChat(rideId: rideId, limit: 120);
        setModalState(() {
          messages = items;
          localError = null;
        });
      } on DioException catch (e) {
        setModalState(() => localError = _err(e));
      } catch (_) {
        setModalState(
          () => localError = _t('تعذر تحميل المحادثة', 'Failed to load chat'),
        );
      }
    }

    if (!mounted) return;
    await showMaslakiBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            if (messages.isEmpty && localError == null) {
              unawaited(refresh(setModalState));
            }
            return Padding(
              padding: EdgeInsets.only(
                left: 12,
                right: 12,
                bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
                top: 6,
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.68,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.mapPageRideChatTitle,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: localError != null
                            ? Center(
                                child: Text(
                                  localError!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                              )
                            : messages.isEmpty
                            ? Center(child: Text(l10n.mapPageRideChatEmpty))
                            : ListView.builder(
                                itemCount: messages.length,
                                itemBuilder: (_, i) {
                                  final msg = messages[i];
                                  final role =
                                      _str(msg['senderRole']) ?? 'system';
                                  final senderName =
                                      _str(msg['sender']?['fullName']) ??
                                      (role == 'captain'
                                          ? l10n.commonYou
                                          : role == 'customer'
                                          ? l10n.commonCustomer
                                          : l10n.commonSystem);
                                  final text = _str(msg['messageText']) ?? '-';
                                  final mine = role == 'captain';
                                  return Align(
                                    alignment: mine
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 6),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: mine
                                            ? Colors.green.withValues(
                                                alpha: 0.14,
                                              )
                                            : context
                                                  .maslakiTokens
                                                  .surfaceSecondary,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            senderName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(text),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      if (composerError != null &&
                          composerError!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: FormErrorBanner(message: composerError),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: scrollCoordinator.anchor(
                              'messageText',
                              TextField(
                                controller: textCtrl,
                                focusNode: scrollCoordinator.focusNodeFor(
                                  'messageText',
                                ),
                                textInputAction: TextInputAction.send,
                                onChanged: (_) {
                                  if (composerError == null &&
                                      localError == null) {
                                    return;
                                  }
                                  setModalState(() {
                                    composerError = null;
                                    localError = null;
                                  });
                                },
                                onSubmitted: (_) async {
                                  final text = textCtrl.text.trim();
                                  if (sending) return;
                                  if (text.isEmpty) {
                                    setModalState(
                                      () => composerError =
                                          l10n.validationMessageRequired,
                                    );
                                    await scrollCoordinator.focusFirstError(
                                      const ['messageText'],
                                    );
                                    return;
                                  }
                                  setModalState(() => sending = true);
                                  try {
                                    await _api.sendRideChatMessage(
                                      rideId: rideId,
                                      messageText: text,
                                    );
                                    textCtrl.clear();
                                    setModalState(() => composerError = null);
                                    await refresh(setModalState);
                                  } finally {
                                    setModalState(() => sending = false);
                                  }
                                },
                                decoration: InputDecoration(
                                  hintText: l10n.mapPageWriteMessageHint,
                                  errorText: composerError,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: sending
                                ? null
                                : () async {
                                    final text = textCtrl.text.trim();
                                    if (text.isEmpty) {
                                      setModalState(
                                        () => composerError =
                                            l10n.validationMessageRequired,
                                      );
                                      await scrollCoordinator.focusFirstError(
                                        const ['messageText'],
                                      );
                                      return;
                                    }
                                    setModalState(() => sending = true);
                                    try {
                                      await _api.sendRideChatMessage(
                                        rideId: rideId,
                                        messageText: text,
                                      );
                                      textCtrl.clear();
                                      setModalState(() => composerError = null);
                                      await refresh(setModalState);
                                    } catch (_) {
                                      setModalState(() {
                                        localError =
                                            l10n.mapPageRideChatSendFailed;
                                      });
                                    } finally {
                                      setModalState(() => sending = false);
                                    }
                                  },
                            child: Text(l10n.commonSend),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    scrollCoordinator.dispose();
    textCtrl.dispose();
  }

  Future<void> _requestProfileEdit() async {
    final p = _profileMap;
    if (p == null) return;

    final l10n = context.l10n;
    final nameCtrl = TextEditingController(text: _str(p['fullName']) ?? '');
    final phoneCtrl = TextEditingController(text: _str(p['phone']) ?? '');
    final carMakeCtrl = TextEditingController(text: _str(p['carMake']) ?? '');
    final carModelCtrl = TextEditingController(text: _str(p['carModel']) ?? '');
    final noteCtrl = TextEditingController();
    final scrollCoordinator = FormScrollCoordinator();

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final fieldErrors = <String, String>{};
          String? formError;
          var submitting = false;

          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              Future<void> submit() async {
                final changes = <String, dynamic>{};
                if (nameCtrl.text.trim().isNotEmpty &&
                    nameCtrl.text.trim() != (_str(p['fullName']) ?? '')) {
                  changes['fullName'] = nameCtrl.text.trim();
                }
                if (phoneCtrl.text.trim().isNotEmpty &&
                    phoneCtrl.text.trim() != (_str(p['phone']) ?? '')) {
                  changes['phone'] = phoneCtrl.text.trim();
                }
                if (carMakeCtrl.text.trim().isNotEmpty &&
                    carMakeCtrl.text.trim() != (_str(p['carMake']) ?? '')) {
                  changes['carMake'] = carMakeCtrl.text.trim();
                }
                if (carModelCtrl.text.trim().isNotEmpty &&
                    carModelCtrl.text.trim() != (_str(p['carModel']) ?? '')) {
                  changes['carModel'] = carModelCtrl.text.trim();
                }

                if (changes.isEmpty) {
                  setDialogState(() {
                    formError = l10n.taxiCaptainProfileEditNoChanges;
                  });
                  return;
                }

                setDialogState(() {
                  submitting = true;
                  formError = null;
                  fieldErrors.clear();
                });

                try {
                  await _api.requestCaptainProfileEdit(
                    requestedChanges: changes,
                    captainNote: noteCtrl.text.trim(),
                  );
                  if (!dialogContext.mounted) return;
                  Navigator.pop(dialogContext, true);
                } on DioException catch (e) {
                  final parsed = parseBackendFieldErrors(e);
                  final backendErrors = <String, String>{};
                  if (parsed.hasAnyErrors) {
                    for (final entry in parsed.fieldCodes.entries) {
                      if (entry.key == '_form') continue;
                      final fieldLabel = switch (entry.key) {
                        'fullName' => l10n.commonName,
                        'phone' => l10n.commonPhone,
                        'carMake' => l10n.taxiCaptainCarMakeLabel,
                        'carModel' => l10n.taxiCaptainCarModelLabel,
                        _ => null,
                      };
                      backendErrors[entry.key] = resolveFormFieldError(
                        l10n: l10n,
                        field: entry.key,
                        code: entry.value,
                        fieldLabel: fieldLabel,
                      );
                    }
                  }
                  setDialogState(() {
                    submitting = false;
                    if (backendErrors.isNotEmpty) {
                      fieldErrors
                        ..clear()
                        ..addAll(backendErrors);
                      formError = resolveFormLevelError(
                        l10n,
                        code: parsed.formCode,
                        fallback: l10n.validationReviewRequiredFields,
                      );
                    } else {
                      formError = _err(e);
                    }
                  });
                  if (backendErrors.isNotEmpty) {
                    await scrollCoordinator.focusFirstError(const [
                      'fullName',
                      'phone',
                      'carMake',
                      'carModel',
                    ]);
                  }
                } catch (_) {
                  setDialogState(() {
                    submitting = false;
                    formError = l10n.errorsServerFailure;
                  });
                }
              }

              return AnimatedPadding(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
                ),
                child: AlertDialog(
                  title: Text(l10n.taxiCaptainProfileEditRequestTitle),
                  content: Directionality(
                    textDirection: context.appTextDirection,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FormErrorBanner(message: formError),
                          scrollCoordinator.anchor(
                            'fullName',
                            TextField(
                              controller: nameCtrl,
                              focusNode: scrollCoordinator.focusNodeFor(
                                'fullName',
                              ),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) {
                                if (fieldErrors.containsKey('fullName') ||
                                    formError != null) {
                                  setDialogState(() {
                                    fieldErrors.remove('fullName');
                                    if (fieldErrors.isEmpty) formError = null;
                                  });
                                }
                              },
                              decoration: InputDecoration(
                                labelText: l10n.commonName,
                                errorText: fieldErrors['fullName'],
                              ),
                            ),
                          ),
                          scrollCoordinator.anchor(
                            'phone',
                            TextField(
                              controller: phoneCtrl,
                              focusNode: scrollCoordinator.focusNodeFor(
                                'phone',
                              ),
                              textInputAction: TextInputAction.next,
                              keyboardType: TextInputType.phone,
                              onChanged: (_) {
                                if (fieldErrors.containsKey('phone') ||
                                    formError != null) {
                                  setDialogState(() {
                                    fieldErrors.remove('phone');
                                    if (fieldErrors.isEmpty) formError = null;
                                  });
                                }
                              },
                              decoration: InputDecoration(
                                labelText: l10n.commonPhone,
                                errorText: fieldErrors['phone'],
                              ),
                            ),
                          ),
                          scrollCoordinator.anchor(
                            'carMake',
                            TextField(
                              controller: carMakeCtrl,
                              focusNode: scrollCoordinator.focusNodeFor(
                                'carMake',
                              ),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) {
                                if (fieldErrors.containsKey('carMake') ||
                                    formError != null) {
                                  setDialogState(() {
                                    fieldErrors.remove('carMake');
                                    if (fieldErrors.isEmpty) formError = null;
                                  });
                                }
                              },
                              decoration: InputDecoration(
                                labelText: l10n.taxiCaptainCarMakeLabel,
                                errorText: fieldErrors['carMake'],
                              ),
                            ),
                          ),
                          scrollCoordinator.anchor(
                            'carModel',
                            TextField(
                              controller: carModelCtrl,
                              focusNode: scrollCoordinator.focusNodeFor(
                                'carModel',
                              ),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) {
                                if (fieldErrors.containsKey('carModel') ||
                                    formError != null) {
                                  setDialogState(() {
                                    fieldErrors.remove('carModel');
                                    if (fieldErrors.isEmpty) formError = null;
                                  });
                                }
                              },
                              decoration: InputDecoration(
                                labelText: l10n.taxiCaptainCarModelLabel,
                                errorText: fieldErrors['carModel'],
                              ),
                            ),
                          ),
                          TextField(
                            controller: noteCtrl,
                            textInputAction: TextInputAction.done,
                            decoration: InputDecoration(
                              labelText: l10n.mapPageOptionalNote,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: submitting
                          ? null
                          : () => Navigator.pop(dialogContext, false),
                      child: Text(l10n.commonCancel),
                    ),
                    FilledButton(
                      onPressed: submitting ? null : submit,
                      child: Text(l10n.commonSend),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );

      if (ok == true) {
        _snack(l10n.taxiCaptainProfileEditRequestSent);
      }
    } finally {
      scrollCoordinator.dispose();
      nameCtrl.dispose();
      phoneCtrl.dispose();
      carMakeCtrl.dispose();
      carModelCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Map<String, dynamic>? get _ride {
    return taxiRideViewFromEnvelope(_currentRideEnvelope);
  }

  Map<String, dynamic>? get _profileMap {
    final p = _profile?['profile'];
    return p is Map ? Map<String, dynamic>.from(p) : null;
  }

  Map<String, dynamic>? get _sub {
    final s =
        _subscription?['subscription'] ??
        _profile?['subscription'] ??
        _dashboard?['subscription'];
    return s is Map ? Map<String, dynamic>.from(s) : null;
  }

  bool get _locked => _sub?['canAccess'] != true && _sub != null;

  int get _remainingRides {
    final rideCredit = _sub?['rideCredit'];
    if (rideCredit is Map) {
      return _asInt(rideCredit['remainingRides']) ?? 0;
    }
    return 0;
  }

  @override
  /// يبني لوحة الكابتن كاملة، بما فيها الخريطة والرحلات الحالية ولوحة الملف.
  Widget build(BuildContext context) {
    final useDesktop = DesktopDashboardFrame.shouldUse(context);
    final pageTitle = _pageTitle();
    final pageSubtitle = _pageSubtitle();
    final drawerWidget = AppUserDrawer(
      title: pageTitle,
      subtitle: pageSubtitle,
      items: [
        AppUserDrawerItem(
          icon: Icons.local_taxi,
          label: _t('الرحلات الجديدة', 'New trips'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.newTrips),
        ),
        AppUserDrawerItem(
          icon: Icons.directions_car_filled_outlined,
          label: _t('الرحلات الحالية', 'Current trips'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.currentTrips),
        ),
        AppUserDrawerItem(
          icon: Icons.check_circle_outline_rounded,
          label: _t('الرحلات المكتملة', 'Completed trips'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.completedTrips),
        ),
        AppUserDrawerItem(
          icon: Icons.cancel_outlined,
          label: _t('الرحلات الملغاة', 'Cancelled trips'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.cancelledTrips),
        ),
        AppUserDrawerItem(
          icon: Icons.attach_money_rounded,
          label: _t('الأرباح', 'Earnings'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.earnings),
        ),
        AppUserDrawerItem(
          icon: Icons.insights_outlined,
          label: _t('التقارير', 'Reports'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.reports),
        ),
        AppUserDrawerItem(
          icon: Icons.emoji_events_outlined,
          label: context.l10n.taxiCaptainContestsTitle,
          onTap: (_) async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TaxiCaptainCompetitionsScreen(),
              ),
            );
          },
        ),
        AppUserDrawerItem(
          icon: Icons.notifications_active_outlined,
          label: _t('الإشعارات', 'Notifications'),
          onTap: (_) async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TaxiCaptainNotificationsScreen(),
              ),
            );
          },
        ),
        AppUserDrawerItem(
          icon: Icons.person_outline_rounded,
          label: _t('الملف الشخصي', 'Profile'),
          onTap: (_) async =>
              _replaceCaptainView(TaxiCaptainDashboardIntent.profile),
        ),
        AppUserDrawerItem(
          icon: Icons.manage_accounts_outlined,
          label: _t('إعدادات الحساب', 'Account settings'),
          onTap: (_) async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsAccountScreen(),
              ),
            );
          },
        ),
        AppUserDrawerItem(
          icon: Icons.support_agent_outlined,
          label: _t('الدعم', 'Support'),
          onTap: (_) async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SupportTicketsScreen(),
              ),
            );
          },
        ),
      ],
    );
    final bodyContent = IndexedStack(
      index: _tab,
      children: [_rideTab(), _dashboardTab(), _profileTab()],
    );

    return Scaffold(
      backgroundColor: context.maslakiTokens.backgroundPrimary,
      resizeToAvoidBottomInset: false,
      drawer: useDesktop ? null : drawerWidget,
      appBar: AppBar(
        backgroundColor: context.maslakiTokens.backgroundPrimary,
        foregroundColor: context.maslakiTokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        title: Text(pageTitle),
        actions: [
          if (useDesktop)
            IconButton(
              tooltip: _t('الرحلات', 'Rides'),
              onPressed: () => _setTab(0),
              icon: const Icon(Icons.local_taxi),
            ),
          if (useDesktop)
            IconButton(
              tooltip: _t('اللوحة', 'Dashboard'),
              onPressed: () => _setTab(1),
              icon: const Icon(Icons.insights),
            ),
          if (useDesktop)
            IconButton(
              tooltip: _t('الملف الشخصي', 'Profile'),
              onPressed: () => _setTab(2),
              icon: const Icon(Icons.person),
            ),
          IconButton(
            tooltip: _t('المسابقات', 'Competitions'),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TaxiCaptainCompetitionsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.emoji_events_outlined),
          ),
          IconButton(
            tooltip: _t('الإشعارات', 'Notifications'),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TaxiCaptainNotificationsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.notifications_active_outlined),
          ),
          IconButton(
            onPressed: _sending
                ? null
                : () async {
                    await _refreshMeta();
                    await _tick(full: true);
                  },
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: useDesktop
            ? Padding(
                padding: const EdgeInsets.all(14),
                child: DesktopDashboardFrame(
                  sidebar: _DesktopCaptainSidebar(
                    captainName:
                        ref.read(authControllerProvider).user?.fullName ??
                        _t('كابتن التكسي', 'Taxi Captain'),
                    online: _online,
                    streamConnected: _streamConnected,
                    followMe: _followMe,
                    locked: _locked,
                    activeTab: _tab,
                    onSelectTab: _setTab,
                    onRefresh: _sending
                        ? null
                        : () async {
                            await _refreshMeta();
                            await _tick(full: true);
                          },
                    onToggleFollow: () =>
                        setState(() => _followMe = !_followMe),
                    onLogout: () =>
                        ref.read(authControllerProvider.notifier).logout(),
                  ),
                  title: pageTitle,
                  subtitle: pageSubtitle,
                  quickActions: [
                    DesktopQuickActionButton(
                      icon: Icons.local_taxi,
                      label: _t('الرحلات', 'Rides'),
                      selected: _tab == 0,
                      onPressed: () => _setTab(0),
                    ),
                    DesktopQuickActionButton(
                      icon: Icons.insights,
                      label: _t('اللوحة', 'Dashboard'),
                      selected: _tab == 1,
                      onPressed: () => _setTab(1),
                    ),
                    DesktopQuickActionButton(
                      icon: Icons.person,
                      label: _t('الملف الشخصي', 'Profile'),
                      selected: _tab == 2,
                      onPressed: () => _setTab(2),
                    ),
                    DesktopQuickActionButton(
                      icon: Icons.emoji_events_outlined,
                      label: _t('المسابقات', 'Competitions'),
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const TaxiCaptainCompetitionsScreen(),
                          ),
                        );
                      },
                    ),
                    DesktopQuickActionButton(
                      icon: Icons.notifications_active_outlined,
                      label: _t('الإشعارات', 'Notifications'),
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const TaxiCaptainNotificationsScreen(),
                          ),
                        );
                      },
                    ),
                    DesktopQuickActionButton(
                      icon: _followMe ? Icons.gps_fixed : Icons.gps_not_fixed,
                      label: _followMe
                          ? _t('تتبع الخريطة', 'Map Tracking')
                          : _t('وضع حر', 'Free Mode'),
                      selected: _followMe,
                      onPressed: () => setState(() => _followMe = !_followMe),
                    ),
                    DesktopQuickActionButton(
                      icon: Icons.refresh,
                      label: _t('تحديث', 'Refresh'),
                      onPressed: _sending
                          ? null
                          : () async {
                              await _refreshMeta();
                              await _tick(full: true);
                            },
                    ),
                  ],
                  child: bodyContent,
                ),
              )
            : bodyContent,
      ),
      bottomNavigationBar: useDesktop
          ? null
          : NavigationBar(
              backgroundColor: context.maslakiTokens.cardPrimary.withValues(
                alpha: 0.96,
              ),
              indicatorColor: context.maslakiTokens.primaryAccent.withValues(
                alpha: 0.16,
              ),
              surfaceTintColor: Colors.transparent,
              selectedIndex: _tab,
              onDestinationSelected: _setTab,
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.local_taxi),
                  label: _t('الرحلات', 'Rides'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.insights),
                  label: _t('اللوحة', 'Dashboard'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.person),
                  label: _t('الملف الشخصي', 'Profile'),
                ),
              ],
            ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              heroTag: null,
              backgroundColor: context.maslakiTokens.primaryAccent,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              onPressed: () => setState(() => _followMe = !_followMe),
              icon: Icon(_followMe ? Icons.gps_fixed : Icons.gps_not_fixed),
              label: Text(_followMe ? _t('تتبع', 'Track') : _t('حر', 'Free')),
            )
          : null,
    );
  }

  Widget _rideTab() {
    final status = _str(_ride?['status']);
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: const MapOptions(initialCenter: _center, initialZoom: 15.5),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              retinaMode:
                  (MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0) > 1.0,
              maxZoom: 19,
              userAgentPackageName: 'app.maslaki.bismayah',
              tileProvider: NetworkTileProvider(
                headers: {
                  'User-Agent': 'MaslakiTaxi/1.0 (+https://maslaki.app)',
                },
              ),
            ),
            const RichAttributionWidget(
              attributions: [
                TextSourceAttribution('OpenStreetMap contributors'),
              ],
            ),
            if (_routePoints.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: _routePoints,
                    strokeWidth: 7,
                    color: Colors.black.withValues(alpha: 0.2),
                  ),
                  Polyline(
                    points: _routePoints,
                    strokeWidth: 4.4,
                    color: const Color(0xFF1565C0),
                  ),
                ],
              ),
            MarkerLayer(markers: _markers()),
          ],
        ),
        Positioned(top: 12, left: 12, right: 12, child: _topPanel()),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: SafeArea(child: _bottomPanel(status)),
        ),
      ],
    );
  }

  Widget _topPanel() {
    final tokens = context.maslakiTokens;
    final t = _lastSync;
    final last = t == null
        ? '--:--'
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final rideCredit = (_sub?['rideCredit'] is Map)
        ? Map<String, dynamic>.from(_sub!['rideCredit'] as Map)
        : const <String, dynamic>{};
    final packageRides = (_asInt(rideCredit['packageRides']) ?? 30).clamp(
      1,
      1000,
    );
    final remaining = _remainingRides;
    final creditRatio = (remaining / packageRides).clamp(0.0, 1.0).toDouble();
    final creditColor = remaining <= 0
        ? tokens.danger
        : (remaining <= 5 ? tokens.warning : tokens.success);

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: tokens.cardPrimary.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: tokens.borderSubtle),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _CaptainLiveDot(
                    color: _streamConnected ? tokens.success : tokens.warning,
                    pulsing: _streamConnected,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _streamConnected
                          ? _t('متصل مباشرة', 'Live')
                          : _t('جارٍ إعادة الاتصال…', 'Reconnecting…'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (_routeLoading) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Icon(Icons.sync_rounded, size: 14, color: tokens.textMuted),
                  const SizedBox(width: 4),
                  Text(
                    last,
                    style: TextStyle(color: tokens.textMuted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _CaptainOnlineButton(
                      online: _online,
                      locked: _locked,
                      label: _locked
                          ? _t('الحساب موقوف، اشحن رصيدك', 'Locked, top up')
                          : (_online
                                ? _t('أنت متاح الآن', 'You are online')
                                : _t('ابدأ استقبال الرحلات', 'Go online')),
                      hint: _locked
                          ? null
                          : (_online
                                ? _t('اضغط للتوقف', 'Tap to go offline')
                                : _t('اضغط للتشغيل', 'Tap to start')),
                      onTap: _locked ? null : () => _setOnline(!_online),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Tooltip(
                    message: _t('الرحلات المتبقية', 'Remaining rides'),
                    child: SizedBox(
                      width: 58,
                      height: 58,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox.expand(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: creditRatio),
                              duration: const Duration(milliseconds: 700),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) =>
                                  CircularProgressIndicator(
                                    value: value,
                                    strokeWidth: 5,
                                    strokeCap: StrokeCap.round,
                                    backgroundColor: tokens.borderSubtle,
                                    color: creditColor,
                                  ),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$remaining',
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 17,
                                  height: 1,
                                ),
                              ),
                              Text(
                                _t('رحلة', 'rides'),
                                style: TextStyle(
                                  color: tokens.textMuted,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.initialIntent !=
                      TaxiCaptainDashboardIntent.defaultHome ||
                  _focusedRideId != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _CaptainPill(
                        text: _intentTitle(widget.initialIntent),
                        color: tokens.primaryAccent,
                      ),
                      if (_focusedRideId != null)
                        _CaptainPill(
                          text:
                              '${_t('رحلة مستهدفة', 'Focused ride')} #$_focusedRideId',
                          color: tokens.warning,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomPanel(String? status) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final panelHeight = (screenHeight * 0.44).clamp(250.0, 430.0).toDouble();
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: 220, maxHeight: panelHeight),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          // Follows the theme like the buttons and cards inside it, so they
          // stay readable by day and by night.
          color: context.maslakiTokens.cardPrimary.withValues(alpha: 0.97),
          border: Border.all(color: context.maslakiTokens.borderSubtle),
          borderRadius: BorderRadius.circular(12),
        ),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _locked
            ? SingleChildScrollView(child: _subscriptionCard(compact: false))
            : (_ride == null
                  ? (widget.initialIntent ==
                            TaxiCaptainDashboardIntent.currentTrips
                        ? _currentTripsEmptyPanel()
                        : _nearbyPanel())
                  : SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: _activeRidePanel(status),
                    )),
      ),
    );
  }

  Widget _activeRidePanel(String? status) {
    final ride = _ride!;
    final nonAvailable = _t('غير متوفر', 'Not available');
    final fare =
        _asInt(ride['finalFare']) ??
        _asInt(ride['agreedFareIqd']) ??
        _asInt(ride['proposedFareIqd']);
    final fareLabel = fare != null && fare > 0 ? _money(fare) : nonAvailable;
    final rideId = _asInt(ride['id']);
    final vehicle = ride['vehicle'] is Map
        ? Map<String, dynamic>.from(ride['vehicle'] as Map)
        : ride['captain'] is Map && (ride['captain'] as Map)['vehicle'] is Map
        ? Map<String, dynamic>.from((ride['captain'] as Map)['vehicle'] as Map)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          rideId != null && rideId > 0
              ? '${_t('رحلة', 'Ride')} #$rideId'
              : _t('رحلة', 'Ride'),
          style: TextStyle(
            color: context.maslakiTokens.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${_t('الحالة', 'Status')}: ${_status(status)}',
          style: TextStyle(color: context.maslakiTokens.textSecondary),
        ),
        Text(
          '${_t('من', 'From')}: ${_str(ride['pickup']?['label']) ?? nonAvailable}',
          style: TextStyle(color: context.maslakiTokens.textSecondary),
        ),
        Text(
          '${_t('إلى', 'To')}: ${_str(ride['dropoff']?['label']) ?? nonAvailable}',
          style: TextStyle(color: context.maslakiTokens.textSecondary),
        ),
        if (_distanceEtaSummary(ride) != null)
          Text(
            _distanceEtaSummary(ride)!,
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
        Text(
          '${_t('الأجرة', 'Fare')}: $fareLabel',
          style: TextStyle(color: context.maslakiTokens.success),
        ),
        if (vehicle != null)
          Text(
            [
              _str(vehicle['vehicleMake']),
              _str(vehicle['vehicleModel']),
              _asInt(vehicle['vehicleYear'])?.toString(),
              _str(vehicle['vehicleColor']),
              _str(vehicle['vehiclePlate']),
            ].whereType<String>().where((item) => item.isNotEmpty).join(' • '),
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
        Text(
          '${_t('النطاق التقديري للنظام', 'System estimate range')}: ${_systemEstimateLabel(ride)}',
          style: TextStyle(color: context.maslakiTokens.primaryAccent),
        ),
        if (_couponCaptainSummary(ride) != null)
          Text(
            _couponCaptainSummary(ride)!,
            style: TextStyle(color: context.maslakiTokens.warning),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _sending
                  ? null
                  : () {
                      final pickup = _latLng(ride['pickup']);
                      if (pickup == null) return;
                      _openInWaze(
                        destination: pickup,
                        targetLabel: _t('موقع الزبون', 'Customer location'),
                      );
                    },
              icon: const Icon(Icons.person_pin_circle_rounded),
              label: Text(_t('فتح موقع الزبون', 'Open customer location')),
            ),
            FilledButton.tonalIcon(
              onPressed: _sending
                  ? null
                  : () {
                      final dropoff = _latLng(ride['dropoff']);
                      if (dropoff == null) return;
                      _openInWaze(
                        destination: dropoff,
                        targetLabel: _t('نقطة الوصول', 'Dropoff point'),
                      );
                    },
              icon: const Icon(Icons.flag_rounded),
              label: Text(_t('فتح موقع الوصول', 'Open dropoff point')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (status == 'captain_assigned' ||
            status == 'captain_arriving' ||
            status == 'ride_started') ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: rideId == null || rideId <= 0
                    ? null
                    : () => _openRideChatBottomSheet(rideId),
                icon: const Icon(Icons.chat_rounded),
                label: Text(_t('دردشة', 'Chat')),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (status == 'captain_assigned') ...[
          FilledButton(
            onPressed: _sending ? null : () => _advance('arrive'),
            child: Text(_t('التوجّه إلى الزبون', 'Head to customer')),
          ),
          const SizedBox(height: 8),
          // قبل التوجه فقط يمكن للكابتن الإلغاء؛ بعده يُقفل ويظهر مخرج الطوارئ.
          OutlinedButton.icon(
            onPressed: _sending ? null : _cancelAssignedRide,
            icon: const Icon(Icons.close_rounded),
            label: Text(_t('إلغاء الرحلة', 'Cancel ride')),
          ),
        ],
        if (status == 'captain_arriving')
          FilledButton(
            onPressed: _sending ? null : () => _advance('start'),
            child: Text(_t('بدء الرحلة', 'Start ride')),
          ),
        if (status == 'ride_started')
          FilledButton(
            onPressed: _sending ? null : () => _advance('complete'),
            child: Text(_t('إنهاء الرحلة', 'End ride')),
          ),
        if (status == 'captain_arriving' || status == 'ride_started') ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _sending ? null : _raiseCaptainEmergency,
            style: OutlinedButton.styleFrom(
              foregroundColor: context.maslakiTokens.danger,
              side: BorderSide(color: context.maslakiTokens.danger),
            ),
            icon: const Icon(Icons.sos_rounded),
            label: Text(_t('مساعدة / حالة طارئة', 'Help / Emergency')),
          ),
        ],
      ],
    );
  }

  Widget _nearbyPanel() {
    final focusedRideId = _focusedRideId;
    final nearby = List<Map<String, dynamic>>.from(_nearby);
    if (focusedRideId != null) {
      nearby.sort((a, b) {
        final aMatch = _asInt(a['id']) == focusedRideId ? 0 : 1;
        final bMatch = _asInt(b['id']) == focusedRideId ? 0 : 1;
        if (aMatch != bMatch) return aMatch - bMatch;
        return (_asInt(b['id']) ?? 0).compareTo(_asInt(a['id']) ?? 0);
      });
    }

    final focusedSnapshotId = _asInt(_focusedRideSnapshot?['id']);
    final showFocusedSnapshotCard =
        _focusedRideSnapshot != null &&
        focusedSnapshotId != null &&
        !nearby.any((item) => _asInt(item['id']) == focusedSnapshotId);
    final hasNearby = nearby.isNotEmpty;
    final showFallback = _focusedRideUnavailable;

    if (!hasNearby && !showFocusedSnapshotCard && !showFallback) {
      return Center(
        child: Text(
          _t('لا توجد طلبات ضمن نطاقك', 'No requests within your range'),
          style: TextStyle(color: context.maslakiTokens.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showFallback) _focusedRideUnavailableCard(),
        if (showFallback && (showFocusedSnapshotCard || hasNearby))
          const SizedBox(height: 8),
        if (showFocusedSnapshotCard) ...[
          _focusedRideSnapshotCard(_focusedRideSnapshot!),
          if (hasNearby) const SizedBox(height: 8),
        ],
        if (hasNearby)
          Expanded(
            child: ListView.separated(
              itemCount: nearby.length,
              separatorBuilder: (_, index) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = nearby[i];
                final nonAvailable = _t('غير متوفر', 'Not available');
                final fare = _asInt(r['proposedFareIqd']);
                final fareLabel = fare != null && fare > 0
                    ? _money(fare)
                    : nonAvailable;
                final myBid = r['myBid'] is Map
                    ? Map<String, dynamic>.from(r['myBid'] as Map)
                    : null;
                final myBidId = _asInt(myBid?['id']);
                final currentBidId = _asInt(r['currentBidId']);
                final isCurrentNegotiationBid =
                    myBidId != null &&
                    currentBidId != null &&
                    myBidId == currentBidId;
                final queueTag = myBid == null
                    ? _t('جديد', 'New')
                    : isCurrentNegotiationBid
                    ? _t('دورك الآن', 'Your turn now')
                    : _t('بانتظار الدور', 'Waiting turn');
                final queueColor = myBid == null
                    ? context.maslakiTokens.success
                    : isCurrentNegotiationBid
                    ? context.maslakiTokens.warning
                    : context.maslakiTokens.textSecondary;
                final negotiationRemaining = _negotiationRemainingSeconds(
                  r,
                  myBid,
                );
                final negotiationProgress = negotiationRemaining == null
                    ? null
                    : (negotiationRemaining / 300).clamp(0.0, 1.0).toDouble();
                final rideId = _asInt(r['id']);
                final isFocused =
                    focusedRideId != null &&
                    rideId != null &&
                    rideId == focusedRideId;
                return Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.maslakiTokens.surfaceSecondary,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isFocused
                          ? Colors.orangeAccent.withValues(alpha: 0.85)
                          : context.maslakiTokens.textPrimary.withValues(
                              alpha: 0.1,
                            ),
                      width: isFocused ? 1.4 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rideId != null && rideId > 0
                                  ? '${_t('الطلب', 'Request')} #$rideId'
                                  : _t('الطلب', 'Request'),
                              style: TextStyle(
                                color: context.maslakiTokens.textPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (_rideCategoryBadge(r['rideCategory'])
                              case final badge?)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: badge,
                            ),
                          if (isFocused)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.orangeAccent.withValues(
                                  alpha: 0.2,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _t('مستهدفة', 'Focused'),
                                style: TextStyle(
                                  color: context.maslakiTokens.warning,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: queueColor.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              queueTag,
                              style: TextStyle(
                                color: queueColor,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_t('من', 'From')}: ${_str(r['pickup']?['label']) ?? nonAvailable}',
                        style: TextStyle(
                          color: context.maslakiTokens.textSecondary,
                        ),
                      ),
                      Text(
                        '${_t('إلى', 'To')}: ${_str(r['dropoff']?['label']) ?? nonAvailable}',
                        style: TextStyle(
                          color: context.maslakiTokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            '${_t('أجرة الزبون', 'Customer fare')}: $fareLabel',
                            style: TextStyle(
                              color: context.maslakiTokens.success,
                            ),
                          ),
                          const Spacer(),
                          if (myBid != null)
                            Builder(
                              builder: (_) {
                                final myBidFare = _asInt(
                                  myBid['offeredFareIqd'],
                                );
                                final myBidFareLabel =
                                    myBidFare != null && myBidFare > 0
                                    ? _money(myBidFare)
                                    : nonAvailable;
                                return Text(
                                  '${_t('عرضك', 'Your offer')}: $myBidFareLabel',
                                  style: TextStyle(
                                    color: context.maslakiTokens.primaryAccent,
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                      Text(
                        '${_t('النطاق التقديري للنظام', 'System estimate range')}: ${_systemEstimateLabel(r)}',
                        style: TextStyle(
                          color: context.maslakiTokens.primaryAccent,
                        ),
                      ),
                      if (_distanceEtaSummary(r) != null)
                        Text(
                          _distanceEtaSummary(r)!,
                          style: TextStyle(
                            color: context.maslakiTokens.textSecondary,
                          ),
                        ),
                      if (_couponCaptainSummary(r) != null)
                        Text(
                          _couponCaptainSummary(r)!,
                          style: TextStyle(
                            color: context.maslakiTokens.warning,
                          ),
                        ),
                      if (negotiationRemaining != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(
                              Icons.timer_outlined,
                              size: 16,
                              color: context.maslakiTokens.warning,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _t(
                                  'الوقت المتبقي للتفاوض',
                                  'Remaining negotiation time',
                                ),
                                style: TextStyle(
                                  color: context.maslakiTokens.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              _countdownText(negotiationRemaining),
                              style: TextStyle(
                                color: negotiationRemaining <= 15
                                    ? context.maslakiTokens.danger
                                    : context.maslakiTokens.warning,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: negotiationProgress,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(999),
                          backgroundColor: context.maslakiTokens.borderSubtle,
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if ((_asInt(r['proposedFareIqd']) ?? 0) > 0)
                            FilledButton.icon(
                              onPressed: _sending
                                  ? null
                                  : () => _acceptCustomerFare(r),
                              icon: const Icon(Icons.check_circle_outline),
                              label: Text(
                                _t('قبول السعر', 'Accept customer fare'),
                              ),
                            ),
                          FilledButton.tonal(
                            onPressed: _sending ? null : () => _submitBid(r),
                            child: Text(
                              myBid == null
                                  ? _t('إرسال العرض', 'Send Offer')
                                  : _t('تعديل عرضي', 'Edit My Offer'),
                            ),
                          ),
                          if (myBid == null)
                            OutlinedButton.icon(
                              onPressed: _sending
                                  ? null
                                  : () => _declineRideRequest(r),
                              icon: const Icon(Icons.close_rounded),
                              label: Text(_t('رفض الطلب', 'Decline request')),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _focusedRideUnavailableCard() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: context.maslakiTokens.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _t(
                'لم تعد الرحلة المستهدفة متاحة. يمكنك التحديث أو متابعة الطلبات الحالية.',
                'Focused ride is no longer available. Refresh or continue with current requests.',
              ),
              style: TextStyle(color: context.maslakiTokens.textPrimary),
            ),
          ),
          TextButton.icon(
            onPressed: _sending
                ? null
                : () async {
                    await _tick(full: true);
                  },
            icon: const Icon(Icons.refresh),
            label: Text(_t('تحديث', 'Refresh')),
          ),
        ],
      ),
    );
  }

  Widget _focusedRideSnapshotCard(Map<String, dynamic> ride) {
    final nonAvailable = _t('غير متوفر', 'Not available');
    final fare =
        _asInt(ride['agreedFareIqd']) ?? _asInt(ride['proposedFareIqd']);
    final fareLabel = fare != null && fare > 0 ? _money(fare) : nonAvailable;
    final status = _status(_str(ride['status']));
    final rideId = _asInt(ride['id']);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  rideId != null && rideId > 0
                      ? '${_t('رحلة محددة', 'Selected ride')} #$rideId'
                      : _t('رحلة محددة', 'Selected ride'),
                  style: TextStyle(
                    color: context.maslakiTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _sending || rideId == null || rideId <= 0
                    ? null
                    : () async {
                        await _focusRideById(
                          rideId,
                          showUnavailableMessage: true,
                        );
                      },
                icon: const Icon(Icons.refresh_rounded),
                label: Text(_t('إعادة التحقق', 'Recheck')),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${_t('الحالة', 'Status')}: $status',
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
          Text(
            '${_t('من', 'From')}: ${_str(ride['pickup']?['label']) ?? nonAvailable}',
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
          Text(
            '${_t('إلى', 'To')}: ${_str(ride['dropoff']?['label']) ?? nonAvailable}',
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
          if (_distanceEtaSummary(ride) != null)
            Text(
              _distanceEtaSummary(ride)!,
              style: TextStyle(color: context.maslakiTokens.textSecondary),
            ),
          Text(
            '${_t('الأجرة', 'Fare')}: $fareLabel',
            style: TextStyle(color: context.maslakiTokens.success),
          ),
          Text(
            '${_t('النطاق التقديري للنظام', 'System estimate range')}: ${_systemEstimateLabel(ride)}',
            style: TextStyle(color: context.maslakiTokens.primaryAccent),
          ),
          if (_couponCaptainSummary(ride) != null)
            Text(
              _couponCaptainSummary(ride)!,
              style: TextStyle(color: context.maslakiTokens.warning),
            ),
        ],
      ),
    );
  }

  Widget _currentTripsEmptyPanel() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_focusedRideUnavailable) _focusedRideUnavailableCard(),
            if (_focusedRideUnavailable) const SizedBox(height: 8),
            if (_focusedRideSnapshot != null) ...[
              _focusedRideSnapshotCard(_focusedRideSnapshot!),
              const SizedBox(height: 10),
            ],
            Text(
              _t(
                'لا توجد رحلة نشطة حالياً ضمن صفحة الرحلات الحالية.',
                'There is no active ride right now in Current trips view.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.maslakiTokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () =>
                      _replaceCaptainView(TaxiCaptainDashboardIntent.newTrips),
                  icon: const Icon(Icons.local_taxi_rounded),
                  label: Text(_t('عرض الرحلات الجديدة', 'Open new trips')),
                ),
                OutlinedButton.icon(
                  onPressed: _sending
                      ? null
                      : () async {
                          await _tick(full: true);
                        },
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_t('تحديث الآن', 'Refresh now')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dashboardTab() {
    final tokens = context.maslakiTokens;
    final m = (_dashboard?['metrics'] is Map)
        ? Map<String, dynamic>.from(_dashboard!['metrics'] as Map)
        : <String, dynamic>{};
    final history = (_dashboard?['history'] is List)
        ? _toMapList(_dashboard!['history'])
        : const <Map<String, dynamic>>[];
    final filteredHistory = _dashboardHistoryFilterStatus == null
        ? history
        : history
              .where(
                (item) => _str(item['status']) == _dashboardHistoryFilterStatus,
              )
              .toList(growable: false);

    int rides(String k) => _asInt((m[k] as Map?)?['ridesCount']) ?? 0;
    int earn(String k) => _asInt((m[k] as Map?)?['earningsIqd']) ?? 0;
    final captainName =
        ref.read(authControllerProvider).user?.fullName ??
        _t('كابتن', 'Captain');
    final greeting = DateTime.now().hour < 12
        ? _t('صباح الخير', 'Good morning')
        : _t('مساء الخير', 'Good evening');

    return Directionality(
      textDirection: context.appTextDirection,
      child: RefreshIndicator(
        onRefresh: () async {
          await _refreshMeta();
          await _tick(full: true);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            _captainQuickTabs(currentTab: _tab, onSelectTab: _setTab),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  // Darkened so white text stays readable in light and
                  // dark themes (dark accents are pastel).
                  colors: [
                    Color.lerp(tokens.primaryAccent, Colors.black, 0.28)!,
                    Color.lerp(
                      Color.lerp(
                        tokens.primaryAccent,
                        tokens.secondaryAccent,
                        0.7,
                      )!,
                      Colors.black,
                      0.38,
                    )!,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: tokens.primaryAccent.withValues(alpha: 0.28),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$greeting، $captainName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _CaptainPill(
                        text: _online
                            ? _t('متاح', 'Online')
                            : _t('غير متاح', 'Offline'),
                        color: Colors.white,
                        filled: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _t('أرباح اليوم', "Today's earnings"),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: earn('day').toDouble()),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        _money(value.round()),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.local_taxi_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${rides('day')} ${_t('رحلة اليوم', 'rides today')}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _subscriptionCard(compact: true),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _metricCard(
                    _t('اليوم', 'Today'),
                    rides('day'),
                    earn('day'),
                    icon: Icons.today_rounded,
                    color: tokens.primaryAccent,
                    selected: _period == 'day',
                    onTap: () => _switchDashboardPeriod('day'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricCard(
                    _t('الأسبوع', 'Week'),
                    rides('week'),
                    earn('week'),
                    icon: Icons.date_range_rounded,
                    color: tokens.secondaryAccent,
                    selected: _period == 'week',
                    onTap: () => _switchDashboardPeriod('week'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _metricCard(
                    _t('الشهر', 'Month'),
                    rides('month'),
                    earn('month'),
                    icon: Icons.calendar_month_rounded,
                    color: tokens.success,
                    selected: _period == 'month',
                    onTap: () => _switchDashboardPeriod('month'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricCard(
                    _t('الإجمالي', 'Total'),
                    rides('total'),
                    earn('total'),
                    icon: Icons.workspace_premium_rounded,
                    color: tokens.warning,
                    selected: _period == 'all',
                    onTap: () => _switchDashboardPeriod('all'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _t('سجل الرحلات', 'Ride history'),
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                Text(
                  '${filteredHistory.length}',
                  style: TextStyle(color: tokens.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _periodChip('day', _t('اليوم', 'Today')),
                  const SizedBox(width: 8),
                  _periodChip('week', _t('الأسبوع', 'Week')),
                  const SizedBox(width: 8),
                  _periodChip('month', _t('الشهر', 'Month')),
                  const SizedBox(width: 8),
                  _periodChip('all', _t('الكل', 'All')),
                ],
              ),
            ),
            if (_dashboardHistoryFilterStatus != null) ...[
              const SizedBox(height: 8),
              Text(
                '${_t('تصفية الحالة', 'Status filter')}: ${_status(_dashboardHistoryFilterStatus)}',
                style: TextStyle(color: tokens.warning),
              ),
            ],
            const SizedBox(height: 10),
            if (filteredHistory.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 28),
                decoration: BoxDecoration(
                  color: tokens.cardPrimary,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.route_rounded,
                      size: 38,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _t(
                        'لا توجد رحلات في هذه الفترة',
                        'No rides in this period',
                      ),
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                  ],
                ),
              )
            else
              ...filteredHistory.map(_historyTile),
          ],
        ),
      ),
    );
  }

  Widget _historyTile(Map<String, dynamic> r) {
    final tokens = context.maslakiTokens;
    final status = _str(r['status']) ?? '';
    final cancelled = status.contains('cancel');
    final color = status == 'completed'
        ? tokens.success
        : (cancelled ? tokens.danger : tokens.warning);
    final pickup = _str((r['pickup'] as Map?)?['label']);
    final dropoff = _str((r['dropoff'] as Map?)?['label']);
    final created = DateTime.tryParse(_str(r['createdAt']) ?? '')?.toLocal();
    final when = created == null
        ? ''
        : '${created.day}/${created.month} · ${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';
    final fare =
        _asInt(r['agreedFareIqd']) ?? _asInt(r['proposedFareIqd']) ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: tokens.cardPrimary,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            final rideId = _asInt(r['id']);
            if (rideId == null || rideId <= 0) return;
            await _replaceCaptainView(
              TaxiCaptainDashboardIntent.tripDetails,
              rideId: rideId,
            );
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    status == 'completed'
                        ? Icons.check_rounded
                        : (cancelled
                              ? Icons.close_rounded
                              : Icons.local_taxi_rounded),
                    color: color,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (pickup != null || dropoff != null)
                            ? '${pickup ?? '-'}  ←  ${dropoff ?? '-'}'
                            : '${_t('رحلة', 'Ride')} #${r['id']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          _status(status),
                          if (when.isNotEmpty) when,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tokens.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _money(fare),
                  style: TextStyle(
                    color: cancelled ? tokens.textMuted : tokens.success,
                    fontWeight: FontWeight.w800,
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _captainServiceCategoryLabel(String? value) {
    switch (value) {
      case 'women_only':
        return _t('نساء فقط', 'Women only');
      case 'kids':
        return _t('أطفال (جونيور)', 'Kids (junior)');
      case 'men_only':
        return _t('رجال فقط', 'Men only');
      default:
        return _t('عام', 'General');
    }
  }

  /// A small pill naming a women-only or junior request; null for regular.
  Widget? _rideCategoryBadge(dynamic rawCategory) {
    final category = '${rawCategory ?? 'regular'}';
    final (IconData icon, String label, Color color) = switch (category) {
      'women' => (
        Icons.woman_rounded,
        _t('نساء فقط', 'Women only'),
        const Color(0xFFD9468F),
      ),
      'junior' => (
        Icons.child_care_rounded,
        _t('جونيور', 'Junior'),
        const Color(0xFFF29D38),
      ),
      _ => (Icons.local_taxi_rounded, '', Colors.transparent),
    };
    if (label.isEmpty) return null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileTab() {
    final p = _profileMap;
    return Directionality(
      textDirection: context.appTextDirection,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _captainQuickTabs(currentTab: _tab, onSelectTab: _setTab),
          const SizedBox(height: 10),
          _subscriptionCard(compact: false),
          const SizedBox(height: 10),
          _profileRow(_t('الاسم', 'Name'), _str(p?['fullName']) ?? '-'),
          _profileRow(_t('الهاتف', 'Phone'), _str(p?['phone']) ?? '-'),
          _profileRow(_t('البلوك', 'Block'), _str(p?['block']) ?? '-'),
          _profileRow(
            _t('البناية', 'Building'),
            _str(p?['buildingNumber']) ?? '-',
          ),
          _profileRow(_t('الشقة', 'Apartment'), _str(p?['apartment']) ?? '-'),
          _profileRow(
            _t('نوع الكابتن', 'Captain type'),
            _captainServiceCategoryLabel(_str(p?['serviceCategory'])),
          ),
          Divider(color: context.maslakiTokens.borderSubtle),
          _profileRow(
            _t('نوع السيارة', 'Car Make'),
            _str(p?['carMake']) ?? '-',
          ),
          _profileRow(_t('الموديل', 'Model'), _str(p?['carModel']) ?? '-'),
          _profileRow(_t('السنة', 'Year'), _str(p?['carYear']) ?? '-'),
          _profileRow(_t('اللوحة', 'Plate'), _str(p?['plateNumber']) ?? '-'),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _sending ? null : _requestProfileEdit,
            icon: const Icon(Icons.edit_note),
            label: Text(
              _t(
                'طلب تعديل البيانات (موافقة الأدمن)',
                'Request Profile Edit (Admin Approval)',
              ),
            ),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: context.maslakiTokens.warning),
            ),
        ],
      ),
    );
  }

  Widget _subscriptionCard({required bool compact}) {
    final tokens = context.maslakiTokens;
    final s = _sub;
    final can = s?['canAccess'] == true;
    final pending = s?['cashPaymentPending'] == true;
    final rideCredit = (s?['rideCredit'] is Map)
        ? Map<String, dynamic>.from(s!['rideCredit'] as Map)
        : const <String, dynamic>{};
    final remainingRides = _asInt(rideCredit['remainingRides']) ?? 0;
    final packageRides = _asInt(rideCredit['packageRides']) ?? 30;
    final fee =
        _asInt(rideCredit['packageAmountIqd']) ??
        _asInt(s?['discountedMonthlyFeeIqd']) ??
        15000;
    final perRide = packageRides > 0 ? (fee / packageRides).round() : 0;
    final discount = _asInt(s?['discountPercent']) ?? 0;
    final ratio = packageRides > 0
        ? (remainingRides / packageRides).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final low = can && remainingRides <= 5;
    final accent = !can
        ? (pending ? tokens.warning : tokens.danger)
        : (low ? tokens.warning : tokens.success);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardPrimary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  can
                      ? Icons.confirmation_number_rounded
                      : (pending
                            ? Icons.hourglass_top_rounded
                            : Icons.lock_rounded),
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      can
                          ? _t('رصيد الرحلات فعال', 'Ride credit active')
                          : (pending
                                ? _t(
                                    'بانتظار اعتماد الشحن',
                                    'Top-up approval pending',
                                  )
                                : _t('رصيد الرحلات نافد', 'Ride credit empty')),
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_t('الحزمة', 'Package')}: $packageRides ${_t('رحلة', 'rides')} · ${_money(fee)} (${_money(perRide)} ${_t('للرحلة', 'per ride')})',
                      style: TextStyle(color: tokens.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$remainingRides',
                style: TextStyle(
                  color: accent,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: ratio),
              duration: const Duration(milliseconds: 800),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 8,
                backgroundColor: tokens.borderSubtle,
                color: accent,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_t('الرحلات المتبقية', 'Remaining rides')}: $remainingRides / $packageRides',
            style: TextStyle(color: tokens.textSecondary, fontSize: 12),
          ),
          if (discount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${_t('الخصم', 'Discount')}: $discount%',
                style: TextStyle(color: tokens.success, fontSize: 12),
              ),
            ),
          if (low)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _t(
                  'تنبيه: رصيد الرحلات قريب من النفاد',
                  'Alert: ride credit is almost empty',
                ),
                style: TextStyle(color: tokens.warning, fontSize: 12),
              ),
            ),
          if (!can)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: (pending || _sending) ? null : _requestCashPayment,
                  icon: const Icon(Icons.bolt_rounded),
                  label: Text(
                    pending
                        ? _t('تم إرسال طلب الشحن', 'Top-up request submitted')
                        : '${_t('طلب شحن', 'Request top-up')} $packageRides ${_t('رحلة', 'rides')} · ${_money(fee)}',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Widget _subscriptionCardLegacy({required bool compact}) {
    final s = _sub;
    final can = s?['canAccess'] == true;
    final pending = s?['cashPaymentPending'] == true;
    final days = _asInt(s?['remainingDays']) ?? 0;
    final fee = _asInt(s?['discountedMonthlyFeeIqd']) ?? 10000;
    final discount = _asInt(s?['discountPercent']) ?? 0;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: can
            ? Colors.teal.withValues(alpha: 0.2)
            : Colors.red.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            can
                ? _t('الاشتراك فعال', 'Subscription active')
                : (pending
                      ? _t('بانتظار اعتماد التسديد', 'Payment approval pending')
                      : _t('الاشتراك منتهي', 'Subscription expired')),
            style: TextStyle(
              color: context.maslakiTokens.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            can
                ? '${_t('المتبقي', 'Remaining')}: $days ${_t('يوم', 'days')}'
                : '${_t('المبلغ المطلوب', 'Required amount')}: ${_money(fee)}',
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
          Text(
            '${_t('الخصم', 'Discount')}: $discount%',
            style: TextStyle(color: context.maslakiTokens.textSecondary),
          ),
          if (!can)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton(
                onPressed: (pending || _sending) ? null : _requestCashPayment,
                child: Text(
                  pending
                      ? _t('تم إرسال طلب التسديد', 'Payment request submitted')
                      : _t('طلب تسديد نقدي', 'Request cash payment'),
                ),
              ),
            ),
          if (!compact && can && days <= 7)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _t(
                  'تنبيه: بقي أقل من أسبوع على انتهاء الاشتراك',
                  'Alert: less than one week left on subscription',
                ),
                style: TextStyle(color: context.maslakiTokens.warning),
              ),
            ),
        ],
      ),
    );
  }

  Widget _metricCard(
    String title,
    int rides,
    int earnings, {
    VoidCallback? onTap,
    IconData icon = Icons.insights_rounded,
    Color? color,
    bool selected = false,
  }) {
    final tokens = context.maslakiTokens;
    final accent = color ?? tokens.primaryAccent;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.12)
                : tokens.cardPrimary,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.6)
                  : tokens.borderSubtle,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: accent, size: 20),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  _money(earnings),
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$rides ${_t('رحلة', 'rides')}',
                style: TextStyle(color: tokens.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _periodChip(String value, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _period == value,
      onSelected: (_) => _switchDashboardPeriod(value),
    );
  }

  Widget _captainQuickTabs({
    required int currentTab,
    required ValueChanged<int> onSelectTab,
  }) {
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _captainQuickTabChip(
            label: _t('الرحلات', 'Rides'),
            selected: currentTab == 0,
            onTap: () => onSelectTab(0),
          ),
          const SizedBox(width: 8),
          _captainQuickTabChip(
            label: _t('اللوحة', 'Dashboard'),
            selected: currentTab == 1,
            onTap: () => onSelectTab(1),
          ),
          const SizedBox(width: 8),
          _captainQuickTabChip(
            label: _t('الملف الشخصي', 'Profile'),
            selected: currentTab == 2,
            onTap: () => onSelectTab(2),
          ),
        ],
      ),
    );
  }

  Widget _captainQuickTabChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? context.maslakiTokens.primaryAccent.withValues(alpha: 0.16)
          : context.maslakiTokens.cardPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected
              ? context.maslakiTokens.primaryAccent.withValues(alpha: 0.35)
              : context.maslakiTokens.secondaryAccent.withValues(alpha: 0.22),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: selected
                  ? context.maslakiTokens.primaryAccent
                  : context.maslakiTokens.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              k,
              style: TextStyle(color: context.maslakiTokens.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(color: context.maslakiTokens.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  List<Marker> _markers() {
    final list = <Marker>[];
    final rideForMarkers = _ride ?? _focusedRideSnapshot;
    final pickup = _latLng(rideForMarkers?['pickup']);
    final dropoff = _latLng(rideForMarkers?['dropoff']);
    if (pickup != null) {
      list.add(
        Marker(
          point: pickup,
          width: 40,
          height: 40,
          child: const Icon(
            Icons.trip_origin,
            color: Color(0xFF1B7F4B),
            size: 30,
          ),
        ),
      );
    }
    if (dropoff != null) {
      list.add(
        Marker(
          point: dropoff,
          width: 40,
          height: 40,
          child: const Icon(
            Icons.location_on,
            color: Color(0xFFC62828),
            size: 32,
          ),
        ),
      );
    }
    if (_captainPoint != null) {
      list.add(
        Marker(
          point: _captainPoint!,
          width: 46,
          height: 46,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xFF2E6A51),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.local_taxi, color: Colors.white, size: 28),
          ),
        ),
      );
    }
    return list;
  }

  LatLng? _latLng(dynamic v) {
    if (v is! Map) return null;
    final m = Map<String, dynamic>.from(v);
    final lat = _asDouble(m['latitude']) ?? _asDouble(m['lat']);
    final lng = _asDouble(m['longitude']) ?? _asDouble(m['lng']);
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  List<Map<String, dynamic>> _toMapList(dynamic v) {
    if (v is! List) return const [];
    return v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  int? _asInt(dynamic v) => v is int ? v : tryParseLocalizedInt(v);
  double? _asDouble(dynamic v) =>
      v is num ? v.toDouble() : tryParseLocalizedDouble(v);
  DateTime? _asDate(dynamic v) {
    final t = _str(v);
    if (t == null || t.isEmpty) return null;
    return DateTime.tryParse(t);
  }

  int? _negotiationRemainingSeconds(
    Map<String, dynamic> ride,
    Map<String, dynamic>? myBid,
  ) {
    if (myBid == null) return null;
    final myBidId = _asInt(myBid['id']);
    final currentBidId = _asInt(ride['currentBidId']);
    if (myBidId == null || currentBidId == null || myBidId != currentBidId) {
      return null;
    }
    final timeoutSeconds = 300;
    final anchor = _asDate(myBid['updatedAt']) ?? _asDate(myBid['createdAt']);
    if (anchor == null) return null;
    final expiresAt = anchor.add(Duration(seconds: timeoutSeconds));
    final seconds = expiresAt.difference(DateTime.now()).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  String _countdownText(int seconds) {
    final mm = (seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (seconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  String? _str(dynamic v) {
    final s = '${v ?? ''}'.trim();
    return s.isEmpty ? null : s;
  }

  String _money(int n) {
    final s = n.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (m) => ',',
    );
    return '$s IQD';
  }

  TaxiFareEstimateRange _systemEstimateForRide(Map<String, dynamic> ride) {
    final pickup = _latLng(ride['pickup']);
    final dropoff = _latLng(ride['dropoff']);
    if (pickup == null || dropoff == null) {
      return TaxiFarePolicy.estimateFromDistanceMeters(null);
    }
    final distanceM = _routeService.distanceMeters(pickup, dropoff);
    final durationSeconds = ((distanceM / 1000) / 35 * 3600).round();
    return TaxiFarePolicy.estimateFromDistanceMeters(
      distanceM,
      durationSeconds: durationSeconds,
    );
  }

  String _systemEstimateLabel(Map<String, dynamic> ride) {
    final est = _systemEstimateForRide(ride);
    return '${_money(est.lowIqd)} - ${_money(est.highIqd)}';
  }

  String? _distanceEtaSummary(Map<String, dynamic> ride) {
    var distanceM =
        _asInt(ride['estimatedDistanceM']) ?? _asInt(ride['distanceMeters']);
    var durationSeconds =
        _asInt(ride['estimatedDurationS']) ??
        _asInt(ride['estimatedDurationSeconds']) ??
        _asInt(ride['etaSeconds']);

    if (distanceM == null || distanceM <= 0) {
      final pickup = _latLng(ride['pickup']);
      final dropoff = _latLng(ride['dropoff']);
      if (pickup != null && dropoff != null) {
        distanceM = _routeService.distanceMeters(pickup, dropoff).round();
      }
    }

    if ((durationSeconds == null || durationSeconds <= 0) &&
        distanceM != null &&
        distanceM > 0) {
      durationSeconds = ((distanceM / 1000) / 35 * 3600).round();
    }

    if (distanceM == null || distanceM <= 0 || durationSeconds == null) {
      return null;
    }
    final distanceKm = distanceM / 1000.0;
    final distanceText = distanceKm >= 10
        ? distanceKm.toStringAsFixed(0)
        : distanceKm.toStringAsFixed(1);
    final etaMinutes = (durationSeconds / 60).ceil().clamp(1, 1440);
    return _t(
      'المسافة $distanceText كم • ETA $etaMinutes دقيقة',
      'Distance $distanceText km • ETA $etaMinutes min',
    );
  }

  String? _couponCaptainSummary(Map<String, dynamic> ride) {
    final couponCode =
        _str(ride['couponCodeSnapshot']) ?? _str(ride['couponCode']);
    final discount = _asInt(ride['couponDiscountIqd']) ?? 0;
    if ((couponCode == null || couponCode.isEmpty) && discount <= 0) {
      return null;
    }
    if (discount > 0) {
      return _t(
        'القسيمة $couponCode • خصم ${_money(discount)} (يتحمّله النظام ويُسوّى للكابتن ضمن الاشتراك)',
        'Coupon $couponCode • discount ${_money(discount)} (covered by system and settled to captain subscription)',
      );
    }
    return _t(
      'يوجد كوبون على الرحلة (الخصم يتحمله النظام)',
      'This ride has a coupon (system-covered discount).',
    );
  }

  String _status(String? s) {
    switch (s) {
      case 'searching':
        return _t('جارٍ البحث عن كابتن', 'Searching for captain');
      case 'captain_assigned':
        return _t('تم تعيين الكابتن', 'Captain assigned');
      case 'captain_arriving':
        return _t('في الطريق إلى الزبون', 'On the way to customer');
      case 'ride_started':
        return _t('الرحلة قيد التنفيذ', 'Ride in progress');
      case 'completed':
        return _t('مكتملة', 'Completed');
      case 'cancelled':
        return _t('ملغاة', 'Cancelled');
      case 'expired':
        return _t('منتهية', 'Expired');
      default:
        return _t('غير معروف', 'Unknown');
    }
  }

  String _err(DioException e) {
    return mapDioError(
      e,
      fallback: _t(
        'تعذر الوصول إلى الخادم. حاول مرة أخرى.',
        'Unable to reach server. Please try again.',
      ),
      customMessages: {
        'DELIVERY_SUBSCRIPTION_EXPIRED': _t(
          'انتهى الاشتراك. يرجى طلب تسديد نقدي.',
          'Subscription expired. Please request cash payment.',
        ),
        'DELIVERY_SUBSCRIPTION_PAYMENT_PENDING': _t(
          'تم إرسال طلب التسديد. بانتظار موافقة الإدارة.',
          'Payment request sent. Waiting for admin approval.',
        ),
        'DELIVERY_ACCOUNT_PENDING_APPROVAL': _t(
          'الحساب بانتظار موافقة الإدارة.',
          'Account is pending admin approval.',
        ),
        'TAXI_CHAT_CLOSED': _t(
          'الدردشة متاحة فقط أثناء التفاوض أو الرحلة النشطة.',
          'Taxi chat is available only during negotiation or an active trip.',
        ),
        'TAXI_RIDE_ALREADY_DECLINED': _t(
          'سبق أن رفضت هذا الطلب.',
          'You already declined this request.',
        ),
        'TAXI_CAPTAIN_ALREADY_HAS_BID': _t(
          'لديك عرض قائم على هذا الطلب. عدّل عرضك بدل رفضه.',
          'You already have a bid on this request. Edit it instead of declining.',
        ),
      },
      appendRequestId: true,
    );
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  double? _sanitizeHeading(double v) =>
      (v.isFinite && v >= 0 && v <= 360) ? v : null;
  double? _sanitizeSpeed(double v) => (v.isFinite && v >= 0) ? v * 3.6 : null;
}

class _CaptainLiveDot extends StatefulWidget {
  const _CaptainLiveDot({required this.color, required this.pulsing});

  final Color color;
  final bool pulsing;

  @override
  State<_CaptainLiveDot> createState() => _CaptainLiveDotState();
}

class _CaptainLiveDotState extends State<_CaptainLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _CaptainLiveDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final animate = widget.pulsing && !reduceMotion;
    if (animate && !_c.isAnimating) {
      _c.repeat();
    } else if (!animate && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 16,
      height: 16,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 8 + 8 * _c.value,
              height: 8 + 8 * _c.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color.withValues(alpha: 0.35 * (1 - _c.value)),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaptainOnlineButton extends StatelessWidget {
  const _CaptainOnlineButton({
    required this.online,
    required this.locked,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final bool online;
  final bool locked;
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final bg = locked
        ? tokens.danger.withValues(alpha: 0.14)
        : (online ? tokens.success : tokens.surfaceSecondary);
    final fg = locked
        ? tokens.danger
        : (online ? tokens.surfacePrimary : tokens.textPrimary);
    return Semantics(
      button: true,
      toggled: online,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  onTap!();
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: online ? Colors.transparent : tokens.borderSubtle,
              ),
              boxShadow: online
                  ? [
                      BoxShadow(
                        color: tokens.success.withValues(alpha: 0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Icon(
                    locked
                        ? Icons.lock_rounded
                        : (online
                              ? Icons.power_settings_new_rounded
                              : Icons.play_arrow_rounded),
                    key: ValueKey('$online$locked'),
                    color: fg,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      if (hint != null)
                        Text(
                          hint!,
                          style: TextStyle(
                            color: fg,
                            fontSize: 11.5,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptainPill extends StatelessWidget {
  const _CaptainPill({
    required this.text,
    required this.color,
    this.filled = false,
  });

  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: filled ? 0.22 : 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}
