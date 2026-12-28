import '../../budget_recipes/budget_recipes_api.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_feature_flags.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/platform/ios_store_policy.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/utils/product_offer_pricing.dart';
import '../../auth/presentation/mandatory_phone_verification_screen.dart';
import '../../auth/state/auth_controller.dart';
import '../../payments/data/payments_api.dart';
import '../../payments/payment_labels.dart';
import '../../payments/ui/fib_payment_screen.dart';
import '../../payments/ui/payment_method_selector.dart';
import '../models/order_item_presentation_model.dart';
import '../logic/order_preview_errors.dart';
import '../../support/models/support_context.dart';
import '../../support/ui/support_request_sheet.dart';
import '../state/cart_controller.dart';
import '../state/delivery_address_controller.dart';
import '../state/live_cart_sync.dart';
import '../state/orders_controller.dart';
import '../../search/data/catalog_search_api.dart';
import 'delivery_addresses_screen.dart';
import 'widgets/order_item_widgets.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final ScrollController _scrollController = ScrollController();
  final couponCtrl = TextEditingController();
  final GlobalKey _itemsSectionKey = GlobalKey();
  final GlobalKey _addressSectionKey = GlobalKey();
  final GlobalKey _couponSectionKey = GlobalKey();
  bool openingFinalReview = false;
  OutOfStockDetails? _outOfStockDetails;

  Map<String, dynamic>? _appliedCoupon;
  int _couponDiscount = 0;

  /// Chosen before "مراجعة نهائية". Cash stays the default.
  CheckoutPaymentMethod _paymentMethod = CheckoutPaymentMethod.cash;
  bool _fibAvailable = false;
  bool _cardAvailable = false;
  bool _zaincashAvailable = false;

  /// An unfinished FIB payment from before (app closed mid-payment).
  PaymentCheckout? _pendingPayment;
  bool _checkingCoupon = false;
  String? _couponError;
  bool _couponNeedsPhoneVerification = false;

  @override
  void initState() {
    super.initState();
    ref.read(liveCartSyncProvider).cartOpened();
    Future.microtask(_refreshCartFromCatalog);
    Future.microtask(() async {
      if (!mounted) return;
      await ref.read(deliveryAddressControllerProvider.notifier).bootstrap();
    });
    if (AppFeatureFlags.electronicPayments) {
      Future.microtask(_loadPaymentOptions);
    }
  }

  /// The cart is restored from the device, so prices can be days old. Refresh
  /// them (and drop sold-out items) as soon as the cart opens.
  Future<void> _refreshCartFromCatalog() async {
    final ids = ref
        .read(cartControllerProvider)
        .items
        .map((item) => item.product.id)
        .toList(growable: false);
    if (ids.isEmpty) return;
    try {
      final result = await ref.read(catalogSearchApiProvider).lookup(ids);
      if (!mounted) return;
      final outcome = ref
          .read(cartControllerProvider.notifier)
          .applyCatalogRefresh(
            fresh: result.items,
            unavailableIds: result.unavailableIds,
          );
      if (!outcome.changed) return;
      final parts = <String>[
        if (outcome.removed.isNotEmpty)
          'لم يعد متوفرًا وحُذف من السلة: ${outcome.removed.join('، ')}',
        if (outcome.repriced.isNotEmpty)
          'تغيّر سعر: ${outcome.repriced.join('، ')}',
      ];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(parts.join('\n')),
          duration: const Duration(seconds: 6),
        ),
      );
    } catch (_) {
      // Offline or older server: the checkout review still re-prices.
    }
  }

  Future<void> _loadPaymentOptions() async {
    if (!AppFeatureFlags.electronicPayments) return;
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthed) return;
    final api = ref.read(paymentsApiProvider);
    try {
      final info = await api.methods();
      if (mounted) {
        setState(() {
          _fibAvailable = info.fibAvailable;
          _cardAvailable = info.cardAvailable;
          _zaincashAvailable = info.zaincashAvailable;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _fibAvailable = false;
          _cardAvailable = false;
          _zaincashAvailable = false;
        });
      }
    }
    // Resume / settle a FIB payment left open when the app was closed.
    final pendingId = await PendingPaymentStore.read();
    if (pendingId == null || !mounted) return;
    try {
      final pending = await api.getCheckout(pendingId);
      if (!mounted) return;
      if (pending.isOrderCreated) {
        await PendingPaymentStore.clear();
        ref.read(cartControllerProvider.notifier).clear();
        await ref.read(ordersControllerProvider.notifier).loadMyOrders();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('دفعتك تأكدت وطلبك انرسل ✅')),
        );
        await _showBudgetAfterOrder();
      } else if (pending.isLive || pending.needsReview) {
        setState(() => _pendingPayment = pending);
      } else {
        await PendingPaymentStore.clear();
      }
    } catch (_) {
      // Not found / not ours any more.
      await PendingPaymentStore.clear();
    }
  }

  // Advisory only: an unavailable budget service must never block checkout.
  Future<void> _showBudgetAfterOrder() async {
    if (!AppFeatureFlags.budgetRecipes || !mounted) return;
    try {
      final data = await ref
          .read(budgetRecipesApiProvider)
          .budget(monthValue(baghdadNow()))
          .timeout(const Duration(seconds: 2));
      final budget = asMap(data['budget']);
      if (!mounted || budget.isEmpty) return;
      final remaining = moneyValue(budget['remaining']);
      final exceeded = asRows(budget['lines'])
          .where((line) => line['alert'] == 'limit' || line['alert'] == 'near')
          .map((line) => textValue(line['label']))
          .join('، ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'مصروفي: باقي ${iqd(remaining)} بعد الطلب. ${exceeded.isEmpty ? "" : "انتبه لميزانية $exceeded."}',
          ),
        ),
      );
    } catch (_) {
      /* The order has already succeeded. */
    }
  }

  /// Opens the FIB screen; on a placed order clears the cart like cash does.
  Future<void> _runFibPayment(PaymentCheckout checkout) async {
    final result = await showFibPaymentScreen(context, checkout);
    if (!mounted) return;
    setState(() => _pendingPayment = null);
    if (result != null && result.isOrderCreated) {
      ref.read(cartControllerProvider.notifier).clear();
      await ref.read(ordersControllerProvider.notifier).loadMyOrders();
      await _showBudgetAfterOrder();
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  Future<void> _payWithFib(
    Map<String, dynamic> payload, {
    CheckoutPaymentMethod method = CheckoutPaymentMethod.fib,
  }) async {
    final checkout = await ref
        .read(paymentsApiProvider)
        .startCheckout(
          method: method,
          idempotencyKey: newPaymentIdempotencyKey(),
          order: payload,
        );
    if (!mounted) return;
    await _runFibPayment(checkout);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    couponCtrl.dispose();
    super.dispose();
  }

  Future<void> _validateCoupon() async {
    if (_checkingCoupon) return;
    final code = couponCtrl.text.trim();
    if (code.isEmpty) return;
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthed || auth.isSessionRecoveryInProgress) {
      setState(() {
        _couponError = 'يرجى تسجيل الدخول لاستخدام الكوبون.';
        _couponNeedsPhoneVerification = false;
        _appliedCoupon = null;
        _couponDiscount = 0;
      });
      return;
    }
    final cart = ref.read(cartControllerProvider);
    setState(() {
      _checkingCoupon = true;
      _couponError = null;
      _couponNeedsPhoneVerification = false;
    });
    try {
      final api = ref.read(ordersApiProvider);
      final result = await api.validateCoupon(
        code: code,
        merchantId: cart.isMultiStore ? null : cart.merchantId,
        orderSubtotal: cart.subtotal,
      );
      if (!mounted) return;
      setState(() {
        final rawCoupon = result['coupon'];
        _appliedCoupon = rawCoupon is Map
            ? Map<String, dynamic>.from(rawCoupon)
            : null;
        _couponDiscount = (result['discountAmount'] as num?)?.toInt() ?? 0;
        _checkingCoupon = false;
        _couponNeedsPhoneVerification = false;
      });
    } catch (e) {
      if (!mounted) return;
      final needsPhoneVerification =
          extractApiErrorCode(e) == 'PHONE_VERIFICATION_REQUIRED';
      setState(() {
        _appliedCoupon = null;
        _couponDiscount = 0;
        _couponNeedsPhoneVerification = needsPhoneVerification;
        _couponError = needsPhoneVerification
            ? 'لتطبيق الكوبون، أكّد رقم هاتف حسابك مرة واحدة برسالة SMS.'
            : mapAnyError(
                e,
                fallback: 'الكوبون غير صالح',
                customMessages: {
                  'COUPON_NOT_FOUND': 'الكوبون غير موجود.',
                  'COUPON_EXPIRED': 'انتهت صلاحية هذا الكوبون.',
                  'COUPON_NOT_STARTED': 'هذا الكوبون غير متاح بعد.',
                  'COUPON_INACTIVE': 'هذا الكوبون غير مفعل حالياً.',
                  'COUPON_NOT_TARGETED': 'هذا الكوبون غير مخصص لحسابك الحالي.',
                  'COUPON_USER_LIMIT_REACHED':
                      'استنفدت عدد الاستخدامات المسموح بها لهذا الكوبون.',
                  'COUPON_TOTAL_LIMIT_REACHED':
                      'تم استنفاد هذا الكوبون بالكامل.',
                  'COUPON_NO_TIERS':
                      'لا توجد شرائح خصم صالحة لهذا الكوبون حالياً.',
                },
              );
        _checkingCoupon = false;
      });
    }
  }

  Future<void> _verifyPhoneForCoupon() async {
    final verified = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            const MandatoryPhoneVerificationScreen(allowLogout: false),
      ),
    );
    if (!mounted || verified != true) return;
    await _validateCoupon();
  }

  Future<void> _verifyPhoneForCheckout() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            const MandatoryPhoneVerificationScreen(allowLogout: false),
      ),
    );
  }

  void _removeCoupon() {
    couponCtrl.clear();
    setState(() {
      _appliedCoupon = null;
      _couponDiscount = 0;
      _couponError = null;
      _couponNeedsPhoneVerification = false;
    });
  }

  Map<String, dynamic> _buildCheckoutPayload({
    required CartState cart,
    required int addressId,
  }) {
    final payload = <String, dynamic>{'note': null, 'addressId': addressId};
    if (cart.recipeSelectionIds.isNotEmpty) {
      payload['recipeSelectionIds'] = cart.recipeSelectionIds;
    }
    if (cart.storesCount > 1) {
      payload['storeOrders'] = cart.storeSections
          .map(
            (section) => {
              'merchantId': section.merchantId,
              'items': section.items
                  .map(
                    (item) => {
                      'productId': item.product.id,
                      'quantity': item.quantity,
                      if (item.selectedModifiers.isNotEmpty)
                        'selectedModifiers': item.selectedModifiers,
                      if (item.selectedVariantPayload != null)
                        'selectedVariant': item.selectedVariantPayload,
                      if (item.selectedVariantSelections.isNotEmpty)
                        'selectedVariantSelections':
                            item.selectedVariantSelections,
                    },
                  )
                  .toList(),
            },
          )
          .toList();
      final couponId = (_appliedCoupon?['id'] as num?)?.toInt();
      if (couponId != null && couponId > 0) payload['couponId'] = couponId;
      final couponCode = _appliedCoupon?['code']?.toString().trim();
      if (couponCode != null && couponCode.isNotEmpty) {
        payload['couponCode'] = couponCode;
      }
    } else {
      payload['merchantId'] = cart.merchantId;
      payload['items'] = cart.items
          .map(
            (item) => {
              'productId': item.product.id,
              'quantity': item.quantity,
              if (item.selectedModifiers.isNotEmpty)
                'selectedModifiers': item.selectedModifiers,
              if (item.selectedVariantPayload != null)
                'selectedVariant': item.selectedVariantPayload,
              if (item.selectedVariantSelections.isNotEmpty)
                'selectedVariantSelections': item.selectedVariantSelections,
            },
          )
          .toList();
      final couponId = (_appliedCoupon?['id'] as num?)?.toInt();
      if (couponId != null && couponId > 0) payload['couponId'] = couponId;
      final couponCode = _appliedCoupon?['code']?.toString().trim();
      if (couponCode != null && couponCode.isNotEmpty) {
        payload['couponCode'] = couponCode;
      }
    }
    return payload;
  }

  Future<bool> _showFinalReviewSheet(Map<String, dynamic> preview) async {
    final stores = List<Map<String, dynamic>>.from(
      (preview['stores'] as List? ?? const []).map(
        (item) => Map<String, dynamic>.from(item as Map),
      ),
    );
    final totals = Map<String, dynamic>.from(
      (preview['totals'] as Map? ?? const <String, dynamic>{}),
    );
    final confirm = await showMaslakiBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'مراجعة نهائية للطلب',
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                if (stores.length > 1) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'الطلب من أكثر من متجر وقد يستغرق وقتًا أطول قليلًا.',
                    textDirection: TextDirection.rtl,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ...stores.map((store) {
                        final items = List<Map<String, dynamic>>.from(
                          (store['items'] as List? ?? const []).map(
                            (entry) => Map<String, dynamic>.from(entry as Map),
                          ),
                        );
                        final pricing = Map<String, dynamic>.from(
                          (store['pricing'] as Map? ??
                              const <String, dynamic>{}),
                        );
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.maslakiTokens.textPrimary
                                  .withValues(alpha: 0.12),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${store['merchantName'] ?? 'متجر'}',
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...items.map(
                                (item) => _buildCartReviewItem(
                                  item,
                                  TextDirection.rtl,
                                ),
                              ),
                              const Divider(height: 18),
                              Row(
                                children: [
                                  Text(
                                    formatIqd(
                                      (pricing['totalAmount'] as num?)
                                              ?.toDouble() ??
                                          0,
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Spacer(),
                                  const Text(
                                    'إجمالي المتجر',
                                    textDirection: TextDirection.rtl,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              _SummaryRow(
                                'إجمالي قبل الخصم',
                                formatIqd(
                                  (totals['grossSubtotal'] as num?)
                                          ?.toDouble() ??
                                      0,
                                ),
                              ),
                              _SummaryRow(
                                'خصومات المنتجات',
                                '- ${formatIqd((totals['productDiscountTotal'] as num?)?.toDouble() ?? 0)}',
                                color: Colors.greenAccent,
                              ),
                              _SummaryRow(
                                'خصم الكوبون',
                                '- ${formatIqd((totals['couponDiscountTotal'] as num?)?.toDouble() ?? 0)}',
                                color: Colors.greenAccent,
                              ),
                              _SummaryRow(
                                'رسوم الخدمة',
                                formatIqd(
                                  (totals['serviceFeeTotal'] as num?)
                                          ?.toDouble() ??
                                      0,
                                ),
                              ),
                              _SummaryRow(
                                'أجور التوصيل',
                                formatIqd(
                                  (totals['deliveryFeeTotal'] as num?)
                                          ?.toDouble() ??
                                      0,
                                ),
                              ),
                              if (stores.length > 1)
                                const Padding(
                                  padding: EdgeInsets.only(top: 4),
                                  child: Text(
                                    '1000 د.ع لأول متجر، و500 د.ع لكل متجر إضافي، بحد أقصى 2000 د.ع.',
                                    textAlign: TextAlign.right,
                                    textDirection: TextDirection.rtl,
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                              const Divider(),
                              _SummaryRow(
                                'الإجمالي النهائي',
                                formatIqd(
                                  (totals['totalAmount'] as num?)?.toDouble() ??
                                      0,
                                ),
                                bold: true,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  textDirection: TextDirection.rtl,
                  children: [
                    Icon(switch (_paymentMethod) {
                      CheckoutPaymentMethod.fib =>
                        Icons.account_balance_rounded,
                      CheckoutPaymentMethod.card => Icons.credit_card_rounded,
                      CheckoutPaymentMethod.zaincash =>
                        Icons.account_balance_wallet_rounded,
                      CheckoutPaymentMethod.cash => Icons.payments_rounded,
                    }, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'طريقة الدفع: ${switch (_paymentMethod) {
                          CheckoutPaymentMethod.fib => 'دفع إلكتروني عبر FIB (قبل إرسال الطلب)',
                          CheckoutPaymentMethod.card => 'بطاقة بنكية (قبل إرسال الطلب)',
                          CheckoutPaymentMethod.zaincash => 'دفع إلكتروني عبر زين كاش (قبل إرسال الطلب)',
                          CheckoutPaymentMethod.cash => paymentMethodLabel('cash_on_delivery'),
                        }}',
                        key: const ValueKey('review-payment-method'),
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.start,
                        softWrap: true,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('رجوع للتعديل'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('review-confirm'),
                        onPressed: () => Navigator.of(context).pop(true),
                        icon: Icon(
                          _paymentMethod == CheckoutPaymentMethod.cash
                              ? Icons.check_circle_outline
                              : Icons.lock_rounded,
                        ),
                        label: Text(
                          _paymentMethod == CheckoutPaymentMethod.cash
                              ? 'تأكيد نهائي'
                              : 'ادفع ${formatIqd((totals['totalAmount'] as num?)?.toDouble() ?? 0)}',
                        ),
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
    return confirm == true;
  }

  Future<void> _submitCheckout() async {
    if (openingFinalReview || ref.read(ordersControllerProvider).placingOrder) {
      return;
    }
    final auth = ref.read(authControllerProvider);
    if (auth.isAuthed && auth.user?.phoneVerified != true) {
      await _verifyPhoneForCheckout();
      return;
    }
    final cart = ref.read(cartControllerProvider);
    final selectedAddress = ref
        .read(deliveryAddressControllerProvider)
        .selectedAddress;
    if (selectedAddress == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الرجاء اختيار عنوان التوصيل أولًا.')),
      );
      return;
    }
    setState(() {
      openingFinalReview = true;
      _outOfStockDetails = null;
    });
    try {
      final payload = _buildCheckoutPayload(
        cart: cart,
        addressId: selectedAddress.id,
      );
      final preview = await ref.read(ordersApiProvider).previewOrder(payload);
      if (!mounted) return;
      ref.read(liveCartSyncProvider).reachedCheckout();
      final confirmed = await _showFinalReviewSheet(preview);
      if (!mounted || !confirmed) return;
      if (AppFeatureFlags.electronicPayments &&
          !onlinePaymentsHidden &&
          _paymentMethod != CheckoutPaymentMethod.cash) {
        // Pay first; the server places the order only after FIB confirms.
        await _payWithFib(payload, method: _paymentMethod);
        return;
      }
      final ok = await ref
          .read(ordersControllerProvider.notifier)
          .checkout(
            note: '',
            couponId: (_appliedCoupon?['id'] as num?)?.toInt(),
            couponCode: _appliedCoupon?['code']?.toString(),
          );
      if (ok) await _showBudgetAfterOrder();
      if (mounted && ok) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        final outOfStock = OutOfStockDetails.fromError(e);
        final merchantClosed = MerchantClosedDetails.fromError(e);
        if (outOfStock != null) {
          setState(() => _outOfStockDetails = outOfStock);
        }
        final languageCode = Localizations.localeOf(context).languageCode;
        final localeMessage =
            outOfStock?.messageForLanguageCode(languageCode) ??
            merchantClosed?.messageForLanguageCode(languageCode);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              localeMessage ??
                  mapAnyError(e, fallback: 'تعذر مراجعة الطلب الآن'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => openingFinalReview = false);
      } else {
        openingFinalReview = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartControllerProvider);
    final orders = ref.watch(ordersControllerProvider);
    final auth = ref.watch(authControllerProvider);
    final needsPhoneVerification =
        auth.isAuthed && auth.user?.phoneVerified != true;
    final selectedAddress = ref
        .watch(deliveryAddressControllerProvider)
        .selectedAddress;
    final finalTotal = (cart.total - _couponDiscount)
        .clamp(0, double.infinity)
        .toDouble();

    ref.listen<OrdersState>(ordersControllerProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(next.error!)));
      }
    });

    return Scaffold(
      appBar: MaslakiTopBar(
        title: cart.merchantName == null
            ? 'سلة التسوق'
            : 'سلة ${cart.merchantName}',
        subtitle: 'راجع المنتجات ثم أكّد طلبك',
        actions: [
          IconButton(
            tooltip: 'الدعم / مشكلة في السلة',
            onPressed: () => showSupportRequestSheet(
              context,
              supportContext: SupportContext.cart(
                merchantId: cart.merchantId,
                merchantName: cart.merchantName,
              ),
            ),
            icon: const Icon(Icons.support_agent_rounded),
          ),
        ],
      ),
      bottomNavigationBar: cart.items.isEmpty
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: MaslakiPrimaryButton(
                key: const ValueKey('cart-confirm-order'),
                label: needsPhoneVerification
                    ? 'أكّد رقم الهاتف لإكمال الطلب'
                    : 'تأكيد الطلب • ${formatIqd(finalTotal)}',
                onPressed: (orders.placingOrder || openingFinalReview)
                    ? null
                    : needsPhoneVerification
                    ? _verifyPhoneForCheckout
                    : _submitCheckout,
                icon: (orders.placingOrder || openingFinalReview)
                    ? null
                    : needsPhoneVerification
                    ? Icons.verified_user_outlined
                    : Icons.check_circle_rounded,
              ),
            ),
      body: SafeArea(
        top: false,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: cart.items.isEmpty
              ? const Center(
                  child: MaslakiEmptyState(
                    icon: Icons.shopping_bag_outlined,
                    title: 'السلة فارغة',
                    body:
                        'ابدأ بإضافة منتجات من المتجر ثم عد هنا لمراجعة الطلب.',
                  ),
                )
              : ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 120),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (needsPhoneVerification) ...[
                      Semantics(
                        container: true,
                        label: 'يجب تأكيد رقم الهاتف قبل إكمال الطلب',
                        child: Card(
                          key: const ValueKey(
                            'cart-phone-verification-required',
                          ),
                          color: Theme.of(context).colorScheme.errorContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.verified_user_outlined,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onErrorContainer,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'أكّد حسابك قبل إكمال الطلب',
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onErrorContainer,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'سنرسل رمز OTP إلى رقم هاتف حسابك برسالة SMS. التأكيد مطلوب مرة واحدة فقط.',
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onErrorContainer,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  key: const ValueKey(
                                    'cart-verify-phone-before-checkout',
                                  ),
                                  onPressed: _verifyPhoneForCheckout,
                                  icon: const Icon(Icons.chat_rounded),
                                  label: const Text('تأكيد رقم الهاتف عبر SMS'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (AppFeatureFlags.electronicPayments &&
                        _pendingPayment != null)
                      Card(
                        key: const ValueKey('cart-pending-payment'),
                        child: ListTile(
                          leading: const Icon(Icons.account_balance_rounded),
                          title: Text(
                            _pendingPayment!.needsReview
                                ? 'دفعتك بـ FIB قيد المراجعة'
                                : 'عندك دفعة FIB مفتوحة (${formatIqd(_pendingPayment!.amount.toDouble())})',
                            textDirection: TextDirection.rtl,
                          ),
                          subtitle: const Text(
                            'كمّلها أو ألغيها قبل ما تطلب من جديد',
                            textDirection: TextDirection.rtl,
                          ),
                          trailing: const Icon(Icons.chevron_left_rounded),
                          onTap: () => _runFibPayment(_pendingPayment!),
                        ),
                      ),
                    const SizedBox(height: 4),
                    KeyedSubtree(
                      key: _itemsSectionKey,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: cart.items.map((item) {
                              final presentation =
                                  OrderItemPresentationModel.fromCartItemModel(
                                    item,
                                  );
                              final pricing = computeProductOfferPricing(
                                item.product,
                                quantity: item.quantity,
                              );
                              final markedOutOfStock =
                                  _outOfStockDetails?.matchesCartItem(
                                    productId: item.product.id,
                                    variantId: item.selectedVariantId,
                                  ) ==
                                  true;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: markedOutOfStock
                                        ? Colors.redAccent.withValues(
                                            alpha: 0.7,
                                          )
                                        : context.maslakiTokens.textPrimary
                                              .withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    OrderItemMiniCard(
                                      item: presentation,
                                      compact: false,
                                      showStoreName: cart.isMultiStore,
                                      showSections: true,
                                    ),
                                    if (pricing.lineDiscountTotal > 0) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        '\u062e\u0635\u0645 ${formatIqd(pricing.lineDiscountTotal)}${pricing.freeUnits > 0 ? ' \u2022 \u0645\u062c\u0627\u0646\u064a ${pricing.freeUnits}' : ''}',
                                        textDirection: TextDirection.rtl,
                                        style: const TextStyle(
                                          color: Colors.greenAccent,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                    if ((pricing.offerLabel ?? '')
                                        .trim()
                                        .isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        pricing.offerLabel!,
                                        textDirection: TextDirection.rtl,
                                        style: TextStyle(
                                          color: Colors.white.withValues(
                                            alpha: 0.72,
                                          ),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                    if (markedOutOfStock) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        _outOfStockDetails
                                                ?.messageForLanguageCode(
                                                  Localizations.localeOf(
                                                    context,
                                                  ).languageCode,
                                                ) ??
                                            'هذا الخيار غير متوفر حالياً — احذف المنتج أو اختر لوناً/مقاساً آخر.',
                                        textDirection: TextDirection.rtl,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Colors.redAccent,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        IconButton(
                                          tooltip: 'تقليل الكمية',
                                          onPressed: () => ref
                                              .read(
                                                cartControllerProvider.notifier,
                                              )
                                              .decrementItem(
                                                item.product.id,
                                                merchantId: item.merchantId,
                                                selectedModifiers:
                                                    item.selectedModifiers,
                                                selectedVariantId:
                                                    item.selectedVariantId,
                                                selectedVariantSelections: item
                                                    .selectedVariantSelections,
                                              ),
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                          ),
                                        ),
                                        Semantics(
                                          label: 'الكمية ${item.quantity}',
                                          child: Container(
                                            constraints: const BoxConstraints(
                                              minWidth: 44,
                                              minHeight: 44,
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              '${item.quantity}',
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'زيادة الكمية',
                                          onPressed: () => ref
                                              .read(
                                                cartControllerProvider.notifier,
                                              )
                                              .addItem(
                                                product: item.product,
                                                merchantId: item.merchantId,
                                                merchantName: item.merchantName,
                                                selectedModifiers:
                                                    item.selectedModifiers,
                                                selectedVariantId:
                                                    item.selectedVariantId,
                                                selectedVariantSelections: item
                                                    .selectedVariantSelections,
                                              ),
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'حذف المنتج',
                                          onPressed: () => ref
                                              .read(
                                                cartControllerProvider.notifier,
                                              )
                                              .removeItem(
                                                item.product.id,
                                                merchantId: item.merchantId,
                                                selectedModifiers:
                                                    item.selectedModifiers,
                                                selectedVariantId:
                                                    item.selectedVariantId,
                                                selectedVariantSelections: item
                                                    .selectedVariantSelections,
                                              ),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    KeyedSubtree(
                      key: _addressSectionKey,
                      child: Card(
                        child: ListTile(
                          title: Text(
                            selectedAddress?.shortText ??
                                'الرجاء إضافة أو اختيار عنوان توصيل',
                          ),
                          trailing: IconButton.filledTonal(
                            onPressed: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const DeliveryAddressesScreen(
                                    selectOnTap: true,
                                  ),
                                ),
                              );
                              if (!mounted) return;
                              await ref
                                  .read(
                                    deliveryAddressControllerProvider.notifier,
                                  )
                                  .bootstrap(silent: true);
                            },
                            icon: const Icon(Icons.edit_location_alt_outlined),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    KeyedSubtree(
                      key: _couponSectionKey,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: _appliedCoupon == null
                              ? Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: couponCtrl,
                                            textCapitalization:
                                                TextCapitalization.characters,
                                            decoration: const InputDecoration(
                                              hintText: 'أدخل رمز الكوبون',
                                              isDense: true,
                                              border: OutlineInputBorder(),
                                            ),
                                            onSubmitted: (_) =>
                                                _validateCoupon(),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton(
                                          onPressed: _checkingCoupon
                                              ? null
                                              : _validateCoupon,
                                          child: _checkingCoupon
                                              ? const SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white,
                                                      ),
                                                )
                                              : const Text('تطبيق'),
                                        ),
                                      ],
                                    ),
                                    if (_couponError != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 10),
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: Text(
                                            _couponError!,
                                            textAlign: TextAlign.start,
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (_couponNeedsPhoneVerification)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 10),
                                        child: SizedBox(
                                          width: double.infinity,
                                          child: FilledButton.tonalIcon(
                                            key: const Key(
                                              'cart_verify_phone_for_coupon',
                                            ),
                                            onPressed: _checkingCoupon
                                                ? null
                                                : _verifyPhoneForCoupon,
                                            icon: const Icon(
                                              Icons.verified_user_outlined,
                                            ),
                                            label: const Text(
                                              'تأكيد رقم الهاتف الآن',
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                )
                              : Row(
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      color: Colors.greenAccent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'تم تطبيق "${_appliedCoupon!['code']}" بخصم ${formatIqd(_couponDiscount.toDouble())}',
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _removeCoupon,
                                      child: const Text('إزالة'),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                    if (AppFeatureFlags.electronicPayments &&
                        !onlinePaymentsHidden) ...[
                      const SizedBox(height: 10),
                      PaymentMethodSelector(
                        key: const ValueKey('cart-payment-method'),
                        selected: _paymentMethod,
                        fibAvailable: _fibAvailable,
                        cardAvailable: _cardAvailable,
                        zaincashAvailable: _zaincashAvailable,
                        onChanged: (method) =>
                            setState(() => _paymentMethod = method),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

Widget _buildCartReviewItem(
  Map<String, dynamic> item,
  TextDirection textDirection,
) {
  final variantSelections = List<dynamic>.from(
    item['selectedVariantSelections'] as List? ??
        item['selected_variant_options_json'] as List? ??
        const [],
  );
  final variantLabel = variantSelections.isEmpty
      ? null
      : variantSelections
            .map((selection) {
              final map = Map<String, dynamic>.from(selection as Map);
              final group = '${map['groupLabel'] ?? map['groupCode'] ?? ''}'
                  .trim();
              final option = '${map['optionLabel'] ?? map['optionCode'] ?? ''}'
                  .trim();
              if (group.isEmpty) return option;
              if (option.isEmpty) return group;
              return '$group: $option';
            })
            .join(' • ');

  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          children: [
            Text(formatIqd((item['lineTotal'] as num?)?.toDouble() ?? 0)),
            const Spacer(),
            Expanded(
              child: Text(
                '${item['productName'] ?? 'منتج'} x ${(item['quantity'] as num?)?.toInt() ?? 0}',
                textAlign: TextAlign.right,
                textDirection: textDirection,
              ),
            ),
          ],
        ),
        if (variantLabel != null && variantLabel.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Builder(
              builder: (context) => Text(
                variantLabel,
                textDirection: textDirection,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: context.maslakiTokens.textMuted,
                  fontSize: 11,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  const _SummaryRow(this.label, this.value, {this.bold = false, this.color});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      fontSize: bold ? 16 : 14,
      color: color,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(value, textAlign: TextAlign.left, style: style),
          ),
          Expanded(
            child: Text(label, textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }
}
