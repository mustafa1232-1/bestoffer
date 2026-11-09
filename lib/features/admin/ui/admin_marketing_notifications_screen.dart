import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error_mapper.dart';
import '../state/admin_controller.dart';

class AdminMarketingNotificationsScreen extends ConsumerStatefulWidget {
  const AdminMarketingNotificationsScreen({super.key});

  @override
  ConsumerState<AdminMarketingNotificationsScreen> createState() =>
      _AdminMarketingNotificationsScreenState();
}

class _AdminMarketingNotificationsScreenState
    extends ConsumerState<AdminMarketingNotificationsScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _target = 'customer_home';
  String _cadence = 'once';
  DateTime _scheduledAt = DateTime.now();
  bool _saving = false;
  bool _loading = true;
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _merchants = const [];
  List<Map<String, dynamic>> _products = const [];
  int? _merchantId;
  int? _productId;
  bool _loadingProducts = false;

  static const _targets = <String, String>{
    'customer_home': 'الصفحة الرئيسية',
    'customer_shopping': 'التسوق والمتاجر',
    'customer_offers': 'العروض',
    'customer_orders': 'طلبات المستخدم',
    'social_home': 'المجتمع',
    'social_reels': 'الريلز',
    'taxi_map': 'طلب تكسي',
    'services_marketplace': 'الخدمات',
    'jobs_my_applications': 'الوظائف',
    'customer_merchant': 'متجر معين',
    'customer_product': 'منتج معين',
    'notice_only': 'تنويه فقط دون صفحة محددة',
  };

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(adminApiProvider);
      final results = await Future.wait<Object>([
        api.marketingNotificationCampaigns(),
        api.merchants(),
      ]);
      final items = results[0] as List<Map<String, dynamic>>;
      final merchants = List<dynamic>.from(results[1] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      if (mounted) {
        setState(() {
          _items = items;
          _merchants = merchants;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message(mapAnyError(e, fallback: 'تعذر تحميل حملات الإشعارات'));
    }
  }

  Future<void> _selectTarget(String value) async {
    setState(() {
      _target = value;
      if (value != 'customer_merchant' && value != 'customer_product') {
        _merchantId = null;
      }
      if (value != 'customer_product') {
        _productId = null;
        _products = const [];
      }
    });
  }

  Future<void> _selectMerchant(int? merchantId) async {
    setState(() {
      _merchantId = merchantId;
      _productId = null;
      _products = const [];
      _loadingProducts = _target == 'customer_product' && merchantId != null;
    });
    if (_target != 'customer_product' || merchantId == null) return;
    try {
      final raw = await ref
          .read(adminApiProvider)
          .adBoardMerchantProducts(merchantId);
      final products = raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      if (!mounted || _merchantId != merchantId) return;
      setState(() {
        _products = products;
        _loadingProducts = false;
      });
    } catch (error) {
      if (!mounted || _merchantId != merchantId) return;
      setState(() => _loadingProducts = false);
      _message(mapAnyError(error, fallback: 'تعذر تحميل منتجات هذا المتجر'));
    }
  }

  void _message(String value) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));

  Future<void> _pickSchedule() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
    );
    if (time == null) return;
    setState(
      () => _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _submit({required bool now}) async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      _message('اكتب عنوان الإشعار ونصه أولاً');
      return;
    }
    if ((_target == 'customer_merchant' || _target == 'customer_product') &&
        _merchantId == null) {
      _message('اختر المتجر الذي سيفتحه الإشعار');
      return;
    }
    if (_target == 'customer_product' && _productId == null) {
      _message('اختر المنتج الذي سيفتحه الإشعار');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(adminApiProvider)
          .createMarketingNotificationCampaign(
            title: _title.text.trim(),
            body: _body.text.trim(),
            target: _target,
            cadence: _cadence,
            scheduledAt: now ? DateTime.now() : _scheduledAt,
            merchantId: _merchantId,
            productId: _productId,
          );
      _title.clear();
      _body.clear();
      if (!mounted) return;
      _message(now ? 'تم اعتماد الإرسال الآن' : 'تمت جدولة الإشعار');
      await _load();
    } catch (e) {
      if (mounted) _message(mapAnyError(e, fallback: 'تعذر حفظ الإشعار'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setStatus(Map<String, dynamic> item, String status) async {
    final id = int.tryParse('${item['id']}');
    if (id == null) return;
    try {
      await ref
          .read(adminApiProvider)
          .updateMarketingNotificationCampaignStatus(id, status);
      await _load();
    } catch (e) {
      if (mounted) _message(mapAnyError(e, fallback: 'تعذر تحديث الحملة'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = _scheduledAt;
    return Scaffold(
      appBar: AppBar(title: const Text('إرسال الإشعارات')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'إنشاء إشعار للمستخدمين',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _title,
                      maxLength: 120,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الإشعار',
                      ),
                    ),
                    TextField(
                      controller: _body,
                      maxLength: 500,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'نص الإشعار',
                      ),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _target,
                      decoration: const InputDecoration(
                        labelText: 'الصفحة التي يفتحها الإشعار',
                      ),
                      items: _targets.entries
                          .map(
                            (entry) => DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => _selectTarget(value ?? _target),
                    ),
                    if (_target == 'customer_merchant' ||
                        _target == 'customer_product') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: _merchantId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'المتجر المطلوب',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        items: _merchants
                            .map((merchant) {
                              final id = int.tryParse('${merchant['id']}') ?? 0;
                              return DropdownMenuItem<int>(
                                value: id,
                                child: Text(
                                  '${merchant['name'] ?? 'متجر #$id'}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            })
                            .toList(growable: false),
                        onChanged: _saving ? null : _selectMerchant,
                      ),
                    ],
                    if (_target == 'customer_product') ...[
                      const SizedBox(height: 12),
                      if (_loadingProducts)
                        const LinearProgressIndicator()
                      else
                        DropdownButtonFormField<int>(
                          initialValue: _productId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'المنتج المطلوب',
                            prefixIcon: Icon(Icons.inventory_2_outlined),
                          ),
                          items: _products
                              .map((product) {
                                final id =
                                    int.tryParse('${product['id']}') ?? 0;
                                return DropdownMenuItem<int>(
                                  value: id,
                                  child: Text(
                                    '${product['name'] ?? 'منتج #$id'}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              })
                              .toList(growable: false),
                          onChanged: _saving
                              ? null
                              : (value) => setState(() => _productId = value),
                        ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _cadence,
                      decoration: const InputDecoration(labelText: 'التكرار'),
                      items: const [
                        DropdownMenuItem(
                          value: 'once',
                          child: Text('مرة واحدة'),
                        ),
                        DropdownMenuItem(
                          value: 'daily',
                          child: Text('كل يوم في هذا الوقت'),
                        ),
                        DropdownMenuItem(
                          value: 'every_4_hours',
                          child: Text('كل 4 ساعات'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _cadence = value ?? _cadence),
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.schedule_rounded),
                      title: const Text('موعد أول إرسال'),
                      subtitle: Text(
                        '${date.year}/${date.month}/${date.day}  '
                        '${date.hour.toString().padLeft(2, '0')}:'
                        '${date.minute.toString().padLeft(2, '0')}',
                      ),
                      trailing: TextButton(
                        onPressed: _pickSchedule,
                        child: const Text('تغيير'),
                      ),
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: _saving ? null : () => _submit(now: true),
                          icon: const Icon(Icons.send_rounded),
                          label: const Text('إرسال الآن'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : () => _submit(now: false),
                          icon: const Icon(Icons.event_rounded),
                          label: const Text('جدولة'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'الحملات الحالية',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_items.isEmpty)
              const Text('لا توجد حملات حتى الآن')
            else
              ..._items.map((item) {
                final status = '${item['status'] ?? ''}';
                final target = '${item['target'] ?? ''}';
                return Card(
                  child: ListTile(
                    leading: Icon(
                      item['is_system'] == true
                          ? Icons.auto_awesome_rounded
                          : Icons.campaign_rounded,
                    ),
                    title: Text('${item['title'] ?? ''}'),
                    subtitle: Text(
                      '${item['body'] ?? ''}\n${_targets[target] ?? target}'
                      ' • $status • أُرسل إلى ${item['sent_count'] ?? 0}',
                    ),
                    isThreeLine: true,
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) => _setStatus(item, value),
                      itemBuilder: (_) => [
                        if (status != 'active')
                          const PopupMenuItem(
                            value: 'active',
                            child: Text('تفعيل'),
                          ),
                        if (status == 'active')
                          const PopupMenuItem(
                            value: 'paused',
                            child: Text('إيقاف مؤقت'),
                          ),
                        const PopupMenuItem(
                          value: 'cancelled',
                          child: Text('إلغاء'),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
