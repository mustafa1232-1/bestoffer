import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/product_offer_pricing.dart';
import '../../auth/state/auth_controller.dart';
import '../models/cart_item_model.dart';
import 'cart_controller.dart';

typedef LiveCartSender = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> body,
);

/// Sends [body] to the server. Overridable in tests.
final liveCartSenderProvider = Provider<LiveCartSender>((ref) {
  return (body) async {
    final response = await ref
        .read(dioClientProvider)
        .dio
        .put(
          '/api/live-carts/me',
          data: body,
          options: Options(extra: const {'requiresAuth': true}),
        );
    final data = response.data;
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  };
});

final liveCartSyncProvider = Provider<LiveCartSync>((ref) {
  final sync = LiveCartSync(ref);
  ref.onDispose(sync.dispose);
  return sync;
});

/// Mirrors the signed-in customer's cart to the server so order staff can get
/// ready before checkout.
///
/// Rules:
/// - Best effort and silent: it never blocks, delays or shows anything.
/// - Only a verified signed-in customer is mirrored; guests never are.
/// - A cart merely restored from disk is not activity, so it is not sent until
///   the customer changes it or opens it.
class LiveCartSync {
  LiveCartSync(
    this._ref, {
    this.debounce = const Duration(seconds: 3),
    this.dwell = const Duration(seconds: 60),
    this.retryDelay = const Duration(seconds: 15),
  });

  final Ref _ref;
  final Duration debounce;
  final Duration dwell;
  final Duration retryDelay;

  static const int _maxRetries = 8;
  static const Map<String, int> _rank = {
    'cart': 0,
    'dwell': 1,
    'cart_opened': 2,
    'checkout': 3,
  };
  static const int _maxLines = 60;

  ProviderSubscription<CartState>? _cartSub;
  ProviderSubscription<AuthState>? _authSub;
  Timer? _debounceTimer;
  Timer? _dwellTimer;
  Timer? _retryTimer;
  AppLifecycleListener? _lifecycle;
  bool _started = false;
  bool _disposed = false;
  bool _serverOff = false;
  bool _sending = false;
  bool _dirty = false;
  int _retries = 0;
  int _seq = 0;

  /// Changes when the basket ends, so a failed signal never jumps to the next.
  int _epoch = 0;
  int? _userId;
  String _clientId = _newClientId();
  String _pendingSignal = 'cart';
  String? _lastFingerprint;

  static String _newClientId() {
    final random = Random();
    return List.generate(
      16,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
  }

  /// Called once by the customer app. Until then every call is a no-op.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    _userId = _ref.read(authControllerProvider).user?.id;
    _lastFingerprint = _fingerprint(_ref.read(cartControllerProvider).items);
    _cartSub = _ref.listen<CartState>(cartControllerProvider, _onCart);
    _authSub = _ref.listen<AuthState>(authControllerProvider, _onAuth);
    _lifecycle = AppLifecycleListener(onResume: _resume);
  }

  void dispose() {
    _disposed = true;
    _cartSub?.close();
    _authSub?.close();
    _lifecycle?.dispose();
    _cancelTimers();
  }

  /// The customer opened the cart screen.
  void cartOpened() => _signal('cart_opened');

  /// The customer reached the final review of the order.
  void reachedCheckout() => _signal('checkout');

  void _cancelTimers() {
    _debounceTimer?.cancel();
    _dwellTimer?.cancel();
    _retryTimer?.cancel();
    _debounceTimer = _dwellTimer = _retryTimer = null;
  }

  static bool _sendable(AuthState auth) =>
      auth.isAuthed &&
      !auth.isSessionRecoveryInProgress &&
      auth.isCustomer &&
      auth.user?.phoneVerified == true;

  bool get _canSend =>
      _started &&
      !_disposed &&
      !_serverOff &&
      _sendable(_ref.read(authControllerProvider));

  void _onAuth(AuthState? previous, AuthState next) {
    if (next.user?.id == _userId) {
      // Same person, session usable again: send what had to wait.
      if (previous != null && !_sendable(previous) && _sendable(next)) {
        _resume();
      }
      return;
    }
    _userId = next.user?.id;
    _cancelTimers();
    _dirty = false;
    _epoch += 1;
    _retries = 0;
    _seq = 0;
    _clientId = _newClientId();
    _pendingSignal = 'cart';
    _lastFingerprint = _fingerprint(_ref.read(cartControllerProvider).items);
  }

