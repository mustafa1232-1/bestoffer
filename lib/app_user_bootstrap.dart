// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:collection';
import 'dart:ui';

import 'package:app_links/app_links.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:maslaki/l10n/app_localizations.dart';

import 'core/calls/in_app_call_overlay_coordinator.dart';
import 'core/calls/incoming_call_service.dart';
import 'core/constants/api.dart';
import 'core/diagnostics/build_identity_guard.dart';
import 'core/diagnostics/build_info.dart';
import 'core/diagnostics/qa_build_badge.dart';
import 'core/errors/app_runtime_error_presentation.dart';
import 'core/i18n/app_localizations_context.dart';
import 'core/navigation/app_route_observer.dart';
import 'core/network/phone_verification_prompt.dart';
import 'core/platform/edge_to_edge_system_ui.dart';
import 'core/platform/app_flavor.dart';
import 'core/platform/app_platform_capabilities.dart';
import 'core/media/media_cache_service.dart';
import 'core/notifications/local_notification_service.dart';
import 'core/notifications/notification_navigation.dart';
import 'core/notifications/push_notification_service.dart';
import 'core/realtime/maslaki_realtime_service.dart';
import 'core/sections/section_availability_controller.dart';
import 'core/sections/app_maintenance_screen.dart';
import 'core/sections/section_availability_models.dart';
import 'core/settings/app_settings_controller.dart';
import 'core/storage/secure_storage.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/state/auth_controller.dart';
import 'features/orders/state/live_cart_sync.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/auth/presentation/mandatory_phone_verification_screen.dart';
import 'features/admin/ui/admin_dashboard_screen.dart';
import 'features/customer/ui/maslaki_user_shell.dart';
import 'features/orders/ui/widgets/customer_active_order_banner.dart';
import 'features/services/ui/maslaki_services_operations_screen.dart';
import 'features/notifications/data/notifications_api.dart';
import 'features/notifications/state/notifications_controller.dart';
import 'features/social/ui/social_call_screen.dart';
import 'features/social/ui/social_content_navigation.dart';
import 'features/startup/state/app_startup_controller.dart';
import 'features/startup/ui/app_first_launch_screen.dart';
import 'features/settings/ui/pages/settings_account_screen.dart';

const _sentryDsn = String.fromEnvironment('SENTRY_DSN', defaultValue: '');
const _appEnvName = String.fromEnvironment(
  'APP_ENV',
  defaultValue: 'development',
);
const _appVersionName = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: 'dev',
);
final _crashReportGate = _CrashReportGate();

Future<void> _runAppWithOptionalSentry(Widget app) async {
  if (_sentryDsn.trim().isEmpty) {
    runApp(app);
    return;
  }

  await SentryFlutter.init((options) {
    options.dsn = _sentryDsn.trim();
    options.environment = _appEnvName.trim();
    options.release = _appVersionName.trim();
    options.sendDefaultPii = false;
    options.enableAppLifecycleBreadcrumbs = true;
    options.enableUserInteractionBreadcrumbs = false;
    options.enableAutoNativeBreadcrumbs = true;
    options.beforeBreadcrumb = (breadcrumb, hint) {
      if (breadcrumb == null) {
        return null;
      }
      final rawData = breadcrumb.data ?? const <String, dynamic>{};
      final scrubbed = Map<String, dynamic>.from(rawData);
      for (final key in scrubbed.keys.toList()) {
        final lower = key.toLowerCase();
        if (lower.contains('token') ||
            lower.contains('secret') ||
            lower.contains('password') ||
            lower.contains('authorization') ||
            lower.contains('phone') ||
            lower.contains('address') ||
            lower.contains('payment')) {
          scrubbed[key] = '[redacted]';
        }
      }
      return Breadcrumb(
        message: breadcrumb.message,
        category: breadcrumb.category,
        type: breadcrumb.type,
        level: breadcrumb.level,
        data: scrubbed,
        timestamp: breadcrumb.timestamp,
      );
    };
  }, appRunner: () => runApp(app));
}

/// Purpose:
/// Ù†Ù‚Ø·Ø© Ø§Ù„Ø¥Ù‚Ù„Ø§Ø¹ Ø§Ù„Ø±Ø¦ÙŠØ³ÙŠØ© Ù„ØªØ·Ø¨ÙŠÙ‚ Ø§Ù„Ø¹Ù…ÙŠÙ„/Ø§Ù„Ø£Ø¯Ù…Ù†/Ø§Ù„Ù…ÙˆØ¸ÙÙŠÙ† Ø¯Ø§Ø®Ù„ Flutter.
///
/// Used by:
/// - Android/iOS/Desktop entrypoint Ø§Ù„Ø¹Ø§Ø¯ÙŠ
///
/// Depends on:
/// - Riverpod bootstrap
/// - auth/startup/settings controllers
/// - local/push notifications
/// - in-app call overlays
///
/// Critical notes:
/// - ØªØ±ØªÙŠØ¨ Ø§Ù„ØªÙ‡ÙŠØ¦Ø© Ù‡Ù†Ø§ Ø­Ø³Ø§Ø³: Flutter bindings -> error hooks -> notifications
///   -> startup bootstrap -> auth bootstrap -> routing.
/// - Ø£ÙŠ ÙƒØ³Ø± Ù‡Ù†Ø§ ÙŠØ¸Ù‡Ø± Ø¹Ø§Ø¯Ø©Ù‹ ÙƒØ´Ø§Ø´Ø© Ø¨ÙŠØ¶Ø§Ø¡ Ø£Ùˆ ØªØ¹Ù„ÙŠÙ‚ Ù…Ø¨ÙƒØ± Ù‚Ø¨Ù„ Ø¸Ù‡ÙˆØ± Ø£ÙˆÙ„ Ø´Ø§Ø´Ø©.
///
/// Maintenance notes:
/// - Ø¥Ø°Ø§ Ù„Ù… ÙŠÙØªØ­ Ø§Ù„ØªØ·Ø¨ÙŠÙ‚ Ø£Ùˆ ØªØ¹Ø·Ù„ Ù…Ø¨Ø§Ø´Ø±Ø© Ø¨Ø¹Ø¯ Ø§Ù„Ø¥Ù‚Ù„Ø§Ø¹ØŒ Ø§Ø¨Ø¯Ø£ Ù…Ù† Ù‡Ø°Ø§ Ø§Ù„Ù…Ù„Ù Ø«Ù…
///   Ø§ÙØ­Øµ `AppStartupController`, `AuthController` ÙˆØªÙ‡ÙŠØ¦Ø© Ø§Ù„Ø¥Ø´Ø¹Ø§Ø±Ø§Øª.
void runUserAppBootstrap() {
  AppFlavorContext.setCurrent(AppFlavor.user);
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await configureEdgeToEdgeSystemUi();
    _logStartupEvent(
      'startup_begin',
      status: 'binding_ready',
      duration: Duration.zero,
    );
    installAppRuntimeErrorPresentation();
    if (!await BuildIdentityGuard.validateOrShow(BuildIdentitySpec.user)) {
      return;
    }

    // Build-identity contract (Social V3 §0): prove which binary is running.
    // The compile-time line is emitted synchronously so it survives even an
    // early crash; the enriched line adds the runtime applicationId/version.
    debugPrint(BuildInfo.compileTime.toLogLine());
    unawaited(BuildInfo.load().then((info) => debugPrint(info.toLogLine())));

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      final stack = details.stack ?? StackTrace.current;
      Zone.current.handleUncaughtError(details.exception, stack);
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      _reportFatalError('platform', error, stack);
      return true;
    };

    if (appSupportsPushMessaging) {
      try {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
        _logStartupEvent(
          'firebase_init_result',
          status: 'background_handler_registered',
          duration: Duration.zero,
        );
      } catch (error) {
        _logStartupEvent(
          'firebase_init_result',
          status: 'background_handler_failed',
          duration: Duration.zero,
          errorType: error.runtimeType.toString(),
        );
      }
    } else {
      _logStartupEvent(
        'firebase_init_result',
        status: 'unsupported_platform',
        duration: Duration.zero,
      );
    }
    await _runAppWithOptionalSentry(
      ProviderScope(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.user),
          appStartupInitialDoneProvider.overrideWithValue(false),
          appSettingsStorageScopeProvider.overrideWithValue(
            AppFlavor.user.storageScope,
          ),
        ],
        child: const MaslakiApp(),
      ),
    );
  }, (error, stack) => _reportFatalError('zone', error, stack));
}

