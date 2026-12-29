import 'dart:async';

import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/locale_text.dart';
import '../../../core/utils/currency.dart';
import '../state/delivery_controller.dart';
import 'delivery_order_detail_screen.dart';

/// The three figures a courier asks for after a shift.
enum DeliveryMoneyKind { priceDifference, serviceFee, total }

double _num(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('${value ?? ''}') ?? 0;

extension on DeliveryMoneyKind {
  String label(BuildContext context) => switch (this) {
    DeliveryMoneyKind.priceDifference => context.lt(
      ar: 'فروقات أسعار المواد',
      en: 'Item price differences',
    ),
    DeliveryMoneyKind.serviceFee => context.lt(
      ar: 'رسوم الخدمة',
      en: 'Service fees',
    ),
    DeliveryMoneyKind.total => context.lt(
      ar: 'المستحق الكلي للتطبيق',
      en: 'Total due to the app',
    ),
  };

  String hint(BuildContext context) => switch (this) {
    DeliveryMoneyKind.priceDifference => context.lt(
      ar: 'سعر المواد بالتطبيق ناقص المدفوع للمتجر',
      en: 'App item price minus what the store was paid',
    ),
    DeliveryMoneyKind.serviceFee => context.lt(
      ar: 'رسوم التطبيق على كل طلب',
      en: 'The app fee on each order',
    ),
    DeliveryMoneyKind.total => context.lt(
      ar: 'الفروقات مع رسوم الخدمة',
      en: 'Differences plus service fees',
    ),
  };

  IconData get icon => switch (this) {
    DeliveryMoneyKind.priceDifference => Icons.compare_arrows_rounded,
    DeliveryMoneyKind.serviceFee => Icons.receipt_long_rounded,
    DeliveryMoneyKind.total => Icons.functions_rounded,
  };

  String get field => switch (this) {
    DeliveryMoneyKind.priceDifference => 'priceDifferenceTotal',
    DeliveryMoneyKind.serviceFee => 'serviceFeeTotal',
    DeliveryMoneyKind.total => 'total',
  };
}

List<(String, String)> _periods(BuildContext context) => [
  ('day', context.lt(ar: 'اليوم', en: 'Today')),
  ('week', context.lt(ar: 'الأسبوع', en: 'Week')),
  ('month', context.lt(ar: 'الشهر', en: 'Month')),
  ('all', context.lt(ar: 'الكل', en: 'All')),
];

class DeliveryMoneyPanel extends ConsumerStatefulWidget {
  const DeliveryMoneyPanel({super.key});

  @override
  ConsumerState<DeliveryMoneyPanel> createState() => DeliveryMoneyPanelState();
}

class DeliveryMoneyPanelState extends ConsumerState<DeliveryMoneyPanel> {
  String _period = 'day';
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await ref
          .read(deliveryApiProvider)
          .earningsBreakdown(period: _period);
      if (!mounted || request != _request) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _data = null;
        _loading = false;
        _failed = true;
      });
    }
  }

  void _select(String period) {
    if (period == _period) return;
    // The old period's figures must not sit under the new period's name.
    _period = period;
    _data = null;
    unawaited(refresh());
  }

  void _open(DeliveryMoneyKind kind) {
    final data = _data;
    if (data == null) return;
    final periodLabel = _periods(context)
        .firstWhere((period) => period.$1 == _period)
        .$2;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeliveryMoneyDetailScreen(
          kind: kind,
          data: data,
          periodLabel: periodLabel,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final data = _data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.lt(ar: 'حساب الطلبات', en: 'Order money'),
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (key, label) in _periods(context))
              ChoiceChip(
                key: ValueKey('delivery-money-period-$key'),
                label: Text(label),
                selected: _period == key,
                onSelected: (_) => _select(key),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 2,
          child: _loading ? const LinearProgressIndicator() : null,
        ),
        const SizedBox(height: 8),
        if (_failed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                Text(
                  context.lt(
                    ar: 'تعذر تحميل حساب الطلبات.',
                    en: 'Could not load the order money.',
                  ),
                  style: TextStyle(color: tokens.textPrimary),
                ),
                TextButton(
                  onPressed: refresh,
                  child: Text(context.lt(ar: 'إعادة المحاولة', en: 'Retry')),
                ),
              ],
            ),
          )
        else ...[
          _MoneyCard(
            key: const ValueKey('delivery-money-total'),
            kind: DeliveryMoneyKind.total,
            value: data == null
                ? null
                : _num(data[DeliveryMoneyKind.total.field]),
            onTap: data == null ? null : () => _open(DeliveryMoneyKind.total),
          ),
          const SizedBox(height: 10),
          if (data != null)
            Text(
              context.lt(
                ar:
                    'الطلبات المكتملة: ${_num(data['ordersCount']).toInt()} • '
                    'أجور توصيلك: ${formatIqd(_num(data['deliveryFeeTotal']))}',
                en:
                    'Completed orders: ${_num(data['ordersCount']).toInt()} • '
                    'Your delivery pay: ${formatIqd(_num(data['deliveryFeeTotal']))}',
              ),
              style: TextStyle(color: tokens.textSecondary),
            ),
        ],
      ],
    );
  }
}

