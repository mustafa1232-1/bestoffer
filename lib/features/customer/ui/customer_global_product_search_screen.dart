import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/i18n/locale_text.dart';
import '../../../core/media/cached_app_image.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/utils/parsers.dart';
import '../../../core/widgets/loading_skeletons.dart';
import '../../auth/state/auth_controller.dart';
import '../../behavior/data/behavior_api.dart';
import '../../merchants/models/merchant_model.dart';
import '../../merchants/state/merchants_controller.dart';
import '../../merchants/ui/merchant_products_screen.dart';
import '../../orders/state/cart_controller.dart';
import '../../orders/ui/cart_screen.dart';
import '../../products/models/product_model.dart';
import '../../products/ui/product_summary_card.dart';
import '../../products/ui/product_variant_picker_sheet.dart';
import '../../products/utils/product_variant_label_set.dart';
import '../../search/data/catalog_search_api.dart';
import '../../search/logic/arabic_normalize.dart';

/// SharedPreferences key holding the customer's last searches (newest first).
const String kRecentCatalogSearchesKey = 'maslaki.search.recent.v1';
const int _kMaxRecentSearches = 10;
const Duration _kSuggestDebounce = Duration(milliseconds: 150);
const int _kSearchPageSize = 24;

enum _SearchView { idle, suggesting, results }

/// Product search across every store: live suggestions while typing, then
/// ranked products with their store and a direct add-to-cart control.
class CustomerGlobalProductSearchScreen extends ConsumerStatefulWidget {
  final String? initialQuery;

  const CustomerGlobalProductSearchScreen({super.key, this.initialQuery});

  @override
  ConsumerState<CustomerGlobalProductSearchScreen> createState() =>
      _CustomerGlobalProductSearchScreenState();
}