void _logStartupEvent(
  String event, {
  required String status,
  required Duration duration,
  int? statusCode,
  String? errorType,
}) {
  final fields = <String>[
    'platform=$appPlatformName',
    'status=$status',
    'durationMs=${duration.inMilliseconds}',
    if (statusCode != null) 'statusCode=$statusCode',
    if (errorType != null && errorType.trim().isNotEmpty)
      'errorType=${_sanitizeStartupLogValue(errorType)}',
  ];
  debugPrint('[startup][$event] ${fields.join(' ')}');
}

String _sanitizeStartupLogValue(String value) {
  final text = value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
  if (text.length <= 160) return text;
  return '${text.substring(0, 160)}...';
}

/// ÙŠØ±Ø³Ù„ Ø§Ù„Ø£Ø®Ø·Ø§Ø¡ Ø§Ù„Ù‚Ø§ØªÙ„Ø© Ø¥Ù„Ù‰ `debugPrint` Ø¨Ø´ÙƒÙ„ Ø®ÙÙŠÙ ÙŠÙ…ÙƒÙ† Ø§Ù„Ø§Ø¹ØªÙ…Ø§Ø¯ Ø¹Ù„ÙŠÙ‡ Ø­ØªÙ‰
/// Ø¹Ù†Ø¯Ù…Ø§ Ù„Ø§ ØªÙƒÙˆÙ† Ø¨Ø§Ù‚ÙŠ Ø§Ù„Ø®Ø¯Ù…Ø§Øª Ø£Ùˆ Ø§Ù„Ù€ crash reporters Ø¬Ø§Ù‡Ø²Ø© Ø¨Ø¹Ø¯.
void _reportFatalError(String source, Object error, StackTrace stack) {
  final fingerprint = _crashReportGate.buildFingerprint(
    source: source,
    error: error,
    stack: stack,
  );
  if (!_crashReportGate.tryAcquire(fingerprint)) {
    debugPrint('[fatal][$source] duplicate crash suppressed');
    return;
  }
  // Keep this lightweight: survives both debug and release.
  debugPrint('[fatal][$source] $error');
  debugPrintStack(stackTrace: stack, label: '[fatal][$source] stack');
  unawaited(
    _reportCrashEvent(
      source: source,
      error: error,
      stack: stack,
      fingerprint: fingerprint,
    ).whenComplete(() => _crashReportGate.release(fingerprint)),
  );
}

Future<void> _reportCrashEvent({
  required String source,
  required Object error,
  required StackTrace stack,
  required String fingerprint,
}) async {
  try {
    final store = SecureStore();
    final token = await store.readToken();
    if (token == null || token.trim().isEmpty) return;

    final dio = Dio(
      BaseOptions(
        baseUrl: Api.baseUrl,
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
          'X-Client-Platform': appPlatformName,
        },
      ),
    );

    // APP_VERSION is rarely passed at build time ("dev"); use the installed
    // version so crashes can be tied to a release.
    var appVersion = _appVersionName;
    if (appVersion.trim().isEmpty || appVersion == 'dev') {
      appVersion = (await BuildInfo.load()).appVersion;
    }
    await dio.post(
      '/api/system/crash-events',
      data: {
        'source': source,
        'message': '$error',
        'stackTrace': '$stack',
        'platform': appPlatformName,
        'appVersion': appVersion,
        'extra': {
          'fingerprint': fingerprint,
          'environment': kReleaseMode ? 'production' : _appEnvName,
        },
      },
    );
  } catch (_) {
    // Do not throw from fatal reporter.
  }
}

class _CrashReportGate {
  _CrashReportGate({
    Duration duplicateWindow = const Duration(minutes: 2),
    Duration rateWindow = const Duration(minutes: 2),
    int maxEventsPerWindow = 8,
  }) : _duplicateWindow = duplicateWindow,
       _rateWindow = rateWindow,
       _maxEventsPerWindow = maxEventsPerWindow;

  final Duration _duplicateWindow;
  final Duration _rateWindow;
  final int _maxEventsPerWindow;
  final Map<String, DateTime> _recentFingerprints = <String, DateTime>{};
  final Set<String> _inFlightFingerprints = <String>{};
  final ListQueue<DateTime> _recentReports = ListQueue<DateTime>();

  String buildFingerprint({
    required String source,
    required Object error,
    required StackTrace stack,
  }) {
    final stackLines = stack
        .toString()
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(6)
        .join('|');
    return [
      source.trim().toLowerCase(),
      error.runtimeType.toString(),
      '$error'.trim(),
      stackLines,
    ].join('::');
  }

