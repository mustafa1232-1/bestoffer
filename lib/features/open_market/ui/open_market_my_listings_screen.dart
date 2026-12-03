import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/cached_app_image.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/platform/ios_store_policy.dart';
import '../data/open_market_api.dart';
import '../data/open_market_value_parser.dart';
import 'open_market_editor_screen.dart';
import 'open_market_listing_screen.dart';

class OpenMarketMyListingsScreen extends ConsumerStatefulWidget {
  const OpenMarketMyListingsScreen({super.key});
  @override
  ConsumerState<OpenMarketMyListingsScreen> createState() =>
      _OpenMarketMyListingsScreenState();
}

class _OpenMarketMyListingsScreenState
    extends ConsumerState<OpenMarketMyListingsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await ref.read(openMarketApiProvider).mine();
      if (mounted) {
        setState(() {
          _items = rows;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = mapAnyError(e, fallback: 'تعذر تحميل إعلاناتك.'),
        );
      }
    }
  }

  Future<void> _status(int id, String status) async {
    await ref.read(openMarketApiProvider).setStatus(id, status);
    await _load();
  }

  Future<void> _promote(int id) async {
    try {
      await ref.read(openMarketApiProvider).requestPromotion(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال طلب الترقية إلى الإدارة.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapAnyError(e, fallback: 'تعذر طلب الترقية.')),
          ),
        );
      }
    }
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => OpenMarketEditorScreen(listing: item)),
    );
    if (changed == true) await _load();
  }

  Future<void> _remove(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف الإعلان؟'),
        content: const Text(
          'سيختفي الإعلان من السوق ومن قائمة إعلاناتك، ولا يمكن إعادته.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('تراجع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _status(id, 'removed');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إعلاناتي')),
    body: SafeArea(
      child: _items == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(_error!),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: _items!.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 160),
                        Icon(Icons.inventory_2_outlined, size: 70),
                        SizedBox(height: 14),
                        Center(child: Text('لم تنشر أي غرض بعد')),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                      itemCount: _items!.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final item = _items![i];
                        final id = openMarketInt(item['id']) ?? 0;
                        final images = openMarketStringList(item['images']);
                        final status = '${item['status']}';
                        return Card(
                          child: InkWell(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    OpenMarketListingScreen(listingId: id),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: SizedBox(
                                      width: 92,
                                      height: 92,
                                      child: images.isEmpty
                                          ? const ColoredBox(
                                              color: Color(0xFFE8ECE8),
                                              child: Icon(Icons.image_outlined),
                                            )
                                          : CachedAppImage(
                                              imageUrl: images.first,
                                              fit: BoxFit.cover,
                                              memCacheWidth: 240,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${item['title']}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text('${item['priceIqd']} د.ع'),
                                        Text(
                                          status == 'sold'
                                              ? 'تم البيع'
                                              : status == 'paused'
                                              ? 'متوقف'
                                              : 'معروض الآن',
                                        ),
                                        Wrap(
                                          spacing: 4,
                                          children: [
                                            TextButton.icon(
                                              onPressed: () => _edit(item),
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                size: 18,
                                              ),
                                              label: const Text('تعديل'),
                                            ),
                                            if (status == 'active')
                                              TextButton(
                                                onPressed: () =>
                                                    _status(id, 'sold'),
                                                child: const Text('تم البيع'),
                                              ),
                                            // Paid promotion is not offered
                                            // in the iOS build.
                                            if (status == 'active' &&
                                                !openMarketPromotionHidden)
                                              TextButton(
                                                onPressed: () => _promote(id),
                                                child: const Text('ترقية'),
                                              ),
                                            if (status != 'active')
                                              TextButton(
                                                onPressed: () =>
                                                    _status(id, 'active'),
                                                child: const Text(
                                                  'إعادة النشر',
                                                ),
                                              ),
                                            TextButton.icon(
                                              onPressed: () => _remove(id),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                size: 18,
                                              ),
                                              label: const Text('حذف'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () async {
        final changed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const OpenMarketEditorScreen()),
        );
        if (changed == true) _load();
      },
      icon: const Icon(Icons.add_rounded),
      label: const Text('إعلان جديد'),
    ),
  );
}