class _CustomerGlobalProductSearchScreenState
    extends ConsumerState<CustomerGlobalProductSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _resultsScroll = ScrollController();

  _SearchView _view = _SearchView.idle;

  // Live suggestions.
  Timer? _debounceTimer;
  CancelToken? _suggestCancel;
  int _suggestSeq = 0;
  bool _suggestLoading = false;
  List<CatalogSuggestion> _suggestions = const [];

  // Idle state.
  List<CatalogSuggestion> _popular = const [];
  List<String> _recent = const [];

  // Full results.
  CancelToken? _searchCancel;
  int _searchSeq = 0;
  String _submittedQuery = '';
  String? _correctedQuery;
  String? _didYouMean;
  int? _total;
  List<CatalogSearchStore> _stores = const [];
  List<Map<String, dynamic>> _items = const [];
  int? _nextOffset;
  bool _loading = false;
  bool _loadingMore = false;
  bool _loadMoreFailed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _resultsScroll.addListener(_onResultsScroll);
    unawaited(_loadRecent());
    unawaited(_loadPopular());
    final initial = widget.initialQuery?.trim() ?? '';
    if (initial.isNotEmpty) {
      _searchCtrl.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_submit(initial, source: 'initial'));
      });
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _suggestCancel?.cancel();
    _searchCancel?.cancel();
    _resultsScroll.removeListener(_onResultsScroll);
    _resultsScroll.dispose();
    _searchFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  CatalogSearchApi get _api => ref.read(catalogSearchApiProvider);

  bool get _canCustomerActions {
    final auth = ref.read(authControllerProvider);
    return !auth.isBackoffice && !auth.isOwner && !auth.isDelivery;
  }

  void _track(
    String eventName, {
    required String action,
    String? entityType,
    int? entityId,
    Map<String, dynamic>? metadata,
  }) {
    // Fire-and-forget: analytics never blocks or breaks the search flow.
    try {
      unawaited(
        ref
            .read(behaviorApiProvider)
            .trackEvent(
              eventName: eventName,
              category: 'search',
              action: action,
              entityType: entityType,
              entityId: entityId,
              metadata: metadata,
            )
            .catchError((_) {}),
      );
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Recent + popular
  // ---------------------------------------------------------------------------

  Future<void> _loadRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(kRecentCatalogSearchesKey) ?? const [];
      if (!mounted) return;
      setState(() {
        _recent = stored
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .take(_kMaxRecentSearches)
            .toList(growable: false);
      });
    } catch (_) {
      // Recent searches are a convenience only.
    }
  }

  Future<void> _persistRecent(List<String> values) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (values.isEmpty) {
        await prefs.remove(kRecentCatalogSearchesKey);
      } else {
        await prefs.setStringList(kRecentCatalogSearchesKey, values);
      }
    } catch (_) {}
  }

  void _rememberSearch(String query) {
    final normalized = normalizeArabic(query);
    if (normalized.isEmpty) return;
    final next = <String>[
      query,
      ..._recent.where((entry) => normalizeArabic(entry) != normalized),
    ].take(_kMaxRecentSearches).toList(growable: false);
    setState(() => _recent = next);
    unawaited(_persistRecent(next));
  }

  void _removeRecent(String query) {
    final next = _recent.where((e) => e != query).toList(growable: false);
    setState(() => _recent = next);
    unawaited(_persistRecent(next));
  }

  void _clearRecent() {
    setState(() => _recent = const []);
    unawaited(_persistRecent(const []));
  }

  Future<void> _loadPopular() async {
    try {
      final items = await _api.suggest('', limit: 10);
      if (!mounted) return;
      setState(() => _popular = items);
    } catch (_) {
      // Popular suggestions are optional.
    }
  }

  // ---------------------------------------------------------------------------
  // Live suggestions
  // ---------------------------------------------------------------------------

  void _onQueryChanged(String value) {
    final query = value.trim();
    _debounceTimer?.cancel();
    if (query.isEmpty) {
      _suggestCancel?.cancel();
      _suggestSeq++;
      setState(() {
        _view = _SearchView.idle;
        _suggestions = const [];
        _suggestLoading = false;
      });
      return;
    }
    setState(() => _view = _SearchView.suggesting);
    _debounceTimer = Timer(_kSuggestDebounce, () => _fetchSuggestions(query));
  }

  Future<void> _fetchSuggestions(String query) async {
    _suggestCancel?.cancel();
    final token = CancelToken();
    _suggestCancel = token;
    final seq = ++_suggestSeq;
    setState(() => _suggestLoading = true);
    try {
      final items = await _api.suggest(query, cancelToken: token);
      if (!mounted || seq != _suggestSeq) return;
      setState(() {
        _suggestions = items;
        _suggestLoading = false;
      });
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) return;
      if (!mounted || seq != _suggestSeq) return;
      setState(() {
        _suggestions = const [];
        _suggestLoading = false;
      });
    }
  }

  void _fillQuery(String text) {
    _searchCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _searchFocus.requestFocus();
    _onQueryChanged(text);
  }

  void _clearQuery() {
    _searchCtrl.clear();
    _onQueryChanged('');
    _searchFocus.requestFocus();
  }

  void _onFieldTap() {
    if (_view != _SearchView.results) return;
    final text = _searchCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() => _view = _SearchView.suggesting);
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_kSuggestDebounce, () => _fetchSuggestions(text));
  }

  Future<void> _onSuggestionTap(CatalogSuggestion suggestion) async {
    _track(
      'search.suggestion_tap',
      action: 'suggestion_tap',
      entityType: suggestion.kind == CatalogSuggestionKind.store
          ? 'merchant'
          : null,
      entityId: suggestion.merchantId,
      metadata: {
        'query': _searchCtrl.text.trim(),
        'text': suggestion.text,
        'kind': suggestion.kind.name,
      },
    );
    if (suggestion.kind == CatalogSuggestionKind.store &&
        (suggestion.merchantId ?? 0) > 0) {
      await _openStoreById(suggestion.merchantId!);
      return;
    }
    await _submit(suggestion.text, source: suggestion.kind.name);
  }

  // ---------------------------------------------------------------------------
  // Full search
  // ---------------------------------------------------------------------------

  Future<void> _submit(String raw, {String source = 'keyboard'}) async {
    final query = raw.trim();
    if (query.isEmpty) return;
    _debounceTimer?.cancel();
    _suggestCancel?.cancel();
    _suggestSeq++;
    if (_searchCtrl.text != query) {
      _searchCtrl.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    _searchFocus.unfocus();
    _rememberSearch(query);
    setState(() {
      _view = _SearchView.results;
      _suggestLoading = false;
    });
    await _runSearch(query, source: source);
  }

  Future<void> _runSearch(
    String query, {
    bool silent = false,
    String source = 'keyboard',
  }) async {
    _searchCancel?.cancel();
    final token = CancelToken();
    _searchCancel = token;
    final seq = ++_searchSeq;
    setState(() {
      _submittedQuery = query;
      _error = null;
      _loadMoreFailed = false;
      _loadingMore = false;
      if (!silent) {
        _loading = true;
        _items = const [];
        _stores = const [];
        _nextOffset = null;
        _total = null;
        _correctedQuery = null;
        _didYouMean = null;
      }
    });
    if (!silent && _resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    try {
      final page = await _api.searchProducts(
        query,
        offset: 0,
        limit: _kSearchPageSize,
        cancelToken: token,
      );
      if (!mounted || seq != _searchSeq) return;
      final items = _dedupe(const [], page.items);
      setState(() {
        _items = items;
        _stores = page.stores;
        _correctedQuery = page.correctedQuery;
        _didYouMean = page.didYouMean;
        _total = page.total;
        _nextOffset = _sanitizeNextOffset(page.nextOffset, 0);
        _loading = false;
      });
      _track(
        'search.submit',
        action: 'submit',
        metadata: {
          'query': query,
          'resultsCount': page.total ?? items.length,
          'source': source,
          if (page.correctedQuery != null)
            'correctedQuery': page.correctedQuery,
        },
      );
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) return;
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _loading = false;
        _error = context.lt(
          ar: 'تعذر تنفيذ البحث الآن، تحقق من الاتصال وحاول مرة أخرى.',
          en: 'Search failed. Check your connection and try again.',
        );
      });
    }
  }

  int? _sanitizeNextOffset(int? next, int currentOffset) {
    if (next == null || next <= currentOffset) return null;
    return next;
  }

  List<Map<String, dynamic>> _dedupe(
    List<Map<String, dynamic>> existing,
    List<Map<String, dynamic>> incoming,
  ) {
    final seen = existing.map(_itemKey).toSet();
    final out = [...existing];
    for (final item in incoming) {
      if (seen.add(_itemKey(item))) out.add(item);
    }
    return out;
  }

  String _itemKey(Map<String, dynamic> item) =>
      '${_merchantIdOf(item)}:${item['productId'] ?? item['id']}';

  void _onResultsScroll() {
    // Only the footer retry button retries a failed page.
    if (_loadMoreFailed) return;
    if (_resultsScroll.positions.length != 1) return;
    if (_resultsScroll.position.extentAfter < 600) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadMore() async {
    final offset = _nextOffset;
    if (_loading || _loadingMore || offset == null) return;
    if (_submittedQuery.isEmpty) return;
    final seq = _searchSeq;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      final page = await _api.searchProducts(
        _correctedQuery ?? _submittedQuery,
        offset: offset,
        limit: _kSearchPageSize,
        cancelToken: _searchCancel,
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _items = _dedupe(_items, page.items);
        _nextOffset = _sanitizeNextOffset(page.nextOffset, offset);
        _loadingMore = false;
      });
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) return;
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _loadingMore = false;
        _loadMoreFailed = true;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Item mapping
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _merchantMapOf(Map<String, dynamic> item) {
    final raw = item['merchant'];
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  int _merchantIdOf(Map<String, dynamic> item) {
    final merchant = _merchantMapOf(item);
    return parseInt(
      merchant['id'] ?? item['merchantId'] ?? item['merchant_id'],
    );
  }

  ProductModel _toProduct(Map<String, dynamic> item) {
    final merchantId = _merchantIdOf(item);
    final payload = <String, dynamic>{
      ...item,
      'id': item['productId'] ?? item['id'],
      'merchant_id': merchantId,
      'merchantId': merchantId,
      'category_id': item['categoryId'] ?? item['category_id'],
      'categoryId': item['categoryId'] ?? item['category_id'],
      'image_url': item['imageUrl'] ?? item['image_url'],
      'discounted_price':
          item['discountedPrice'] ??
          item['discounted_price'] ??
          item['finalPrice'],
      'discountedPrice':
          item['discountedPrice'] ??
          item['discounted_price'] ??
          item['finalPrice'],
      'free_delivery': item['freeDelivery'] ?? item['free_delivery'] ?? false,
      'freeDelivery': item['freeDelivery'] ?? item['free_delivery'] ?? false,
      'requires_prescription':
          item['requiresPrescription'] ??
          item['requires_prescription'] ??
          false,
      'requiresPrescription':
          item['requiresPrescription'] ??
          item['requires_prescription'] ??
          false,
      'requires_review':
          item['requiresReview'] ?? item['requires_review'] ?? false,
      'requiresReview':
          item['requiresReview'] ?? item['requires_review'] ?? false,
      'attributes': item['attributes'] ?? const [],
      'summaryAttributes':
          item['summaryAttributes'] ??
          item['summary_attributes'] ??
          item['attributes'] ??
          const [],
      'variantGroups':
          item['variantGroups'] ?? item['variant_groups'] ?? const [],
      'media': item['media'] ?? const [],
      'primaryMedia': item['primaryMedia'] ?? item['primary_media'],
      'hasVariants': item['hasVariants'] ?? item['has_variants'],
      'metadata_json':
          item['metadata_json'] ?? item['metadataJson'] ?? const {},
    };
    return ProductModel.fromJson(payload);
  }

  MerchantModel _toMerchant(Map<String, dynamic> item) {
    final merchant = _merchantMapOf(item);
    return MerchantModel.fromJson({
      ...merchant,
      'id': _merchantIdOf(item),
      'name': parseString(
        merchant['name'] ?? item['merchantName'],
        fallback: 'متجر',
      ),
      'type': parseString(merchant['type'], fallback: 'market'),
      'activityType':
          merchant['activityType'] ??
          merchant['activity_type'] ??
          item['activityType'],
      'isOpen': parseBool(
        merchant['isOpen'] ?? merchant['is_open'] ?? item['isOpen'],
        fallback: true,
      ),
      'supportsPharmacyWorkflow': parseBool(
        merchant['supportsPharmacyWorkflow'] ??
            merchant['supports_pharmacy_workflow'] ??
            item['supportsPharmacyWorkflow'],
      ),
      'hasDiscountOffer': false,
      'hasFreeDeliveryOffer': parseBool(item['freeDelivery']),
      'supportsChat': parseBool(merchant['supportsChat']),
      'supportsAttachments': parseBool(merchant['supportsAttachments']),
      'isVerified': parseBool(merchant['isVerified']),
    });
  }

  double _finalPriceOf(Map<String, dynamic> item, ProductModel product) {
    final raw = tryParseLocalizedDouble(item['finalPrice']);
    if (raw != null && raw > 0) return raw;
    return product.hasDiscount ? product.discountedPrice! : product.price;
  }

  // ---------------------------------------------------------------------------
  // Navigation + cart
  // ---------------------------------------------------------------------------

  Future<void> _openProduct(Map<String, dynamic> item) async {
    final merchant = _toMerchant(item);
    if (merchant.id <= 0) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MerchantProductsScreen(
          merchant: merchant,
          initialCategoryId: parseNullableInt(item['categoryId']),
          initialProductId: parseNullableInt(item['productId'] ?? item['id']),
        ),
      ),
    );
  }

  Future<void> _openStoreById(int merchantId, {MerchantModel? fallback}) async {
    MerchantModel? merchant;
    try {
      final raw = await ref.read(merchantsApiProvider).getById(merchantId);
      merchant = MerchantModel.fromJson(raw);
    } catch (_) {
      merchant = fallback;
    }
    if (!mounted) return;
    if (merchant == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            context.lt(
              ar: 'تعذر فتح المتجر حالياً',
              en: 'Could not open the store right now',
            ),
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MerchantProductsScreen(merchant: merchant!),
      ),
    );
  }

  Future<void> _openStore(CatalogSearchStore store) {
    return _openStoreById(
      store.id,
      fallback: MerchantModel(
        id: store.id,
        name: store.name,
        type: 'market',
        activityType: store.activityType ?? 'market',
        imageUrl: store.imageUrl,
        logoUrl: store.logoUrl,
        isOpen: store.isOpen,
        hasDiscountOffer: false,
        hasFreeDeliveryOffer: false,
      ),
    );
  }

  Future<void> _openCart() async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CartScreen()));
  }

  void _showStoreLimitSnack() {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss);
    messenger.showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('يمكنك الطلب من 6 متاجر كحد أقصى في السلة الواحدة.'),
      ),
    );
  }

  Future<void> _addToCart(Map<String, dynamic> item) async {
    if (!_canCustomerActions) return;
    final product = _toProduct(item);
    final merchant = _toMerchant(item);
    if (merchant.id <= 0 || !merchant.isOpen) return;
    if (merchant.supportsPharmacyWorkflow &&
        product.requiresPharmacyConversation) {
      await _openProduct(item);
      return;
    }

    var variantSelections = const <Map<String, dynamic>>[];
    int? variantId;
    if (product.hasVariants) {
      final variantLabels = productVariantLabelsForCatalogType(merchant.type);
      final seeded = ProductSummaryCardData.fromProduct(
        product,
        locale: Localizations.localeOf(context),
        colorGroupLabelAr: variantLabels.colorLabelAr,
        colorGroupLabelEn: variantLabels.colorLabelEn,
        sizeGroupLabelAr: variantLabels.sizeLabelAr,
        sizeGroupLabelEn: variantLabels.sizeLabelEn,
      ).resolveSelection();
      final picked = await showProductVariantPickerSheet(
        context,
        product: product,
        initialSelections: seeded.selectedVariantSelections,
        colorGroupLabelAr: variantLabels.colorLabelAr,
        colorGroupLabelEn: variantLabels.colorLabelEn,
        sizeGroupLabelAr: variantLabels.sizeLabelAr,
        sizeGroupLabelEn: variantLabels.sizeLabelEn,
        unavailablePromptAr: variantLabels.unavailablePromptAr,
        unavailablePromptEn: variantLabels.unavailablePromptEn,
      );
      if (!mounted || picked == null) return;
      variantSelections = picked;
      variantId =
          product.variantForSelectionEntries(picked)?.id ?? seeded.variantId;
    }

    final status = ref
        .read(cartControllerProvider.notifier)
        .addItem(
          product: product,
          merchantId: merchant.id,
          merchantName: merchant.name,
          selectedVariantId: variantId,
          selectedVariantSelections: variantSelections,
        );
    if (!mounted) return;
    if (status == CartAddStatus.storeLimitExceeded) {
      _showStoreLimitSnack();
      return;
    }
    HapticFeedback.selectionClick();
    _track(
      'search.add_to_cart',
      action: 'add_to_cart',
      entityType: 'product',
      entityId: product.id,
      metadata: {
        'query': _submittedQuery,
        'merchantId': merchant.id,
        'hasVariants': product.hasVariants,
      },
    );
    if (product.hasVariants) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss);
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          content: Text(
            context.lt(
              ar: 'تمت إضافة ${product.name} إلى السلة',
              en: '${product.name} was added to the cart',
            ),
          ),
        ),
      );
    }
  }

  void _decrement(Map<String, dynamic> item) {
    final product = _toProduct(item);
    ref
        .read(cartControllerProvider.notifier)
        .decrementItem(product.id, merchantId: _merchantIdOf(item));
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final cart = ref.watch(cartControllerProvider);
    final canAct = _canCustomerActions;
    final showCartBar = canAct && cart.totalItems > 0;

    final backToResults =
        _view == _SearchView.suggesting && _submittedQuery.isNotEmpty;
    return PopScope(
      canPop: !backToResults,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !backToResults) return;
        _restoreResultsView();
      },
      child: Scaffold(
        backgroundColor: tokens.backgroundPrimary,
        bottomNavigationBar: showCartBar ? _buildCartBar(cart) : null,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: KeyedSubtree(
                    key: ValueKey(_view),
                    child: switch (_view) {
                      _SearchView.idle => _buildIdle(),
                      _SearchView.suggesting => _buildSuggestions(),
                      _SearchView.results => _buildResults(cart, canAct),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _restoreResultsView() {
    _searchCtrl.text = _submittedQuery;
    _searchFocus.unfocus();
    setState(() => _view = _SearchView.results);
  }

  Widget _buildHeader() {
    final tokens = context.maslakiTokens;
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      child: Row(
        children: [
          if (canPop)
            IconButton(
              key: const Key('catalog_search_back'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () {
                if (_view == _SearchView.suggesting &&
                    _submittedQuery.isNotEmpty) {
                  _restoreResultsView();
                  return;
                }
                Navigator.of(context).maybePop();
              },
              icon: Icon(Icons.arrow_back_rounded, color: tokens.textPrimary),
            )
          else
            const SizedBox(width: 4),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: tokens.cardPrimary,
                border: Border.all(
                  color: tokens.primaryAccent.withValues(alpha: 0.35),
                ),
              ),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchCtrl,
                builder: (context, value, _) {
                  return TextField(
                    key: const Key('catalog_search_field'),
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    autofocus: (widget.initialQuery ?? '').trim().isEmpty,
                    textInputAction: TextInputAction.search,
                    cursorColor: tokens.primaryAccent,
                    maxLength: 80,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    onChanged: _onQueryChanged,
                    onSubmitted: (text) => _submit(text),
                    onTap: _onFieldTap,
                    decoration: InputDecoration(
                      counterText: '',
                      border: InputBorder.none,
                      isDense: true,
                      hintText: context.lt(
                        ar: 'ابحث عن أي منتج… جبن، حليب، رز',
                        en: 'Search any product… cheese, milk, rice',
                      ),
                      hintStyle: TextStyle(
                        color: tokens.textMuted,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: tokens.primaryAccent,
                      ),
                      suffixIcon: value.text.isEmpty
                          ? null
                          : IconButton(
                              key: const Key('catalog_search_clear'),
                              tooltip: context.lt(ar: 'مسح', en: 'Clear'),
                              onPressed: _clearQuery,
                              icon: Icon(
                                Icons.close_rounded,
                                color: tokens.textMuted,
                              ),
                            ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Idle: recent + popular ----------------------------------------------

  Widget _buildIdle() {
    final tokens = context.maslakiTokens;
    final hasRecent = _recent.isNotEmpty;
    final hasPopular = _popular.isNotEmpty;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (hasRecent) ...[
          _SectionHeader(
            title: context.lt(
              ar: 'عمليات البحث الأخيرة',
              en: 'Recent searches',
            ),
            actionLabel: context.lt(ar: 'مسح', en: 'Clear'),
            onAction: _clearRecent,
          ),
          for (final entry in _recent)
            _RecentRow(
              key: ValueKey('recent_$entry'),
              text: entry,
              onTap: () => _submit(entry, source: 'recent'),
              onFill: () => _fillQuery(entry),
              onRemove: () => _removeRecent(entry),
            ),
          const SizedBox(height: 16),
        ],
        if (hasPopular) ...[
          _SectionHeader(
            title: context.lt(ar: 'الأكثر طلباً', en: 'Popular right now'),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in _popular)
                ActionChip(
                  avatar: Icon(
                    Icons.trending_up_rounded,
                    size: 18,
                    color: tokens.primaryAccent,
                  ),
                  label: Text(item.text),
                  backgroundColor: tokens.cardPrimary,
                  side: BorderSide(color: tokens.borderSubtle),
                  labelStyle: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  onPressed: () => _onSuggestionTap(item),
                ),
            ],
          ),
        ],
        if (!hasRecent && !hasPopular)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: _EmptyHint(
              icon: Icons.manage_search_rounded,
              title: context.lt(
                ar: 'ابحث في كل المتاجر مرة واحدة',
                en: 'Search every store at once',
              ),
              subtitle: context.lt(
                ar: 'اكتب اسم المنتج وسنريك من أي متجر تطلبه وبأي سعر.',
                en: 'Type a product and see which store has it and at what price.',
              ),
            ),
          ),
      ],
    );
  }

  // ---- Suggestions ----------------------------------------------------------

  Widget _buildSuggestions() {
    final tokens = context.maslakiTokens;
    final query = _searchCtrl.text.trim();
    return Column(
      children: [
        SizedBox(
          height: 2,
          child: _suggestLoading
              ? LinearProgressIndicator(
                  minHeight: 2,
                  color: tokens.primaryAccent,
                  backgroundColor: Colors.transparent,
                )
              : null,
        ),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (query.isNotEmpty)
                _SuggestionRow(
                  key: const Key('catalog_search_submit_row'),
                  icon: Icons.search_rounded,
                  title: Text(
                    context.lt(
                      ar: 'ابحث عن «$query»',
                      en: 'Search for “$query”',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.primaryAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  onTap: () => _submit(query),
                ),
              for (final suggestion in _suggestions)
                _SuggestionRow(
                  key: ValueKey(
                    'suggestion_${suggestion.kind.name}_${suggestion.text}_${suggestion.merchantId ?? ''}',
                  ),
                  icon: _suggestionIcon(suggestion.kind),
                  imageUrl: suggestion.kind == CatalogSuggestionKind.product
                      ? suggestion.imageUrl
                      : null,
                  title: _HighlightedText(
                    text: suggestion.text,
                    query: query,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                    highlightStyle: const TextStyle(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  subtitle: _suggestionSubtitle(suggestion),
                  onTap: () => _onSuggestionTap(suggestion),
                  onFill: suggestion.kind == CatalogSuggestionKind.store
                      ? null
                      : () => _fillQuery(suggestion.text),
                ),
              if (!_suggestLoading && _suggestions.isEmpty && query.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Text(
                    context.lt(
                      ar: 'اضغط بحث لعرض كل النتائج',
                      en: 'Press search to see all results',
                    ),
                    style: TextStyle(color: tokens.textMuted, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  IconData _suggestionIcon(CatalogSuggestionKind kind) {
    switch (kind) {
      case CatalogSuggestionKind.category:
        return Icons.category_outlined;
      case CatalogSuggestionKind.store:
        return Icons.storefront_outlined;
      case CatalogSuggestionKind.popular:
        return Icons.trending_up_rounded;
      case CatalogSuggestionKind.product:
        return Icons.shopping_basket_outlined;
    }
  }

  String? _suggestionSubtitle(CatalogSuggestion s) {
    final parts = <String>[];
    switch (s.kind) {
      case CatalogSuggestionKind.store:
        parts.add(context.lt(ar: 'متجر', en: 'Store'));
      case CatalogSuggestionKind.category:
        parts.add(context.lt(ar: 'قسم', en: 'Category'));
        if (s.storesCount > 0) parts.add(_storesCountLabel(s.storesCount));
      case CatalogSuggestionKind.product:
      case CatalogSuggestionKind.popular:
        if (s.storesCount > 1) {
          parts.add(_storesCountLabel(s.storesCount));
        } else if ((s.merchantName ?? '').trim().isNotEmpty) {
          parts.add(s.merchantName!.trim());
        }
        final price = s.minPrice;
        if (price != null && price > 0) {
          parts.add(
            s.storesCount > 1
                ? context.lt(
                    ar: 'من ${formatIqd(price)}',
                    en: 'from ${formatIqd(price)}',
                  )
                : formatIqd(price),
          );
        }
    }
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }

  String _storesCountLabel(int count) {
    if (count == 1) return context.lt(ar: 'في متجر واحد', en: 'In 1 store');
    if (count == 2) return context.lt(ar: 'في متجرين', en: 'In 2 stores');
    return context.lt(ar: 'في $count متاجر', en: 'In $count stores');
  }

  // ---- Results ---------------------------------------------------------------

  Widget _buildResults(CartState cart, bool canAct) {
    final tokens = context.maslakiTokens;
    if (_loading && _items.isEmpty) {
      return ListView(
        key: const Key('catalog_search_loading'),
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: List.generate(6, (_) => const ProductRowSkeleton()),
      );
    }
    if (_error != null && _items.isEmpty) {
      return MaslakiErrorRetry(
        message: _error!,
        onRetry: () => _runSearch(_submittedQuery),
      );
    }

    final slivers = <Widget>[];
    final corrected = _correctedQuery;
    if (corrected != null && _items.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.primaryAccent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_fix_high_rounded,
                    size: 18,
                    color: tokens.primaryAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.lt(
                        ar: 'لم نجد «$_submittedQuery»، هذه نتائج «$corrected»',
                        en: 'No results for “$_submittedQuery”. Showing “$corrected”.',
                      ),
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_stores.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: _SectionHeader(
              title: context.lt(ar: 'متاجر', en: 'Stores'),
            ),
          ),
        ),
      );
      slivers.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: (MediaQuery.textScalerOf(context).scale(14) + 34).clamp(
              48.0,
              96.0,
            ),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _stores.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final store = _stores[index];
                return _StoreChip(
                  key: ValueKey('search_store_${store.id}'),
                  store: store,
                  onTap: () => _openStore(store),
                );
              },
            ),
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      slivers.add(
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            child: _buildEmptyResults(),
          ),
        ),
      );
    } else {
      final total = _total ?? _items.length;
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Text(
              context.lt(
                ar: '$total نتيجة لـ «${corrected ?? _submittedQuery}»',
                en: '$total results for “${corrected ?? _submittedQuery}”',
              ),
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
      final highlightQuery = corrected ?? _submittedQuery;
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = _items[index];
              final product = _toProduct(item);
              final merchant = _toMerchant(item);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchResultRow(
                  key: ValueKey('search_result_${_itemKey(item)}'),
                  product: product,
                  merchant: merchant,
                  finalPrice: _finalPriceOf(item, product),
                  query: highlightQuery,
                  quantityInCart: _quantityInCart(cart, product, merchant),
                  canAct: canAct,
                  onTap: () => _openProduct(item),
                  onAdd: () => _addToCart(item),
                  onDecrement: () => _decrement(item),
                ),
              );
            }, childCount: _items.length),
          ),
        ),
      );
      slivers.add(SliverToBoxAdapter(child: _buildListFooter()));
    }

    return RefreshIndicator(
      onRefresh: () => _runSearch(_submittedQuery, silent: true),
      child: CustomScrollView(
        key: const Key('catalog_search_results'),
        controller: _resultsScroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: slivers,
      ),
    );
  }

  int _quantityInCart(
    CartState cart,
    ProductModel product,
    MerchantModel merchant,
  ) {
    var count = 0;
    for (final entry in cart.items) {
      if (entry.product.id != product.id) continue;
      if (entry.merchantId != merchant.id) continue;
      if (!product.hasVariants &&
          (entry.selectedVariantId != null ||
              entry.selectedModifiers.isNotEmpty)) {
        continue;
      }
      count += entry.quantity;
    }
    return count;
  }

  Widget _buildListFooter() {
    final tokens = context.maslakiTokens;
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }
    if (_loadMoreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextButton.icon(
            onPressed: _loadMore,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(
              context.lt(ar: 'تعذر تحميل المزيد، أعد المحاولة', en: 'Retry'),
            ),
          ),
        ),
      );
    }
    if (_nextOffset == null && _items.length > 6) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        child: Center(
          child: Text(
            context.lt(ar: 'وصلت إلى نهاية النتائج', en: 'End of results'),
            style: TextStyle(color: tokens.textMuted, fontSize: 12),
          ),
        ),
      );
    }
    return const SizedBox(height: 28);
  }

  Widget _buildEmptyResults() {
    final tokens = context.maslakiTokens;
    final suggestion = _didYouMean;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _EmptyHint(
          icon: Icons.search_off_rounded,
          title: context.lt(
            ar: 'لا توجد منتجات لـ «$_submittedQuery»',
            en: 'No products for “$_submittedQuery”',
          ),
          subtitle: context.lt(
            ar: 'جرّب كلمة أقصر أو اسماً آخر للمنتج، مثل «جبن» بدل «جبنة بيضاء».',
            en: 'Try a shorter word or another name for the product.',
          ),
        ),
        if (suggestion != null) ...[
          const SizedBox(height: 16),
          InkWell(
            key: const Key('catalog_search_did_you_mean'),
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              _track(
                'search.suggestion_tap',
                action: 'did_you_mean',
                metadata: {'query': _submittedQuery, 'text': suggestion},
              );
              _submit(suggestion, source: 'did_you_mean');
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: context.lt(ar: 'هل تقصد: ', en: 'Did you mean: '),
                    ),
                    TextSpan(
                      text: suggestion,
                      style: TextStyle(
                        color: tokens.primaryAccent,
                        fontWeight: FontWeight.w900,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    TextSpan(
                      text: context.lt(ar: '؟', en: '?'),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens.textPrimary, fontSize: 15),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCartBar(CartState cart) {
    final tokens = context.maslakiTokens;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: MaslakiCard(
          key: const Key('catalog_search_cart_bar'),
          radius: 20,
          backgroundColor: tokens.surfacePrimary,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.shopping_cart_rounded,
                      color: tokens.primaryAccent,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${cart.totalItems}',
                      style: TextStyle(
                        color: tokens.primaryAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.lt(
                    ar: '${formatIqd(cart.total)} الإجمالي',
                    en: 'Total ${formatIqd(cart.total)}',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tokens.textSecondary, fontSize: 13),
                ),
              ),
              SizedBox(
                width: 124,
                child: MaslakiPrimaryButton(
                  label: context.lt(ar: 'عرض السلة', en: 'View cart'),
                  onPressed: _openCart,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Widgets
// -----------------------------------------------------------------------------

/// Text with the parts matching [query] (Arabic-normalized) in bold.
class _HighlightedText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle style;
  final TextStyle highlightStyle;
  final int maxLines;

  const _HighlightedText({
    required this.text,
    required this.query,
    required this.style,
    required this.highlightStyle,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final ranges = arabicMatchRanges(text, query);
    if (ranges.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      if (range.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, range.start)));
      }
      // Colour only: a weight change splits the Arabic shaping run and
      // breaks letter joining at the boundary ("جب|ن").
      spans.add(
        TextSpan(
          text: text.substring(range.start, range.end),
          style: TextStyle(
            color: highlightStyle.color ?? context.maslakiTokens.primaryAccent,
            backgroundColor: highlightStyle.backgroundColor,
          ),
        ),
      );
      cursor = range.end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _SectionHeader({required this.title, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: tokens.primaryAccent,
            ),
            child: Text(actionLabel!),
          ),
      ],
    );
  }
}

class _RecentRow extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final VoidCallback onFill;
  final VoidCallback onRemove;

  const _RecentRow({
    super.key,
    required this.text,
    required this.onTap,
    required this.onFill,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(Icons.history_rounded, color: tokens.textMuted, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tokens.textPrimary, fontSize: 15),
              ),
            ),
            IconButton(
              tooltip: context.lt(ar: 'تعديل', en: 'Edit'),
              visualDensity: VisualDensity.compact,
              onPressed: onFill,
              icon: Icon(
                Icons.north_west_rounded,
                color: tokens.textMuted,
                size: 18,
              ),
            ),
            IconButton(
              tooltip: context.lt(ar: 'حذف', en: 'Remove'),
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: Icon(
                Icons.close_rounded,
                color: tokens.textMuted,
                size: 18,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  final IconData icon;
  final String? imageUrl;
  final Widget title;
  final String? subtitle;
  final VoidCallback onTap;
  final VoidCallback? onFill;

  const _SuggestionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.imageUrl,
    this.subtitle,
    this.onFill,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final url = (imageUrl ?? '').trim();
    final leading = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: tokens.primaryAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? Icon(icon, color: tokens.primaryAccent, size: 20)
          : CachedAppImage(
              imageUrl: url,
              width: 40,
              height: 40,
              fit: BoxFit.cover,
              memCacheWidth: 120,
              placeholder: (_, _) =>
                  Icon(icon, color: tokens.primaryAccent, size: 20),
              errorWidget: (_, _, _) =>
                  Icon(icon, color: tokens.primaryAccent, size: 20),
            ),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 8),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  title,
                  if ((subtitle ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tokens.textMuted, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            if (onFill != null)
              IconButton(
                tooltip: context.lt(ar: 'إكمال', en: 'Fill'),
                visualDensity: VisualDensity.compact,
                onPressed: onFill,
                icon: Icon(
                  Icons.north_west_rounded,
                  color: tokens.textMuted,
                  size: 18,
                ),
              )
            else
              const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }
}

class _StoreChip extends StatelessWidget {
  final CatalogSearchStore store;
  final VoidCallback onTap;

  const _StoreChip({super.key, required this.store, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final url = (store.displayImageUrl ?? '').trim();
    return Material(
      color: tokens.cardPrimary,
      shape: StadiumBorder(side: BorderSide(color: tokens.borderSubtle)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipOval(
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: url.isEmpty
                      ? ColoredBox(
                          color: tokens.primaryAccent.withValues(alpha: 0.1),
                          child: Icon(
                            Icons.storefront_rounded,
                            size: 18,
                            color: tokens.primaryAccent,
                          ),
                        )
                      : CachedAppImage(
                          imageUrl: url,
                          width: 30,
                          height: 30,
                          fit: BoxFit.cover,
                          memCacheWidth: 90,
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                store.name,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 6),
              _OpenDot(isOpen: store.isOpen),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenDot extends StatelessWidget {
  final bool isOpen;

  const _OpenDot({required this.isOpen});

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isOpen ? tokens.success : tokens.danger,
      ),
    );
  }
}

class _SearchResultRow extends StatelessWidget {
  final ProductModel product;
  final MerchantModel merchant;
  final double finalPrice;
  final String query;
  final int quantityInCart;
  final bool canAct;
  final VoidCallback onTap;
  final VoidCallback onAdd;
  final VoidCallback onDecrement;

  const _SearchResultRow({
    super.key,
    required this.product,
    required this.merchant,
    required this.finalPrice,
    required this.query,
    required this.quantityInCart,
    required this.canAct,
    required this.onTap,
    required this.onAdd,
    required this.onDecrement,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    final imageUrl = (product.displayImageUrl ?? '').trim();
    final showOldPrice = product.price > 0 && finalPrice < product.price;
    final discount = showOldPrice
        ? ((1 - finalPrice / product.price) * 100).round()
        : 0;
    final placeholder = ColoredBox(
      color: tokens.primaryAccent.withValues(alpha: 0.06),
      child: Icon(
        Icons.shopping_basket_outlined,
        color: tokens.primaryAccent.withValues(alpha: 0.6),
        size: 30,
      ),
    );

    return Material(
      color: tokens.cardPrimary,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 78,
                  height: 78,
                  child: imageUrl.isEmpty
                      ? placeholder
                      : CachedAppImage(
                          imageUrl: imageUrl,
                          width: 78,
                          height: 78,
                          fit: BoxFit.cover,
                          memCacheWidth: 234,
                          placeholder: (_, _) => placeholder,
                          errorWidget: (_, _, _) => placeholder,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _HighlightedText(
                      text: product.name,
                      query: query,
                      maxLines: 2,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                      highlightStyle: const TextStyle(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.storefront_outlined,
                          size: 14,
                          color: tokens.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            merchant.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _OpenDot(isOpen: merchant.isOpen),
                        if (!merchant.isOpen) ...[
                          const SizedBox(width: 4),
                          Text(
                            context.lt(ar: 'مغلق', en: 'Closed'),
                            style: TextStyle(
                              color: tokens.danger,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        Text(
                          formatIqd(finalPrice),
                          style: TextStyle(
                            color: tokens.primaryAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (showOldPrice)
                          Text(
                            formatIqd(product.price),
                            style: TextStyle(
                              color: tokens.textMuted,
                              fontSize: 12,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        if (discount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.danger.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '-$discount%',
                              style: TextStyle(
                                color: tokens.danger,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (product.hasVariants && quantityInCart > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        context.lt(
                          ar: 'في السلة: $quantityInCart',
                          en: 'In cart: $quantityInCart',
                        ),
                        style: TextStyle(
                          color: tokens.success,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (canAct) ...[const SizedBox(width: 8), _buildAction(context)],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAction(BuildContext context) {
    final tokens = context.maslakiTokens;
    final compactStyle = FilledButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      minimumSize: const Size(64, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    if (!merchant.isOpen) {
      return FilledButton(
        key: ValueKey('search_closed_${product.id}'),
        style: compactStyle,
        onPressed: null,
        child: Text(
          context.lt(ar: 'مغلق الآن', en: 'Closed now'),
          style: const TextStyle(fontSize: 12),
        ),
      );
    }
    if (merchant.supportsPharmacyWorkflow &&
        product.requiresPharmacyConversation) {
      return OutlinedButton(
        key: ValueKey('search_view_in_store_${product.id}'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(64, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: onTap,
        child: Text(
          context.lt(ar: 'عرض في المتجر', en: 'View in store'),
          style: const TextStyle(fontSize: 12),
        ),
      );
    }
    if (product.hasVariants) {
      return FilledButton.tonalIcon(
        key: ValueKey('search_add_${product.id}'),
        style: compactStyle,
        onPressed: onAdd,
        icon: const Icon(Icons.tune_rounded, size: 18),
        label: Text(context.lt(ar: 'اختر', en: 'Options')),
      );
    }
    if (quantityInCart <= 0) {
      return FilledButton.icon(
        key: ValueKey('search_add_${product.id}'),
        style: compactStyle,
        onPressed: onAdd,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: Text(context.lt(ar: 'إضافة', en: 'Add')),
      );
    }
    return Container(
      key: ValueKey('search_stepper_${product.id}'),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: tokens.primaryAccent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.primaryAccent.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepperButton(
            key: ValueKey('search_dec_${product.id}'),
            icon: quantityInCart == 1
                ? Icons.delete_outline_rounded
                : Icons.remove_rounded,
            tooltip: context.lt(ar: 'إنقاص', en: 'Decrease'),
            onPressed: onDecrement,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 22),
            child: Text(
              '$quantityInCart',
              key: ValueKey('search_qty_${product.id}'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.primaryAccent,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
          _StepperButton(
            key: ValueKey('search_inc_${product.id}'),
            icon: Icons.add_rounded,
            tooltip: context.lt(ar: 'زيادة', en: 'Increase'),
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _StepperButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      icon: Icon(icon, size: 18, color: tokens.primaryAccent),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.maslakiTokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 52,
          color: tokens.primaryAccent.withValues(alpha: 0.7),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textMuted, fontSize: 13, height: 1.4),
        ),
      ],
    );
  }
}