  bool tryAcquire(String fingerprint) {
    final now = DateTime.now();
    _prune(now);
    if (_inFlightFingerprints.contains(fingerprint)) {
      return false;
    }
    final previous = _recentFingerprints[fingerprint];
    if (previous != null && now.difference(previous) < _duplicateWindow) {
      return false;
    }
    if (_recentReports.length >= _maxEventsPerWindow) {
      return false;
    }
    _inFlightFingerprints.add(fingerprint);
    _recentFingerprints[fingerprint] = now;
    _recentReports.addLast(now);
    return true;
  }

  void release(String fingerprint) {
    _inFlightFingerprints.remove(fingerprint);
  }

  void _prune(DateTime now) {
    while (_recentReports.isNotEmpty &&
        now.difference(_recentReports.first) >= _rateWindow) {
      _recentReports.removeFirst();
    }
    final expired = _recentFingerprints.entries
        .where((entry) => now.difference(entry.value) >= _duplicateWindow)
        .map((entry) => entry.key)
        .toList(growable: false);
    for (final key in expired) {
      _recentFingerprints.remove(key);
    }
  }
}

/// Ø§Ù„ØºÙ„Ø§Ù Ø§Ù„Ø£Ø¹Ù„Ù‰ Ù„Ù„ØªØ·Ø¨ÙŠÙ‚. Ù…Ø³Ø¤ÙˆÙ„ÙŠØªÙ‡ Ø§Ù„Ø£Ø³Ø§Ø³ÙŠØ© ØªÙ…Ø±ÙŠØ± locale/theme/routing
/// ÙˆØ±Ø¨Ø· Ø·Ø¨Ù‚Ø§Øª Ø§Ù„Ø¥Ø´Ø¹Ø§Ø±Ø§Øª ÙˆØ§Ù„ØªÙ†Ù‚Ù„ Ø¨Ø­Ø§Ù„Ø© Ø§Ù„Ù…ØµØ§Ø¯Ù‚Ø© Ø§Ù„Ø­Ø§Ù„ÙŠØ©.
class MaslakiApp extends ConsumerStatefulWidget {
  const MaslakiApp({super.key});

  @override
  ConsumerState<MaslakiApp> createState() => _MaslakiAppState();
}

