import 'package:flutter/foundation.dart';

/// App Store (iPhone/iPad) content policy.
///
/// Apple review (Nov 2026) rejected the iOS build for:
/// - 1.4.3: tobacco, hookah and vape products.
/// - 5.1.1(ix): features that read as paid services for merchants/advertisers.
///
/// The iOS build therefore leaves out, on the client only:
/// - the community social network (feed, reels, stories, social profiles).
///   Private 1:1 chats stay: buyers use them to contact sellers.
/// - paid upgrades (car/property seller plans, premium membership) and the
///   open market listing promotion request: payments that come from sellers
///   or advertisers, not from customers paying for their own order.
/// - tobacco, hookah and vape discovery entries. The Maslaki Markets
///   storefront can show its regular catalog on request.
/// - the pharmacy section (prescriptions count as healthcare, a regulated
///   field under 5.1.1(ix)).
/// - online payment (FIB / ZainCash) at checkout: cash only for now.
///
/// Product decision 2026-12-03, on EVERY platform (Android, iOS, web): the
/// social network, jobs, real estate and cars sections, car/motorcycle
/// listings in the open market, and paid promotion of open market listings
/// are switched off. Flip the `k...Enabled` flags below to bring one back.
///
/// No backend rule changes.
@visibleForTesting
bool? debugIosStorePolicyOverride;

bool get iosStorePolicyActive {
  final override = debugIosStorePolicyOverride;
  if (override != null) return override;
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
}

// ---- Switched off on every platform (2026-12-03) --------------------------
const bool kSocialNetworkEnabled = false;
const bool kJobsEnabled = false;
const bool kRealEstateEnabled = false;
const bool kCarsEnabled = false;
const bool kOpenMarketPromotionEnabled = false;

/// Round icon shortcuts (shopping, taxi, services) under the home search bar.
/// The cards below already open each section.
const bool kHomeCategoryRailEnabled = false;

/// Tests of the switched-off features set this to true to run them as on.
@visibleForTesting
bool? debugSwitchedOffFeaturesOverride;

bool _on(bool flag) => debugSwitchedOffFeaturesOverride ?? flag;

/// Community feed, reels, stories, social profiles and friend requests.
/// Private 1:1 chats stay: buyers use them to contact sellers.
bool get socialNetworkHidden =>
    !_on(kSocialNetworkEnabled) || iosStorePolicyActive;

/// Paid upgrades only sell car/property seller plans and the social premium
/// membership, so they go when those features go (and always on iOS).
bool get paidUpgradesHidden =>
    iosStorePolicyActive ||
    (!_on(kCarsEnabled) &&
        !_on(kRealEstateEnabled) &&
        !_on(kSocialNetworkEnabled));

bool get jobsHidden => !_on(kJobsEnabled);
bool get realEstateHidden => !_on(kRealEstateEnabled);
bool get carsHidden => !_on(kCarsEnabled);

bool get homeCategoryRailHidden => !_on(kHomeCategoryRailEnabled);

bool get openMarketPromotionHidden =>
    !_on(kOpenMarketPromotionEnabled) || iosStorePolicyActive;

// ---- iOS only -------------------------------------------------------------
bool get pharmacyHidden => iosStorePolicyActive;

/// Medical services in the Maslaki Services catalog (home doctor visits,
/// nursing, home lab tests): healthcare, same 5.1.1(ix) reasoning as pharmacy.
bool get medicalServicesHidden => iosStorePolicyActive;

/// Online payment methods (FIB, ZainCash) at checkout. iOS offers cash only.
bool get onlinePaymentsHidden => iosStorePolicyActive;

/// "Become a service provider" sign-up entries (customer side).
bool get providerSignupHidden => iosStorePolicyActive;

