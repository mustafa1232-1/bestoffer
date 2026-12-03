import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_guard.dart';
import '../../../core/media/cached_app_image.dart';
import '../../../core/moderation/user_moderation_actions.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/platform/ios_store_policy.dart';
import '../data/open_market_api.dart';
import '../data/open_market_catalog.dart';
import '../data/open_market_value_parser.dart';
import 'open_market_editor_screen.dart';
import 'open_market_listing_screen.dart';
import 'open_market_my_listings_screen.dart';

class OpenMarketScreen extends ConsumerStatefulWidget {
  const OpenMarketScreen({super.key});

  @override
  ConsumerState<OpenMarketScreen> createState() => _OpenMarketScreenState();
}

class _OpenMarketScreenState extends ConsumerState<OpenMarketScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _items = <Map<String, dynamic>>[];
  Timer? _debounce;
  String _category = 'all';
  String? _subcategory;
  String? _brand;
  String _sort = 'recommended';
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 500 && !_loadingMore && _hasMore) {
      unawaited(_load());
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _hasMore = true;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final rows = await ref
          .read(openMarketApiProvider)
          .list(
            category: _category,
            subcategory: _subcategory,
            brand: _brand,
            search: _search.text,
            sort: _sort,
            offset: reset ? 0 : _items.length,
          );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(rows);
        _hasMore = rows.length == 20;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = mapAnyError(error, fallback: 'تعذر تحميل الإعلانات.'),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => _load(reset: true),
    );
  }

  Future<void> _openEditor() async {
    final signedIn = await requireAuthBeforeAction(
      context,
      featureArabic: 'سجّل الدخول لنشر إعلان في السوق المفتوح.',
      featureEnglish: 'Sign in to publish a listing in the open market.',
    );
    if (!signedIn || !mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const OpenMarketEditorScreen()),
    );
    if (changed == true) await _load(reset: true);
  }

  Future<void> _openMyListings() async {
    final signedIn = await requireAuthBeforeAction(
      context,
      featureArabic: 'سجّل الدخول لعرض إعلاناتك.',
      featureEnglish: 'Sign in to view your listings.',
    );
    if (!signedIn || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OpenMarketMyListingsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = ref.watch(blockedUsersProvider);
    final visible = blocked.isEmpty
        ? _items
        : _items
              .where((e) => !blocked.contains(openMarketInt(e['sellerUserId'])))
              .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'سوق بسماية المفتوح',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'بيع واشترِ من أهل منطقتك',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton.tonalIcon(
              onPressed: _openMyListings,
              icon: const Icon(Icons.format_list_bulleted_rounded, size: 20),
              label: const Text('إعلاناتي'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(reset: true),
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: SearchBar(
                    controller: _search,
                    hintText: 'ابحث عن غرض، جهاز، أثاث...',
                    leading: const Icon(Icons.search_rounded),
                    trailing: _search.text.isEmpty
                        ? null
                        : [
                            IconButton(
                              tooltip: 'مسح البحث',
                              onPressed: () {
                                _search.clear();
                                _load(reset: true);
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                    onChanged: (value) {
                      setState(() {});
                      _searchChanged(value);
                    },
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 52,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: openMarketCategories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, index) {
                      final item = openMarketCategories[index];
                      return FilterChip(
                        avatar: Icon(item.$3, size: 18),
                        label: Text(item.$2),
                        selected: _category == item.$1,
                        onSelected: (_) {
                          setState(() {
                            _category = item.$1;
                            _subcategory = null;
                            _brand = null;
                          });
                          _load(reset: true);
                        },
                      );
                    },
                  ),
                ),
              ),
              if (marketCategory(_category) case final category?)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 48,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 3,
                      ),
                      scrollDirection: Axis.horizontal,
                      itemCount: category.subcategories.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, index) {
                        final node = index == 0
                            ? null
                            : category.subcategories[index - 1];
                        return ChoiceChip(
                          label: Text(node?.label ?? 'كل ${category.label}'),
                          selected: _subcategory == node?.code,
                          onSelected: (_) {
                            setState(() {
                              _subcategory = node?.code;
                              _brand = null;
                            });
                            _load(reset: true);
                          },
                        );
                      },
                    ),
                  ),
                ),
              if (marketSubcategory(_category, _subcategory)
                  case final subcategory?)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 48,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 3,
                      ),
                      scrollDirection: Axis.horizontal,
                      itemCount: subcategory.brands.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, index) {
                        final code = index == 0
                            ? null
                            : subcategory.brands[index - 1];
                        return ChoiceChip(
                          avatar: code == null
                              ? null
                              : CircleAvatar(
                                  child: marketBrandIcons[code] == null
                                      ? Text(
                                          (marketBrandNames[code] ?? code)
                                              .characters
                                              .first
                                              .toUpperCase(),
                                        )
                                      : Icon(marketBrandIcons[code], size: 18),
                                ),
                          label: Text(
                            code == null
                                ? 'كل الماركات'
                                : marketBrandNames[code] ?? code,
                          ),
                          selected: _brand == code,
                          onSelected: (_) {
                            setState(() => _brand = code);
                            _load(reset: true);
                          },
                        );
                      },
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'أحدث الإعلانات',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      DropdownButton<String>(
                        value: _sort,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(
                            value: 'recommended',
                            child: Text('المقترحة'),
                          ),
                          DropdownMenuItem(
                            value: 'latest',
                            child: Text('الأحدث'),
                          ),
                          DropdownMenuItem(
                            value: 'price_low',
                            child: Text('الأرخص'),
                          ),
                          DropdownMenuItem(
                            value: 'price_high',
                            child: Text('الأغلى'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() => _sort = value);
                          _load(reset: true);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              if (_loading && _items.isEmpty)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null && _items.isEmpty)
                SliverFillRemaining(
                  child: _MarketEmpty(
                    icon: Icons.cloud_off_outlined,
                    title: _error!,
                    action: 'إعادة المحاولة',
                    onTap: () => _load(reset: true),
                  ),
                )
              else if (visible.isEmpty)
                SliverFillRemaining(
                  child: _MarketEmpty(
                    icon: Icons.storefront_outlined,
                    title: 'لا توجد إعلانات مطابقة',
                    action: 'بيع غرضك',
                    onTap: _openEditor,
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 110),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 250,
                          mainAxisExtent: 330,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: visible.length + (_loadingMore ? 2 : 0),
                    itemBuilder: (_, index) => index >= visible.length
                        ? const Center(child: CircularProgressIndicator())
                        : _ListingCard(
                            item: visible[index],
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => OpenMarketListingScreen(
                                    listingId:
                                        openMarketInt(visible[index]['id']) ??
                                        0,
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openEditor,
        icon: const Icon(Icons.add_rounded),
        label: const Text('بيع غرضك'),
      ),
    );
  }
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({required this.item, required this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final images = openMarketStringList(item['images']);
    final price = openMarketInt(item['priceIqd']) ?? 0;
    final category = '${item['category'] ?? ''}';
    final subcategory = '${item['subcategory'] ?? ''}';
    final subtype = marketSubcategory(category, subcategory);
    final attributes = item['attributes'] is Map
        ? Map<String, dynamic>.from(item['attributes'] as Map)
        : const <String, dynamic>{};
    final summary = marketCardFieldCodes(category, subcategory)
        .where((code) => '${attributes[code] ?? ''}'.trim().isNotEmpty)
        .take(3)
        .toList();
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                SizedBox(
                  height: 170,
                  width: double.infinity,
                  child: images.isEmpty
                      ? const ColoredBox(
                          color: Color(0xFFE8ECE8),
                          child: Icon(Icons.image_outlined, size: 48),
                        )
                      : CachedAppImage(
                          imageUrl: images.first,
                          fit: BoxFit.contain,
                          memCacheWidth: 480,
                        ),
                ),
                PositionedDirectional(
                  top: 8,
                  start: 8,
                  child: _Badge(
                    text: item['condition'] == 'new'
                        ? 'جديد'
                        : item['condition'] == 'like_new'
                        ? 'كالجديد'
                        : 'مستعمل',
                  ),
                ),
                if (item['isPromoted'] == true && !openMarketPromotionHidden)
                  const PositionedDirectional(
                    top: 8,
                    end: 8,
                    child: _Badge(text: 'مميّز', gold: true),
                  ),
                if (item['listingKind'] == 'wanted')
                  const PositionedDirectional(
                    bottom: 8,
                    start: 8,
                    child: _Badge(text: 'مطلوب'),
                  ),
                if (subtype != null)
                  PositionedDirectional(
                    bottom: 8,
                    end: 8,
                    child: _Badge(text: subtype.label),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['title'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$price د.ع',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: summary.map((code) {
                        final label = marketFields[code]?.label ?? code;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$label: ${attributes[code]}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 16),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          '${item['locationLabel'] ?? 'بسماية'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.gold = false});
  final String text;
  final bool gold;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: gold
          ? const Color(0xFFE8B839)
          : Theme.of(context).colorScheme.surface.withValues(alpha: .92),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
      ),
    ),
  );
}

class _MarketEmpty extends StatelessWidget {
  const _MarketEmpty({
    required this.icon,
    required this.title,
    required this.action,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    ),
  );
}