class _MaslakiAppState extends ConsumerState<MaslakiApp>
    with WidgetsBindingObserver {
  static const Duration _authBootstrapTimeout = Duration(seconds: 20);
  static const Duration _startupStepTimeout = Duration(seconds: 75);
  static const Duration _bestEffortStepTimeout = Duration(seconds: 8);

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final SentryNavigatorObserver _sentryObserver = SentryNavigatorObserver();
  final _OpsBreadcrumbNavigatorObserver _opsBreadcrumbObserver =
      _OpsBreadcrumbNavigatorObserver();
  ProviderSubscription<AuthState>? _authStateSub;
  StreamSubscription<NotificationTapPayload>? _notificationTapSub;
  StreamSubscription<NotificationTapPayload>? _pushTapSub;
  StreamSubscription<Uri>? _appLinkSub;
  StreamSubscription<NotificationLiveEvent>? _socialCallSub;
  StreamSubscription<void>? _phoneVerificationPromptSub;
  Timer? _socialCallReconnectTimer;
  NotificationTapPayload? _pendingTapPayload;
  _PendingIncomingSocialCall? _pendingIncomingSocialCall;
  StreamSubscription<CallEvent?>? _callKitEventSub;
  int? _pushSyncedUserId;
  int? _socialCallLastEventId;
  bool _pushSyncInFlight = false;
  bool _roleMismatchLogoutInFlight = false;
  bool _phoneVerificationPromptInFlight = false;
  bool _phoneVerificationPromptRequested = false;
  bool _phoneVerificationServerGateActive = false;
  int _socialCallReconnectAttempt = 0;
  String? _lastOpenedExternalReelLink;

  /// ÙŠØ±Ø§Ù‚Ø¨ ØªØºÙŠÙ‘Ø± Ø¬Ù„Ø³Ø© Ø§Ù„Ù…ØµØ§Ø¯Ù‚Ø© ÙˆÙŠØ­ÙˆÙ‘Ù„ Ø§Ù„ØªØ·Ø¨ÙŠÙ‚ Ø¨ÙŠÙ† Ø´Ø§Ø´Ø© Ø§Ù„Ø¯Ø®ÙˆÙ„ ÙˆØ§Ù„ÙˆØ¬Ù‡Ø©
  /// Ø§Ù„Ù…Ù†Ø§Ø³Ø¨Ø© Ù„Ù„Ø¯ÙˆØ±ØŒ ÙƒÙ…Ø§ ÙŠØ±Ø¨Ø· listeners Ø§Ù„Ø®Ø§ØµØ© Ø¨Ø§Ù„Ù†Ù‚Ø± Ø¹Ù„Ù‰ Ø§Ù„Ø¥Ø´Ø¹Ø§Ø±Ø§Øª.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initExternalReelLinks();
    ref.read(liveCartSyncProvider).start();
    _authStateSub = ref.listenManual<AuthState>(authControllerProvider, (
      previous,
      next,
    ) {
      _handleAuthStateChanged(previous, next);
    });
    _phoneVerificationPromptSub = PhoneVerificationPromptCoordinator
        .instance
        .requests
        .listen((_) => _handlePhoneVerificationPrompt());
    if (PhoneVerificationPromptCoordinator.instance.takePending()) {
      _phoneVerificationServerGateActive = true;
    }
    Future.microtask(() async {
      if (!mounted) return;
      final authBootstrap = _guardedStartupStep(
        'auth_bootstrap',
        ref.read(authControllerProvider.notifier).bootstrap(),
        timeout: _authBootstrapTimeout,
      );
      await _guardedStartupStep(
        'media_cache_maintenance',
        ref.read(mediaCacheServiceProvider).scheduleMaintenance(),
        timeout: _bestEffortStepTimeout,
      );
      if (!mounted) return;
      await _guardedStartupStep(
        'app_startup_bootstrap',
        ref.read(appStartupControllerProvider.notifier).bootstrap(),
        timeout: _startupStepTimeout,
      );
      if (!mounted) return;
      await _guardedStartupStep(
        'section_availability_bootstrap',
        ref.read(sectionAvailabilityControllerProvider.notifier).bootstrap(),
        timeout: _bestEffortStepTimeout,
      );
      if (!mounted) return;
      final localNotifications = ref.read(localNotificationsProvider);
      await _guardedStartupStep(
        'local_notifications_initialize',
        localNotifications.initialize(),
        timeout: _bestEffortStepTimeout,
      );
      if (!mounted) return;
      _notificationTapSub = localNotifications.tapStream.listen(
        _handleNotificationTap,
      );
      _bindCallKitEvents();
      await authBootstrap;
      if (!mounted) return;
      final auth = ref.read(authControllerProvider);
      // Cold start from the lock-screen "Answer" button: join that call now.
      unawaited(_restoreAcceptedCallKitCall());
      if (_hasVerifiedSession(auth)) {
        await _guardedStartupStep(
          'realtime_bind',
          ref.read(maslakiRealtimeServiceProvider).bindAuthenticatedSession(),
          timeout: _bestEffortStepTimeout,
        );
        if (!mounted) return;
        await _ensurePushReadyAndSync(auth);
      }
    });
  }

  Future<void> _guardedStartupStep(
    String label,
    Future<void> future, {
    required Duration timeout,
  }) async {
    final watch = Stopwatch()..start();
    if (label == 'auth_bootstrap') {
      _logStartupEvent(
        'session_restore_begin',
        status: 'auth_bootstrap',
        duration: Duration.zero,
      );
    }
    try {
      await future.timeout(timeout);
      if (label == 'auth_bootstrap') {
        _logStartupEvent(
          'session_restore_result',
          status: 'completed',
          duration: watch.elapsed,
        );
      }
    } catch (error, stack) {
      if (label == 'auth_bootstrap') {
        _logStartupEvent(
          'session_restore_result',
          status: 'timeout_or_error',
          duration: watch.elapsed,
          errorType: error.runtimeType.toString(),
        );
      }
      debugPrint('[startup][$label] $error');
      debugPrintStack(stackTrace: stack, label: '[startup][$label] stack');
    }
  }

  void _initExternalReelLinks() {
    final appLinks = AppLinks();
    unawaited(() async {
      try {
        final initial = await appLinks.getInitialLink();
        if (!mounted || initial == null) return;
        _handleExternalReelLink(initial);
      } catch (error) {
        debugPrint('[app-link] initial link ignored: $error');
      }
    }());
    _appLinkSub = appLinks.uriLinkStream.listen(
      _handleExternalReelLink,
      onError: (Object error) {
        debugPrint('[app-link] stream link ignored: $error');
      },
    );
  }

  void _handleExternalReelLink(Uri uri) {
    final reelId = userExternalReelIdFromUri(uri);
    if (reelId == null) return;
    final key = uri.toString();
    if (_lastOpenedExternalReelLink == key) return;
    _lastOpenedExternalReelLink = key;
    _openExternalReel(reelId);
  }

  void _openExternalReel(int reelId) {
    final auth = ref.read(authControllerProvider);
    if (auth.isMaslakiServicesOperator) {
      _redirectToHome(auth);
      return;
    }
    final nav = _navigatorKey.currentState;
    if (nav == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openExternalReel(reelId);
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(openSocialReelsV3(nav.context, reelId: reelId));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authStateSub?.close();
    _notificationTapSub?.cancel();
    _pushTapSub?.cancel();
    _appLinkSub?.cancel();
    _socialCallSub?.cancel();
    _phoneVerificationPromptSub?.cancel();
    _socialCallReconnectTimer?.cancel();
    _callKitEventSub?.cancel();
    super.dispose();
  }

  void _handlePhoneVerificationPrompt() {
    if (!PhoneVerificationPromptCoordinator.instance.takePending()) return;
    if (!mounted || _phoneVerificationServerGateActive) return;
    setState(() {
      _phoneVerificationServerGateActive = true;
    });
  }

  Future<void> _openPhoneVerificationPrompt() async {
    if (!mounted ||
        _phoneVerificationPromptInFlight ||
        !_phoneVerificationPromptRequested) {
      return;
    }
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthed || !auth.isCustomer) return;
    // The root auth gate already owns the screen when the local user model is
    // known to be unverified. This overlay is for a newer server-side gate that
    // the running client discovered from a 428 response.
    if (auth.user?.phoneVerified != true) {
      _phoneVerificationPromptRequested = false;
      return;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openPhoneVerificationPrompt();
      });
      return;
    }
    _phoneVerificationPromptRequested = false;
    _phoneVerificationPromptInFlight = true;
    try {
      await navigator.push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) =>
              const MandatoryPhoneVerificationScreen(allowLogout: false),
        ),
      );
    } finally {
      _phoneVerificationPromptInFlight = false;
    }
  }

  /// Native Answer / Decline buttons (CallKit / Android call UI).
  void _bindCallKitEvents() {
    if (!IncomingCallService.supported || _callKitEventSub != null) return;
    _callKitEventSub = FlutterCallkitIncoming.onEvent.listen((event) {
      switch (event) {
        case CallEventActionCallAccept(:final callKitParams):
          final call = CallKitCallRef.fromParams(callKitParams);
          if (call == null) return;
          unawaited(
            _openIncomingSocialCall(
              threadId: call.threadId,
              sessionId: call.sessionId,
              remoteDisplayName: call.callerName,
              initialAction: 'accept',
              callUuid: call.callUuid,
            ),
          );
        case CallEventActionCallDecline(:final callKitParams):
          // Native layers post the same token when the app is closed; the
          // server ignores the second decline.
          final call = CallKitCallRef.fromParams(callKitParams);
          unawaited(
            IncomingCallService.declineWithToken(call?.callActionToken),
          );
        case CallEventActionCallEnded(:final callKitParams):
          final call = CallKitCallRef.fromParams(callKitParams);
          if (call == null) return;
          // The user can hang up from the Android ongoing-call notification or
          // iOS CallKit while Flutter is backgrounded. Mirror that native
          // action to the server so the peer ends immediately as well.
          unawaited(
            ref
                .read(socialCallApiProvider)
                .sendThreadCallSignal(
                  threadId: call.threadId,
                  sessionId: call.sessionId,
                  signalType: 'hangup',
                )
                .catchError((_) => <String, dynamic>{}),
          );
        default:
          break;
      }
    });
  }

  Future<void> _restoreAcceptedCallKitCall() async {
    final calls = await IncomingCallService.activeCalls();
    for (final call in calls) {
      if (!call.accepted) continue;
      await _openIncomingSocialCall(
        threadId: call.threadId,
        sessionId: call.sessionId,
        remoteDisplayName: call.callerName,
        initialAction: 'accept',
        callUuid: call.callUuid,
      );
      return;
    }
  }

  /// ÙŠØ¹ÙŠØ¯ Ø§Ù„Ù…Ø³ØªØ®Ø¯Ù… Ø¥Ù„Ù‰ Ø´Ø§Ø´Ø© Ø§Ù„Ø¯Ø®ÙˆÙ„ Ø¨Ø¹Ø¯ logout Ø£Ùˆ Ø§Ù†ØªÙ‡Ø§Ø¡ Ø§Ù„Ø¬Ù„Ø³Ø©.
  ///
  /// Maintenance notes:
  /// - Ø¥Ø°Ø§ Ø¨Ù‚ÙŠØª Ø´Ø§Ø´Ø© Ù‚Ø¯ÙŠÙ…Ø© ÙÙŠ stack Ø¨Ø¹Ø¯ logout Ø§ÙØ­Øµ Ù‡Ø°Ø§ Ø§Ù„Ù…Ø³Ø§Ø± Ù…Ø¹
  ///   listeners Ø§Ù„Ø®Ø§ØµØ© Ø¨Ù€ `AuthController`.
  void _redirectToLogin() {
    final nav = _navigatorKey.currentState;
    if (nav == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _redirectToLogin();
      });
      return;
    }
    nav.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  /// ÙŠÙˆØ¬Ù‡ Ø§Ù„Ù…Ø³ØªØ®Ø¯Ù… Ø¥Ù„Ù‰ home Ø§Ù„Ù…Ù†Ø§Ø³Ø¨Ø© Ù„Ø¯ÙˆØ±Ù‡ Ø¨Ø¹Ø¯ Ù†Ø¬Ø§Ø­ bootstrap Ø£Ùˆ login.
  void _redirectToHome(AuthState auth) {
    final nav = _navigatorKey.currentState;
    if (nav == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _redirectToHome(auth);
      });
      return;
    }
    nav.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => _homeForAuth(auth)),
      (route) => false,
    );
  }

  /// ÙŠØ®ØªØ§Ø± Ø´Ø§Ø´Ø© Ø§Ù„Ø¨Ø¯Ø§ÙŠØ© Ø§Ù„ØµØ­ÙŠØ­Ø© Ø­Ø³Ø¨ claims Ø§Ù„Ø¬Ù„Ø³Ø© Ø§Ù„Ø­Ø§Ù„ÙŠØ©.
  ///
  /// Critical notes:
  /// - Ù‡Ø°Ø§ Ù„ÙŠØ³ route guard ÙƒØ§Ù…Ù„Ø§Ù‹ØŒ Ù„ÙƒÙ†Ù‡ Ø£ÙˆÙ„ Ù†Ù‚Ø·Ø© ØªÙ‚Ø³ÙŠÙ… UX Ø­Ø³Ø¨ Ø§Ù„Ø¯ÙˆØ±.
  Widget _homeForAuth(AuthState auth) {
    // Staff accounts use the user app shell until the dedicated employee app
    // is released. Route by the persisted role explicitly so a transient
    // permissions snapshot cannot send the account back to login.
    final role = auth.user?.role.trim().toLowerCase();
    if (auth.isMaslakiServicesOperator) {
      return const MaslakiServicesOperationsScreen();
    }
    if (role == 'staff' || auth.isAdminDashboardUser) {
      return const AdminDashboardScreen();
    }
    return const MaslakiUserShell();
  }

  bool _isUserAppRole(AuthState auth) {
    final role = auth.user?.role.trim().toLowerCase();
    return role == 'staff' ||
        auth.isCustomer ||
        auth.isAdminDashboardUser ||
        auth.isServiceProvider;
  }

  bool _hasVerifiedSession(AuthState auth) =>
      auth.isAuthed && auth.user != null;

  void _addOpsBreadcrumb({
    required String message,
    required String category,
    Map<String, dynamic> data = const <String, dynamic>{},
  }) {
    if (_sentryDsn.trim().isEmpty) return;
    Sentry.addBreadcrumb(
      Breadcrumb(
        message: message,
        category: category,
        type: 'navigation',
        level: SentryLevel.info,
        data: data,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(ref.read(maslakiRealtimeServiceProvider).setAppActive(false));
      return;
    }
    unawaited(ref.read(maslakiRealtimeServiceProvider).setAppActive(true));
    unawaited(
      ref
          .read(sectionAvailabilityControllerProvider.notifier)
          .refresh(silent: true),
    );
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthed || auth.user == null) return;
    unawaited(_ensurePushReadyAndSync(auth));
  }

  /// ÙŠØ¤Ø¬Ù„ ÙØªØ­ ÙˆØ¬Ù‡Ø© Ø§Ù„Ø¥Ø´Ø¹Ø§Ø± Ø­ØªÙ‰ ØªØªÙˆÙØ± Ø¬Ù„Ø³Ø© ÙˆÙ…Ù„Ø§Ø­Ù‚ navigator.
  void _handleNotificationTap(NotificationTapPayload payload) {
    _addOpsBreadcrumb(
      message: 'notification_received',
      category: 'notifications',
      data: {'target': payload.target ?? '', 'type': payload.type ?? ''},
    );
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthed) {
      _pendingTapPayload = payload;
      return;
    }
    final quickAction = (payload.quickActionId ?? '').trim().toLowerCase();
    if (quickAction.isEmpty || quickAction == 'open') {
      unawaited(_trackNotificationAction(payload, requestState: 'opened'));
    }
    if (quickAction.isNotEmpty && quickAction != 'open') {
      unawaited(_trackNotificationAction(payload, requestState: 'ignored'));
    }
    _openFromNotificationPayload(payload);
  }

  void _handleAuthStateChanged(AuthState? previous, AuthState next) {
    final wasAuthed = previous == null ? false : _hasVerifiedSession(previous);
    final isAuthed = _hasVerifiedSession(next);
    final previousUserId = previous?.user?.id;
    final nextUserId = next.user?.id;
    final previousBindingKey = previous == null
        ? null
        : _buildCallLiveBindingKey(previous);
    final nextBindingKey = _buildCallLiveBindingKey(next);

    final verificationResolved = next.user?.phoneVerified == true;
    if (_phoneVerificationServerGateActive &&
        (!isAuthed || verificationResolved)) {
      if (mounted) {
        setState(() {
          _phoneVerificationServerGateActive = false;
        });
      }
    }

    if (_phoneVerificationPromptRequested && isAuthed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openPhoneVerificationPrompt();
      });
    }

    if (wasAuthed && !isAuthed) {
      _pushSyncedUserId = null;
      unawaited(ref.read(pushNotificationsProvider).unregisterCurrentToken());
      unawaited(ref.read(maslakiRealtimeServiceProvider).clearSession());
      unawaited(_syncCallLiveStreams(next));
      if (!next.guestMode) {
        _redirectToLogin();
      }
      return;
    }

    if (!wasAuthed && isAuthed) {
      _addOpsBreadcrumb(
        message: 'user_login_success',
        category: 'auth',
        data: {'role': next.user?.role ?? '', 'userId': next.user?.id ?? 0},
      );
      final startup = ref.read(appStartupControllerProvider);
      if (startup.isReady) {
        _redirectToHome(next);
      }
    }

    if (isAuthed) {
      unawaited(
        ref.read(maslakiRealtimeServiceProvider).bindAuthenticatedSession(),
      );
    }

    if (isAuthed && nextUserId != null && previousUserId != nextUserId) {
      unawaited(_ensurePushReadyAndSync(next));
    }

    if (previousBindingKey != nextBindingKey) {
      unawaited(_syncCallLiveStreams(next));
    }
  }

  Future<void> _ensurePushReadyAndSync(AuthState auth) async {
    if (!mounted || !auth.isAuthed || auth.user == null) return;
    ref.read(notificationsControllerProvider.notifier).startRealtime();
    final push = ref.read(pushNotificationsProvider);
    final initWatch = Stopwatch()..start();
    try {
      await push.initialize().timeout(_bestEffortStepTimeout);
      _logStartupEvent(
        'push_init_result',
        status: 'initialized',
        duration: initWatch.elapsed,
      );
    } catch (error) {
      _logStartupEvent(
        'push_init_result',
        status: 'ignored_timeout_or_error',
        duration: initWatch.elapsed,
        errorType: error.runtimeType.toString(),
      );
      return;
    }
    if (!mounted) return;
    _pushTapSub ??= push.tapStream.listen(_handleNotificationTap);

    final userId = auth.user!.id;
    if (_pushSyncInFlight || _pushSyncedUserId == userId) return;
    _pushSyncInFlight = true;
    final syncWatch = Stopwatch()..start();
    try {
      final synced = await push
          .syncToken(userId: userId)
          .timeout(_bestEffortStepTimeout);
      if (synced) _pushSyncedUserId = userId;
      _logStartupEvent(
        'push_init_result',
        status: synced ? 'token_synced' : 'token_not_ready',
        duration: syncWatch.elapsed,
      );
    } catch (error) {
      _logStartupEvent(
        'push_init_result',
        status: 'sync_ignored_timeout_or_error',
        duration: syncWatch.elapsed,
        errorType: error.runtimeType.toString(),
      );
      // Keep sync best-effort; lifecycle resume will retry if needed.
    } finally {
      _pushSyncInFlight = false;
    }
  }

  Future<void> _trackNotificationAction(
    NotificationTapPayload payload, {
    required String requestState,
    Map<String, dynamic> extra = const {},
  }) async {
    try {
      final api = NotificationsApi(ref.read(dioClientProvider).dio);
      await api.trackAction(
        actionId: (payload.quickActionId ?? 'open').trim().isEmpty
            ? 'open'
            : payload.quickActionId!.trim().toLowerCase(),
        notificationId: payload.notificationId,
        target: payload.target,
        entityType: payload.targetEntity,
        entityId: payload.entityId,
        requestState: requestState,
        payload: {
          if (payload.orderId != null) 'orderId': payload.orderId,
          if (payload.rideId != null) 'rideId': payload.rideId,
          if (payload.type != null) 'type': payload.type,
          if (extra.isNotEmpty) ...extra,
        },
      );
    } catch (_) {
      // Best-effort operational telemetry.
    }
  }

  /// ÙŠÙØªØ­ Ø§Ù„Ù…Ø³Ø§Ø± Ø§Ù„Ù†Ø§ØªØ¬ Ù…Ù† payload Ø§Ù„Ø¥Ø´Ø¹Ø§Ø± Ø¯Ø§Ø®Ù„ navigator Ø§Ù„Ø±Ø¦ÙŠØ³ÙŠ.
  ///
  /// Maintenance notes:
  /// - Ø¹Ù†Ø¯ Ø§Ù„Ø´ÙƒÙˆÙ‰ Ù…Ù† "Ø§Ù„Ø¶ØºØ· Ø¹Ù„Ù‰ Ø§Ù„Ø¥Ø´Ø¹Ø§Ø± Ù„Ø§ ÙŠÙØªØ­ Ø´ÙŠØ¦Ø§Ù‹" Ø§ÙØ­Øµ:
  ///   payload -> `NotificationNavigation` -> navigator state -> auth state.
  void _openFromNotificationPayload(NotificationTapPayload payload) {
    final nav = _navigatorKey.currentState;
    if (nav == null) {
      _pendingTapPayload = payload;
      return;
    }

    unawaited(() async {
      await ref
          .read(sectionAvailabilityControllerProvider.notifier)
          .refresh(silent: true);
      if (!mounted) return;
      final auth = ref.read(authControllerProvider);
      if ((payload.target ?? '').trim().toLowerCase() ==
              'device_login_approval' &&
          auth.isCustomer) {
        await nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const SettingsAccountScreen(),
          ),
        );
        return;
      }
      if (auth.isMaslakiServicesOperator) {
        if (_isServicesOperatorNotification(payload)) {
          await NotificationNavigation.open(
            navigator: nav,
            auth: auth,
            payload: payload,
          );
          await _trackNotificationAction(
            payload,
            requestState: 'services_operator_target_opened',
          );
        } else {
          _redirectToHome(auth);
          await _trackNotificationAction(
            payload,
            requestState: 'services_operator_home_only',
          );
        }
        return;
      }
      await NotificationNavigation.open(
        navigator: nav,
        auth: auth,
        payload: payload,
      );
    }());
  }

  bool _isServicesOperatorNotification(NotificationTapPayload payload) {
    final target = (payload.target ?? '').trim().toLowerCase();
    final type = (payload.type ?? '').trim().toLowerCase();
    final targetModule = (payload.targetModule ?? '').trim().toLowerCase();
    final requestId =
        payload.requestId ??
        (target == 'service_request_details' ? payload.entityId : null);
    if ((requestId ?? 0) <= 0) return false;
    return target == 'service_request_details' ||
        target == 'services_provider_requests' ||
        type.startsWith('services.central.') ||
        type.startsWith('services.request.') ||
        targetModule == 'service_provider';
  }

  Future<void> _syncCallLiveStreams(AuthState auth) async {
    await _socialCallSub?.cancel();
    _socialCallSub = null;
    _socialCallReconnectTimer?.cancel();
    _socialCallReconnectAttempt = 0;
    _socialCallLastEventId = null;

    if (!auth.isAuthed || auth.user == null) return;

    if (_shouldListenSocialCalls(auth)) {
      _connectSocialCallStream();
    }
  }

  String _buildCallLiveBindingKey(AuthState auth) {
    if (!auth.isAuthed || auth.user == null) return 'guest';
    return [
      auth.user!.id,
      auth.isBackoffice,
      auth.isOwner,
      auth.isDelivery,
      auth.isAccountant,
      auth.isHr,
      auth.isTaxiCaptain,
    ].join(':');
  }

  bool _shouldListenSocialCalls(AuthState auth) =>
      appInAppCallsEnabled &&
      auth.isAuthed &&
      !auth.isBackoffice &&
      !auth.isOwner &&
      !auth.isDelivery &&
      !auth.isTaxiCaptain &&
      !auth.isHr &&
      !auth.isAccountant;

  void _connectSocialCallStream() {
    _socialCallSub?.cancel();
    _socialCallReconnectTimer?.cancel();
    final api = NotificationsApi(
      ref.read(dioClientProvider).dio,
      realtime: ref.read(maslakiRealtimeServiceProvider),
    );
    _socialCallSub = api
        .streamEvents(lastEventId: _socialCallLastEventId, channel: 'social')
        .listen(
          _onSocialCallLiveEvent,
          onError: (_) => _scheduleSocialCallReconnect(),
          onDone: _scheduleSocialCallReconnect,
          cancelOnError: true,
        );
  }

  void _scheduleSocialCallReconnect() {
    final auth = ref.read(authControllerProvider);
    if (!_shouldListenSocialCalls(auth)) return;
    if (_socialCallReconnectTimer?.isActive == true) return;
    _socialCallReconnectAttempt = (_socialCallReconnectAttempt + 1).clamp(1, 6);
    final delaySeconds = switch (_socialCallReconnectAttempt) {
      1 => 2,
      2 => 4,
      3 => 8,
      4 => 12,
      5 => 20,
      _ => 30,
    };
    _socialCallReconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!mounted) return;
      _connectSocialCallStream();
    });
  }

  void _onSocialCallLiveEvent(NotificationLiveEvent event) {
    if (event.event == 'connected' || event.event == 'replayed') {
      _socialCallReconnectAttempt = 0;
      return;
    }
    if (event.event == 'resync_required') {
      _socialCallReconnectAttempt = 0;
      _socialCallLastEventId = _readPositiveInt(event.data['latestEventId']);
      return;
    }
    if (event.event != 'social_call_update') return;
    if (!_acceptLiveEventId(event.eventId)) return;

    final eventType = _readText(event.data['eventType']);
    if (eventType != 'incoming_call') return;

    final sessionMap = event.data['session'] is Map
        ? Map<String, dynamic>.from(event.data['session'] as Map)
        : const <String, dynamic>{};
    final callerMap = event.data['caller'] is Map
        ? Map<String, dynamic>.from(event.data['caller'] as Map)
        : const <String, dynamic>{};
    final threadId =
        _readPositiveInt(event.data['threadId'] ?? event.data['thread_id']) ??
        0;
    if (threadId <= 0) return;

    unawaited(
      _openIncomingSocialCall(
        threadId: threadId,
        sessionId: _readPositiveInt(
          sessionMap['id'] ??
              event.data['sessionId'] ??
              event.data['session_id'],
        ),
        remoteDisplayName:
            _readText(event.data['remoteDisplayName']) ??
            _readText(sessionMap['remoteDisplayName']) ??
            _readText(callerMap['fullName']),
      ),
    );
  }

  bool _acceptLiveEventId(int? eventId) {
    if (eventId == null || eventId <= 0) return true;
    final currentLast = _socialCallLastEventId;
    if (currentLast != null && eventId <= currentLast) return false;
    _socialCallLastEventId = eventId;
    return true;
  }

  Future<void> _openIncomingSocialCall({
    required int threadId,
    int? sessionId,
    String? remoteDisplayName,
    String? initialAction,
    String? callUuid,
  }) async {
    final nav = _navigatorKey.currentState;
    if (nav == null || !_hasVerifiedSession(ref.read(authControllerProvider))) {
      _pendingIncomingSocialCall = _PendingIncomingSocialCall(
        threadId: threadId,
        sessionId: sessionId,
        remoteDisplayName: remoteDisplayName,
        initialAction: initialAction,
        callUuid: callUuid,
      );
      return;
    }
    var action = initialAction;
    var nativeCallUuid = callUuid;
    if (nativeCallUuid == null && sessionId != null) {
      // The app opened while the native UI was ringing for this call: reuse an
      // "Answer" already tapped there, otherwise stop the native ring because
      // the in-app call screen takes over.
      final native = (await IncomingCallService.activeCalls())
          .where((call) => call.sessionId == sessionId)
          .firstOrNull;
      if (native != null && native.accepted) {
        action ??= 'accept';
        nativeCallUuid = native.callUuid;
      } else {
        await IncomingCallService.endCallForSession(sessionId);
      }
    }
    final key = InAppCallOverlayCoordinator.socialKey(
      threadId: threadId,
      sessionId: sessionId,
    );
    if (!InAppCallOverlayCoordinator.tryOpen(key)) return;
    try {
      if (nativeCallUuid != null && action == 'accept') {
        // Keeps the platform call (and its microphone foreground service /
        // CallKit audio session) alive for the duration of the WebRTC call.
        unawaited(
          FlutterCallkitIncoming.setCallConnected(nativeCallUuid)
              .catchError((_) {}),
        );
      }
      await nav.push(
        MaterialPageRoute<void>(
          builder: (_) => SocialCallScreen(
            threadId: threadId,
            isCaller: false,
            initialSessionId: sessionId,
            remoteDisplayName: remoteDisplayName,
            initialAction: action,
          ),
        ),
      );
    } finally {
      InAppCallOverlayCoordinator.close(key);
      if (nativeCallUuid != null) {
        unawaited(IncomingCallService.endCall(nativeCallUuid));
      }
    }
  }

  int? _readPositiveInt(dynamic value) {
    if (value == null) return null;
    final parsed = int.tryParse('$value');
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  String? _readText(dynamic value) {
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final settings = ref.watch(appSettingsControllerProvider);
    final startup = ref.watch(appStartupControllerProvider);
    final sectionAvailability = ref.watch(
      sectionAvailabilityControllerProvider,
    );
    final pendingPayload = _pendingTapPayload;

    if (_hasVerifiedSession(auth) && !_isUserAppRole(auth)) {
      if (!_roleMismatchLogoutInFlight) {
        _roleMismatchLogoutInFlight = true;
        Future.microtask(() async {
          await ref.read(authControllerProvider.notifier).logout();
          _roleMismatchLogoutInFlight = false;
        });
      }
    } else {
      _roleMismatchLogoutInFlight = false;
    }

    final customerNeedsPhoneVerification =
        _hasVerifiedSession(auth) &&
        auth.isCustomer &&
        (_phoneVerificationServerGateActive ||
            auth.user?.phoneVerified != true);

    if (_hasVerifiedSession(auth) &&
        !customerNeedsPhoneVerification &&
        pendingPayload != null) {
      _pendingTapPayload = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openFromNotificationPayload(pendingPayload);
      });
    }

    if (appInAppCallsEnabled &&
        _hasVerifiedSession(auth) &&
        !customerNeedsPhoneVerification) {
      final pendingSocialCall = _pendingIncomingSocialCall;
      if (pendingSocialCall != null) {
        _pendingIncomingSocialCall = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(
            _openIncomingSocialCall(
              threadId: pendingSocialCall.threadId,
              sessionId: pendingSocialCall.sessionId,
              remoteDisplayName: pendingSocialCall.remoteDisplayName,
              initialAction: pendingSocialCall.initialAction,
              callUuid: pendingSocialCall.callUuid,
            ),
          );
        });
      }
    }

    final globalMaintenance =
        sectionAvailability.initialized &&
        !auth.isSuperAdmin &&
        sectionAvailability
                .entryFor(AppSectionKeys.app, displayName: 'التطبيق')
                .status ==
            SectionAvailabilityStatus.maintenance;
    final appHome = globalMaintenance
        ? AppMaintenanceScreen(
            entry: sectionAvailability.entryFor(
              AppSectionKeys.app,
              displayName: 'التطبيق',
            ),
          )
        : switch (startup.phase) {
            AppStartupPhase.onboarding => const AppFirstLaunchScreen(),
            AppStartupPhase.ready =>
              auth.isSessionRecoveryInProgress
                  ? const AppFirstLaunchScreen()
                  : (_hasVerifiedSession(auth)
                        ? (customerNeedsPhoneVerification
                              ? const MandatoryPhoneVerificationScreen()
                              : _homeForAuth(auth))
                        : auth.isGuest
                        ? const MaslakiUserShell()
                        : const LoginScreen()),
            AppStartupPhase.idle ||
            AppStartupPhase.checkingServer ||
            AppStartupPhase.serverCheckFailed => const AppFirstLaunchScreen(),
          };
    Intl.defaultLocale = settings.locale.languageCode;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => context.l10n.appName,
      navigatorKey: _navigatorKey,
      navigatorObservers: [
        _sentryObserver,
        _opsBreadcrumbObserver,
        appRouteObserver,
      ],
      locale: settings.locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.themed(settings.maslakiTheme),
      darkTheme: AppTheme.themed(
        settings.maslakiTheme,
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      themeAnimationDuration: settings.effectiveAnimationsEnabled
          ? const Duration(milliseconds: 220)
          : Duration.zero,
      themeAnimationCurve: Curves.easeOutCubic,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        return QaBuildBadge(
          child: EdgeToEdgeSystemUi(
            child: AppBackdrop(
              animationsEnabled: settings.effectiveAnimationsEnabled,
              weatherEffectsEnabled: settings.effectiveWeatherEffectsEnabled,
              child: CustomerActiveOrderBannerHost(
                onOpenOrder: (order) => _openFromNotificationPayload(
                  NotificationTapPayload(
                    orderId: order.id,
                    type: 'customer_order_status',
                    target: 'order_tracking',
                    targetModule: 'customer',
                    roleScope: 'customer',
                    appSurface: 'user',
                  ),
                ),
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: !settings.effectiveAnimationsEnabled,
                  ),
                  child: AppResponsiveShell(child: child),
                ),
              ),
            ),
          ),
        );
      },
      home: appHome,
    );
  }
}