/// True when a section (see `AppSectionKeys`) is switched off on this
/// platform.
bool isSectionHiddenByStorePolicy(String sectionKey) {
  switch (sectionKey.trim().toLowerCase()) {
    case 'community':
      return socialNetworkHidden;
    case 'jobs':
      return jobsHidden;
    case 'real_estate':
      return realEstateHidden;
    case 'cars':
      return carsHidden;
    case 'pharmacy':
      return pharmacyHidden;
    default:
      return false;
  }
}

const Set<String> _tobaccoCodes = <String>{
  'smoking_supplies',
  'smoking',
  'tobacco',
  'cigarettes',
  'cigarette',
  'vapes',
  'vape',
  'hookah',
  'hookahs',
  'hookahs_accessories',
  'electronic_hookahs',
  'shisha',
  'e-cigarettes',
  'ecigarettes',
};

/// Fields that hold a store activity / catalog / category code.
const List<String> _codeFields = <String>[
  'activityType',
  'activity_type',
  'catalogType',
  'catalog_type',
  'discoverySubcategory',
  'discovery_subcategory',
  'subcategoryCode',
  'subcategory_code',
  'categoryCode',
  'category_code',
  'storeActivity',
  'store_activity',
];

/// Fields that hold a human-readable name of a store, product or category.
const List<String> _nameFields = <String>[
  'name',
  'nameAr',
  'nameEn',
  'name_ar',
  'name_en',
  'title',
  'labelAr',
  'labelEn',
  'label_ar',
  'label_en',
  'displayNameAr',
  'displayNameEn',
  'display_name_ar',
  'display_name_en',
  'categoryName',
  'category_name',
  'productName',
  'product_name',
  'merchantName',
  'merchant_name',
];

/// Whole words (after Arabic normalisation) that mark tobacco content.
const Set<String> _tobaccoWords = <String>{
  // Arabic
  'سكائر', 'سكاير', 'سجائر', 'سجاير', 'سيكارة', 'سيكاره', 'سيجارة', 'سيجاره',
  'جكاير', 'جكارة', 'جكاره', 'جگاير', 'جگارة', 'سيجار', 'تبغ', 'تنباك',
  'معسل', 'نيكوتين', 'اركيلة', 'اركيله', 'اراكيل', 'نركيلة', 'نركيله',
  'ارگيلة', 'ارگيله', 'شيشة', 'شيشه', 'فيب', 'فيبات', 'فيبس',
  // English
  'cigarette', 'cigarettes', 'cigar', 'cigars', 'tobacco', 'nicotine',
  'vape', 'vapes', 'vaping', 'hookah', 'hookahs', 'shisha', 'narghile',
  'e-cigarette', 'e-cigarettes', 'ecigarette', 'e-liquid', 'eliquid',
};

String _normalizeArabic(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp('[ً-ْـ]'), '');
}

bool _textMentionsTobacco(String raw) {
  if (raw.isEmpty) return false;
  final tokens = _normalizeArabic(raw).split(RegExp(r'[^a-z0-9\-؀-ۿ]+'));
  for (var token in tokens) {
    if (token.isEmpty) continue;
    if (_tobaccoWords.contains(token)) return true;
    // Arabic prefixes: ال / و / ب / ل / وال / بال
    for (final prefix in const ['وال', 'بال', 'ال', 'و', 'ب', 'ل']) {
      if (token.length > prefix.length + 2 && token.startsWith(prefix)) {
        final stem = token.substring(prefix.length);
        if (_tobaccoWords.contains(stem)) return true;
      }
    }
  }
  return false;
}

bool _isTrue(dynamic value) =>
    value == true || '$value'.trim().toLowerCase() == 'true';

/// True when [item] is a pharmacy store, a pharmacy activity row or a
/// prescription product.
bool isPharmacyCatalogItem(Map<dynamic, dynamic> item) {
  for (final field in const ['activityType', 'activity_type']) {
    final value = item[field];
    if (value is String && value.trim().toLowerCase() == 'pharmacy') {
      return true;
    }
  }
  for (final field in const [
    'supportsPharmacyWorkflow',
    'supports_pharmacy_workflow',
    'requiresPrescription',
    'requires_prescription',
  ]) {
    if (_isTrue(item[field])) return true;
  }
  // Home store rails flag pharmacy stores with `pharmacy: true`.
  if (item['pharmacy'] == true &&
      (item.containsKey('name') || item.containsKey('id'))) {
    return true;
  }
  return false;
}

