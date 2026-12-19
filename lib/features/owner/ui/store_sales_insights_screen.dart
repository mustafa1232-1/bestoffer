import 'dart:async';

import 'package:core_design_system/core_design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/locale_text.dart';
import '../../../core/utils/currency.dart';
import '../../orders/ui/widgets/order_item_widgets.dart';
import '../state/owner_controller.dart';

double _num(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('${value ?? ''}') ?? 0;
int _int(Object? value) => _num(value).round();
Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};
List<Map<String, dynamic>> _list(Object? value) => value is List
    ? value.whereType<Map>().map(_map).toList(growable: false)
    : const [];

/// What is happening in the store: best and least sellers, sales against the
/// previous period, customers, and the busiest hours and days.
class StoreSalesInsightsScreen extends ConsumerStatefulWidget {
  const StoreSalesInsightsScreen({super.key});

  @override
  ConsumerState<StoreSalesInsightsScreen> createState() =>
      _StoreSalesInsightsScreenState();
}

class _StoreSalesInsightsScreenState
    extends ConsumerState<StoreSalesInsightsScreen> {
  String _period = 'month';
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref
          .read(ownerApiProvider)
          .salesInsights(period: _period);
      if (!mounted || request != _request) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      final denied = error is DioException && error.response?.statusCode == 403;
      setState(() {
        _data = null;
        _loading = false;
        _error = denied
            ? context.lt(
                ar: 'ليست لديك صلاحية عرض تقارير المتجر.',
                en: 'You do not have permission to view store reports.',
              )
            : context.lt(
                ar: 'تعذر تحميل إحصائيات المتجر.',
                en: 'Could not load the store statistics.',
              );
      });
    }
  }

  void _select(String period) {
    if (period == _period) return;
    _period = period;
    _data = null;
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.lt(ar: 'إحصائيات المبيعات', en: 'Sales statistics'),
        ),
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (key, label) in [
                    ('day', context.lt(ar: 'اليوم', en: 'Today')),
                    ('week', context.lt(ar: 'الأسبوع', en: 'Week')),
                    ('month', context.lt(ar: 'الشهر', en: 'Month')),
                    ('all', context.lt(ar: 'الكل', en: 'All')),
                  ])
                    ChoiceChip(
                      key: ValueKey('store-insights-period-$key'),
                      label: Text(label),
                      selected: _period == key,
                      onSelected: (_) => _select(key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (data != null)
                ..._sections(context, data)
              else if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 80),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 60),
                  child: Column(
                    children: [
                      Text(_error ?? '', textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _load,
                        child: Text(
                          context.lt(ar: 'إعادة المحاولة', en: 'Retry'),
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

  List<Widget> _sections(BuildContext context, Map<String, dynamic> data) {
    final summary = _map(data['summary']);
    final previous = data['previous'] is Map ? _map(data['previous']) : null;
    final best = _list(data['bestSellers']);
    final least = _list(data['leastSellers']);
    final catalog = _map(data['catalog']);
    final customers = _map(data['customers']);
    final unavailableBest = best
        .where(
          (product) =>
              product['inCatalog'] == true && product['isAvailable'] != true,
        )
        .toList(growable: false);
    final unsold = _int(catalog['unsold']);
    final unavailable = _int(catalog['unavailable']);
    final totalCustomers = _int(customers['total']);
    final returning = _int(customers['returning']);

    return [
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth > 700 ? 3 : 2;
          final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
          Widget tile(
            String label,
            String value, {
            String? field,
            IconData? icon,
          }) => SizedBox(
            width: width,
            child: _Tile(
              label: label,
              value: value,
              icon: icon,
              change: field == null || previous == null
                  ? null
                  : _change(_num(summary[field]), _num(previous[field])),
            ),
          );
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              tile(
                context.lt(ar: 'المبيعات', en: 'Sales'),
                formatIqd(_num(summary['sales'])),
                field: 'sales',
                icon: Icons.payments_outlined,
              ),
              tile(
                context.lt(ar: 'الطلبات المكتملة', en: 'Completed orders'),
                '${_int(summary['completed'])}',
                field: 'completed',
                icon: Icons.task_alt_rounded,
              ),
              tile(
                context.lt(ar: 'متوسط الطلب', en: 'Average order'),
                formatIqd(_num(summary['averageOrder'])),
                field: 'averageOrder',
                icon: Icons.insights_outlined,
              ),
              tile(
                context.lt(ar: 'القطع المباعة', en: 'Items sold'),
                '${_int(summary['itemsSold'])}',
                icon: Icons.shopping_bag_outlined,
              ),
              tile(
                context.lt(ar: 'الطلبات الملغاة', en: 'Cancelled orders'),
                '${_int(summary['cancelled'])}',
                icon: Icons.cancel_outlined,
              ),
              tile(
                context.lt(ar: 'الزبائن', en: 'Customers'),
                '$totalCustomers',
                icon: Icons.people_outline_rounded,
              ),
            ],
          );
        },
      ),
      if (previous != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            context.lt(
              ar: 'النسب مقارنة بنفس الوقت من الفترة السابقة.',
              en: 'Changes compare with the same point of the previous period.',
            ),
            style: TextStyle(
              color: context.maslakiTokens.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
      if (unavailableBest.isNotEmpty) ...[
        const SizedBox(height: 12),
        _Alert(
          context.lt(
            ar: 'منتجات عليها طلب لكنها غير متوفرة الآن: ${unavailableBest.map((p) => p['name']).join('، ')}',
            en: 'In demand but unavailable now: ${unavailableBest.map((p) => p['name']).join(', ')}',
          ),
        ),
      ],
      const SizedBox(height: 14),
      _Section(
        title: context.lt(ar: 'الأكثر مبيعاً', en: 'Best sellers'),
        subtitle: context.lt(
          ar: 'حسب عدد القطع المباعة بالطلبات المكتملة',
          en: 'By items sold in completed orders',
        ),
        child: best.isEmpty
            ? _Empty(
                context.lt(
                  ar: 'لا توجد مبيعات مكتملة لهذه الفترة.',
                  en: 'No completed sales in this period.',
                ),
              )
            : Column(
                children: [
                  for (var i = 0; i < best.length; i += 1)
                    _ProductRow(
                      key: ValueKey('store-best-$i'),
                      rank: i + 1,
                      product: best[i],
                    ),
                ],
              ),
      ),
      const SizedBox(height: 14),
      _Section(
        title: context.lt(ar: 'الأقل مبيعاً', en: 'Least sellers'),
        subtitle: context.lt(
          ar: 'من المنتجات المتوفرة حالياً، وتشمل ما لم يُبع أبداً',
          en: 'Among available products, including those never sold',
        ),
        child: least.isEmpty
            ? _Empty(
                context.lt(
                  ar: 'لا توجد منتجات متوفرة حالياً.',
                  en: 'No products are available now.',
                ),
              )
            : Column(
                children: [
                  for (var i = 0; i < least.length; i += 1)
                    _ProductRow(
                      key: ValueKey('store-least-$i'),
                      rank: i + 1,
                      product: least[i],
                    ),
                ],
              ),
      ),
      const SizedBox(height: 14),
      _Section(
        title: context.lt(ar: 'حالة المنتجات', en: 'Catalogue'),
        child: Column(
          children: [
            _Line(
              context.lt(ar: 'كل المنتجات', en: 'All products'),
              '${_int(catalog['products'])}',
            ),
            _Line(
              context.lt(
                ar: 'متوفرة ولم تُبع بهذه الفترة',
                en: 'Available but unsold in this period',
              ),
              '$unsold',
            ),
            _Line(
              context.lt(ar: 'غير متوفرة', en: 'Unavailable'),
              '$unavailable',
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _Section(
        title: context.lt(ar: 'الزبائن', en: 'Customers'),
        child: Column(
          children: [
            _Line(
              context.lt(ar: 'اشتروا بهذه الفترة', en: 'Bought in this period'),
              '$totalCustomers',
            ),
            _Line(
              context.lt(
                ar: 'زبائن طلبوا أكثر من مرة',
                en: 'Ordered more than once',
              ),
              '$returning',
            ),
            _Line(
              context.lt(
                ar: 'أول طلب لهم من المتجر',
                en: 'First order from the store',
              ),
              '${totalCustomers - returning}',
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _BusyTimes(
        hours: _list(data['hours']),
        weekdays: _list(data['weekdays']),
      ),
      const SizedBox(height: 24),
    ];
  }

  /// Percentage change, or null when there is nothing to compare with.
  static int? _change(double now, double before) =>
      before <= 0 ? null : (((now - before) / before) * 100).round();
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    this.icon,
    this.change,
  });

  final String label;
  final String value;
  final IconData? icon;
  final int? change;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final change = this.change;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.cardPrimary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: tokens.primaryAccent, size: 20),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(color: tokens.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 17,
            ),
          ),
          if (change != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  change >= 0
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 16,
                  color: change >= 0 ? tokens.success : tokens.danger,
                ),
                const SizedBox(width: 4),
                Text(
                  '${change.abs()}%',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({super.key, required this.rank, required this.product});

  final int rank;
  final Map<String, dynamic> product;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final quantity = _int(product['quantity']);
    final status = product['inCatalog'] != true
        ? context.lt(ar: 'محذوف من المتجر', en: 'Removed from the store')
        : product['isAvailable'] != true
        ? context.lt(ar: 'غير متوفر الآن', en: 'Unavailable now')
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.textSecondary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 6),
          OrderItemThumbnail(imageUrl: product['imageUrl'] as String?),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${product['name'] ?? '-'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  quantity == 0
                      ? context.lt(
                          ar: 'لم يُبع بهذه الفترة',
                          en: 'Not sold in this period',
                        )
                      : context.lt(
                          ar: 'ضمن ${_int(product['ordersCount'])} طلب • ${formatIqd(_num(product['revenue']))}',
                          en: 'In ${_int(product['ordersCount'])} orders • ${formatIqd(_num(product['revenue']))}',
                        ),
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                if (status != null)
                  Text(
                    status,
                    style: TextStyle(
                      color: tokens.danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$quantity',
            style: TextStyle(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 18,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            context.lt(ar: 'قطعة', en: 'sold'),
            style: TextStyle(color: tokens.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _BusyTimes extends StatelessWidget {
  const _BusyTimes({required this.hours, required this.weekdays});

  final List<Map<String, dynamic>> hours;
  final List<Map<String, dynamic>> weekdays;

  static String _hourLabel(BuildContext context, int hour) {
    final h12 = hour % 12 == 0 ? 12 : hour % 12;
    return hour < 12
        ? context.lt(ar: '$h12 صباحاً', en: '$h12 AM')
        : context.lt(ar: '$h12 مساءً', en: '$h12 PM');
  }

  static String _dayLabel(BuildContext context, int day) => switch (day) {
    0 => context.lt(ar: 'الأحد', en: 'Sunday'),
    1 => context.lt(ar: 'الاثنين', en: 'Monday'),
    2 => context.lt(ar: 'الثلاثاء', en: 'Tuesday'),
    3 => context.lt(ar: 'الأربعاء', en: 'Wednesday'),
    4 => context.lt(ar: 'الخميس', en: 'Thursday'),
    5 => context.lt(ar: 'الجمعة', en: 'Friday'),
    _ => context.lt(ar: 'السبت', en: 'Saturday'),
  };

  List<Widget> _bars(
    BuildContext context,
    List<Map<String, dynamic>> rows,
    String Function(Map<String, dynamic> row) label, {
    required int take,
  }) {
    final tokens = context.maslakiTokens;
    final sorted = [...rows]
      ..sort((a, b) => _int(b['orders']).compareTo(_int(a['orders'])));
    final top = sorted.isEmpty ? 1 : _int(sorted.first['orders']);
    return [
      for (final row in sorted.take(take))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                child: Text(
                  label(row),
                  style: TextStyle(color: tokens.textPrimary),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    value: top <= 0 ? 0 : _int(row['orders']) / top,
                    color: tokens.primaryAccent,
                    backgroundColor: tokens.surfaceSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_int(row['orders'])}',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Text(
        text,
        style: TextStyle(
          color: tokens.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return _Section(
      title: context.lt(ar: 'أوقات الذروة', en: 'Busiest times'),
      subtitle: context.lt(
        ar: 'حسب عدد الطلبات غير الملغاة',
        en: 'By orders that were not cancelled',
      ),
      child: hours.isEmpty
          ? _Empty(
              context.lt(
                ar: 'لا توجد طلبات لهذه الفترة.',
                en: 'No orders in this period.',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading(context.lt(ar: 'الساعات', en: 'Hours')),
                ..._bars(
                  context,
                  hours,
                  (row) => _hourLabel(context, _int(row['hour'])),
                  take: 5,
                ),
                if (weekdays.length > 1) ...[
                  heading(context.lt(ar: 'الأيام', en: 'Days')),
                  ..._bars(
                    context,
                    weekdays,
                    (row) => _dayLabel(context, _int(row['weekday'])),
                    take: 7,
                  ),
                ],
              ],
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardPrimary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 17,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final color = context.maslakiTokens.textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: color)),
          ),
          Text(
            value,
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceSecondary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.warning),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: tokens.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: context.maslakiTokens.textSecondary),
    ),
  );
}