int? userExternalReelIdFromUri(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final isWebLink =
      scheme == 'https' &&
      (host == 'maslaki.app' ||
          host == 'www.maslaki.app' ||
          host == 'bestoffer-production.up.railway.app');
  final isUserScheme = scheme == 'maslaki-user' && host == 'open';
  if (!isWebLink && !isUserScheme) return null;

  int? positiveId(String? raw) {
    final value = int.tryParse((raw ?? '').trim());
    return value != null && value > 0 ? value : null;
  }

  for (final key in const <String>['reelId', 'reel_id', 'r', 'id']) {
    final id = positiveId(uri.queryParameters[key]);
    if (id != null) return id;
  }

  final segments = uri.pathSegments
      .map((segment) => segment.trim().toLowerCase())
      .where((segment) => segment.isNotEmpty)
      .toList(growable: false);
  for (var index = 0; index < segments.length - 1; index++) {
    if (segments[index] == 'r' ||
        segments[index] == 'reel' ||
        segments[index] == 'reels') {
      final id = positiveId(segments[index + 1]);
      if (id != null) return id;
    }
  }
  return null;
}

class _PendingIncomingSocialCall {
  final int threadId;
  final int? sessionId;
  final String? remoteDisplayName;
  final String? initialAction;
  final String? callUuid;