class _MoneyCard extends StatelessWidget {
  const _MoneyCard({
    super.key,
    required this.kind,
    required this.value,
    required this.onTap,
  });

  final DeliveryMoneyKind kind;
  final double? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final isTotal = kind == DeliveryMoneyKind.total;
    return Material(
      color: isTotal ? tokens.surfaceSecondary : tokens.cardPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isTotal ? tokens.primaryAccent : tokens.borderSubtle,
          width: isTotal ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(kind.icon, color: tokens.primaryAccent, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.label(context),
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      kind.hint(context),
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      value == null ? '—' : formatIqd(value!),
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                context.lt(ar: 'التفاصيل', en: 'Details'),
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: tokens.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// How one figure was reached: the sum, then each order behind it.
class DeliveryMoneyDetailScreen extends StatelessWidget {
  const DeliveryMoneyDetailScreen({
    super.key,
    required this.kind,
    required this.data,
    required this.periodLabel,
  });

  final DeliveryMoneyKind kind;
  final Map<String, dynamic> data;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final allRows = ((data['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
    // Orders without a difference would only hide the ones that have one.
    final rows = kind == DeliveryMoneyKind.priceDifference
        ? allRows
              .where(
                (row) =>
                    _num(row['priceDifference']) != 0 ||
                    row['paidToStore'] == null,
              )
              .toList(growable: false)
        : allRows;
    return Scaffold(
      appBar: AppBar(title: Text('${kind.label(context)} • $periodLabel')),
      body: SafeArea(
        top: false,
        child: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: rows.length + 1,
          itemBuilder: (context, index) {
            if (index > 0) return _OrderCard(kind: kind, row: rows[index - 1]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _summary(context),
                const SizedBox(height: 14),
                Text(
                  context.lt(ar: 'تفاصيل كل طلب', en: 'Order by order'),
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Text(
                      kind == DeliveryMoneyKind.priceDifference
                          ? context.lt(
                              ar: 'لا توجد فروقات بالأسعار لهذه الفترة.',
                              en: 'No price differences in this period.',
                            )
                          : context.lt(
                              ar: 'لا توجد طلبات مكتملة لهذه الفترة.',
                              en: 'No completed orders in this period.',
                            ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                  ),
                if (allRows.length < _num(data['ordersCount']))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      context.lt(
                        ar: 'القائمة من آخر ${allRows.length} طلب، والمجموع يشمل الكل.',
                        en: 'Listed from the latest ${allRows.length} orders; the totals cover all of them.',
                      ),
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _summary(BuildContext context) {
    final difference = _num(data['priceDifferenceTotal']);
    final net = _num(data['netDueToApp']);
    final coupon = _num(data['couponTotal']);
    final collection = _num(data['collectionDifferenceTotal']);
    final unrecorded = _num(data['unrecordedCount']).toInt();
    return _Box(
      children: switch (kind) {
        DeliveryMoneyKind.priceDifference => [
          _Line(
            context.lt(
              ar: 'فروقات للتطبيق (دفعت أقل)',
              en: 'For the app (you paid less)',
            ),
            _num(data['priceDifferenceForApp']),
          ),
          _Line(
            context.lt(
              ar: 'فروقات لك (دفعت أكثر)',
              en: 'For you (you paid more)',
            ),
            _num(data['priceDifferenceForCourier']),
          ),
          const Divider(),
          _Line(kind.label(context), difference, strong: true),
          if (unrecorded > 0)
            _Note(
              context.lt(
                ar: '$unrecorded طلب بدون مبلغ مسجل للمتجر، لذلك لا يظهر له فرق.',
                en: '$unrecorded orders have no recorded store payment, so they show no difference.',
              ),
            ),
        ],
        DeliveryMoneyKind.serviceFee => [
          _Line(
            context.lt(ar: 'عدد الطلبات', en: 'Orders'),
            _num(data['ordersCount']),
            money: false,
          ),
          const Divider(),
          _Line(
            kind.label(context),
            _num(data['serviceFeeTotal']),
            strong: true,
          ),
        ],
        DeliveryMoneyKind.total => [
          _Line(DeliveryMoneyKind.priceDifference.label(context), difference),
          _Line(
            DeliveryMoneyKind.serviceFee.label(context),
            _num(data['serviceFeeTotal']),
          ),
          const Divider(),
          _Line(kind.label(context), _num(data['total']), strong: true),
          if (coupon != 0)
            _Line(
              context.lt(ar: 'خصم الكوبونات', en: 'Coupon discounts'),
              -coupon,
            ),
          if (collection != 0)
            _Line(
              context.lt(
                ar: 'فرق المبلغ المستلم من الزبون',
                en: 'Customer cash difference',
              ),
              collection,
            ),
          const Divider(),
          _Line(
            net >= 0
                ? context.lt(ar: 'الصافي عليك للتطبيق', en: 'You owe the app')
                : context.lt(
                    ar: 'الصافي لك عند التطبيق',
                    en: 'The app owes you',
                  ),
            net.abs(),
            strong: true,
          ),
          _Note(
            context.lt(
              ar: 'محسوب من طلبات هذه الفترة، قبل أي مبلغ سددته سابقاً.',
              en: 'From the orders of this period, before anything you already paid.',
            ),
          ),
        ],
      },
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.kind, required this.row});

  final DeliveryMoneyKind kind;
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final orderId = _num(row['orderId']).toInt();
    final when = DateTime.tryParse('${row['completedAt'] ?? ''}')?.toLocal();
    final paid = row['paidToStore'];
    final difference = _num(row['priceDifference']);
    String two(int value) => value.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Box(
        key: ValueKey('delivery-money-order-$orderId'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DeliveryOrderDetailScreen(orderId: orderId),
          ),
        ),
        children: [
          Text(
            '#$orderId • ${row['merchantName'] ?? '-'}',
            style: TextStyle(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          Text(
            [
              '${row['customerName'] ?? '-'}',
              if (when != null)
                '${when.year}/${two(when.month)}/${two(when.day)} ${two(when.hour)}:${two(when.minute)}',
            ].join(' • '),
            style: TextStyle(color: tokens.textSecondary, fontSize: 12),
          ),
          const Divider(),
          if (kind != DeliveryMoneyKind.serviceFee) ...[
            _Line(
              context.lt(ar: 'سعر المواد بالتطبيق', en: 'App item price'),
              _num(row['productValue']),
            ),
            if (paid == null)
              _Note(
                context.lt(
                  ar: 'لم يسجل المبلغ المدفوع للمتجر.',
                  en: 'The store payment was not recorded.',
                ),
              )
            else
              _Line(
                context.lt(ar: 'المدفوع للمتجر', en: 'Paid to the store'),
                _num(paid),
              ),
            _Line(
              difference < 0
                  ? context.lt(
                      ar: 'فرق السعر (لك)',
                      en: 'Price difference (yours)',
                    )
                  : context.lt(ar: 'فرق السعر', en: 'Price difference'),
              difference,
              strong: kind == DeliveryMoneyKind.priceDifference,
            ),
          ],
          if (kind == DeliveryMoneyKind.serviceFee)
            _Line(
              context.lt(ar: 'مبلغ الفاتورة', en: 'Invoice total'),
              _num(row['invoiceTotal']),
            ),
          if (kind != DeliveryMoneyKind.priceDifference)
            _Line(
              DeliveryMoneyKind.serviceFee.label(context),
              _num(row['serviceFee']),
              strong: kind == DeliveryMoneyKind.serviceFee,
            ),
          if (kind == DeliveryMoneyKind.total) ...[
            const Divider(),
            _Line(kind.label(context), _num(row['total']), strong: true),
            if (_num(row['coupon']) != 0)
              _Line(
                context.lt(ar: 'خصم الكوبون', en: 'Coupon discount'),
                -_num(row['coupon']),
              ),
            if (_num(row['collectionDifference']) != 0)
              _Line(
                context.lt(
                  ar: 'فرق المبلغ المستلم من الزبون',
                  en: 'Customer cash difference',
                ),
                _num(row['collectionDifference']),
              ),
          ],
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({super.key, required this.children, this.onTap});

  final List<Widget> children;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Material(
      color: tokens.cardPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false, this.money = true});

  final String label;
  final double value;
  final bool strong;
  final bool money;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: context.maslakiTokens.textPrimary,
      fontWeight: strong ? FontWeight.w900 : FontWeight.w500,
      fontSize: strong ? 16 : 14,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Text(money ? formatIqd(value) : '${value.toInt()}', style: style),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(
        color: context.maslakiTokens.textSecondary,
        fontSize: 12,
      ),
    ),
  );
}
