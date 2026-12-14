import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/i18n/locale_text.dart';
import '../../../core/utils/currency.dart';
import '../state/admin_controller.dart';
import 'admin_taxi_ride_status.dart';

/// لوحة التحكم الكاملة لرحلة تكسي واحدة: الخريطة والتتبع المباشر، الأجرة
/// وتعديلها أو الخصم، الإلغاء، ومجرى أحداث الرحلة.
class AdminTaxiRideControlScreen extends ConsumerStatefulWidget {
  const AdminTaxiRideControlScreen({super.key, required this.rideId});

  final int rideId;

  @override
  ConsumerState<AdminTaxiRideControlScreen> createState() =>
      _AdminTaxiRideControlScreenState();
}

class _AdminTaxiRideControlScreenState
    extends ConsumerState<AdminTaxiRideControlScreen> {
  static const Duration _refreshEvery = Duration(seconds: 15);

  final MapController _mapController = MapController();
  Map<String, dynamic>? _payload;
  bool _loading = true;
  bool _busy = false;
  bool _inFlight = false;
  String? _error;
  String? _trackingReason;
  bool _followCaptain = true;
  Timer? _timer;

  bool get _tracking => _trackingReason != null;

  Map<String, dynamic> get _ride =>
      Map<String, dynamic>.from((_payload?['ride'] as Map?) ?? const {});

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(_refreshEvery, (_) {
      if (!mounted || _busy) return;
      final status = '${_ride['status'] ?? ''}';
      if (!isTaxiRideOpen(status) && _payload != null) return;
      unawaited(_load(silent: true));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    if (!silent) {
      setState(() {
        _loading = _payload == null;
        _error = null;
      });
    }
    try {
      final data = await ref
          .read(adminApiProvider)
          .monitoringTaxiRideDetail(
            widget.rideId,
            includeLive: _tracking,
            reason: _trackingReason,
          );
      if (!mounted) return;
      setState(() {
        _payload = data;
        _error = null;
      });
      _followLiveLocation();
    } on DioException catch (error) {
      if (!mounted) return;
      final status = error.response?.statusCode;
      if (_tracking && status == 403) {
        // No live-tracking permission: keep the ride view without the location.
        setState(() => _trackingReason = null);
        _snack(
          context.lt(
            ar: 'ليس لديك صلاحية التتبع المباشر.',
            en: 'You do not have live tracking permission.',
          ),
        );
      } else if (!silent || _payload == null) {
        setState(() {
          _error = context.lt(
            ar: 'تعذّر تحميل الرحلة.',
            en: 'Unable to load the ride.',
          );
        });
      }
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _error = context.lt(ar: 'تعذّر تحميل الرحلة.', en: 'Unable to load.');
      });
    } finally {
      _inFlight = false;
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  void _followLiveLocation() {
    final live = _liveLocation;
    if (live == null || !_followCaptain) return;
    try {
      _mapController.move(live, _mapController.camera.zoom);
    } catch (_) {
      // Map not laid out yet.
    }
  }

  LatLng? get _liveLocation {
    final raw = _payload?['liveLocation'];
    if (raw is! Map) return null;
    final lat = _toDouble(raw['latitude']);
    final lng = _toDouble(raw['longitude']);
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  LatLng? _point(String latKey, String lngKey) {
    final lat = _toDouble(_ride[latKey]);
    final lng = _toDouble(_ride[lngKey]);
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  Future<void> _startTracking() async {
    final reason = await _askText(
      title: context.lt(ar: 'تتبع مباشر', en: 'Live tracking'),
      hint: context.lt(ar: 'سبب التتبع', en: 'Reason for tracking'),
      initial: context.lt(
        ar: 'متابعة الرحلة من لوحة التحكم',
        en: 'Following the ride from the control panel',
      ),
      confirm: context.lt(ar: 'ابدأ التتبع', en: 'Start tracking'),
    );
    if (reason == null || !mounted) return;
    setState(() {
      _trackingReason = reason;
      _followCaptain = true;
    });
    await _load(silent: true);
  }

  Future<void> _cancelRide() async {
    final reason = await _askText(
      title: context.lt(ar: 'إلغاء الرحلة', en: 'Cancel ride'),
      hint: context.lt(
        ar: 'سبب الإلغاء (يظهر في سجل الرحلة)',
        en: 'Cancellation reason (kept in the ride log)',
      ),
      confirm: context.lt(ar: 'إلغاء الرحلة', en: 'Cancel ride'),
      destructive: true,
      minLength: 3,
    );
    if (reason == null || !mounted) return;
    await _runAction(
      () => ref
          .read(adminApiProvider)
          .cancelTaxiRide(widget.rideId, reasonText: reason),
      success: context.lt(ar: 'تم إلغاء الرحلة.', en: 'Ride cancelled.'),
    );
  }

  Future<void> _editFare() async {
    final current = _currentFare;
    final result = await showModalBottomSheet<_FareChange>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FareEditSheet(currentFare: current),
    );
    if (result == null || !mounted) return;
    await _runAction(
      () => ref
          .read(adminApiProvider)
          .changeTaxiRideFare(
            widget.rideId,
            fareIqd: result.fareIqd,
            discountIqd: result.discountIqd,
            reasonText: result.reason,
          ),
      success: context.lt(
        ar: 'تم تعديل الأجرة وإبلاغ الزبون والكابتن.',
        en: 'Fare updated; the customer and captain were notified.',
      ),
    );
  }

  Future<void> _runAction(
    Future<Object?> Function() action, {
    required String success,
  }) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      _snack(success);
      await _load(silent: true);
    } on DioException catch (error) {
      if (!mounted) return;
      _snack(_actionError(error));
    } catch (_) {
      if (!mounted) return;
      _snack(context.lt(ar: 'تعذّر تنفيذ الإجراء.', en: 'Action failed.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _actionError(DioException error) {
    final code = error.response?.statusCode;
    final data = error.response?.data;
    final message = data is Map ? '${data['message'] ?? ''}' : '';
    if (code == 403) {
      return context.lt(
        ar: 'ليس لديك صلاحية لهذا الإجراء.',
        en: 'You do not have permission for this action.',
      );
    }
    if (code == 409 || message == 'TAXI_RIDE_ALREADY_CLOSED') {
      return context.lt(
        ar: 'الرحلة انتهت أو أُلغيت بالفعل.',
        en: 'The ride has already ended or been cancelled.',
      );
    }
    if (code == 400) {
      return context.lt(
        ar: 'المبلغ غير صحيح: الخصم لا يتجاوز الأجرة.',
        en: 'Invalid amount: the discount cannot exceed the fare.',
      );
    }
    return context.lt(ar: 'تعذّر تنفيذ الإجراء.', en: 'Action failed.');
  }

  int get _currentFare {
    final status = '${_ride['status'] ?? ''}';
    final agreed = _toInt(_ride['agreed_fare_iqd']);
    final proposed = _toInt(_ride['proposed_fare_iqd']);
    if (isTaxiRideWithCaptain(status) && agreed > 0) return agreed;
    return proposed;
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<String?> _askText({
    required String title,
    required String hint,
    required String confirm,
    String initial = '',
    bool destructive = false,
    int minLength = 1,
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(hintText: hint),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.lt(ar: 'رجوع', en: 'Back')),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    )
                  : null,
              onPressed: () {
                final text = controller.text.trim();
                if (text.length < minLength) return;
                Navigator.of(dialogContext).pop(text);
              },
              child: Text(confirm),
            ),
          ],
        );
      },
    );
  }

  Future<void> _call(String? phone) async {
    final value = (phone ?? '').trim();
    if (value.isEmpty) return;
    await launchUrl(Uri(scheme: 'tel', path: value));
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final status = '${ride['status'] ?? ''}';
    final open = isTaxiRideOpen(status);

    return Scaffold(
      appBar: AppBar(
        title: Text('${context.lt(ar: 'رحلة', en: 'Ride')} #${widget.rideId}'),
        actions: [
          IconButton(
            tooltip: context.lt(ar: 'تحديث', en: 'Refresh'),
            onPressed: _inFlight ? null : () => _load(silent: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _payload == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? ''),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: Text(
                        context.lt(ar: 'إعادة المحاولة', en: 'Retry'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () => _load(silent: true),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  _StatusHeader(ride: ride),
                  const SizedBox(height: 12),
                  _buildMap(context),
                  const SizedBox(height: 12),
                  if (open) _buildActions(context),
                  if (open) const SizedBox(height: 12),
                  _FareCard(ride: ride, currentFare: _currentFare),
                  const SizedBox(height: 12),
                  _PeopleCard(ride: ride, onCall: _call),
                  const SizedBox(height: 12),
                  _RouteCard(ride: ride),
                  const SizedBox(height: 12),
                  _TimelineCard(
                    events: ((_payload?['events'] as List?) ?? const [])
                        .whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList(growable: false),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pickup = _point('pickup_latitude', 'pickup_longitude');
    final dropoff = _point('dropoff_latitude', 'dropoff_longitude');
    final live = _liveLocation;
    final center = live ?? pickup ?? dropoff ?? const LatLng(33.3152, 44.3661);
    final liveRaw = _payload?['liveLocation'];
    final fresh = liveRaw is Map && liveRaw['is_fresh'] == true;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 300,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 14,
                initialCameraFit: pickup != null && dropoff != null
                    ? CameraFit.coordinates(
                        coordinates: [pickup, dropoff, ?live],
                        padding: const EdgeInsets.fromLTRB(40, 70, 40, 40),
                        maxZoom: 16,
                      )
                    : null,
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture && _followCaptain) {
                    setState(() => _followCaptain = false);
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'app.maslaki.user',
                ),
                if (pickup != null && dropoff != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [pickup, dropoff],
                        strokeWidth: 3,
                        color: scheme.primary.withValues(alpha: 0.55),
                        pattern: const StrokePattern.dotted(),
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (pickup != null)
                      _pin(pickup, Icons.trip_origin_rounded, Colors.green),
                    if (dropoff != null)
                      _pin(dropoff, Icons.flag_rounded, Colors.redAccent),
                    if (live != null)
                      Marker(
                        point: live,
                        width: 46,
                        height: 46,
                        child: Container(
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: const [
                              BoxShadow(blurRadius: 8, color: Colors.black26),
                            ],
                          ),
                          child: Icon(
                            Icons.local_taxi_rounded,
                            color: scheme.onPrimary,
                            size: 22,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            PositionedDirectional(
              top: 10,
              start: 10,
              end: 10,
              child: Row(
                children: [
                  if (_tracking)
                    _MapBadge(
                      icon: Icons.sensors_rounded,
                      color: fresh ? Colors.green : Colors.orange,
                      label: live == null
                          ? context.lt(
                              ar: 'لا يوجد موقع للكابتن بعد',
                              en: 'No captain location yet',
                            )
                          : fresh
                          ? context.lt(ar: 'تتبع مباشر', en: 'Live')
                          : context.lt(
                              ar: 'آخر موقع قديم',
                              en: 'Last location is stale',
                            ),
                    ),
                  const Spacer(),
                  if (_tracking && live != null && !_followCaptain)
                    _MapBadge(
                      icon: Icons.my_location_rounded,
                      color: scheme.primary,
                      label: context.lt(ar: 'تتبع الكابتن', en: 'Follow'),
                      onTap: () {
                        setState(() => _followCaptain = true);
                        _followLiveLocation();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Marker _pin(LatLng point, IconData icon, Color color) {
    return Marker(
      point: point,
      width: 40,
      height: 40,
      child: Icon(icon, color: color, size: 32),
    );
  }

  Widget _buildActions(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ride = _ride;
    final captainPhone = '${ride['captain_phone'] ?? ''}';
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _ActionButton(
          icon: _tracking ? Icons.sensors_rounded : Icons.near_me_rounded,
          label: _tracking
              ? context.lt(ar: 'التتبع يعمل', en: 'Tracking on')
              : context.lt(ar: 'تتبع مباشر', en: 'Live tracking'),
          color: scheme.primary,
          onTap: _busy || _tracking ? null : _startTracking,
        ),
        _ActionButton(
          icon: Icons.price_change_rounded,
          label: context.lt(ar: 'تعديل المبلغ / خصم', en: 'Fare / discount'),
          color: const Color(0xFFF59E0B),
          onTap: _busy ? null : _editFare,
        ),
        if (captainPhone.trim().isNotEmpty)
          _ActionButton(
            icon: Icons.call_rounded,
            label: context.lt(ar: 'اتصال بالكابتن', en: 'Call captain'),
            color: Colors.green,
            onTap: () => _call(captainPhone),
          ),
        _ActionButton(
          icon: Icons.cancel_rounded,
          label: context.lt(ar: 'إلغاء الرحلة', en: 'Cancel ride'),
          color: scheme.error,
          onTap: _busy ? null : _cancelRide,
        ),
      ],
    );
  }
}

class _FareChange {
  const _FareChange({this.fareIqd, this.discountIqd, this.reason});

  final int? fareIqd;
  final int? discountIqd;
  final String? reason;
}

class _FareEditSheet extends StatefulWidget {
  const _FareEditSheet({required this.currentFare});

  final int currentFare;

  @override
  State<_FareEditSheet> createState() => _FareEditSheetState();
}

class _FareEditSheetState extends State<_FareEditSheet> {
  late final TextEditingController _fare = TextEditingController(
    text: widget.currentFare > 0 ? '${widget.currentFare}' : '',
  );
  final TextEditingController _discount = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _fare.dispose();
    _discount.dispose();
    _reason.dispose();
    super.dispose();
  }

  int get _fareValue => int.tryParse(_fare.text.trim()) ?? 0;
  int get _discountValue => int.tryParse(_discount.text.trim()) ?? 0;

  void _submit() {
    final fare = _fareValue;
    final discount = _discountValue;
    if (fare <= 0) {
      setState(
        () => _error = context.lt(ar: 'أدخل الأجرة.', en: 'Enter the fare.'),
      );
      return;
    }
    if (discount > fare) {
      setState(
        () => _error = context.lt(
          ar: 'الخصم أكبر من الأجرة.',
          en: 'The discount exceeds the fare.',
        ),
      );
      return;
    }
    if (fare == widget.currentFare && discount == 0) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop(
      _FareChange(
        fareIqd: fare,
        discountIqd: discount > 0 ? discount : null,
        reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = (_fareValue - _discountValue).clamp(0, 1 << 31);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.lt(ar: 'تعديل مبلغ الرحلة', en: 'Change ride fare'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.lt(
              ar: 'الأجرة الحالية ${formatIqd(widget.currentFare)}. يصل التعديل للزبون والكابتن فورًا.',
              en: 'Current fare ${formatIqd(widget.currentFare)}. The customer and captain see the change right away.',
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _fare,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: context.lt(ar: 'الأجرة (د.ع)', en: 'Fare (IQD)'),
              prefixIcon: const Icon(Icons.payments_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _discount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: context.lt(ar: 'خصم (د.ع)', en: 'Discount (IQD)'),
              prefixIcon: const Icon(Icons.discount_outlined),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final amount in const [500, 1000, 2000, 5000])
                ActionChip(
                  label: Text('-${formatIqd(amount, withCode: false)}'),
                  onPressed: () => setState(() {
                    _discount.text = '$amount';
                    _error = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: InputDecoration(
              labelText: context.lt(
                ar: 'السبب (اختياري)',
                en: 'Reason (optional)',
              ),
              prefixIcon: const Icon(Icons.notes_rounded),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.lt(ar: 'المبلغ النهائي', en: 'Final amount'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  formatIqd(net),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.check_rounded),
            label: Text(context.lt(ar: 'حفظ التعديل', en: 'Save')),
          ),
        ],
      ),
    );
  }
}

class _StatusHeader extends StatelessWidget {
  const _StatusHeader({required this.ride});

  final Map<String, dynamic> ride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = '${ride['status'] ?? ''}';
    final color = taxiRideStatusColor(status);
    final category = '${ride['ride_category'] ?? 'regular'}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: color.withValues(alpha: 0.2),
            child: Icon(taxiRideStatusIcon(status), color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  taxiRideStatusLabel(context, status),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${taxiRideCategoryLabel(context, category)} · ${taxiElapsedLabel(context, ride['created_at'])}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (ride['cancel_is_emergency'] == true)
            Icon(Icons.sos_rounded, color: theme.colorScheme.error),
        ],
      ),
    );
  }
}

class _FareCard extends StatelessWidget {
  const _FareCard({required this.ride, required this.currentFare});

  final Map<String, dynamic> ride;
  final int currentFare;

  @override
  Widget build(BuildContext context) {
    final adminDiscount = _toInt(ride['admin_discount_iqd']);
    final couponDiscount = _toInt(ride['coupon_discount_iqd']);
    final original = _toInt(ride['fare_before_admin_change_iqd']);
    return _SectionCard(
      icon: Icons.payments_rounded,
      title: context.lt(ar: 'الأجرة', en: 'Fare'),
      children: [
        _InfoRow(
          label: context.lt(ar: 'المبلغ الحالي', en: 'Current amount'),
          value: formatIqd(currentFare),
          strong: true,
        ),
        if (original > 0 && original != currentFare)
          _InfoRow(
            label: context.lt(
              ar: 'قبل تعديل الإدارة',
              en: 'Before admin change',
            ),
            value: formatIqd(original),
          ),
        if (adminDiscount > 0)
          _InfoRow(
            label: context.lt(ar: 'خصم الإدارة', en: 'Admin discount'),
            value: '-${formatIqd(adminDiscount)}',
          ),
        if (couponDiscount > 0)
          _InfoRow(
            label: context.lt(ar: 'خصم الكوبون', en: 'Coupon discount'),
            value: '-${formatIqd(couponDiscount)}',
          ),
        _InfoRow(
          label: context.lt(ar: 'السعر المقترح أولًا', en: 'First proposed'),
          value: formatIqd(_toInt(ride['proposed_fare_iqd'])),
        ),
      ],
    );
  }
}

class _PeopleCard extends StatelessWidget {
  const _PeopleCard({required this.ride, required this.onCall});

  final Map<String, dynamic> ride;
  final Future<void> Function(String? phone) onCall;

  @override
  Widget build(BuildContext context) {
    final car = [
      ride['car_make'],
      ride['car_model'],
      ride['car_color'],
    ].where((v) => '${v ?? ''}'.trim().isNotEmpty).join(' · ');
    final plate = '${ride['plate_number'] ?? ''}'.trim();
    final captain = '${ride['captain_name'] ?? ''}'.trim();
    return _SectionCard(
      icon: Icons.people_alt_rounded,
      title: context.lt(ar: 'الزبون والكابتن', en: 'Customer & captain'),
      children: [
        _InfoRow(
          label: context.lt(ar: 'الزبون', en: 'Customer'),
          value: '${ride['customer_name'] ?? '—'}',
        ),
        _InfoRow(
          label: context.lt(ar: 'الكابتن', en: 'Captain'),
          value: captain.isEmpty
              ? context.lt(ar: 'لم يُسند بعد', en: 'Not assigned yet')
              : captain,
        ),
        if (car.isNotEmpty)
          _InfoRow(
            label: context.lt(ar: 'السيارة', en: 'Car'),
            value: car,
          ),
        if (plate.isNotEmpty)
          _InfoRow(
            label: context.lt(ar: 'اللوحة', en: 'Plate'),
            value: plate,
          ),
        if (ride['rating_avg'] != null)
          _InfoRow(
            label: context.lt(ar: 'تقييم الكابتن', en: 'Captain rating'),
            value: '${ride['rating_avg']} / 5',
          ),
      ],
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.ride});

  final Map<String, dynamic> ride;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      icon: Icons.route_rounded,
      title: context.lt(ar: 'المسار', en: 'Route'),
      children: [
        _InfoRow(
          label: context.lt(ar: 'من', en: 'From'),
          value: '${ride['pickup_label'] ?? '—'}',
        ),
        _InfoRow(
          label: context.lt(ar: 'إلى', en: 'To'),
          value: '${ride['dropoff_label'] ?? '—'}',
        ),
      ],
    );
  }
}

class _TimelineCard extends StatelessWidget {
  const _TimelineCard({required this.events});

  final List<Map<String, dynamic>> events;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final latest = events.reversed.take(12).toList(growable: false);
    return _SectionCard(
      icon: Icons.timeline_rounded,
      title: context.lt(ar: 'سجل الرحلة', en: 'Ride log'),
      children: [
        if (latest.isEmpty)
          Text(context.lt(ar: 'لا توجد أحداث بعد.', en: 'No events yet.')),
        for (final event in latest)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Icon(
                    Icons.circle,
                    size: 9,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${event['message'] ?? event['event_type'] ?? ''}',
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        taxiClockLabel(event['created_at']),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: strong
                  ? theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    )
                  : theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: color.withValues(alpha: enabled ? 0.14 : 0.06),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapBadge extends StatelessWidget {
  const _MapBadge({
    required this.icon,
    required this.color,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(30),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double? _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}');
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? 0;
}
