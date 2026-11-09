import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error_mapper.dart';
import '../../mimo/mimo_character.dart';
import '../state/admin_controller.dart';
import 'admin_orders_overview_screen.dart';

class AdminMimoOperationsTab extends ConsumerStatefulWidget {
  const AdminMimoOperationsTab({super.key});

  @override
  ConsumerState<AdminMimoOperationsTab> createState() =>
      _AdminMimoOperationsTabState();
}

class _AdminMimoOperationsTabState
    extends ConsumerState<AdminMimoOperationsTab> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _orders = const [];
  List<Map<String, dynamic>> _couriers = const [];
  int? _assigningOrderId;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  int _asInt(Object? value) => int.tryParse('$value') ?? 0;
  List<Map<String, dynamic>> _maps(Object? value) => [
    for (final item in value is List ? value : const <dynamic>[])
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(adminApiProvider);
      final responses = await Future.wait([
        api.monitoringOrders(status: 'pending_no_driver', limit: 50),
        api.monitoringDeliveryCouriers(status: 'online', limit: 100),
      ]);
      final couriers = _maps(responses[1]['items'])..sort(_compareCouriers);
      if (!mounted) return;
      setState(() {
        _orders = _maps(responses[0]['items']);
        _couriers = couriers;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = mapAnyError(
          error,
          fallback: 'تعذر تحميل بيانات العمليات الآن.',
        );
      });
    }
  }

  int _compareCouriers(Map<String, dynamic> a, Map<String, dynamic> b) {
    final fresh = (a['presence_fresh'] == true ? 0 : 1).compareTo(
      b['presence_fresh'] == true ? 0 : 1,
    );
    if (fresh != 0) return fresh;
    final busy = (a['busy'] == true ? 1 : 0).compareTo(
      b['busy'] == true ? 1 : 0,
    );
    if (busy != 0) return busy;
    return _asInt(a['active_order_count'])
        .compareTo(_asInt(b['active_order_count']));
  }

  String _courierName(Map<String, dynamic> courier) =>
      '${courier['full_name'] ?? courier['name'] ?? 'دلفري'}';

  Future<void> _chooseCourier(Map<String, dynamic> order) async {
    if (_assigningOrderId != null) return;
    if (_couriers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد دلفري متصل حاليًا.')),
      );
      return;
    }
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .68,
          child: Column(
            children: [
              const Text(
                'اقتراحات ميمو للدلفري',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'مرتبة حسب الاتصال الحديث ثم أقل عدد من الطلبات النشطة.',
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: _couriers.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final courier = _couriers[index];
                    final active = _asInt(courier['active_order_count']);
                    return ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.delivery_dining_rounded),
                      ),
                      title: Text(_courierName(courier)),
                      subtitle: Text(
                        '${active == 0 ? 'متاح الآن' : '$active طلب نشط'}${(courier['coverage_block'] ?? '').toString().isEmpty ? '' : ' • ${courier['coverage_block']}'}',
                      ),
                      trailing: index == 0
                          ? const Chip(label: Text('اقتراح ميمو'))
                          : null,
                      onTap: () => Navigator.pop(context, courier),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final orderId = _asInt(order['id']);
    final courierId = _asInt(selected['user_id'] ?? selected['id']);
    if (orderId <= 0 || courierId <= 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد تعيين الدلفري'),
        content: Text(
          'سيتم تعيين ${_courierName(selected)} للطلب #$orderId وللطلبات المرتبطة بنفس طلب الزبون. هل تريد المتابعة؟',
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تأكيد التعيين'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _assigningOrderId = orderId);
    try {
      await ref
          .read(adminApiProvider)
          .assignMonitoringOrderCourier(
            orderId,
            courierUserId: courierId,
            note: 'Assigned with Mimo admin operations assistant',
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تعيين ${_courierName(selected)} للطلب بنجاح.'),
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            mapAnyError(error, fallback: 'تعذر تعيين الدلفري للطلب.'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _assigningOrderId = null);
    }
  }

  void _openAvailability() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const AdminOrdersOverviewScreen(
        initialStatus: 'in_progress',
        initialTitle: 'المتاح وغير المتاح في الطلبات',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _MimoMessage(
            text: _loading
                ? 'لحظة عمو، أراجع الطلبات والدلفري المتاح...'
                : _orders.isEmpty
                ? 'تمام عمو، لا توجد طلبات تنتظر دلفري الآن.'
                : 'وجدت ${_orders.length} طلب يحتاج تعيين دلفري. أقدر أقترح الأنسب وأعينه بعد تأكيدك.',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _CountCard(
                  icon: Icons.pending_actions_rounded,
                  label: 'تحتاج دلفري',
                  value: _orders.length,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _CountCard(
                  icon: Icons.delivery_dining_rounded,
                  label: 'دلفري متصل',
                  value: _couriers.length,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.inventory_2_outlined),
              ),
              title: const Text('مساعدة المتاح وغير المتاح'),
              subtitle: const Text(
                'تحديث توفر المواد مع تعديل الفاتورة وإشعار الزبون.',
              ),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 18),
              onTap: _openAvailability,
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Card(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 22),
                child: Row(
                  children: [
                    Icon(Icons.manage_search_rounded, size: 30),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'جاري مراجعة الطلبات والدلفري المتاح…',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.error_outline_rounded),
                title: Text(_error!),
                trailing: IconButton(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
            )
          else ...[
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'الطلبات التي تحتاج تدخلاً',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            if (_orders.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: Text('لا توجد طلبات معلقة بلا دلفري.')),
                ),
              )
            else
              for (final order in _orders) _orderCard(order),
          ],
        ],
      ),
    );
  }

  Widget _orderCard(Map<String, dynamic> order) {
    final id = _asInt(order['id']);
    final assigning = _assigningOrderId == id;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'طلب #$id • ${order['merchant_name'] ?? 'متجر'}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text('${order['total_amount'] ?? 0} د.ع'),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${order['customer_full_name'] ?? 'زبون'} • ${order['item_count'] ?? 0} مادة',
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: assigning ? null : () => _chooseCourier(order),
                icon: assigning
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  assigning ? 'جاري التعيين...' : 'اقترح وعيّن دلفري',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MimoMessage extends StatelessWidget {
  const _MimoMessage({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .5),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(
            width: 52,
            height: 58,
            child: MimoCharacter(
              mood: MimoMood.happy,
              sitting: false,
              // Keep the operations dashboard calm and inexpensive; Mimo's
              // full character motion remains available in the customer shell.
              animate: false,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(text, style: const TextStyle(height: 1.55)),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CountCard extends StatelessWidget {
  const _CountCard({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 6),
          Text(
            '$value',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
          Text(label, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
