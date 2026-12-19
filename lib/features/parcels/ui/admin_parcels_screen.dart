import 'dart:async';

import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/parcels_api.dart';
import 'parcels_screens.dart';

class AdminParcelsScreen extends StatefulWidget {
  const AdminParcelsScreen({super.key, this.canManage = true});

  final bool canManage;

  @override
  State<AdminParcelsScreen> createState() => _AdminParcelsScreenState();
}

class _AdminParcelsScreenState extends State<AdminParcelsScreen> {
  final _view = GlobalKey<AdminParcelsViewState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('توصيل الطلبات للزبائن'),
        actions: [
          IconButton(
            tooltip: 'تحديث الطلبات',
            onPressed: () => _view.currentState?.refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AdminParcelsView(key: _view, canManage: widget.canManage),
      ),
    );
  }
}

/// The parcel requests themselves, without a page around them, so the staff
/// orders panel can show them beside the shop orders. Refreshes every 15
/// seconds. [canManage] shows the assign and cancel buttons.
class AdminParcelsView extends ConsumerStatefulWidget {
  const AdminParcelsView({super.key, this.canManage = true});

  final bool canManage;

  @override
  ConsumerState<AdminParcelsView> createState() => AdminParcelsViewState();
}

class AdminParcelsViewState extends ConsumerState<AdminParcelsView> {
  static const _refreshEvery = Duration(seconds: 15);
  static const _filters = <(String?, String)>[
    (null, 'الكل'),
    ('pending', 'بانتظار مندوب'),
    ('accepted', 'تم القبول'),
    ('picked_up', 'قيد التوصيل'),
    ('delivered', 'مكتملة'),
    ('cancelled', 'ملغاة'),
  ];

  final _search = TextEditingController();
  Timer? _timer;
  int _request = 0;
  String? _status;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
    _timer = Timer.periodic(_refreshEvery, (_) {
      if (mounted && !_loading) unawaited(_load(silent: true));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> refresh() => _load();

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    // Only the newest request may fill the list: a slow answer for an old
    // filter or search must not replace the one on screen.
    final request = ++_request;
    if (!silent) setState(() => _loading = true);
    try {
      final items = await ref
          .read(parcelsApiProvider)
          .adminList(status: _status, search: _search.text.trim());
      if (!mounted || request != _request) return;
      setState(() {
        _items = items;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        if (!silent) {
          _items = const [];
          _error = parcelErrorText(error);
        }
        _loading = false;
      });
    }
  }

  Future<void> _assign(Map<String, dynamic> parcel) async {
    final api = ref.read(parcelsApiProvider);
    List<Map<String, dynamic>> couriers;
    try {
      couriers = await api.adminCouriers();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(parcelErrorText(error))));
      return;
    }
    if (!mounted) return;
    final selected = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _CourierPicker(couriers: couriers),
    );
    if (selected == null || !mounted) return;
    try {
      await api.adminAssign(_int(parcel['id']), selected);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تعيين المندوب وإشعاره بالطلب.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(parcelErrorText(error))));
    }
  }

  Future<void> _cancel(Map<String, dynamic> parcel) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء طلب التوصيل؟'),
        content: TextField(
          controller: reason,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: 'سبب الإلغاء (اختياري)',
            hintText: 'سيظهر السبب للزبون',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إلغاء الطلب'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      reason.dispose();
      return;
    }
    try {
      await ref
          .read(parcelsApiProvider)
          .adminCancel(_int(parcel['id']), reason: reason.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إلغاء الطلب وإبلاغ الأطراف.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(parcelErrorText(error))));
    } finally {
      reason.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: TextField(
            key: const ValueKey('admin-parcel-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              labelText: 'رقم الطلب، الاسم، الهاتف أو العنوان',
              suffixIcon: IconButton(
                tooltip: 'بحث',
                onPressed: _load,
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
            onSubmitted: (_) => _load(),
          ),
        ),
        SizedBox(
          height: 58,
          child: ListView.separated(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 6),
            scrollDirection: Axis.horizontal,
            itemCount: _filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final filter = _filters[index];
              return ChoiceChip(
                key: ValueKey('admin-parcel-filter-${filter.$1 ?? 'all'}'),
                label: Text(filter.$2),
                selected: _status == filter.$1,
                onSelected: (_) {
                  setState(() => _status = filter.$1);
                  _load();
                },
              );
            },
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(child: _content()),
      ],
    );
  }

  Widget _content() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 52),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 140),
            Icon(Icons.inventory_2_outlined, size: 56),
            SizedBox(height: 12),
            Center(child: Text('لا توجد طلبات توصيل بهذه الحالة')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) => _AdminParcelCard(
          _items[index],
          canManage: widget.canManage,
          onAssign: () => _assign(_items[index]),
          onCancel: () => _cancel(_items[index]),
        ),
      ),
    );
  }
}