/// True when [item] must not appear in the iOS build.
bool isIosRestrictedCatalogItem(Map<dynamic, dynamic> item) =>
    isTobaccoCatalogItem(item) || isPharmacyCatalogItem(item);

/// True when [item] is a store, product or category for tobacco, hookah or
/// vapes.
bool isTobaccoCatalogItem(Map<dynamic, dynamic> item) {
  for (final field in _codeFields) {
    final value = item[field];
    if (value is String && _tobaccoCodes.contains(value.trim().toLowerCase())) {
      return true;
    }
  }
  final code = item['code'];
  if (code is String && _tobaccoCodes.contains(code.trim().toLowerCase())) {
    // Store activity / discovery subcategory rows carry their key in `code`.
    if (item.containsKey('labelAr') ||
        item.containsKey('label_ar') ||
        item.containsKey('activityType') ||
        item.containsKey('activity_type') ||
        item.containsKey('displayNameAr') ||
        item.containsKey('display_name_ar')) {
      return true;
    }
  }
  for (final field in _nameFields) {
    final value = item[field];
    if (value is String && _textMentionsTobacco(value)) return true;
  }
  return false;
}

/// Removes tobacco and pharmacy stores, products and categories from an API
/// payload.
///
/// Walks lists and maps; any map inside a list that
/// [isIosRestrictedCatalogItem] is dropped. Returns the same instance when
/// nothing changes.
dynamic stripTobaccoContent(dynamic data, {bool allowTobacco = false}) {
  if (data is List) {
    var changed = false;
    final out = <dynamic>[];
    for (final element in data) {
      if (element is Map &&
          (allowTobacco
              ? isPharmacyCatalogItem(element)
              : isIosRestrictedCatalogItem(element))) {
        changed = true;
        continue;
      }
      final next = stripTobaccoContent(element, allowTobacco: allowTobacco);
      if (!identical(next, element)) changed = true;
      out.add(next);
    }
    return changed ? out : data;
  }
  if (data is Map) {
    Map<dynamic, dynamic>? copy;
    for (final entry in data.entries) {
      final value = entry.value;
      if (value is! List && value is! Map) continue;
      final next = stripTobaccoContent(value, allowTobacco: allowTobacco);
      if (!identical(next, value)) {
        copy ??= Map<dynamic, dynamic>.of(data);
        copy[entry.key] = next;
      }
    }
    if (copy == null) return data;
    if (data is Map<String, dynamic>) {
      return Map<String, dynamic>.from(copy);
    }
    return copy;
  }
  return data;
}

/// API paths whose payloads are never filtered: back office, merchant and
/// courier surfaces, auth, payments and the user's own orders.
bool _isExemptPath(String path) {
  final p = path.toLowerCase();
  return p.contains('/api/admin') ||
      p.contains('/api/owner') ||
      p.contains('/api/auth') ||
      p.contains('/api/payments') ||
      p.contains('/api/orders') ||
      p.contains('/api/delivery') ||
      p.contains('/api/accountant') ||
      p.contains('/api/hr');
}

/// Applies the iOS store policy to a GET response payload.
dynamic applyIosStoreResponsePolicy({
  required String method,
  required String path,
  required dynamic data,
}) {
  if (!iosStorePolicyActive) return data;
  if (method.toUpperCase() != 'GET') return data;
  if (_isExemptPath(path)) return data;
  final uriPath = Uri.tryParse(path)?.path ?? path;
  final isMaslakiMarketsCatalog = RegExp(
    r'/api/merchants/265/(products|categories)/?$',
  ).hasMatch(uriPath);
  return stripTobaccoContent(data, allowTobacco: isMaslakiMarketsCatalog);
}