  const _PendingIncomingSocialCall({
    required this.threadId,
    required this.sessionId,
    required this.remoteDisplayName,
    this.initialAction,
    this.callUuid,
  });
}

class _OpsBreadcrumbNavigatorObserver extends NavigatorObserver {
  String _routeName(Route<dynamic>? route) {
    if (route == null) return 'unknown';
    final settingsName = route.settings.name;
    if (settingsName != null && settingsName.trim().isNotEmpty) {
      return settingsName.trim();
    }
    return route.runtimeType.toString();
  }

  void _addRouteBreadcrumb(String event, Route<dynamic>? route) {
    if (_sentryDsn.trim().isEmpty) return;
    final name = _routeName(route).toLowerCase();

    String category = 'navigation';
    if (name.contains('login')) category = 'login';
    if (name.contains('order')) category = 'order';
    if (name.contains('payment')) category = 'payment';
    if (name.contains('taxi') || name.contains('driver')) category = 'driver';
    if (name.contains('merchant') || name.contains('store')) {
      category = 'merchant';
    }

    Sentry.addBreadcrumb(
      Breadcrumb(
        message: event,
        category: category,
        type: 'navigation',
        level: SentryLevel.info,
        data: {'route': name},
      ),
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _addRouteBreadcrumb('route_push', route);
    super.didPush(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _addRouteBreadcrumb('route_replace', newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}
