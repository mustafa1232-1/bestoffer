import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/auth/models/user_model.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/features/orders/state/cart_controller.dart';
import 'package:maslaki/features/orders/state/live_cart_sync.dart';
import 'package:maslaki/features/products/models/product_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends AuthController {
  _Auth(super.ref, AuthState initial) {
    state = initial;
  }
  void set(AuthState value) => state = value;
}

UserModel _user(int id, {bool verified = true, String role = 'user'}) =>
    UserModel.fromJson({
      'id': id,
      'fullName': 'زبون',
      'phone': '0770',
      'role': role,
      'phoneVerified': verified,
    });

AuthState _signedIn(int id, {bool verified = true, String role = 'user'}) =>
    AuthState(
      token: 'token',
      user: _user(id, verified: verified, role: role),
    );

final _burger = ProductModel.fromJson({
  'id': 5,
  'merchantId': 9,
  'name': 'برجر',
  'price': 5000,
  'isAvailable': true,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> sent;
  late Object? failWith;
  Completer<void>? hold;
  late Map<String, dynamic> reply;
  late _Auth auth;

  ProviderContainer build(AuthState initial) {
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(
          (ref) => auth = _Auth(ref, initial),
        ),
        liveCartSenderProvider.overrideWithValue((body) async {
          sent.add(body);
          await hold?.future;
          if (failWith != null) throw failWith!;
          return reply;
        }),
      ],
    );
    container.read(liveCartSyncProvider).start();
    return container;
  }

  void add(ProviderContainer c) => c
      .read(cartControllerProvider.notifier)
      .addItem(product: _burger, merchantId: 9, merchantName: 'روزا');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sent = [];
    failWith = null;
    reply = const {'enabled': true};
  });

  testWidgets('rapid edits become one update with the final cart', (t) async {
    final c = build(_signedIn(1));
    add(c);
    await t.pump(const Duration(seconds: 1));
    add(c);
    await t.pump(const Duration(seconds: 2));
    expect(sent, isEmpty);
    await t.pump(const Duration(seconds: 2));
    expect(sent, hasLength(1));
    final line = (sent.single['items'] as List).single as Map;
    expect(line['quantity'], 2);
    expect(line['unitPrice'], 5000);
    expect(line['merchantId'], 9);
    expect(sent.single['signal'], 'cart');
    c.dispose();
  });

  testWidgets('guests, unverified customers and staff are never sent', (
    t,
  ) async {
    for (final state in [
      const AuthState(guestMode: true),
      _signedIn(1, verified: false),
      _signedIn(1, role: 'admin'),
    ]) {
      final c = build(state);
      add(c);
      c.read(liveCartSyncProvider).cartOpened();
      await t.pump(const Duration(seconds: 70));
      expect(sent, isEmpty);
      c.dispose();
    }
  });

  testWidgets('does nothing until the customer app starts it', (t) async {
    final c = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(
          (ref) => auth = _Auth(ref, _signedIn(1)),
        ),
        liveCartSenderProvider.overrideWithValue((body) async {
          sent.add(body);
          return reply;
        }),
      ],
    );
    add(c);
    c.read(liveCartSyncProvider).cartOpened();
    await t.pump(const Duration(seconds: 10));
    expect(sent, isEmpty);
    c.dispose();
  });

  testWidgets('opening the cart and checkout are sent at once, in order', (
    t,
  ) async {
    final c = build(_signedIn(1));
    add(c);
    c.read(liveCartSyncProvider).cartOpened();
    await t.pump();
    c.read(liveCartSyncProvider).reachedCheckout();
    await t.pump();
    expect(sent.map((b) => b['signal']), ['cart_opened', 'checkout']);
    expect(sent.map((b) => b['seq']), [1, 2]);
    await t.pump(const Duration(seconds: 5));
    expect(sent, hasLength(2));
    c.dispose();
  });

  testWidgets('a minute in the app reports dwell once', (t) async {
    final c = build(_signedIn(1));
    add(c);
    await t.pump(const Duration(seconds: 61));
    await t.pump();
    expect(sent.map((b) => b['signal']), ['cart', 'dwell']);
    await t.pump(const Duration(minutes: 5));
    expect(sent, hasLength(2));
    c.dispose();
  });

  testWidgets('emptying the cart is reported and cancels dwell', (t) async {
    final c = build(_signedIn(1));
    add(c);
    await t.pump(const Duration(seconds: 4));
    c.read(cartControllerProvider.notifier).clear();
    await t.pump(const Duration(seconds: 4));
    expect(sent.last['items'], isEmpty);
    await t.pump(const Duration(minutes: 2));
    expect(sent, hasLength(2));
    c.dispose();
  });

  testWidgets('editing only the note sends nothing', (t) async {
    final c = build(_signedIn(1));
    add(c);
    await t.pump(const Duration(seconds: 4));
    c.read(cartControllerProvider.notifier).setDraftNote('بدون بصل');
    await t.pump(const Duration(seconds: 4));
    expect(sent, hasLength(1));
    c.dispose();
  });

  testWidgets('a failed checkout signal survives until it is delivered', (
    t,
  ) async {
    failWith = DioException.connectionError(
      requestOptions: RequestOptions(),
      reason: 'offline',
    );
    final c = build(_signedIn(1));
    add(c);
    c.read(liveCartSyncProvider).reachedCheckout();
    await t.pump(const Duration(seconds: 16));
    await t.pump(const Duration(seconds: 31));
    expect(sent.every((b) => b['signal'] == 'checkout'), isTrue);
    expect(sent.length, greaterThanOrEqualTo(3));
    // Retries run out, then the app comes back with a network.
    await t.pump(const Duration(minutes: 10));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(minutes: 1));
    }
    final attempts = sent.length;
    await t.pump(const Duration(minutes: 10));
    expect(sent, hasLength(attempts));
    failWith = null;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(sent, hasLength(attempts + 1));
    expect(sent.last['signal'], 'checkout');
    await t.pump(const Duration(minutes: 5));
    expect(sent, hasLength(attempts + 1));
    c.dispose();
  });

  testWidgets('a failed checkout never jumps to the next basket', (t) async {
    failWith = DioException.connectionError(
      requestOptions: RequestOptions(),
      reason: 'offline',
    );
    final c = build(_signedIn(1));
    add(c);
    final gate = Completer<void>();
    hold = gate;
    c.read(liveCartSyncProvider).reachedCheckout();
    await t.pump();
    c.read(cartControllerProvider.notifier).clear();
    gate.complete();
    hold = null;
    await t.pump();
    failWith = null;
    add(c);
    await t.pump(const Duration(seconds: 4));
    expect(sent.last['signal'], 'cart');
    expect(sent.last['items'], hasLength(1));
    c.dispose();
  });

  testWidgets('a change made while the session is loading is sent after', (
    t,
  ) async {
    final c = build(_signedIn(1));
    auth.set(AuthState(token: 'token', user: _user(1), loading: true));
    add(c);
    await t.pump(const Duration(seconds: 10));
    expect(sent, isEmpty);
    auth.set(_signedIn(1));
    await t.pump();
    expect(sent, hasLength(1));
    c.dispose();
  });

  testWidgets('an older server or a switched-off feature stops traffic', (
    t,
  ) async {
    failWith = DioException.badResponse(
      statusCode: 404,
      requestOptions: RequestOptions(),
      response: Response(requestOptions: RequestOptions(), statusCode: 404),
    );
    final c = build(_signedIn(1));
    add(c);
    await t.pump(const Duration(seconds: 4));
    add(c);
    await t.pump(const Duration(seconds: 70));
    expect(sent, hasLength(1));
    c.dispose();
  });

  testWidgets('signing out cancels a pending update', (t) async {
    final c = build(_signedIn(1));
    add(c);
    auth.set(const AuthState());
    await t.pump(const Duration(seconds: 70));
    expect(sent, isEmpty);
    c.dispose();
  });

  testWidgets('a cart restored from disk is not sent by itself', (t) async {
    final first = build(_signedIn(1));
    add(first);
    await t.pump(const Duration(seconds: 4));
    first.dispose();
    await t.pump(const Duration(seconds: 1));
    sent.clear();

    final second = build(_signedIn(1));
    await t.pump(const Duration(seconds: 1));
    expect(second.read(cartControllerProvider).items, isNotEmpty);
    await t.pump(const Duration(seconds: 70));
    expect(sent, isEmpty);
    second.read(liveCartSyncProvider).cartOpened();
    await t.pump();
    expect(sent.single['signal'], 'cart_opened');
    second.dispose();
  });
}
