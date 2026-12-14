import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/locale_text.dart';
import '../../../core/utils/currency.dart';
import '../state/admin_controller.dart';
import 'admin_taxi_ride_control_screen.dart';
import 'admin_taxi_ride_status.dart';

/// لوحة متابعة رحلات التكسي: مؤشرات اليوم، الرحلات النشطة أولًا، وفتح أي
/// رحلة للتحكم بها (تتبع، تعديل المبلغ أو خصم، إلغاء).
class MonitoringTaxiRidesScreen extends ConsumerStatefulWidget {
  const MonitoringTaxiRidesScreen({super.key, this.initialStatus = 'active'});

  /// Server filter: a status, or a group (`active`, `waiting`, `in_trip`),
  /// or null for every ride.
  final String? initialStatus;

  @override
  ConsumerState<MonitoringTaxiRidesScreen> createState() =>
      _MonitoringTaxiRidesScreenState();
}

class _MonitoringTaxiRidesScreenState
    extends ConsumerState<MonitoringTaxiRidesScreen> {
  static const int _pageSize = 25;
  static const Duration _refreshEvery = Duration(seconds: 15);

  late String? _status = widget.initialStatus;
  int _offset = 0;
  int _total = 0;
  bool _loading = false;
  bool _inFlight = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  Map<String, dynamic> _counters = const {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(_refreshEvery, (_) {
      if (mounted) unawaited(_load(silent: true));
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
        _loading = true;
        _error = null;
      });
    }
    final requestedStatus = _status;
    final requestedOffset = _offset;
    try {
      final api = ref.read(adminApiProvider);
      final results = await Future.wait([
        api.monitoringTaxiRides(
          status: requestedStatus,
          limit: _pageSize,
          offset: requestedOffset,
        ),
        api.monitoringTaxiCounters().catchError((_) => _counters),
      ]);
      if (!mounted) return;
      if (requestedStatus != _status || requestedOffset != _offset) return;
      final data = results[0];
      final items = ((data['items'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(growable: false);
      setState(() {
        _items = items;
        _total = (data['total'] as num?)?.toInt() ?? items.length;
        _counters = results[1];
        _error = null;
      });
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _error = context.lt(
          ar: 'تعذّر تحميل الرحلات.',
          en: 'Unable to load rides.',
        );
      });
    } finally {
      _inFlight = false;
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  void _selectStatus(String? status) {
    if (status == _status) return;
    setState(() {
      _status = status;
      _offset = 0;
      _items = const [];
    });
    _load();
  }

  Future<void> _openRide(int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdminTaxiRideControlScreen(rideId: id),
      ),
    );
    if (mounted) unawaited(_load(silent: true));
  }

  int _count(String key) => (_counters[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final filters = <(String?, String)>[
      ('active', context.lt(ar: 'النشطة', en: 'Active')),
      ('waiting', context.lt(ar: 'بانتظار كابتن', en: 'Waiting')),
      ('in_trip', context.lt(ar: 'مع كابتن', en: 'With captain')),
      ('completed', context.lt(ar: 'مكتملة', en: 'Completed')),
      ('cancelled', context.lt(ar: 'ملغاة', en: 'Cancelled')),
      (null, context.lt(ar: 'الكل', en: 'All')),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.lt(ar: 'لوحة رحلات التكسي', en: 'Taxi rides control'),
        ),
        actions: [
          IconButton(
            tooltip: context.lt(ar: 'تحديث', en: 'Refresh'),
            onPressed: _inFlight ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(silent: true),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: _KpiStrip(
                  tiles: [
                    _Kpi(
                      icon: Icons.local_taxi_rounded,
                      label: context.lt(ar: 'نشطة الآن', en: 'Active now'),
                      value: '${_count('active') + _count('searching')}',
                      color: const Color(0xFF3B82F6),
                      onTap: () => _selectStatus('active'),
                    ),
                    _Kpi(
                      icon: Icons.radar_rounded,
                      label: context.lt(ar: 'بانتظار كابتن', en: 'Waiting'),
                      value: '${_count('searching')}',
                      color: const Color(0xFFF59E0B),
                      onTap: () => _selectStatus('waiting'),
                    ),
                    _Kpi(
                      icon: Icons.check_circle_rounded,
                      label: context.lt(ar: 'مكتملة اليوم', en: 'Done today'),
                      value: '${_count('completedToday')}',
                      color: const Color(0xFF10B981),
                      onTap: () => _selectStatus('completed'),
                    ),
                    _Kpi(
                      icon: Icons.payments_rounded,
                      label: context.lt(ar: 'إيراد اليوم', en: 'Revenue today'),
                      value: formatIqd(_count('revenueTodayIqd')),
                      color: const Color(0xFF8B5CF6),
                    ),
                    _Kpi(
                      icon: Icons.cancel_rounded,
                      label: context.lt(
                        ar: 'ملغاة اليوم',
                        en: 'Cancelled today',
                      ),
                      value: '${_count('cancelledToday')}',
                      color: const Color(0xFFEF4444),
                      onTap: () => _selectStatus('cancelled'),
                    ),
                    _Kpi(
                      icon: Icons.sos_rounded,
                      label: context.lt(ar: 'بلاغات طوارئ', en: 'Emergencies'),
                      value: '${_count('openEmergencies')}',
                      color: const Color(0xFFDC2626),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 54,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  children: [
                    for (final filter in filters)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          label: Text(filter.$2),
                          selected: _status == filter.$1,
                          onSelected: (_) => _selectStatus(filter.$1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (_loading && _items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyRides(status: _status),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                sliver: SliverList.separated(
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final ride = _items[index];
                    final id = _toInt(ride['id']);
                    return _RideTile(
                      ride: ride,
                      onTap: id <= 0 ? null : () => _openRide(id),
                    );
                  },
                ),
              ),
            if (_total > _pageSize)
              SliverToBoxAdapter(
                child: _Pager(
                  offset: _offset,
                  pageSize: _pageSize,
                  total: _total,
                  loading: _loading,
                  onPrev: _offset > 0
                      ? () {
                          setState(
                            () => _offset = (_offset - _pageSize).clamp(
                              0,
                              _offset,
                            ),
                          );
                          _load();
                        }
                      : null,
                  onNext: (_offset + _pageSize) < _total
                      ? () {
                          setState(() => _offset += _pageSize);
                          _load();
                        }
                      : null,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}

class _Kpi {
  const _Kpi({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;
}

class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.tiles});

  final List<_Kpi> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 6
            : constraints.maxWidth >= 560
            ? 3
            : 2;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles)
              SizedBox(
                width: width,
                child: _KpiTile(kpi: tile),
              ),
          ],
        );
      },
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({required this.kpi});

  final _Kpi kpi;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: kpi.color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: kpi.onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: kpi.color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(kpi.icon, color: kpi.color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        kpi.value,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      kpi.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
      ),
    );
  }
}

class _RideTile extends StatelessWidget {
  const _RideTile({required this.ride, required this.onTap});

  final Map<String, dynamic> ride;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = '${ride['status'] ?? ''}';
    final color = taxiRideStatusColor(status);
    final customer = '${ride['customer_name'] ?? '—'}';
    final captain = '${ride['captain_name'] ?? ''}'.trim();
    final category = '${ride['ride_category'] ?? 'regular'}';
    final hasEmergency = ride['has_open_emergency'] == true;
    final agreed = _toInt(ride['agreed_fare_iqd']);
    final fare = isTaxiRideWithCaptain(status) && agreed > 0
        ? agreed
        : (agreed > 0 && status == 'completed'
              ? agreed
              : _toInt(ride['proposed_fare_iqd']));
    final discount = _toInt(ride['admin_discount_iqd']);

    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: hasEmergency
                  ? theme.colorScheme.error
                  : theme.colorScheme.outlineVariant,
              width: hasEmergency ? 1.6 : 1,
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          taxiRideStatusIcon(status),
                          size: 15,
                          color: color,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          taxiRideStatusLabel(context, status),
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (category != 'regular') ...[
                    const SizedBox(width: 6),
                    Text(
                      taxiRideCategoryLabel(context, category),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (hasEmergency) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.sos_rounded,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                  ],
                  const Spacer(),
                  Text(
                    '#${ride['id']}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Line(icon: Icons.person_rounded, text: customer),
                        _Line(
                          icon: Icons.local_taxi_rounded,
                          text: captain.isEmpty
                              ? context.lt(
                                  ar: 'لم يُسند كابتن بعد',
                                  en: 'No captain yet',
                                )
                              : captain,
                          muted: captain.isEmpty,
                        ),
                        _Line(
                          icon: Icons.place_rounded,
                          text: context.lt(
                            ar: 'من ${ride['pickup_label'] ?? '—'} إلى ${ride['dropoff_label'] ?? '—'}',
                            en: '${ride['pickup_label'] ?? '—'} to ${ride['dropoff_label'] ?? '—'}',
                          ),
                          muted: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        formatIqd(fare),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (discount > 0)
                        Text(
                          context.lt(
                            ar: 'خصم ${formatIqd(discount, withCode: false)}',
                            en: 'Discount ${formatIqd(discount, withCode: false)}',
                          ),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: const Color(0xFF10B981),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        taxiElapsedLabel(context, ride['created_at']),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text, this.muted = false});

  final IconData icon;
  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = muted
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: muted ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyRides extends StatelessWidget {
  const _EmptyRides({required this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active =
        status == 'active' || status == 'waiting' || status == 'in_trip';
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.local_taxi_outlined,
            size: 56,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            active
                ? context.lt(
                    ar: 'لا توجد رحلات نشطة الآن',
                    en: 'No active rides right now',
                  )
                : context.lt(ar: 'لا توجد رحلات', en: 'No rides'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            context.lt(
              ar: 'تتحدث القائمة تلقائيًا كل 15 ثانية.',
              en: 'The list refreshes every 15 seconds.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager({
    required this.offset,
    required this.pageSize,
    required this.total,
    required this.loading,
    this.onPrev,
    this.onNext,
  });

  final int offset;
  final int pageSize;
  final int total;
  final bool loading;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final start = total == 0 ? 0 : offset + 1;
    final end = (offset + pageSize) < total ? offset + pageSize : total;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: loading ? null : onPrev,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text('$start–$end / $total'),
          IconButton(
            onPressed: loading ? null : onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? 0;
}
