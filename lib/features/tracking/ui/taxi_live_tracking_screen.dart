import 'dart:math' as math;
import 'dart:async';

import 'package:maslaki/core/constants/api.dart';
import 'package:maslaki/core/i18n/app_localizations_context.dart';
import 'package:maslaki/core/i18n/locale_text.dart';
import 'package:maslaki/core/media/cached_app_image.dart';
import 'package:maslaki/core/utils/currency.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/core/network/session_invalidation.dart';
import 'package:maslaki/core/network/api_error_mapper.dart';
import 'package:maslaki/features/support/models/support_context.dart';
import 'package:maslaki/features/support/ui/support_request_sheet.dart';
import 'package:maslaki/features/taxi/data/taxi_api.dart';
import 'package:maslaki/features/taxi/ui/taxi_cancel_reason_sheet.dart';
import 'package:maslaki/features/taxi/ui/taxi_share_ride_friends_sheet.dart';
import 'package:dio/dio.dart';
import 'package:maslaki/features/taxi/domain/taxi_assignment_contract.dart';
import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../pages/map_page.dart';
import '../tracking_map_utils.dart';
import 'live_tracking_shell.dart';

class TaxiLiveTrackingScreen extends ConsumerStatefulWidget {
  final int rideId;
  final bool sharedReadonly;
  final String? publicToken;
  final Map<String, dynamic>? initialEnvelope;

  const TaxiLiveTrackingScreen({
    super.key,
    required this.rideId,
    this.sharedReadonly = false,
    this.publicToken,
    this.initialEnvelope,
  });

  @override
  ConsumerState<TaxiLiveTrackingScreen> createState() =>
      _TaxiLiveTrackingScreenState();
}

