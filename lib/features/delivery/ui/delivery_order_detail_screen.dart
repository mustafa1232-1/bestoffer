import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:core_design_system/core_design_system.dart'
    show showMaslakiBottomSheet;

import '../../../core/i18n/locale_text.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/utils/currency.dart';
import '../../../core/utils/order_status.dart';
import '../../../core/widgets/full_image_viewer.dart';
import '../../orders/models/order_model.dart';
import '../../payments/payment_labels.dart';
import '../../orders/ui/order_chat_screen.dart';
import '../../tracking/ui/delivery_live_tracking_screen.dart';
import '../../../core/navigation/waze_navigation.dart';
import '../state/delivery_controller.dart';
import 'delivery_reconciliation_sheets.dart';
import '../../orders/ui/widgets/order_item_widgets.dart';
import '../../orders/ui/widgets/order_revision_widgets.dart';

import 'package:core_design_system/core_design_system.dart'
    show AppVisualThemeContextX;

class DeliveryOrderDetailScreen extends ConsumerStatefulWidget {
  const DeliveryOrderDetailScreen({
    super.key,
    required this.orderId,
    this.autoRefreshInterval = const Duration(seconds: 4),
  });

  final int orderId;
  final Duration autoRefreshInterval;

  @override
  ConsumerState<DeliveryOrderDetailScreen> createState() =>
      _DeliveryOrderDetailScreenState();
}