class _AdminParcelCard extends StatelessWidget {
  const _AdminParcelCard(
    this.parcel, {
    required this.canManage,
    required this.onAssign,
    required this.onCancel,
  });

  final Map<String, dynamic> parcel;
  final bool canManage;
  final VoidCallback onAssign;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final id = _int(parcel['id']);
    final status = '${parcel['status'] ?? ''}';
    final courier = parcel['courier'] is Map
        ? Map<String, dynamic>.from(parcel['courier'] as Map)
        : const <String, dynamic>{};
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: ValueKey('admin-parcel-$id'),
        leading: ParcelThumb(url: parcel['imageUrl'] as String?),
        title: Text(
          '#$id • ${parcel['itemName'] ?? 'غرض بدون اسم'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _StatusBadge(status: status),
              Text('${parcel['customerName'] ?? 'زبون'}'),
              Text(parcelMoney(parcel['total'])),
            ],
          ),
        ),
        childrenPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
        children: [
          const Divider(),
          ParcelStepper(status: status),
          const SizedBox(height: 12),
          ParcelAddresses(parcel: parcel, showPhones: true),
          if ('${parcel['itemNote'] ?? ''}'.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('ملاحظة: ${parcel['itemNote']}'),
            ),
          ],
          if (courier.isNotEmpty) ...[
            const Divider(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(
                child: Icon(Icons.delivery_dining_rounded),
              ),
              title: Text('${courier['name'] ?? 'مندوب التوصيل'}'),
              subtitle: Text('${courier['phone'] ?? ''}'),
              trailing: IconButton(
                tooltip: 'اتصال بالمندوب',
                onPressed: () => callParcelPhone('${courier['phone'] ?? ''}'),
                icon: const Icon(Icons.call_rounded),
              ),
            ),
          ],
          if (canManage && (status == 'pending' || status == 'accepted')) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: ValueKey('admin-parcel-assign-$id'),
                    onPressed: onAssign,
                    icon: const Icon(Icons.delivery_dining_rounded),
                    label: Text(
                      courier.isEmpty ? 'تعيين مندوب' : 'تغيير المندوب',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  key: ValueKey('admin-parcel-cancel-$id'),
                  tooltip: 'إلغاء الطلب',
                  onPressed: onCancel,
                  icon: const Icon(Icons.cancel_outlined),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CourierPicker extends StatelessWidget {
  const _CourierPicker({required this.couriers});

  final List<Map<String, dynamic>> couriers;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsetsDirectional.fromSTEB(20, 0, 20, 12),
            child: Text(
              'اختر مندوب التوصيل',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: couriers.isEmpty
                ? const Center(child: Text('لا يوجد مندوبون معتمدون حالياً.'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    itemCount: couriers.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final courier = couriers[index];
                      final online = courier['online'] == true;
                      final available = courier['available'] == true;
                      final active = _int(courier['activeCount']);
                      return ListTile(
                        key: ValueKey(
                          'admin-parcel-courier-${courier['userId']}',
                        ),
                        minVerticalPadding: 12,
                        enabled: available,
                        leading: CircleAvatar(
                          backgroundColor: online
                              ? context.maslakiTokens.success.withValues(
                                  alpha: 0.15,
                                )
                              : null,
                          child: Icon(
                            Icons.delivery_dining_rounded,
                            color: online
                                ? context.maslakiTokens.success
                                : null,
                          ),
                        ),
                        title: Text('${courier['name'] ?? 'مندوب'}'),
                        subtitle: Text(
                          '${courier['phone'] ?? ''} • $active طلب نشط • '
                          '${online ? 'متصل الآن' : 'غير متصل'}',
                        ),
                        trailing: available
                            ? const Icon(Icons.chevron_left_rounded)
                            : const Text('مشغول'),
                        onTap: available
                            ? () => Navigator.pop(
                                context,
                                _int(courier['userId']),
                              )
                            : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      'pending' => 'بانتظار مندوب',
      'accepted' => 'تم القبول',
      'picked_up' => 'قيد التوصيل',
      'delivered' => 'تم التوصيل',
      'cancelled' => 'ملغي',
      _ => status,
    };
    final color = switch (status) {
      'delivered' => context.maslakiTokens.success,
      'cancelled' => context.maslakiTokens.danger,
      'picked_up' => context.maslakiTokens.primaryAccent,
      _ => context.maslakiTokens.warning,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

int _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