  void _onCart(CartState? previous, CartState next) {
    final fingerprint = _fingerprint(next.items);
    if (fingerprint == _lastFingerprint) return; // e.g. only the note changed
    _lastFingerprint = fingerprint;
    if (!_ref.read(cartControllerProvider.notifier).hasUserChanges) return;
    if (next.items.isEmpty) {
      _dwellTimer?.cancel();
      _dwellTimer = null;
      // Whatever stage was waiting belonged to the cart that is now gone.
      _pendingSignal = 'cart';
      _epoch += 1;
    }
    if (_serverOff) return;
    _dirty = true;
    _retries = 0;
    if (!_canSend) return;
    if (next.items.isNotEmpty) _armDwell();
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => unawaited(_flush()));
  }

  void _armDwell() {
    _dwellTimer ??= Timer(dwell, () {
      _dwellTimer = null;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
      _signal('dwell');
    });
  }

  void _signal(String signal) {
    if (!_canSend || _ref.read(cartControllerProvider).items.isEmpty) return;
    _raise(signal);
    _dirty = true;
    _retries = 0;
    _debounceTimer?.cancel();
    unawaited(_flush());
  }

  void _raise(String signal) {
    if (_rank[signal]! > _rank[_pendingSignal]!) _pendingSignal = signal;
  }

  void _resume() {
    if (!_dirty || !_canSend) return;
    _retries = 0;
    unawaited(_flush());
  }

  Future<void> _flush() async {
    if (_sending || !_dirty || !_canSend) return;
    _sending = true;
    var waiting = false;
    final epoch = _epoch;
    _retryTimer?.cancel();
    final userId = _userId;
    final signal = _pendingSignal;
    _dirty = false;
    _pendingSignal = 'cart';
    try {
      final result = await _ref.read(liveCartSenderProvider)({
        'clientId': _clientId,
        'seq': ++_seq,
        'signal': signal,
        'items': _ref
            .read(cartControllerProvider)
            .items
            .take(_maxLines)
            .map(_lineJson)
            .toList(growable: false),
      });
      _retries = 0;
      if (result['enabled'] == false) _serverOff = true;
    } catch (error) {
      if (_disposed || userId != _userId) return;
      final status = error is DioException ? error.response?.statusCode : null;
      if (status == 404) {
        _serverOff = true; // server without this feature yet
      } else if (status == null || status >= 500 || status == 429) {
        // Kept even when retries run out: app resume or the next change sends.
        _dirty = true;
        waiting = true;
        if (epoch == _epoch) _raise(signal);
        if (_retries < _maxRetries) {
          _retryTimer = Timer(
            retryDelay * min(4, 1 << _retries),
            () => unawaited(_flush()),
          );
          _retries += 1;
        }
      }
    } finally {
      _sending = false;
      // A newer change arrived while sending and its own timer already fired.
      if (_dirty && !waiting && _debounceTimer?.isActive != true) {
        unawaited(_flush());
      }
    }
  }

  static String _fingerprint(List<CartItemModel> items) => jsonEncode([
    for (final item in items)
      [item.merchantId, item.product.id, item.quantity, _optionsKey(item)],
  ]);

  static String _optionsKey(CartItemModel item) {
    String flat(List<Map<String, dynamic>> entries) {
      final parts = entries.map((entry) {
        final keys = entry.keys.toList()..sort();
        return keys.map((key) => '$key:${entry[key]}').join('|');
      }).toList()..sort();
      return parts.join('||');
    }

    final value =
        '${item.selectedVariantId ?? 0}'
        '/${flat(item.selectedVariantSelections)}'
        '/${flat(item.selectedModifiers)}';
    return value == '0//' ? '' : value;
  }

  /// Short and stable so long option texts never collide after truncation.
  static String _shortKey(String value) {
    if (value.isEmpty) return '';
    var a = 0;
    var b = 7;
    for (final unit in value.codeUnits) {
      a = (a * 31 + unit) % 1000000007;
      b = (b * 37 + unit) % 998244353;
    }
    return '$a-$b-${value.length}';
  }

  static String _optionsLabel(CartItemModel item) {
    final modifiers = item.selectedModifiers
        .map(
          (entry) =>
              '${entry['name'] ?? entry['label'] ?? entry['optionLabel'] ?? ''}'
                  .trim(),
        )
        .where((label) => label.isNotEmpty);
    return [
      if (item.variantSelectionsLabel.isNotEmpty) item.variantSelectionsLabel,
      ...modifiers,
    ].join(' • ');
  }

  static Map<String, dynamic> _lineJson(CartItemModel item) {
    final pricing = computeProductOfferPricing(
      item.product,
      quantity: item.quantity,
      unitPriceOverride: variantSelectionUnitPriceOverride(
        item.product,
        variantId: item.selectedVariantId,
        selections: item.selectedVariantSelections,
      ),
    );
    final label = _optionsLabel(item);
    final key = _shortKey(_optionsKey(item));
    return {
      'merchantId': item.merchantId,
      'productId': item.product.id,
      'quantity': item.quantity,
      'unitPrice': item.quantity > 0 ? pricing.lineTotal / item.quantity : 0,
      if (item.selectedVariantId != null) 'variantId': item.selectedVariantId,
      if (key.isNotEmpty) 'optionsKey': key,
      if (label.isNotEmpty)
        'optionsLabel': label.length > 160 ? label.substring(0, 160) : label,
    };
  }
}