class _DeliveryOrderDetailScreenState
    extends ConsumerState<DeliveryOrderDetailScreen> {
  Map<String, dynamic>? _detail;
  Timer? _autoRefreshTimer;
  bool _loading = true;
  bool _loadInFlight = false;
  bool _actionInFlight = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _startAutoRefresh();
  }

  void _startAutoRefresh() {
    if (widget.autoRefreshInterval == Duration.zero ||
        widget.autoRefreshInterval.isNegative) {
      return;
    }
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(widget.autoRefreshInterval, (_) {
      if (!mounted || _actionInFlight) return;
      unawaited(_load(silent: true));
    });
  }

  Future<void> _load({bool silent = false}) async {
    if (_loadInFlight) return;
    _loadInFlight = true;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final detail = await ref
          .read(deliveryApiProvider)
          .orderDetailV2(widget.orderId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _loading = false;
        _error = mapDioError(
          error,
          fallback: context.lt(
            ar: 'ØªØ¹Ø°Ø± ØªØ­Ù…ÙŠÙ„ ØªÙØ§ØµÙŠÙ„ Ø§Ù„Ø·Ù„Ø¨.',
            en: 'Failed to load order details.',
          ),
          appendRequestId: true,
        );
      });
    } catch (_) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _loading = false;
        _error = context.lt(
          ar: 'تعذر تحميل تفاصيل الطلب.',
          en: 'Failed to load order details.',
        );
      });
    } finally {
      _loadInFlight = false;
    }
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  Map<String, dynamic> get _orderMap {
    final raw = _detail?['order'];
    final out = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final items = _detail?['items'];
    if (!out.containsKey('items') && items is List) {
      out['items'] = items;
    }
    return out;
  }

  Map<String, dynamic> get _merchant =>
      Map<String, dynamic>.from(_detail?['merchant'] as Map? ?? const {});

  Map<String, dynamic> get _customer =>
      Map<String, dynamic>.from(_detail?['customer'] as Map? ?? const {});

  Map<String, dynamic> get _invoice =>
      Map<String, dynamic>.from(_detail?['invoice'] as Map? ?? const {});

  List<Map<String, dynamic>> get _timeline {
    final raw = _detail?['timeline'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: false);
  }

  List<String> get _allowedActions {
    final raw = _detail?['allowedActions'];
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').toList(growable: false);
  }

  OrderModel? get _order {
    final orderMap = _orderMap;
    if (orderMap.isEmpty) return null;
    try {
      return OrderModel.fromJson(orderMap);
    } catch (_) {
      return null;
    }
  }

  Future<void> _openTracking() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeliveryLiveTrackingScreen(orderId: widget.orderId),
      ),
    );
  }

  Future<void> _openChat() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderChatScreen(
          orderId: widget.orderId,
          peerPhone: _order?.customerPhone,
        ),
      ),
    );
  }

  Future<void> _callPhone(String? phone) async {
    final value = (phone ?? '').trim();
    if (value.isEmpty) return;
    await launchUrl(
      Uri.parse('tel:$value'),
      mode: LaunchMode.externalApplication,
    );
  }

  double? _double(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final parsed = double.tryParse('$value');
    return parsed?.isFinite == true ? parsed : null;
  }

  Future<void> _openMap({
    required String label,
    String? query,
    double? latitude,
    double? longitude,
  }) async {
    await openWazeNavigation(
      latitude: latitude,
      longitude: longitude,
      query: query ?? label,
    );
  }

  Future<void> _runAction(String action) async {
    if (_actionInFlight) return;
    setState(() => _actionInFlight = true);
    final controller = ref.read(deliveryControllerProvider.notifier);
    try {
      switch (action) {
        case 'accept':
          await controller.acceptRequest(widget.orderId);
          break;
        case 'reject':
          await controller.rejectRequest(widget.orderId);
          break;
        case 'picked_up':
          final pickup = await showCourierPickupSettlementSheet(
            context,
            expectedStoreAmount: _money(_invoice['subtotal'])
                .clamp(0, double.infinity),
          );
          if (pickup == null) break;
          await controller.pickedUpOrder(
            widget.orderId,
            merchantPaidActual: pickup.merchantPaidActual,
            receiptFile: pickup.receiptFile,
            withoutReceipt: pickup.withoutReceipt,
            merchantPaymentNote: pickup.note,
          );
          break;
        case 'arrived':
          await controller.arrivedOrder(widget.orderId);
          break;
        case 'delivered':
          final paidInApp = isPrepaidPaymentMethod(
            _invoice['paymentMethod']?.toString(),
            prepaidFlag: _invoice['prepaid'] == true,
          );
          if (paidInApp) {
            if (!await confirmPrepaidDelivery(context)) break;
            await controller.deliveredOrder(
              widget.orderId,
              customerReceivedActual: 0,
            );
            break;
          }
          final delivery = await showCourierDeliveryCashSheet(
            context,
            invoiceTotal: _money(_invoice['totalAmount']),
          );
          if (delivery == null) break;
          await controller.deliveredOrder(
            widget.orderId,
            customerReceivedActual: delivery.customerReceivedActual,
          );
          break;
        default:
          break;
      }
      await _load();
    } finally {
      if (mounted) {
        setState(() => _actionInFlight = false);
      }
    }
  }

  Future<void> _openCancelSheet() async {
    final api = ref.read(deliveryApiProvider);
    final reasons = await api.listOrderActionReasons(
      actorScope: 'courier',
      actionKind: 'cancel',
    );
    if (!mounted) return;
    if (reasons.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.lt(
              ar: 'لا توجد أسباب إلغاء متاحة حالياً.',
              en: 'No cancellation reasons are available right now.',
            ),
          ),
        ),
      );
      return;
    }

    final textController = TextEditingController();
    String selectedCode = reasons.first.reasonCode;
    bool submitting = false;

    final submitted = await showMaslakiBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final selectedReason = reasons.firstWhere(
              (entry) => entry.reasonCode == selectedCode,
              orElse: () => reasons.first,
            );
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.viewInsetsOf(context).bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.lt(
                      ar: 'طلب إلغاء من الدلفري',
                      en: 'Courier cancel request',
                    ),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCode,
                    items: reasons
                        .map(
                          (entry) => DropdownMenuItem<String>(
                            value: entry.reasonCode,
                            child: Text(entry.label),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: submitting
                        ? null
                        : (value) {
                            if (value == null) return;
                            setSheetState(() => selectedCode = value);
                          },
                    decoration: InputDecoration(
                      labelText: context.lt(ar: 'السبب', en: 'Reason'),
                    ),
                  ),
                  if (selectedReason.allowsOtherText) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: textController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: context.lt(
                          ar: 'تفاصيل إضافية',
                          en: 'Details',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: submitting
                        ? null
                        : () async {
                            setSheetState(() => submitting = true);
                            try {
                              await ref
                                  .read(deliveryControllerProvider.notifier)
                                  .requestCancelOrder(
                                    widget.orderId,
                                    reasonCode: selectedCode,
                                    reasonText: textController.text,
                                  );
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(true);
                              }
                            } finally {
                              if (sheetContext.mounted) {
                                setSheetState(() => submitting = false);
                              }
                            }
                          },
                    child: Text(
                      context.lt(ar: 'إرسال الطلب', en: 'Submit request'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    textController.dispose();
    if (submitted == true) {
      await _load();
    }
  }

  double _money(dynamic value) => (value is num)
      ? value.toDouble()
      : double.tryParse('${value ?? ''}') ?? 0;

  String? _string(dynamic value) {
    final output = '${value ?? ''}'.trim();
    return output.isEmpty ? null : output;
  }

  String _actionLabel(String action) {
    switch (action) {
      case 'accept':
        return context.lt(ar: 'قبول الطلب', en: 'Accept order');
      case 'reject':
        return context.lt(ar: 'رفض الطلب', en: 'Reject order');
      case 'picked_up':
        return context.lt(ar: 'تم الاستلام', en: 'Picked up');
      case 'arrived':
        return context.lt(ar: 'وصلت', en: 'Arrived');
      case 'delivered':
        return context.lt(ar: 'تم التسليم', en: 'Delivered');
      case 'request_cancel':
        return context.lt(ar: 'طلب إلغاء', en: 'Request cancel');
      default:
        return action;
    }
  }

  String _orderStateLabel(String? value) {
    switch ((value ?? '').trim().toLowerCase()) {
      case 'pending':
        return context.lt(ar: 'قيد الانتظار', en: 'Pending');
      case 'accepted':
        return context.lt(ar: 'مقبول', en: 'Accepted');
      case 'preparing':
        return context.lt(ar: 'قيد التحضير', en: 'Preparing');
      case 'ready':
        return context.lt(ar: 'جاهز', en: 'Ready');
      case 'cancelled':
        return context.lt(ar: 'ملغي', en: 'Cancelled');
      case 'returned':
        return context.lt(ar: 'راجع', en: 'Returned');
      default:
        return orderStatusLabel(_string(_orderMap['status']) ?? '');
    }
  }

  String _courierStateLabel(String? value) {
    switch ((value ?? '').trim().toLowerCase()) {
      case 'assigned':
        return context.lt(ar: 'مخصص', en: 'Assigned');
      case 'accepted':
        return context.lt(ar: 'مقبول من السائق', en: 'Accepted');
      case 'picked_up':
        return context.lt(ar: 'تم الاستلام', en: 'Picked up');
      case 'on_the_way':
        return context.lt(ar: 'في الطريق', en: 'On the way');
      case 'arrived':
        return context.lt(ar: 'وصل', en: 'Arrived');
      case 'delivered':
        return context.lt(ar: 'تم التسليم', en: 'Delivered');
      default:
        return context.lt(ar: 'غير محدد', en: 'Unknown');
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final state = ref.watch(deliveryControllerProvider);
    final items = order?.presentationItems ?? const [];
    final orderStatus = _string(_orderMap['orderState']);
    final courierState = _string(_orderMap['courierState']);
    final paymentMethod =
        _string(_invoice['paymentMethodOther']) ??
        _string(_invoice['paymentMethod']);
    final isPrepaid = isPrepaidPaymentMethod(
      paymentMethod,
      prepaidFlag: _invoice['prepaid'] == true,
    );
    final isCashPayment =
        !isPrepaid && (paymentMethod ?? '').toLowerCase().contains('cash');
    final customerAddressQuery = [
      order?.customerCity,
      order?.customerBlock,
      order?.customerBuildingNumber,
      order?.customerApartment,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          order == null
              ? context.lt(ar: 'تفاصيل الطلب', en: 'Order details')
              : '${context.lt(ar: 'طلب', en: 'Order')} #${order.id}',
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null || order == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        (_error ?? '').isEmpty
                            ? context.lt(
                                ar: 'تعذر تحميل تفاصيل الطلب.',
                                en: 'Failed to load order details.',
                              )
                            : _error!,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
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
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _StatusChip(
                                label:
                                    '${context.lt(ar: 'حالة الطلب', en: 'Order')}: ${_orderStateLabel(orderStatus)}',
                              ),
                              _StatusChip(
                                label:
                                    '${context.lt(ar: 'حالة السائق', en: 'Courier')}: ${_courierStateLabel(courierState)}',
                              ),
                              _StatusChip(
                                label:
                                    '${context.lt(ar: 'الإجمالي', en: 'Total')}: ${formatIqd(order.totalAmount)}',
                              ),
                            ],
                          ),
                          if ((state.error ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              state.error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _SectionCard(
                      title: context.lt(ar: 'الملخص', en: 'Summary'),
                      child: Column(
                        children: [
                          _InfoRow(
                            label: context.lt(ar: 'المتجر', en: 'Merchant'),
                            value:
                                _string(_merchant['name']) ??
                                order.merchantName,
                          ),
                          _InfoRow(
                            label: context.lt(ar: 'العميل', en: 'Customer'),
                            value:
                                _string(_customer['fullName']) ??
                                order.customerFullName,
                          ),
                          _InfoRow(
                            label: context.lt(ar: 'العنوان', en: 'Address'),
                            value:
                                '${order.customerCity} - ${order.customerBlock} - ${order.customerBuildingNumber} ${order.customerApartment}',
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _openMap(
                                  label:
                                      _string(_merchant['name']) ??
                                      order.merchantName,
                                  query:
                                      _string(_merchant['name']) ??
                                      order.merchantName,
                                  latitude:
                                      _double(_merchant['latitude']) ??
                                      order.merchantLatitude,
                                  longitude:
                                      _double(_merchant['longitude']) ??
                                      order.merchantLongitude,
                                ),
                                icon: const Icon(
                                  Icons.store_mall_directory_outlined,
                                ),
                                label: Text(
                                  context.lt(
                                    ar: 'موقع المتجر',
                                    en: 'Store location',
                                  ),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _openMap(
                                  label:
                                      _string(_customer['fullName']) ??
                                      order.customerFullName,
                                  query: customerAddressQuery,
                                  latitude:
                                      _double(_customer['latitude']) ??
                                      order.customerLatitude,
                                  longitude:
                                      _double(_customer['longitude']) ??
                                      order.customerLongitude,
                                ),
                                icon: const Icon(Icons.location_on_outlined),
                                label: Text(
                                  context.lt(
                                    ar: 'موقع الزبون',
                                    en: 'Customer location',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (order.hasExplicitDeliveryAssignment) ...[
                            _InfoRow(
                              label: context.lt(
                                ar: 'حالة التعيين',
                                en: 'Assignment',
                              ),
                              value: switch ((order
                                          .deliveryAssignment
                                          ?.assignmentStatus ??
                                      order.deliveryAssignmentStatus ??
                                      '')
                                  .trim()
                                  .toUpperCase()) {
                                'ASSIGNED' => context.lt(
                                  ar: 'تم إسناد الطلب لك',
                                  en: 'Assigned to you',
                                ),
                                'PENDING_NO_DRIVER' => context.lt(
                                  ar: 'بانتظار دلفري متاح',
                                  en: 'Waiting for available courier',
                                ),
                                'COMPLETED' => context.lt(
                                  ar: 'مكتمل',
                                  en: 'Completed',
                                ),
                                'CANCELLED' => context.lt(
                                  ar: 'ملغي',
                                  en: 'Cancelled',
                                ),
                                _ =>
                                  order.deliveryAssignment?.assignmentStatus ??
                                      order.deliveryAssignmentStatus ??
                                      context.lt(ar: 'غير محدد', en: 'Unknown'),
                              },
                              multiline: true,
                            ),
                          ],
                          if ((order.note ?? '').trim().isNotEmpty)
                            _InfoRow(
                              label: context.lt(
                                ar: 'ملاحظة الطلب',
                                en: 'Order note',
                              ),
                              value: order.note!,
                              multiline: true,
                            ),
                          _InfoRow(
                            label: context.lt(ar: 'الدفع', en: 'Payment'),
                            value: paymentMethod == null
                                ? context.lt(ar: 'غير محدد', en: 'Not set')
                                : isPrepaid
                                ? '${paymentMethodLabel(paymentMethod)} — لا تستلم مبلغ'
                                : paymentMethodLabel(paymentMethod),
                          ),
                        ],
                      ),
                    ),
                    _SectionCard(
                      title: context.lt(ar: 'المنتجات', en: 'Items'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.lt(
                              ar: 'تحقق من عدد المنتجات قبل الاستلام',
                              en: 'Check the item count before pickup',
                            ),
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary
                                  .withValues(alpha: 0.86),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            textDirection: TextDirection.rtl,
                            children: [
                              for (final item in items.take(3))
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 8,
                                  ),
                                  child: FullImageTap(
                                    imageUrl: item.displayImageUrl,
                                    child: OrderItemThumbnail(
                                      imageUrl: item.displayImageUrl,
                                      activityType: item.activityType,
                                      size: 52,
                                    ),
                                  ),
                                ),
                              if (items.length > 3)
                                Container(
                                  width: 52,
                                  height: 52,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: context.maslakiTokens.cardPrimary
                                        .withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: context.maslakiTokens.textPrimary
                                          .withValues(alpha: 0.12),
                                    ),
                                  ),
                                  child: Text(
                                    '+${items.length - 3}',
                                    textDirection: TextDirection.rtl,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          OrderItemsSummaryList(
                            items: items,
                            compact: true,
                            groupByStore:
                                items
                                    .map(
                                      (item) =>
                                          item.storeId ??
                                          item.storeName ??
                                          'store',
                                    )
                                    .toSet()
                                    .length >
                                1,
                          ),
                          if (isCashPayment) ...[
                            const SizedBox(height: 6),
                            _InfoRow(
                              label: context.lt(
                                ar: 'مبلغ النقدية',
                                en: 'Cash amount',
                              ),
                              value: formatIqd(order.totalAmount),
                            ),
                          ],
                          if ((order.note ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            _InfoRow(
                              label: context.lt(
                                ar: 'ملاحظة العميل',
                                en: 'Customer note',
                              ),
                              value: order.note!,
                              multiline: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    OrderRevisionPanel(
                      title: context.lt(
                        ar: 'تحديثات الطلب النهائية',
                        en: 'Final order updates',
                      ),
                      emptyText: context.lt(
                        ar: 'لا توجد تعديلات مطبقة على هذا الطلب.',
                        en: 'No applied revisions for this order.',
                      ),
                      loadRevisions: () => ref
                          .read(deliveryApiProvider)
                          .listOrderRevisions(order.id),
                    ),
                    const SizedBox(height: 12),
                    _SectionCard(
                      title: context.lt(ar: 'أدوات سريعة', en: 'Quick actions'),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _ActionButton(
                            icon: Icons.map_outlined,
                            label: context.lt(ar: 'التتبع', en: 'Tracking'),
                            onPressed: _openTracking,
                          ),
                          _ActionButton(
                            icon: Icons.chat_bubble_outline_rounded,
                            label: context.lt(
                              ar: 'محادثة الطلب',
                              en: 'Order chat',
                            ),
                            onPressed: _openChat,
                          ),
                          _ActionButton(
                            icon: Icons.call_outlined,
                            label: context.lt(
                              ar: 'اتصال بالعميل',
                              en: 'Call customer',
                            ),
                            onPressed: () => _callPhone(order.customerPhone),
                          ),
                          _ActionButton(
                            icon: Icons.storefront_outlined,
                            label: context.lt(
                              ar: 'اتصال بالمتجر',
                              en: 'Call merchant',
                            ),
                            onPressed: () =>
                                _callPhone(_string(_merchant['phone'])),
                          ),
                        ],
                      ),
                    ),
                    _SectionCard(
                      title: context.lt(ar: 'الفاتورة', en: 'Invoice'),
                      child: OrderInvoiceSection(
                        items: items,
                        groupByStore:
                            items
                                .map(
                                  (item) =>
                                      item.storeId ?? item.storeName ?? 'store',
                                )
                                .toSet()
                                .length >
                            1,
                        orderNumber: '#${order.id}',
                        orderTime: order.createdAt,
                        paymentMethod: paymentMethod,
                        subtotal: _money(_invoice['subtotal']),
                        serviceFee: _money(_invoice['serviceFee']),
                        deliveryFee: _money(_invoice['deliveryFee']),
                        couponDiscountTotal: _money(
                          _invoice['couponDiscountTotal'],
                        ),
                        totalAmount: _money(_invoice['totalAmount']),
                        helperText: context.lt(
                          ar: 'راجع المنتجات والمواصفات قبل الموافقة',
                          en: 'Review the items and specs before approving',
                        ),
                      ),
                    ),
                    _SectionCard(
                      title: context.lt(ar: 'التسلسل الزمني', en: 'Timeline'),
                      child: Column(
                        children: _timeline
                            .map((entry) => _TimelineRow(entry: entry))
                            .toList(growable: false),
                      ),
                    ),
                    if (_allowedActions.isNotEmpty)
                      _SectionCard(
                        title: context.lt(
                          ar: 'إجراءات الحالة',
                          en: 'Status actions',
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _allowedActions
                              .map((action) {
                                final isCancel = action == 'request_cancel';
                                return FilledButton.tonal(
                                  onPressed: _actionInFlight
                                      ? null
                                      : () => isCancel
                                            ? _openCancelSheet()
                                            : _runAction(action),
                                  child: Text(_actionLabel(action)),
                                );
                              })
                              .toList(growable: false),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({this.title, required this.child});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((title ?? '').trim().isNotEmpty) ...[
              Text(
                title!,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
      ),
      child: Text(label),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.multiline = false,
  });

  final String label;
  final String value;
  final bool multiline;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: multiline
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 7,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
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
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry});

  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final label =
        '${entry['labelAr'] ?? entry['labelEn'] ?? entry['key'] ?? '-'}';
    final time = '${entry['time'] ?? ''}'.trim();
    final done = time.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 18,
            color: done ? Theme.of(context).colorScheme.primary : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (time.isNotEmpty)
                  Text(time, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