class _TaxiLiveTrackingScreenState extends ConsumerState<TaxiLiveTrackingScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _envelope;
  bool _loading = true;
  String? _error;
  StreamSubscription<TaxiLiveEvent>? _streamSub;
  Timer? _pollTimer;
  int? _lastEventId;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _lifecycleResumed = true;
  bool _submitting = false;
  bool _returnedToTaxiHome = false;
  bool _loadInFlight = false;
  DateTime? _lastLiveEventAt;
  String? _envelopeFingerprint;
  late final VoidCallback _sessionRecoveryListener;

  TaxiApi get _taxiApi => ref.read(taxiApiProvider);

  bool get _isPublic => widget.publicToken != null;
  bool get _isReadonly => _isPublic || widget.sharedReadonly;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionRecoveryListener = _handleSessionRecovery;
    SessionRecoveryBus.instance.addListener(_sessionRecoveryListener);
    _envelope = widget.initialEnvelope;
    _envelopeFingerprint = trackingPayloadFingerprint(_envelope);
    _loading = widget.initialEnvelope == null;
    unawaited(_load(silent: widget.initialEnvelope != null));
    _startLiveUpdates();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeReturnToTaxiHomeIfTerminal();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SessionRecoveryBus.instance.removeListener(_sessionRecoveryListener);
    _stopLiveUpdates();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleResumed = state == AppLifecycleState.resumed;
    if (_lifecycleResumed) {
      if (taxiTrackingIsActive(_envelope)) {
        unawaited(_load(silent: true));
        _startLiveUpdates();
      }
    } else {
      _stopLiveUpdates();
    }
  }

  /// Re-syncs live ride tracking after a silent session recovery.
  ///
  /// Recovery is not a logout: dropping the envelope here used to blank the
  /// map mid-ride, so the current ride is kept and only the live updates are
  /// re-armed.
  void _handleSessionRecovery() {
    if (!mounted) return;
    if (taxiTrackingIsActive(_envelope)) {
      _startLiveUpdates();
      unawaited(_load(silent: true));
    }
  }

  void _startLiveUpdates() {
    if (_returnedToTaxiHome ||
        !_lifecycleResumed ||
        !taxiTrackingIsActive(_envelope)) {
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (_streamSub == null) _connectStream();
    _pollTimer ??= Timer.periodic(Duration(seconds: _isPublic ? 30 : 20), (_) {
      if (!_returnedToTaxiHome &&
          _lifecycleResumed &&
          taxiTrackingIsActive(_envelope)) {
        final staleAfter = Duration(seconds: _isPublic ? 25 : 15);
        final lastEvent = _lastLiveEventAt;
        if (lastEvent == null ||
            DateTime.now().difference(lastEvent) >= staleAfter) {
          unawaited(_load(silent: true));
        }
      }
    });
  }

  void _stopLiveUpdates() {
    _streamSub?.cancel();
    _streamSub = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _scheduleReconnect() {
    if (_returnedToTaxiHome ||
        !_lifecycleResumed ||
        !taxiTrackingIsActive(_envelope)) {
      return;
    }
    if (_reconnectTimer?.isActive == true) return;
    _reconnectAttempt = (_reconnectAttempt + 1).clamp(1, 6);
    final seconds = <int>[2, 4, 8, 12, 20, 30][_reconnectAttempt - 1];
    _reconnectTimer = Timer(Duration(seconds: seconds), _startLiveUpdates);
  }

  bool _isTerminalRide(Map<String, dynamic>? ride) {
    final status = _string(ride?['status'])?.toLowerCase();
    return status == 'completed' ||
        status == 'expired' ||
        status == 'cancelled' ||
        status == 'cancelled_by_customer' ||
        status == 'cancelled_by_captain' ||
        status == 'cancelled_by_admin';
  }

  bool _isCancelledRideStatus(String? status) {
    final normalized = status?.toLowerCase();
    return normalized == 'cancelled' ||
        normalized == 'cancelled_by_customer' ||
        normalized == 'cancelled_by_captain' ||
        normalized == 'cancelled_by_admin';
  }

  void _maybeReturnToTaxiHomeIfTerminal() {
    if (!mounted || _isReadonly || _returnedToTaxiHome) return;
    if (!_isTerminalRide(_ride)) return;
    _returnedToTaxiHome = true;
    Navigator.of(context).pushAndRemoveUntil<void>(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const MapPage(skipInitialBootstrap: true),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
      (route) => false,
    );
  }

  Future<void> _load({bool silent = false}) async {
    if (_loadInFlight) return;
    _loadInFlight = true;
    final previousEnvelope = _envelope;
    final previousRide = taxiRideViewFromEnvelope(previousEnvelope);
    final preserveTerminalSnapshot =
        previousRide != null && _isTerminalRide(previousRide);
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
      if (!taxiTrackingIsActive(_envelope)) _stopLiveUpdates();
    }
    try {
      final data =
          await (_isPublic
                  ? _taxiApi.publicTrackByToken(widget.publicToken!)
                  : widget.sharedReadonly
                  ? _taxiApi.getSharedRideTrack(rideId: widget.rideId)
                  : _taxiApi.getRideDetails(widget.rideId))
              .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final nextEnvelope = trackingMap(data);
      final hasNextEnvelope = nextEnvelope != null && nextEnvelope.isNotEmpty;
      _commitEnvelope(
        hasNextEnvelope
            ? nextEnvelope
            : (preserveTerminalSnapshot
                  ? previousEnvelope ?? const <String, dynamic>{}
                  : const <String, dynamic>{}),
      );
      if (_returnedToTaxiHome) return;
      _maybeReturnToTaxiHomeIfTerminal();
      _startLiveUpdates();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.lt(
          ar: 'تعذر تحميل التتبع الحي لهذه الرحلة.',
          en: 'Failed to load live tracking for this ride.',
        );
      });
    } finally {
      _loadInFlight = false;
    }
  }

  void _connectStream() {
    if (_streamSub != null) return;
    final stream = _isPublic
        ? _taxiApi.streamPublicTrackByToken(widget.publicToken!)
        : _taxiApi.streamRideEvents(
            rideId: widget.rideId,
            lastEventId: _lastEventId,
          );
    _streamSub = stream.listen(
      (event) {
        if (!mounted) return;
        if (_returnedToTaxiHome) return;
        _reconnectAttempt = 0;
        _lastLiveEventAt = DateTime.now();
        if (event.eventId != null) {
          _lastEventId = event.eventId;
        }
        if (_isPublic) {
          if (event.event == 'taxi_location_update') {
            _commitEnvelope(mergeTaxiTrackingEvent(_envelope, event.data));
            if (!taxiTrackingIsActive(_envelope)) _stopLiveUpdates();
            _maybeReturnToTaxiHomeIfTerminal();
          } else if (event.event == 'resync_required' ||
              event.event == 'closed') {
            unawaited(_load(silent: true));
            _scheduleReconnect();
          }
          return;
        }

        if (event.event == 'resync_required') {
          unawaited(_load(silent: true));
          return;
        }

        final eventRideId =
            _readInt(event.data['rideId']) ??
            _readInt(
              event.data['ride'] is Map
                  ? (event.data['ride'] as Map)['id']
                  : null,
            );
        if (eventRideId != widget.rideId) return;
        if (event.event == 'taxi_location_update' ||
            event.event.startsWith('taxi_')) {
          _commitEnvelope(mergeTaxiTrackingEvent(_envelope, event.data));
          if (!taxiTrackingIsActive(_envelope)) _stopLiveUpdates();
          _maybeReturnToTaxiHomeIfTerminal();
        }
      },
      onError: (error, stack) {
        _streamSub = null;
        unawaited(_load(silent: true));
        _scheduleReconnect();
      },
      onDone: () {
        _streamSub = null;
        _scheduleReconnect();
      },
    );
  }

  void _commitEnvelope(Map<String, dynamic> next) {
    if (!mounted) return;
    final fingerprint = trackingPayloadFingerprint(next);
    final changed = fingerprint != _envelopeFingerprint;
    if (!changed && !_loading && _error == null) return;
    setState(() {
      if (changed) {
        _envelope = next;
        _envelopeFingerprint = fingerprint;
      }
      _loading = false;
      _error = null;
    });
  }

  // ignore: unused_element
  Future<void> _shareRide() async {
    final auth = ref.read(authControllerProvider);
    final currentUserId = auth.user?.id;
    if (_isReadonly || currentUserId == null) return;

    await showMaslakiBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: Text(context.lt(ar: 'مشاركة عامة', en: 'Public share')),
                subtitle: Text(
                  context.lt(
                    ar: 'ينشئ رابط تتبع عام للقراءة فقط.',
                    en: 'Creates a public readonly tracking link.',
                  ),
                ),
                onTap: () async {
                  Navigator.of(context).pop();
                  final shareTextPrefix = this.context.lt(
                    ar: 'تتبع رحلة مسلكي:',
                    en: 'Track my Maslaki ride:',
                  );
                  final out = await _taxiApi.createPublicShareToken(
                    widget.rideId,
                  );
                  final token = (out['token'] ?? '').toString().trim();
                  if (token.isEmpty) return;
                  final url = '${Api.baseUrl}/api/taxi/public/track/$token';
                  await SharePlus.instance.share(
                    ShareParams(text: '$shareTextPrefix\n$url'),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.group_outlined),
                title: Text(
                  context.lt(
                    ar: 'مشاركة مع الأصدقاء',
                    en: 'Share with friends',
                  ),
                ),
                subtitle: Text(
                  context.lt(
                    ar: 'تشارك الرحلة داخل التطبيق مع أصدقائك.',
                    en: 'Shares the ride inside the app with your friends.',
                  ),
                ),
                onTap: () async {
                  Navigator.of(context).pop();
                  await showTaxiRideShareFriendsSheet(
                    context: this.context,
                    ref: ref,
                    rideId: widget.rideId,
                    currentUserId: currentUserId,
                    taxiApi: _taxiApi,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _callCaptain() async {
    final phone =
        _string(_ride?['captainPhone']) ??
        _string(_captain?['phone']) ??
        _string(_captain?['captainPhone']);
    if (phone == null || phone.isEmpty) return;
    await launchUrl(
      Uri.parse('tel:$phone'),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _cancelRide() async {
    if (_isReadonly || !_canCancelRide(_ride ?? const <String, dynamic>{})) {
      return;
    }

    final reason = await showTaxiCancelReasonSheet(context, isCaptain: false);
    if (reason == null || !mounted) return;

    setState(() {
      _submitting = true;
    });

    try {
      await _taxiApi.cancelRide(
        widget.rideId,
        reasonCode: reason.code,
        reasonText: reason.text,
      );
      await _load(silent: false);
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = mapDioError(
          error,
          fallback: context.lt(
            ar: 'تعذر إلغاء الرحلة حالياً.',
            en: 'Unable to cancel the ride right now.',
          ),
        );
      });
      // نعيد التحميل لعكس الحالة الحقيقية (مثلاً إذا صار القفل نشطاً).
      await _load(silent: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = context.lt(
          ar: 'تعذر إلغاء الرحلة حالياً.',
          en: 'Unable to cancel the ride right now.',
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  Future<void> _raiseEmergency() async {
    if (_isReadonly) return;
    final ride = _ride ?? const <String, dynamic>{};
    if (!_isActiveRide(ride)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(
            context.lt(ar: 'مساعدة / حالة طارئة', en: 'Help / Emergency'),
          ),
          content: Text(
            context.lt(
              ar: 'سيتم فتح تذكرة عاجلة وإبلاغ الدعم فوراً. لن تُلغى الرحلة تلقائياً؛ سيتواصل معك فريق مسلكي.',
              en: 'An urgent ticket will be opened and support notified immediately. The ride is not auto-cancelled; the Maslaki team will contact you.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.lt(ar: 'تراجع', en: 'Back')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                context.lt(ar: 'إرسال طلب المساعدة', en: 'Send help request'),
              ),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _submitting = true;
    });

    try {
      await _taxiApi.raiseRideEmergency(widget.rideId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.lt(
              ar: 'تم إرسال طلب المساعدة. سيتواصل معك الدعم قريباً.',
              en: 'Help request sent. Support will contact you shortly.',
            ),
          ),
        ),
      );
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = mapDioError(
          error,
          fallback: context.lt(
            ar: 'تعذر إرسال طلب المساعدة حالياً.',
            en: 'Unable to send the help request right now.',
          ),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = context.lt(
          ar: 'تعذر إرسال طلب المساعدة حالياً.',
          en: 'Unable to send the help request right now.',
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  Future<void> _openRideChat() async {
    if (_isReadonly) return;
    final controller = TextEditingController();
    List<Map<String, dynamic>> messages = const [];
    var loading = true;
    var sending = false;
    String? error;

    await showMaslakiBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        Future<void> loadMessages(StateSetter setModalState) async {
          try {
            final items = await _taxiApi.listRideChat(
              rideId: widget.rideId,
              limit: 120,
            );
            setModalState(() {
              messages = items;
              loading = false;
              error = null;
            });
          } catch (_) {
            setModalState(() {
              loading = false;
              error = this.context.l10n.mapPageRideChatLoadFailed;
            });
          }
        }

        return StatefulBuilder(
          builder: (context, setModalState) {
            if (loading && messages.isEmpty && error == null) {
              unawaited(loadMessages(setModalState));
            }
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
                top: 8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    this.context.l10n.mapPageRideChatTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 280,
                    child: loading
                        ? const Center(child: CircularProgressIndicator())
                        : error != null
                        ? Center(child: Text(error!))
                        : messages.isEmpty
                        ? Center(
                            child: Text(this.context.l10n.mapPageRideChatEmpty),
                          )
                        : ListView.builder(
                            reverse: true,
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final item =
                                  messages[messages.length - 1 - index];
                              final mine =
                                  _readInt(item['senderUserId']) ==
                                  ref.read(authControllerProvider).user?.id;
                              return Align(
                                alignment: mine
                                    ? AlignmentDirectional.centerEnd
                                    : AlignmentDirectional.centerStart,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: mine
                                        ? context.maslakiTokens.primaryAccent
                                              .withValues(alpha: 0.18)
                                        : context.maslakiTokens.cardPrimary,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: context.maslakiTokens.borderSubtle,
                                    ),
                                  ),
                                  child: Text(
                                    _string(
                                          item['messageText'] ??
                                              item['message_text'],
                                        ) ??
                                        '',
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      IconButton(
                        onPressed: sending
                            ? null
                            : () async {
                                final text = controller.text.trim();
                                if (text.isEmpty) return;
                                setModalState(() => sending = true);
                                try {
                                  await _taxiApi.sendRideChatMessage(
                                    rideId: widget.rideId,
                                    messageText: text,
                                  );
                                  controller.clear();
                                  await loadMessages(setModalState);
                                } finally {
                                  if (context.mounted) {
                                    setModalState(() => sending = false);
                                  }
                                }
                              },
                        icon: const Icon(Icons.send_rounded),
                      ),
                      Expanded(
                        child: TextField(
                          controller: controller,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) async {},
                          decoration: InputDecoration(
                            hintText: this.context.lt(
                              ar: 'اكتب رسالة...',
                              en: 'Type a message...',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    controller.dispose();
  }

  Future<void> _openRideDetails() async {
    final ride = _ride;
    if (ride == null || !mounted) return;

    final captain = _captain;
    final vehicle = trackingMap(ride['vehicle']);
    final rideId = _readInt(ride['rideId'] ?? ride['id']);
    final statusLabel = _statusLabel(_string(ride['status']) ?? '');
    final finalFare =
        ride['finalFare'] ?? ride['agreedFareIqd'] ?? ride['customerFare'];

    await showMaslakiBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final tokens = context.maslakiTokens;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                context.lt(ar: 'تفاصيل الرحلة', en: 'Ride details'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              _TaxiInfoTile(
                title: context.lt(ar: 'رقم الرحلة', en: 'Ride number'),
                value: rideId != null && rideId > 0 ? '#$rideId' : '-',
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الحالة', en: 'Status'),
                value: statusLabel,
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'السائق', en: 'Captain'),
                value:
                    _string(ride['captainName']) ??
                    _string(captain?['fullName']) ??
                    context.lt(ar: 'غير متوفر', en: 'Not available'),
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'المركبة', en: 'Vehicle'),
                value: _formatVehicleSummary(
                  vehicle,
                  captain,
                  context.lt(ar: 'غير متوفر', en: 'Not available'),
                ),
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'نقطة الاستلام', en: 'Pickup'),
                value:
                    trackingNestedString(ride['pickup'], const ['label']) ??
                    _string(ride['pickupAddress']) ??
                    context.lt(ar: 'غير متوفر', en: 'Not available'),
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الوجهة', en: 'Destination'),
                value:
                    trackingNestedString(ride['dropoff'], const ['label']) ??
                    _string(ride['destinationAddress']) ??
                    context.lt(ar: 'غير متوفر', en: 'Not available'),
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الأجرة النهائية', en: 'Final fare'),
                value: _formatRideFareLabel(
                  context,
                  finalFare,
                  context.lt(ar: 'بانتظار تحديد السعر', en: 'Waiting for fare'),
                ),
              ),
              if (_latestLocation != null)
                _TaxiInfoTile(
                  title: context.lt(ar: 'آخر تحديث', en: 'Last update'),
                  value:
                      trackingNestedString(_latestLocation, const [
                        'updatedAt',
                      ]) ??
                      trackingNestedString(_latestLocation, const [
                        'createdAt',
                      ]) ??
                      context.lt(ar: 'غير متوفر', en: 'Not available'),
                ),
            ],
          ),
        );
      },
    );
  }

  bool _isActiveRide(Map<String, dynamic> ride) {
    final status = _string(ride['status'])?.toLowerCase();
    return status == 'captain_assigned' ||
        status == 'captain_arriving' ||
        status == 'ride_started';
  }

  bool _canCancelRide(Map<String, dynamic> ride) {
    // القفل مصدره الخادم أولاً: بعد توجه الكابتن (captain_arriving) يصبح
    // cancellationLocked = true فيُخفى الزر ويرفض الخادم أي طلب إلغاء عادي.
    if (ride['cancellationLocked'] == true) return false;
    final status = _string(ride['status'])?.toLowerCase();
    return status == 'searching' ||
        status == 'price_raise_required' ||
        status == 'captain_assigned';
  }

  bool _canRaiseEmergency(Map<String, dynamic> ride) {
    if (_isReadonly) return false;
    // مخرج السلامة يظهر عندما يكون الإلغاء العادي مقفولاً والرحلة ما تزال نشطة.
    return _isActiveRide(ride) &&
        (ride['cancellationLocked'] == true || !_canCancelRide(ride));
  }

  String _phaseMessage(Map<String, dynamic> ride) {
    final status = _string(ride['status'])?.toLowerCase();
    switch (status) {
      case 'captain_assigned':
        return context.lt(
          ar: 'الكابتن في الطريق إلى نقطة الاستلام',
          en: 'Captain is heading to pickup',
        );
      case 'captain_arriving':
        return context.lt(
          ar: 'الكابتن يقترب من نقطة الاستلام',
          en: 'Captain is arriving at pickup',
        );
      case 'ride_started':
        return context.lt(
          ar: 'الرحلة جارية إلى الوجهة',
          en: 'Ride is on the way to the destination',
        );
      case 'completed':
        return context.lt(
          ar: 'اكتملت الرحلة بنجاح',
          en: 'Ride completed successfully',
        );
      case 'cancelled':
      case 'cancelled_by_customer':
      case 'cancelled_by_captain':
      case 'cancelled_by_admin':
        return context.lt(ar: 'تم إلغاء الرحلة', en: 'Ride was cancelled');
      case 'expired':
        return context.lt(ar: 'انتهت صلاحية الرحلة', en: 'Ride expired');
      default:
        return context.lt(ar: 'تم تعيين الرحلة', en: 'Ride assigned');
    }
  }

  String _formatDistanceLabel(double? distanceMeters) {
    if (distanceMeters == null || distanceMeters <= 0) {
      return context.lt(ar: 'غير متوفر', en: 'Not available');
    }
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(distanceMeters >= 10000 ? 0 : 1)} km';
  }

  String _formatDurationLabel(int? durationSeconds) {
    if (durationSeconds == null || durationSeconds <= 0) {
      return context.lt(ar: 'غير متوفر', en: 'Not available');
    }
    final minutes = (durationSeconds / 60).round();
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final remaining = minutes % 60;
    if (remaining == 0) return '$hours h';
    return '$hours h $remaining min';
  }

  String _formatEtaLabel(int? minutes) {
    if (minutes == null || minutes <= 0) {
      return context.lt(ar: 'غير متوفر', en: 'Not available');
    }
    return '$minutes min';
  }

  String _formatVehicleSummary(
    Map<String, dynamic>? vehicle,
    Map<String, dynamic>? captain,
    String fallback,
  ) {
    final parts = <String?>[
      _string(vehicle?['vehicleMake'] ?? captain?['carMake']),
      _string(vehicle?['vehicleModel'] ?? captain?['carModel']),
      _readInt(vehicle?['vehicleYear'] ?? captain?['carYear'])?.toString(),
    ].whereType<String>().where((value) => value.trim().isNotEmpty).toList();
    if (parts.isEmpty) return fallback;
    return parts.join(' - ');
  }

  Widget? _buildTrackingIraqiPlate(
    Map<String, dynamic>? captain,
    Map<String, dynamic>? vehicle,
  ) {
    final plateNumber =
        _string(vehicle?['vehiclePlate']) ??
        _string(vehicle?['plate']) ??
        _string(vehicle?['vehicleNumber']) ??
        _string(captain?['plateNumber']);
    final digits = _cleanPlateDigits(
      _string(vehicle?['vehiclePlateDigits']) ??
          _string(vehicle?['plateDigits']) ??
          _string(captain?['plateDigits']),
      fallback: plateNumber,
    );
    if (digits == null || digits.trim().isEmpty) return null;
    return _TrackingIraqiPlateBadge(
      city:
          _string(vehicle?['vehiclePlateGovernorate']) ??
          _string(vehicle?['plateGovernorate']) ??
          _string(captain?['plateGovernorate']),
      category:
          _string(vehicle?['vehiclePlateCategory']) ??
          _string(vehicle?['plateCategory']) ??
          _string(captain?['plateCategory']),
      letter: _cleanPlateLetter(
        _string(vehicle?['vehiclePlateLetter']) ??
            _string(vehicle?['plateLetter']) ??
            _string(captain?['plateLetter']),
        fallback: plateNumber,
      ),
      digits: digits,
    );
  }

  String? _cleanPlateDigits(String? value, {String? fallback}) {
    final raw = (value?.trim().isNotEmpty == true ? value : fallback)?.trim();
    if (raw == null || raw.isEmpty) return null;
    final digits = RegExp(
      r'[0-9\u0660-\u0669]+',
    ).allMatches(raw).map((match) => match.group(0)).join();
    return digits.isEmpty ? raw : digits;
  }

  String? _cleanPlateLetter(String? value, {String? fallback}) {
    final raw = (value?.trim().isNotEmpty == true ? value : fallback)?.trim();
    if (raw == null || raw.isEmpty) return null;
    final match = RegExp(r'[A-Za-z\u0600-\u06FF]').firstMatch(raw);
    return (match?.group(0) ?? raw.substring(0, 1)).trim();
  }

  bool _isLocationStale(Map<String, dynamic>? location) {
    final updatedAt = DateTime.tryParse(
      _string(location?['updatedAt'] ?? location?['createdAt']) ?? '',
    );
    if (updatedAt == null) return false;
    return DateTime.now().difference(updatedAt).inSeconds > 120;
  }

  Widget _buildTrackingSheet(
    BuildContext context,
    ScrollController scrollController,
    Map<String, dynamic> ride,
  ) {
    final tokens = context.maslakiTokens;
    final displayState = taxiRideDisplayState(ride);
    final isWaitingState =
        displayState == 'searching' ||
        displayState == 'negotiating' ||
        displayState == 'price_raise_required';
    final isTerminalState = _isTerminalRide(ride);
    final isActiveState = displayState == 'active';
    final rideStatus = _string(ride['status']) ?? '';
    final isCompletedRide = rideStatus == 'completed';
    final isExpiredRide = rideStatus == 'expired';
    final nonAvailable = context.lt(ar: 'غير متوفر', en: 'Not available');

    final captain = _captain;
    final vehicle = trackingMap(ride['vehicle']);
    final finalFare =
        ride['finalFare'] ??
        ride['agreedFareIqd'] ??
        ride['customerFare'] ??
        ride['proposedFareIqd'];
    final paymentMethod = _string(
      ride['paymentMethod'] ?? ride['paymentType'] ?? ride['payment_method'],
    );
    final pickupLabel =
        trackingNestedString(ride['pickup'], const ['label']) ??
        _string(ride['pickupAddress']) ??
        nonAvailable;
    final dropoffLabel =
        trackingNestedString(ride['dropoff'], const ['label']) ??
        _string(ride['destinationAddress']) ??
        nonAvailable;
    final currentLocation = _latestLocation;
    final captainName =
        _string(ride['captainName']) ??
        _string(captain?['fullName']) ??
        nonAvailable;
    final captainPhoto =
        _string(ride['captainPhotoUrl']) ??
        _string(captain?['profileImageUrl']) ??
        _string(captain?['imageUrl']) ??
        _string(captain?['photoUrl']);
    final captainPhone =
        _string(ride['captainPhone']) ??
        _string(captain?['phone']) ??
        _string(captain?['captainPhone']);
    final captainRating =
        _readNum(ride['captainRating']) ?? _readNum(captain?['ratingAvg']);
    final captainRatingCount =
        _readInt(ride['captainRatingCount']) ??
        _readInt(captain?['ratingCount']) ??
        _readInt(captain?['ridesCount']);
    final captainCompletedTrips =
        _readInt(ride['captainCompletedTrips']) ??
        _readInt(captain?['ridesCount']);
    final plateBadge = _buildTrackingIraqiPlate(captain, vehicle);
    final captainDistanceMeters = _readNum(ride['captainDistanceMeters']);
    final estimatedArrivalMinutes = _readInt(
      ride['captainEstimatedArrivalMinutes'] ?? ride['estimatedArrivalMinutes'],
    );
    final routeDistance = _readNum(
      ride['distanceMeters'] ??
          ride['routeDistance'] ??
          ride['routeDistanceMeters'],
    );
    final routeDuration = _readInt(
      ride['durationSeconds'] ??
          ride['routeDuration'] ??
          ride['routeDurationSeconds'],
    );
    final currentLocationAgeStale = _isLocationStale(currentLocation);
    final currentLocationUpdatedAt =
        trackingNestedString(currentLocation, const ['updatedAt']) ??
        trackingNestedString(currentLocation, const ['createdAt']) ??
        nonAvailable;

    Widget sectionCard(Widget child) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tokens.cardPrimary.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.18),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: child,
      );
    }

    Widget sectionHeader({
      required IconData icon,
      required String title,
      String? subtitle,
    }) {
      return Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.primaryAccent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: tokens.primaryAccent, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    Widget statChip(String label, String value, {IconData? icon}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.surfaceSecondary.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: tokens.primaryAccent),
              const SizedBox(width: 6),
            ],
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (isWaitingState) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Text(
            displayState == 'price_raise_required'
                ? context.lt(
                    ar: 'يجب رفع الأجرة لإعادة فتح البحث',
                    en: 'Raise the fare to reopen search',
                  )
                : displayState == 'negotiating'
                ? context.lt(
                    ar: 'جاري التفاوض مع الكابتن',
                    en: 'Negotiation in progress',
                  )
                : context.lt(
                    ar: 'جاري البحث عن كابتن',
                    en: 'Searching for a captain',
                  ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          sectionCard(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionHeader(
                  icon: Icons.route_rounded,
                  title: context.lt(ar: 'الحالة الحالية', en: 'Current status'),
                  subtitle: _phaseMessage(ride),
                ),
                const SizedBox(height: 12),
                _TaxiInfoTile(
                  title: context.lt(ar: 'الانطلاق', en: 'Pickup'),
                  value: pickupLabel,
                ),
                _TaxiInfoTile(
                  title: context.lt(ar: 'الوجهة', en: 'Destination'),
                  value: dropoffLabel,
                ),
                _TaxiInfoTile(
                  title: context.lt(ar: 'الأجرة', en: 'Fare'),
                  value: _formatRideFareLabel(context, finalFare, nonAvailable),
                ),
                const SizedBox(height: 4),
                Text(
                  displayState == 'price_raise_required'
                      ? context.lt(
                          ar: 'يمكنك رفع الأجرة ثم ستُعرض الرحلة مجدداً.',
                          en: 'Raise the fare and the ride will be shown again.',
                        )
                      : displayState == 'negotiating'
                      ? context.lt(
                          ar: 'بانتظار قبول العرض أو إرسال عرض مضاد.',
                          en: 'Waiting for the captain to respond.',
                        )
                      : context.lt(
                          ar: 'سيبدأ التتبع الحي بعد تعيين الكابتن.',
                          en: 'Live tracking starts after a captain is assigned.',
                        ),
                  style: TextStyle(color: tokens.textSecondary),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        sectionCard(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sectionHeader(
                icon: Icons.local_taxi_rounded,
                title: context.lt(ar: 'الحالة الحالية', en: 'Current status'),
                subtitle: _phaseMessage(ride),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  statChip(
                    context.lt(ar: 'الوصول', en: 'ETA'),
                    _formatEtaLabel(estimatedArrivalMinutes),
                    icon: Icons.schedule_rounded,
                  ),
                  statChip(
                    context.lt(ar: 'المتبقي', en: 'Distance'),
                    _formatDistanceLabel(
                      captainDistanceMeters ?? routeDistance,
                    ),
                    icon: Icons.straighten_rounded,
                  ),
                  statChip(
                    context.lt(ar: 'التحديث', en: 'Update'),
                    currentLocationAgeStale
                        ? context.lt(ar: 'قديم', en: 'Stale')
                        : currentLocationUpdatedAt,
                    icon: currentLocationAgeStale
                        ? Icons.warning_amber_rounded
                        : Icons.bolt_rounded,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        sectionCard(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (captainPhoto != null) ...[
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: tokens.surfaceSecondary,
                      backgroundImage: AppCachedImageProvider(captainPhoto),
                    ),
                    const SizedBox(width: 12),
                  ] else ...[
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: tokens.surfaceSecondary,
                      child: Icon(
                        Icons.person_rounded,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          captainName,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            if (captainRating != null && captainRating > 0)
                              statChip(
                                context.lt(ar: 'التقييم', en: 'Rating'),
                                '${captainRating.toStringAsFixed(1)}${captainRatingCount != null ? ' - $captainRatingCount' : ''}',
                                icon: Icons.star_rounded,
                              ),
                            if (captainCompletedTrips != null &&
                                captainCompletedTrips > 0)
                              statChip(
                                context.lt(ar: 'الرحلات', en: 'Trips'),
                                '$captainCompletedTrips',
                                icon: Icons.emoji_transportation_rounded,
                              ),
                            if (captainPhone != null && captainPhone.isNotEmpty)
                              statChip(
                                context.lt(ar: 'الهاتف', en: 'Phone'),
                                captainPhone,
                                icon: Icons.call_rounded,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (vehicle != null &&
                      _string(vehicle['vehicleImage']) != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: CachedAppImage(
                        imageUrl: _string(vehicle['vehicleImage'])!,
                        width: 92,
                        height: 60,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Container(
                      width: 92,
                      height: 60,
                      decoration: BoxDecoration(
                        color: tokens.surfaceSecondary,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: tokens.borderSubtle),
                      ),
                      child: Icon(
                        Icons.directions_car_rounded,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  const SizedBox(width: 12),
                  if (plateBadge != null) ...[
                    plateBadge,
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _formatVehicleSummary(
                            vehicle,
                            captain,
                            context.lt(
                              ar: 'معلومات المركبة غير مكتملة',
                              en: 'Vehicle information not complete',
                            ),
                          ),
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                                _string(
                                  vehicle?['vehicleColor'] ??
                                      captain?['carColor'],
                                ),
                                _string(
                                  vehicle?['vehicleType'] ??
                                      captain?['vehicleType'],
                                ),
                              ]
                              .whereType<String>()
                              .where((value) => value.trim().isNotEmpty)
                              .join(' - '),
                          textAlign: TextAlign.end,
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        sectionCard(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sectionHeader(
                icon: Icons.alt_route_rounded,
                title: context.lt(
                  ar: 'نقطة الالتقاط والوجهة',
                  en: 'Pickup and destination',
                ),
                subtitle: context.lt(
                  ar: 'المسافة والوقت المتوقع',
                  en: 'Distance and ETA',
                ),
              ),
              const SizedBox(height: 12),
              _TaxiInfoTile(
                title: context.lt(ar: 'الانطلاق', en: 'Pickup'),
                value: pickupLabel,
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الوجهة', en: 'Destination'),
                value: dropoffLabel,
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الوقت المتوقع', en: 'ETA'),
                value: _formatEtaLabel(estimatedArrivalMinutes),
              ),
              _TaxiInfoTile(
                title: context.lt(
                  ar: 'المسافة المتبقية',
                  en: 'Remaining distance',
                ),
                value: _formatDistanceLabel(
                  taxiRideHasPickedUp(ride)
                      ? routeDistance
                      : captainDistanceMeters,
                ),
              ),
              if (routeDuration != null)
                _TaxiInfoTile(
                  title: context.lt(ar: 'مدة الرحلة', en: 'Trip duration'),
                  value: _formatDurationLabel(routeDuration),
                ),
            ],
          ),
        ),
        if (isActiveState) ...[
          const SizedBox(height: 12),
          sectionCard(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionHeader(
                  icon: Icons.contact_support_rounded,
                  title: context.lt(ar: 'إجراءات الرحلة', en: 'Ride actions'),
                  subtitle: context.lt(
                    ar: 'اتصال ومراسلة وتفاصيل الرحلة والمشاركة',
                    en: 'Call, message, ride details, and sharing',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (captainPhone != null && captainPhone.isNotEmpty)
                      FilledButton.icon(
                        onPressed: _callCaptain,
                        icon: const Icon(Icons.call_outlined),
                        label: Text(context.lt(ar: 'اتصال', en: 'Call')),
                      ),
                    OutlinedButton.icon(
                      onPressed: _openRideChat,
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      label: Text(
                        context.lt(ar: 'مراسلة السائق', en: 'Message captain'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openRideDetails,
                      icon: const Icon(Icons.info_outline_rounded),
                      label: Text(
                        context.lt(ar: 'تفاصيل الرحلة', en: 'Ride details'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _shareRide,
                      icon: const Icon(Icons.share_rounded),
                      label: Text(
                        context.lt(ar: 'مشاركة الرحلة', en: 'Share ride'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        sectionCard(
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      context.lt(ar: 'الأجرة النهائية', en: 'Final fare'),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatRideFareLabel(
                        context,
                        finalFare,
                        context.lt(
                          ar: 'بانتظار تحديد السعر',
                          en: 'Waiting for fare',
                        ),
                      ),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      paymentMethod == null || paymentMethod.isEmpty
                          ? context.lt(
                              ar: 'طريقة الدفع غير محددة',
                              en: 'Payment method not set',
                            )
                          : '${context.lt(ar: 'الدفع', en: 'Payment')}: $paymentMethod',
                      textAlign: TextAlign.end,
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: context.lt(ar: 'دعم / مشكلة', en: 'Support'),
                onPressed: () => showSupportRequestSheet(
                  context,
                  supportContext: SupportContext.ride(rideId: widget.rideId),
                ),
                icon: const Icon(Icons.support_agent_rounded),
              ),
              if (_canCancelRide(ride)) ...[
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _submitting ? null : _cancelRide,
                  icon: const Icon(Icons.close_rounded),
                  label: Text(
                    context.lt(ar: 'إلغاء الرحلة', en: 'Cancel ride'),
                  ),
                ),
              ] else if (_canRaiseEmergency(ride)) ...[
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _submitting ? null : _raiseEmergency,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.danger,
                    side: BorderSide(color: tokens.danger),
                  ),
                  icon: const Icon(Icons.sos_rounded),
                  label: Text(
                    context.lt(ar: 'مساعدة / طوارئ', en: 'Help / Emergency'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (isTerminalState) ...[
          const SizedBox(height: 12),
          sectionCard(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionHeader(
                  icon: isCompletedRide
                      ? Icons.check_circle_rounded
                      : isExpiredRide
                      ? Icons.hourglass_bottom_rounded
                      : Icons.block_rounded,
                  title: isCompletedRide
                      ? context.lt(ar: 'الرحلة منتهية', en: 'Ride completed')
                      : isExpiredRide
                      ? context.lt(
                          ar: 'انتهت صلاحية الرحلة',
                          en: 'Ride expired',
                        )
                      : context.lt(ar: 'الرحلة ملغاة', en: 'Ride cancelled'),
                  subtitle: _phaseMessage(ride),
                ),
                const SizedBox(height: 8),
                Text(
                  context.lt(
                    ar: 'يمكنك مراجعة التفاصيل أو مشاركة الرحلة إن كانت متاحة.',
                    en: 'You can review the ride details or share it if available.',
                  ),
                  textAlign: TextAlign.end,
                  style: TextStyle(color: tokens.textSecondary),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        sectionCard(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sectionHeader(
                icon: Icons.timeline_rounded,
                title: context.lt(ar: 'خط زمني للرحلة', en: 'Ride timeline'),
                subtitle: context.lt(
                  ar: 'المراحل المهمة للرحلة الحالية',
                  en: 'Important ride milestones',
                ),
              ),
              const SizedBox(height: 10),
              ..._timeline.map((entry) => _TaxiTimelineRow(entry: entry)),
            ],
          ),
        ),
      ],
    );
  }

  Map<String, dynamic>? get _ride {
    return taxiRideViewFromEnvelope(_envelope);
  }

  Map<String, dynamic>? get _latestLocation {
    return trackingMap(_envelope?['latestLocation']);
  }

  TrackingMotionSample? get _trackedCaptainSample {
    final ride = _ride;
    final point = taxiRideCaptainPoint(ride);
    if (point == null) return null;
    final raw = <String, dynamic>{
      ...?_latestLocation,
      'latitude': point.latitude,
      'longitude': point.longitude,
      'heading':
          _latestLocation?['heading'] ??
          _latestLocation?['bearing'] ??
          ride?['captainHeading'],
      'updatedAt':
          _latestLocation?['updatedAt'] ??
          _latestLocation?['createdAt'] ??
          ride?['updatedAt'],
    };
    return trackingMotionSampleFromMap(raw);
  }

  Map<String, dynamic>? get _captain {
    return trackingMap(_ride?['captain']);
  }

  LatLng get _initialCenter =>
      taxiRideMapFocusPoint(_ride) ?? basmayaTrackingCenter;

  List<Marker> get _markers {
    final tokens = context.maslakiTokens;
    final pickup = taxiRidePickupPoint(_ride);
    final dropoff = taxiRideDropoffPoint(_ride);
    return [
      if (pickup != null)
        Marker(
          point: pickup,
          width: 46,
          height: 46,
          child: Icon(
            Icons.trip_origin_rounded,
            color: tokens.success,
            size: 30,
          ),
        ),
      if (dropoff != null)
        Marker(
          point: dropoff,
          width: 50,
          height: 50,
          child: Icon(
            Icons.location_on_rounded,
            color: tokens.primaryAccent,
            size: 40,
          ),
        ),
    ];
  }

  List<Polyline> get _polylines {
    final tokens = context.maslakiTokens;
    final start = taxiRideRouteStartPoint(_ride);
    final end = taxiRideRouteEndPoint(_ride);
    final points = <LatLng?>[
      start,
      end,
    ].whereType<LatLng>().toList(growable: false);
    if (points.length < 2) return const [];
    return [
      Polyline(
        points: points,
        strokeWidth: 4.2,
        color: tokens.primaryAccent.withValues(alpha: 0.92),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: context.maslakiTokens.backgroundPrimary,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _ride == null) {
      return Scaffold(
        backgroundColor: context.maslakiTokens.backgroundPrimary,
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_error ?? ''),
          ),
        ),
      );
    }

    final ride = _ride!;
    return LiveTrackingShell(
      title: context.lt(ar: 'تتبع رحلة التكسي', en: 'Taxi Live Tracking'),
      initialCenter: _initialCenter,
      markers: _markers,
      polylines: _polylines,
      trackedSample: _trackedCaptainSample,
      trackedMarkerWidth: 56,
      trackedMarkerHeight: 56,
      trackedMarkerBuilder: (context, headingDegrees) {
        final tokens = context.maslakiTokens;
        return Transform.rotate(
          angle: headingDegrees * math.pi / 180,
          child: Container(
            decoration: BoxDecoration(
              color: tokens.surfaceSecondary,
              shape: BoxShape.circle,
              border: Border.all(color: tokens.primaryAccent, width: 1.4),
              boxShadow: [
                BoxShadow(
                  color: tokens.glowPrimary.withValues(alpha: 0.36),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Icon(
              Icons.directions_car_rounded,
              color: tokens.primaryAccent,
              size: 30,
            ),
          ),
        );
      },
      sheetBuilder: (context, scrollController) {
        return _buildTrackingSheet(context, scrollController, ride);
        /*
        final tokens = context.maslakiTokens;
        final displayState = taxiRideDisplayState(ride);
        final isWaitingState =
            displayState == 'searching' || displayState == 'negotiating';
        final nonAvailable = context.lt(
          ar: 'غير متوفر',
          en: 'Not available',
        );

        final vehicle = trackingMap(ride['vehicle']);
        final finalFare =
            ride['finalFare'] ??
            ride['agreedFareIqd'] ??
            ride['proposedFareIqd'];
        if (isWaitingState) {
          return ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              Text(
                displayState == 'negotiating'
                    ? context.lt(
                        ar: 'جاري التفاوض مع الكابتن',
                        en: 'Negotiation in progress',
                      )
                    : context.lt(
                        ar: 'جاري البحث عن كابتن',
                        en: 'Searching for a captain',
                      ),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              _TaxiInfoTile(
                title: context.lt(ar: 'الانطلاق', en: 'Pickup'),
                value:
                    trackingNestedString(ride['pickup'], const ['label']) ??
                    nonAvailable,
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الوجهة', en: 'Dropoff'),
                value:
                    trackingNestedString(ride['dropoff'], const ['label']) ??
                    nonAvailable,
              ),
              _TaxiInfoTile(
                title: context.lt(ar: 'الأجرة', en: 'Fare'),
                value: _formatRideFareLabel(context, finalFare, nonAvailable),
              ),
              const SizedBox(height: 12),
              Text(
                displayState == 'negotiating'
                    ? context.lt(
                        ar: 'بانتظار قبول أحد العروض قبل فتح التتبع الحي.',
                        en: 'Waiting for an accepted offer before live tracking.',
                      )
                    : context.lt(
                        ar: 'سيبدأ التتبع الحي بعد تعيين الكابتن.',
                        en: 'Live tracking starts after a captain is assigned.',
                      ),
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
              ),
            ],
          );
        }

        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Text(
              _rideIdLabel(ride),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            _TaxiStatusBadge(
              label: _statusLabel(_string(ride['status']) ?? ''),
            ),
            const SizedBox(height: 16),
            _TaxiInfoTile(
              title: context.lt(
                ar: 'السائق',
                en: 'Captain',
              ),
              value: _string(_captain?['fullName']) ?? nonAvailable,
            ),
            _TaxiInfoTile(
              title: context.lt(
                ar: 'الانطلاق',
                en: 'Pickup',
              ),
              value:
                  trackingNestedString(ride['pickup'], const ['label']) ??
                  nonAvailable,
            ),
            _TaxiInfoTile(
              title: context.lt(
                ar: 'الوجهة',
                en: 'Dropoff',
              ),
              value:
                  trackingNestedString(ride['dropoff'], const ['label']) ??
                  nonAvailable,
            ),
            _TaxiInfoTile(
              title: context.lt(ar: 'الأجرة', en: 'Fare'),
              value: _formatRideFareLabel(context, finalFare, nonAvailable),
            ),
            _TaxiInfoTile(
              title: context.lt(
                ar: 'المسافة',
                en: 'Trip distance',
              ),
              value: (() {
                final distanceM = _readNum(
                  ride['routeDistance'] ?? ride['routeDistanceMeters'],
                );
                if (distanceM == null || distanceM <= 0) {
                  return nonAvailable;
                }
                if (distanceM < 1000) {
                  return '${distanceM.round()} m';
                }
                return '${(distanceM / 1000).toStringAsFixed(distanceM >= 10000 ? 0 : 1)} km';
              })(),
            ),
            _TaxiInfoTile(
              title: context.lt(
                ar: 'الوصول المتوقع',
                en: 'Estimated arrival',
              ),
              value: (() {
                final minutes = _readInt(ride['estimatedArrivalMinutes']);
                return minutes == null || minutes <= 0
                    ? nonAvailable
                    : '$minutes min';
              })(),
            ),
            if (vehicle != null)
              _TaxiInfoTile(
                title: context.lt(
                  ar: 'السيارة',
                  en: 'Vehicle',
                ),
                value:
                    [
                          trackingString(vehicle['vehicleMake']),
                          trackingString(vehicle['vehicleModel']),
                          trackingString(vehicle['vehicleYear']),
                          trackingString(vehicle['vehicleColor']),
                        ]
                        .whereType<String>()
                        .where((value) => value.isNotEmpty)
                        .join(' - '),
              ),
            if (_latestLocation != null)
              _TaxiInfoTile(
                title: context.lt(
                  ar: 'آخر تحديث',
                  en: 'Last update',
                ),
                value:
                    trackingNestedString(_latestLocation, const [
                      'createdAt',
                    ]) ??
                    trackingNestedString(_latestLocation, const [
                      'updatedAt',
                    ]) ??
                    nonAvailable,
              ),
            const SizedBox(height: 16),
            Text(
              context.lt(
                ar: 'سير الرحلة',
                en: 'Ride timeline',
              ),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            ..._timeline.map((entry) => _TaxiTimelineRow(entry: entry)),
            if (!_isReadonly &&
                displayState == 'active' &&
                (_captain?['phone'] ?? '').toString().trim().isNotEmpty) ...[
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: _shareRide,
                    icon: const Icon(Icons.share_rounded),
                    label: Text(
                      context.lt(ar: 'مشاركة', en: 'Share'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openRideChat,
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    label: Text(
                      context.lt(ar: 'محادثة', en: 'Chat'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _callCaptain,
                    icon: const Icon(Icons.call_outlined),
                    label: Text(context.lt(ar: 'اتصال', en: 'Call')),
                  ),
                ],
              ),
            ],
          ],
        );
        */
      },
    );
  }

  List<_TaxiTimelineEntry> get _timeline {
    final ride = _ride ?? const <String, dynamic>{};
    final eventsRaw = _envelope?['events'];
    final hasAssigned =
        _string(_captain?['fullName']) != null ||
        _string(ride['status']) == 'captain_assigned' ||
        _string(ride['status']) == 'captain_arriving' ||
        _string(ride['status']) == 'ride_started' ||
        _string(ride['status']) == 'completed';
    final hasArriving =
        _string(ride['status']) == 'captain_arriving' ||
        _string(ride['status']) == 'ride_started' ||
        _string(ride['status']) == 'completed';
    final hasStarted =
        _string(ride['status']) == 'ride_started' ||
        _string(ride['status']) == 'completed';
    final hasCompleted = _string(ride['status']) == 'completed';
    final isCancelledRide = _isCancelledRideStatus(_string(ride['status']));
    final eventTexts = eventsRaw is List
        ? eventsRaw
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];

    DateTime? findEvent(String type) {
      for (final item in eventTexts) {
        final candidate = _string(item['eventType'] ?? item['event_type']);
        if (candidate == type) {
          return DateTime.tryParse(
            _string(item['createdAt'] ?? item['created_at']) ?? '',
          );
        }
      }
      return null;
    }

    return [
      _TaxiTimelineEntry(
        label: context.lt(ar: 'إرسال الطلب', en: 'Request sent'),
        done: true,
        time: DateTime.tryParse(
          _string(ride['createdAt'] ?? ride['created_at']) ?? '',
        ),
      ),
      _TaxiTimelineEntry(
        label: context.lt(ar: 'تعيين السائق', en: 'Captain assigned'),
        done: hasAssigned,
        time: findEvent('captain_assigned'),
      ),
      _TaxiTimelineEntry(
        label: context.lt(ar: 'السائق في الطريق', en: 'Captain arriving'),
        done: hasArriving,
        time: findEvent('captain_arriving'),
      ),
      _TaxiTimelineEntry(
        label: context.lt(ar: 'بدأت الرحلة', en: 'Ride started'),
        done: hasStarted,
        time: findEvent('ride_started'),
      ),
      _TaxiTimelineEntry(
        label: context.lt(ar: 'اكتملت الرحلة', en: 'Ride completed'),
        done: hasCompleted || isCancelledRide,
        time: findEvent(isCancelledRide ? 'ride_canceled' : 'ride_completed'),
      ),
    ];
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'price_raise_required':
        return context.lt(ar: 'رفع الأجرة مطلوب', en: 'Price raise required');
      case 'searching':
        return context.lt(ar: 'جارٍ البحث', en: 'Searching');
      case 'captain_assigned':
        return context.lt(ar: 'تم تعيين السائق', en: 'Captain assigned');
      case 'captain_arriving':
        return context.lt(ar: 'السائق في الطريق', en: 'Captain arriving');
      case 'ride_started':
        return context.lt(ar: 'الرحلة بدأت', en: 'Ride started');
      case 'completed':
        return context.lt(ar: 'اكتملت الرحلة', en: 'Completed');
      case 'cancelled':
      case 'cancelled_by_customer':
      case 'cancelled_by_captain':
      case 'cancelled_by_admin':
        return context.lt(ar: 'تم الإلغاء', en: 'Cancelled');
      case 'expired':
        return context.lt(ar: 'انتهت صلاحية الرحلة', en: 'Ride expired');
      default:
        return context.lt(ar: 'رحلة نشطة', en: 'Active ride');
    }
  }

  String? _string(dynamic value) {
    return trackingString(value);
  }

  int? _readInt(dynamic value) => int.tryParse('${value ?? ''}');

  double? _readNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  // ignore: unused_element
  String _rideIdLabel(Map<String, dynamic> ride) {
    final rideId = _readInt(ride['id']) ?? widget.rideId;
    if (rideId <= 0) {
      return context.lt(ar: 'غير متوفر', en: 'Not available');
    }
    return '#$rideId';
  }

  String _formatRideFareLabel(
    BuildContext context,
    dynamic rawFare,
    String nonAvailable,
  ) {
    final fare = _readNum(rawFare);
    if (fare == null || fare <= 0) return nonAvailable;
    return formatIqd(fare.round());
  }
}

// ignore: unused_element
class _TaxiStatusBadge extends StatelessWidget {
  final String label;

  const _TaxiStatusBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Align(
      alignment: AlignmentDirectional.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.primaryAccent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: tokens.secondaryAccent,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _TrackingIraqiPlateBadge extends StatelessWidget {
  final String? city;
  final String? category;
  final String? letter;
  final String digits;

  const _TrackingIraqiPlateBadge({
    required this.city,
    required this.category,
    required this.letter,
    required this.digits,
  });

  @override
  Widget build(BuildContext context) {
    final cleanDigits = digits.trim();
    final cleanLetter = (letter ?? '').trim();
    final cleanCity = (city ?? '').trim();
    final cleanCategory = (category ?? '').trim();
    final displayDigits = cleanDigits.split('').join(' ');

    return Container(
      width: 112,
      height: 52,
      decoration: BoxDecoration(
        color: context.maslakiTokens.cardPrimary,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Colors.black, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Container(
            width: 20,
            alignment: Alignment.center,
            child: const RotatedBox(
              quarterTurns: 3,
              child: Text(
                'IRAQ',
                style: TextStyle(
                  color: Colors.black,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
          Container(width: 1, color: Colors.black),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        SizedBox(
                          width: 22,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                cleanLetter.isEmpty ? '-' : cleanLetter,
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                displayDigits,
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(height: 1, color: Colors.black),
                SizedBox(
                  height: 17,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Row(
                      textDirection: TextDirection.rtl,
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              cleanCity,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              cleanCategory,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0,
                              ),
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
        ],
      ),
    );
  }
}

class _TaxiInfoTile extends StatelessWidget {
  final String title;
  final String value;

  const _TaxiInfoTile({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.cardPrimary.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            title,
            style: TextStyle(
              color: tokens.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaxiTimelineEntry {
  final String label;
  final bool done;
  final DateTime? time;

  const _TaxiTimelineEntry({
    required this.label,
    required this.done,
    required this.time,
  });
}

class _TaxiTimelineRow extends StatelessWidget {
  final _TaxiTimelineEntry entry;

  const _TaxiTimelineRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  entry.label,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: entry.done ? tokens.textPrimary : tokens.textMuted,
                    fontWeight: entry.done ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (entry.time != null)
                  Text(
                    '${entry.time!.day}/${entry.time!.month} ${entry.time!.hour.toString().padLeft(2, '0')}:${entry.time!.minute.toString().padLeft(2, '0')}',
                    style: TextStyle(color: tokens.textMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Icon(
            entry.done
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked,
            color: entry.done ? tokens.primaryAccent : tokens.textMuted,
          ),
        ],
      ),
    );
  }
}
