import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../auth/state/auth_controller.dart';

final paymentsApiProvider = Provider<PaymentsApi>((ref) {
  return PaymentsApi(ref.read(dioClientProvider).dio);
});

/// How the customer pays at checkout.
enum CheckoutPaymentMethod {
  /// نقداً عند الاستلام (existing flow).
  cash('cash_on_delivery'),

  /// FIB online payment (QR / app link / code), paid before the order is sent.
  fib('fib'),

  /// Bank card (Visa/Mastercard) — not available yet.
  card('card'),

  /// ZainCash wallet: paid on ZainCash's page (wallet number + OTP).
  zaincash('zaincash');

  const CheckoutPaymentMethod(this.key);
  final String key;
}

/// Which methods the server can take right now.
class PaymentMethodsInfo {
  const PaymentMethodsInfo({
    this.fibAvailable = false,
    this.cardAvailable = false,
    this.zaincashAvailable = false,
  });

  final bool fibAvailable;
  final bool cardAvailable;
  final bool zaincashAvailable;

  factory PaymentMethodsInfo.fromJson(Map<String, dynamic> json) {
    final methods = (json['methods'] as List? ?? const []).whereType<Map>().map(
      (e) => Map<String, dynamic>.from(e),
    );
    bool available(String key) =>
        methods.any((m) => m['key'] == key && m['available'] == true);
    return PaymentMethodsInfo(
      fibAvailable: available('fib'),
      cardAvailable: available('card'),
      zaincashAvailable: available('zaincash'),
    );
  }
}

/// One electronic payment as the server reports it.
class PaymentCheckout {
  const PaymentCheckout({
    required this.id,
    required this.status,
    required this.amount,
    this.readableCode,
    this.qrCode,
    this.personalAppLink,
    this.businessAppLink,
    this.corporateAppLink,
    this.validUntil,
    this.orderGroupId,
    this.orderIds = const [],
    this.failureCode,
    this.refundReason,
    this.method = 'fib',
    this.redirectUrl,
    this.cardMasked,
  });

  final String id;

  /// 'fib' (FIB app: QR / code), 'card' (FIB-hosted card page) or
  /// 'zaincash' (ZainCash-hosted wallet page).
  final String method;

  /// Card / ZainCash payments: the provider-hosted page to open.
  final String? redirectUrl;

  /// Card payments: e.g. 410000******5000 once paid.
  final String? cardMasked;

  bool get isCard => method == 'card';
  bool get isZaincash => method == 'zaincash';

  /// Paid on a provider-hosted page opened from the app (card, ZainCash).
  bool get isRedirect => isCard || isZaincash;

  /// awaiting_payment | paid | creating_order | order_created | cancelled |
  /// declined | refund_pending | refunded | needs_review
  final String status;
  final int amount;
  final String? readableCode;
  final String? qrCode;
  final String? personalAppLink;
  final String? businessAppLink;
  final String? corporateAppLink;
  final DateTime? validUntil;
  final int? orderGroupId;
  final List<int> orderIds;
  final String? failureCode;
  final String? refundReason;

  bool get isAwaiting => status == 'awaiting_payment';

  /// Paid; the order is being placed right now.
  bool get isProcessing => status == 'paid' || status == 'creating_order';
  bool get isOrderCreated => status == 'order_created';
  bool get isRefund => status == 'refund_pending' || status == 'refunded';
  bool get isClosedUnpaid => status == 'cancelled' || status == 'declined';
  bool get needsReview => status == 'needs_review';

  /// Still moving: keep polling.
  bool get isLive => isAwaiting || isProcessing || status == 'refund_pending';

  /// PNG bytes of FIB's QR (data:image/png;base64,…), or null.
  Uint8List? get qrBytes {
    final raw = qrCode;
    if (raw == null || raw.isEmpty) return null;
    try {
      if (raw.startsWith('data:')) return UriData.parse(raw).contentAsBytes();
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  factory PaymentCheckout.fromJson(Map<String, dynamic> json) {
    final links = json['appLinks'] is Map
        ? Map<String, dynamic>.from(json['appLinks'] as Map)
        : const <String, dynamic>{};
    String? s(Object? v) {
      final t = '${v ?? ''}'.trim();
      return t.isEmpty ? null : t;
    }

    return PaymentCheckout(
      id: '${json['id'] ?? ''}',
      status: '${json['status'] ?? ''}',
      amount: (json['amount'] as num?)?.round() ?? 0,
      readableCode: s(json['readableCode']),
      qrCode: s(json['qrCode']),
      personalAppLink: s(links['personal']),
      businessAppLink: s(links['business']),
      corporateAppLink: s(links['corporate']),
      validUntil: DateTime.tryParse('${json['validUntil'] ?? ''}'),
      orderGroupId: (json['orderGroupId'] as num?)?.toInt(),
      orderIds: [
        for (final e in (json['orderIds'] as List? ?? const []))
          if (e is num) e.toInt(),
      ],
      failureCode: s(json['failureCode']),
      refundReason: s(json['refundReason']),
      method: s(json['method']) ?? 'fib',
      redirectUrl: s(json['redirectUrl']),
      cardMasked: s(json['cardMasked']),
    );
  }
}

class PaymentsApi {
  PaymentsApi(this.dio);

  final Dio dio;

  Future<PaymentMethodsInfo> methods() async {
    final r = await dio.get('/api/payments/methods');
    return PaymentMethodsInfo.fromJson(
      Map<String, dynamic>.from(r.data as Map),
    );
  }

  /// Starts a payment for [order] (the same payload the cart previews). The
  /// server prices it; the app never sends an amount.
  Future<PaymentCheckout> startCheckout({
    required CheckoutPaymentMethod method,
    required String idempotencyKey,
    required Map<String, dynamic> order,
  }) async {
    final r = await dio.post(
      '/api/payments/checkout',
      data: {
        'method': method.key,
        'idempotencyKey': idempotencyKey,
        'order': order,
      },
    );
    return _checkout(r.data);
  }

  Future<PaymentCheckout> getCheckout(String id) async {
    final r = await dio.get('/api/payments/checkout/$id');
    return _checkout(r.data);
  }

  Future<PaymentCheckout> cancelCheckout(String id) async {
    final r = await dio.post('/api/payments/checkout/$id/cancel');
    return _checkout(r.data);
  }

  PaymentCheckout _checkout(Object? data) {
    final map = Map<String, dynamic>.from(data as Map);
    return PaymentCheckout.fromJson(
      Map<String, dynamic>.from(map['checkout'] as Map),
    );
  }
}

/// A random key so a double tap / retry never starts two payments.
String newPaymentIdempotencyKey() {
  final r = Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Remembers an open payment so the app can resume it after being closed.
class PendingPaymentStore {
  static const _key = 'pending_payment_checkout_v1';

  static Future<void> save(String checkoutId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, checkoutId);
    } catch (_) {}
  }

  static Future<String?> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(_key);
      return (v == null || v.isEmpty) ? null : v;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
