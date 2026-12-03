import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_error_mapper.dart';
import '../../auth/state/auth_controller.dart';
import '../../open_market/data/open_market_value_parser.dart';
import '../../social/state/social_controller.dart';
import '../../social/ui/social_chat_quality_monitor_screen.dart';
import '../../social/ui/social_chat_thread_screen.dart';

class AdminOpenMarketScreen extends ConsumerStatefulWidget {
  const AdminOpenMarketScreen({super.key});
  @override
  ConsumerState<AdminOpenMarketScreen> createState() => _State();
}

class _State extends ConsumerState<AdminOpenMarketScreen>
    with SingleTickerProviderStateMixin {
  late final TabController tabs;
  List<Map<String, dynamic>>? listings, interactions, promotions;
  String? error;

  @override
  void initState() {
    super.initState();
    tabs = TabController(length: 3, vsync: this);
    load();
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> rows(dynamic data, String key) =>
      ((data is Map ? data[key] : null) as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  Future<void> load() async {
    try {
      final dio = ref.read(dioClientProvider).dio;
      final out = await Future.wait([
        dio.get(
          '/api/admin/open-market/listings',
          queryParameters: {'limit': 200},
        ),
        dio.get(
          '/api/admin/open-market/interactions',
          queryParameters: {'limit': 300},
        ),
        dio.get('/api/admin/open-market/promotion-requests'),
      ]);
      if (!mounted) return;
      setState(() {
        listings = rows(out[0].data, 'listings');
        interactions = rows(out[1].data, 'interactions');
        promotions = rows(out[2].data, 'requests');
        error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error = mapAnyError(
            e,
            fallback: 'تعذر تحميل بيانات السوق المفتوح.',
          ),
        );
      }
    }
  }

  Future<void> listingStatus(int id, String status) async {
    try {
      await ref
          .read(dioClientProvider)
          .dio
          .patch(
            '/api/admin/open-market/listings/$id/status',
            data: {'status': status},
          );
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapAnyError(e, fallback: 'تعذر تحديث الإعلان.')),
          ),
        );
      }
    }
  }

  Future<void> review(int id, String action) async {
    try {
      await ref
          .read(dioClientProvider)
          .dio
          .patch(
            '/api/admin/open-market/promotion-requests/$id',
            data: {'action': action, 'days': 7},
          );
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapAnyError(e, fallback: 'تعذر تنفيذ القرار.')),
          ),
        );
      }
    }
  }

  Future<void> message(Map<String, dynamic> row, {bool buyer = false}) async {
    final id = contactId(row, buyer: buyer);
    if (id == null) return;
    final thread = await ref
        .read(socialControllerProvider.notifier)
        .createThreadWithUser(id);
    if (thread == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SocialChatThreadScreen(
          threadId: thread.id,
          peerName: '${row[buyer ? 'buyerName' : 'sellerName'] ?? 'المستخدم'}',
          peerPhone: thread.peerPhone,
          peerUserId: id,
          peerImageUrl: thread.peer.imageUrl,
        ),
      ),
    );
  }

  // PostgreSQL BIGINT identifiers can arrive as JSON strings. Never substitute
  // an invalid identifier with zero or send an action to a different user.
  int? recordId(Object? value) {
    final id = openMarketInt(value);
    return id != null && id > 0 ? id : null;
  }

  int? contactId(Map<String, dynamic> row, {bool buyer = false}) => buyer
      ? recordId(row['buyerUserId'])
      : recordId(row['sellerUserId']) ?? recordId(row['requesterUserId']);

  Future<void> call(dynamic phone) async {
    final value = '$phone'.trim();
    if (value.isNotEmpty && value != 'null') {
      await launchUrl(Uri(scheme: 'tel', path: value));
    }
  }

  Widget refresh(Widget child) =>
      RefreshIndicator(onRefresh: load, child: child);
  Widget empty(String label) => ListView(
    children: [
      const SizedBox(height: 160),
      const Icon(Icons.inbox_outlined, size: 64),
      const SizedBox(height: 12),
      Center(child: Text(label)),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('إدارة سوق بسماية المفتوح'),
      actions: [
        IconButton(
          tooltip: 'مراقبة المحادثات',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const SocialChatQualityMonitorScreen(),
            ),
          ),
          icon: const Icon(Icons.mark_chat_read_outlined),
        ),
        IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
      ],
      bottom: TabBar(
        controller: tabs,
        tabs: const [
          Tab(text: 'الإعلانات'),
          Tab(text: 'التفاعلات'),
          Tab(text: 'الترقيات'),
        ],
      ),
    ),
    body: SafeArea(
      child: listings == null && error == null
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error!),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: load,
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            )
          : TabBarView(
              controller: tabs,
              children: [
                refresh(buildListings()),
                refresh(buildInteractions()),
                refresh(buildPromotions()),
              ],
            ),
    ),
  );

  Widget buildListings() {
    final data = listings ?? const [];
    if (data.isEmpty) return empty('لا توجد إعلانات حالياً');
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: data.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final row = data[i];
        final id = recordId(row['id']);
        return Card(
          child: ListTile(
            minVerticalPadding: 12,
            isThreeLine: true,
            title: Text(
              '${row['title'] ?? '-'}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              '${row['sellerName'] ?? '-'} • ${row['sellerPhone'] ?? ''}\n${row['priceIqd'] ?? 0} د.ع • استفسارات ${row['inquiryCount'] ?? 0} • ${row['status']}',
            ),
            onTap: contactId(row) == null ? null : () => message(row),
            trailing: PopupMenuButton<String>(
              tooltip: 'إدارة الإعلان',
              enabled: id != null,
              onSelected: id == null ? null : (v) => listingStatus(id, v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'active', child: Text('إظهار الإعلان')),
                PopupMenuItem(value: 'paused', child: Text('إيقاف مؤقت')),
                PopupMenuItem(value: 'sold', child: Text('تم البيع')),
                PopupMenuItem(value: 'removed', child: Text('إزالة')),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget buildInteractions() {
    final data = interactions ?? const [];
    if (data.isEmpty) return empty('لا توجد تفاعلات مسجلة');
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: data.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final row = data[i];
        return ListTile(
          leading: const Icon(Icons.forum_outlined),
          title: Text('${row['title'] ?? 'بحث في السوق'}'),
          subtitle: Text(
            '${row['buyerName'] ?? 'زائر'} • ${channelLabel(row['channel'])}\n${row['createdAt'] ?? ''}',
          ),
          isThreeLine: true,
          trailing: row['buyerPhone'] == null
              ? null
              : IconButton(
                  onPressed: () => call(row['buyerPhone']),
                  icon: const Icon(Icons.phone_outlined),
                ),
          onTap: contactId(row, buyer: true) == null
              ? null
              : () => message(row, buyer: true),
        );
      },
    );
  }

  Widget buildPromotions() {
    final data = promotions ?? const [];
    if (data.isEmpty) return empty('لا توجد طلبات ترقية معلقة');
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: data.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final row = data[i];
        final id = recordId(row['id']);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${row['title']}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  'البائع: ${row['sellerName'] ?? '-'} • ${row['phone'] ?? ''}',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: contactId(row) == null
                          ? null
                          : () => message(row),
                      icon: const Icon(Icons.forum_outlined),
                      label: const Text('مراسلة'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => call(row['phone']),
                      icon: const Icon(Icons.phone_outlined),
                      label: const Text('اتصال'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: id == null
                            ? null
                            : () => review(id, 'reject'),
                        child: const Text('رفض'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: id == null
                            ? null
                            : () => review(id, 'approve'),
                        child: const Text('ترقية 7 أيام'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String channelLabel(dynamic value) => switch ('$value') {
    'message_app' => 'مراسلة داخل التطبيق',
    'message_whatsapp' => 'مراسلة واتساب',
    'call_app' => 'اتصال داخل التطبيق',
    'call_phone' => 'اتصال هاتفي',
    'call_whatsapp' => 'اتصال واتساب',
    'view' => 'مشاهدة',
    'search' => 'بحث',
    _ => '$value',
  };
}
