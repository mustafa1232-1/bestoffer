import 'dart:async';

import 'package:core_design_system/core_design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/locale_text.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../../core/utils/currency.dart';
import '../state/admin_controller.dart';
import 'monitoring_operations_list_screen.dart';

/// Live carts: what customers are adding before they order.
///
/// Shows "get ready" signals only. The customer's phone is never delivered to
/// this screen, and nothing here starts preparing food.
class AdminLiveCartsScreen extends ConsumerStatefulWidget {
  const AdminLiveCartsScreen({super.key, this.initialCartId});

  final int? initialCartId;

  @override
  ConsumerState<AdminLiveCartsScreen> createState() =>
      _AdminLiveCartsScreenState();
}

class _AdminLiveCartsScreenState extends ConsumerState<AdminLiveCartsScreen>
    with WidgetsBindingObserver {
  static const Duration _refreshEvery = Duration(seconds: 5);

  Timer? _timer;
  int _tab = 0; // 0 live, 1 finished, 2 statistics
  String? _stage;
  bool _loading = true;
  bool _inFlight = false;
  bool _foreground = true;
  int _generation = 0;
  Object? _error;
  Map<String, dynamic> _data = const {};
  bool _canSeeCouriers = false;
  bool _isSuperAdmin = false;
  final Set<int> _handling = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    unawaited(_loadPermissions());
    _timer = Timer.periodic(_refreshEvery, (_) {
      if (_tab == 0 && _foreground) unawaited(_load());
    });
    final cartId = widget.initialCartId;
    if (cartId != null && cartId > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openDetails(cartId);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _tab == 0) unawaited(_load());
  }

  Future<void> _loadPermissions() async {
    try {
      final data = await ref.read(adminApiProvider).myPermissions();
      final allowed =
          data['wildcard'] == true ||
          _maps(data['permissions'])
              .any((entry) => entry['key'] == 'delivery.couriers.read');
      if (!mounted) return;
      setState(() {
        _canSeeCouriers = allowed;
        _isSuperAdmin = data['isSuperAdmin'] == true;
      });
    } catch (_) {
      // The shortcut simply stays hidden.
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _generation += 1;
      _inFlight = false;
      setState(() {
        _loading = true;
        _error = null;
        _data = const {};
      });
    }
    if (_inFlight) return;
    _inFlight = true;
    final generation = _generation;
    try {
      final api = ref.read(adminApiProvider);
      final data = _tab == 2
          ? await api.liveCartStats()
          : await api.liveCarts(
              scope: _tab == 1 ? 'closed' : 'active',
              stage: _tab == 0 ? _stage : null,
            );
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = data;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    } finally {
      if (generation == _generation) _inFlight = false;
    }
  }

  Future<void> _setHandling(int cartId, bool handled) async {
    if (!_handling.add(cartId)) return;
    setState(() {});
    String? message;
    try {
      await ref
          .read(adminApiProvider)
          .setLiveCartHandling(cartId, handled: handled);
    } catch (error) {
      if (mounted) message = _handlingError(context, error);
    }
    if (!mounted) return;
    // A poll already in flight may predate this change: drop its answer.
    _generation += 1;
    _inFlight = false;
    setState(() => _handling.remove(cartId));
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    unawaited(_load());
  }

  void _openDetails(int cartId) {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _CartDetailsSheet(cartId: cartId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      context.lt(ar: 'مباشر', en: 'Live'),
      context.lt(ar: 'منتهية', en: 'Finished'),
      context.lt(ar: 'إحصائيات', en: 'Statistics'),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(context.lt(ar: 'السلات المباشرة', en: 'Live carts')),
        actions: [
          if (_canSeeCouriers)
            IconButton(
              tooltip: context.lt(ar: 'المندوبون', en: 'Couriers'),
              icon: const Icon(Icons.delivery_dining_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MonitoringOperationsListScreen(
                    mode: MonitoringOperationsMode.delivery,
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: context.lt(ar: 'تحديث', en: 'Refresh'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => unawaited(_load()),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(MaslakiSpacing.md),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    for (var i = 0; i < titles.length; i++)
                      ButtonSegment(value: i, label: Text(titles[i])),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (value) {
                    _tab = value.first;
                    unawaited(_load(reset: true));
                  },
                ),
              ),
            ),
            if (_error != null && _data.isNotEmpty)
              _Banner(
                text: context.lt(
                  ar: 'انقطع التحديث. المعروض قد يكون قديماً.',
                  en: 'Updates stopped. This may be out of date.',
                ),
              ),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _data.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(MaslakiSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                mapAnyError(
                  _error!,
                  fallback: context.lt(
                    ar: 'تعذّر تحميل السلات.',
                    en: 'Unable to load carts.',
                  ),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: MaslakiSpacing.sm),
              FilledButton(
                onPressed: () => unawaited(_load(reset: true)),
                child: Text(context.lt(ar: 'إعادة المحاولة', en: 'Retry')),
              ),
            ],
          ),
        ),
      );
    }
    if (_tab == 2) return _Stats(data: _data);
    final carts = _maps(_data['carts']);
    final counters = _data['counters'] is Map
        ? Map<String, dynamic>.from(_data['counters'] as Map)
        : const <String, dynamic>{};
    final now =
        DateTime.tryParse('${_data['serverTime']}')?.toLocal() ??
        DateTime.now();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: MaslakiSpacing.md),
        children: [
          if (_data['enabled'] == false)
            _Banner(
              text: context.lt(
                ar: 'الميزة متوقفة من الخادم.',
                en: 'The feature is turned off on the server.',
              ),
            ),
          if (_tab == 0) _filters(context, counters),
          if (carts.isEmpty)
            MaslakiEmptyState(
              icon: Icons.shopping_cart_outlined,
              title: context.lt(ar: 'لا توجد سلات', en: 'No carts'),
              body: context.lt(
                ar: 'تظهر هنا سلة الزبون خلال ثوانٍ من إضافة أول منتج.',
                en: "A customer's cart appears here seconds after the first item.",
              ),
            ),
          for (final cart in carts)
            Padding(
              key: ValueKey('live-cart-${cart['id']}'),
              padding: const EdgeInsets.only(bottom: MaslakiSpacing.md),
              child: _CartCard(
                cart: cart,
                now: now,
                onOpen: () => _openDetails(_int(cart['id'])),
                busy: _handling.contains(_int(cart['id'])),
                canRelease: cart['handledByMe'] == true || _isSuperAdmin,
                onHandling: (handled) =>
                    unawaited(_setHandling(_int(cart['id']), handled)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filters(BuildContext context, Map<String, dynamic> counters) {
    Widget chip(String? stage, String label, int? count) => ChoiceChip(
      label: Text(count == null ? label : '$label ($count)'),
      selected: _stage == stage,
      onSelected: (_) {
        _stage = stage;
        unawaited(_load(reset: true));
      },
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: MaslakiSpacing.md),
      child: Wrap(
        spacing: MaslakiSpacing.sm,
        runSpacing: MaslakiSpacing.sm,
        children: [
          chip(
            null,
            context.lt(ar: 'الكل', en: 'All'),
            _int(counters['activeCarts']),
          ),
          chip(
            'checkout',
            _stageLabel(context, 'checkout'),
            _int(counters['cartsAtCheckout']),
          ),
          chip(
            'serious',
            _stageLabel(context, 'serious'),
            _int(counters['seriousCarts']),
          ),
          chip('browsing', _stageLabel(context, 'browsing'), null),
        ],
      ),
    );
  }
}

int _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse('${value ?? ''}') ?? 0;

List<Map<String, dynamic>> _maps(Object? value) => (value is List ? value : [])
    .whereType<Map>()
    .map((entry) => Map<String, dynamic>.from(entry))
    .toList(growable: false);

String _stageLabel(BuildContext context, String stage) => switch (stage) {
  'checkout' => context.lt(ar: '🔴 على وشك الطلب', en: '🔴 About to order'),
  'serious' => context.lt(ar: '🟠 جدي', en: '🟠 Serious'),
  _ => context.lt(ar: '🟡 يتصفح', en: '🟡 Browsing'),
};

/// "Serious" says why: opening the cart is a stronger sign than staying.
String _cartStageLabel(BuildContext context, Map<String, dynamic> cart) {
  final stage = '${cart['stage']}';
  if (stage != 'serious') return _stageLabel(context, stage);
  return cart['openedAt'] != null
      ? context.lt(ar: '🟠 فتح السلة', en: '🟠 Opened the cart')
      : context.lt(ar: '🟠 بقى دقيقة', en: '🟠 Stayed a minute');
}

String _handlingError(BuildContext context, Object error) {
  final data = error is DioException ? error.response?.data : null;
  final code = data is Map ? '${data['message'] ?? ''}' : '';
  if (code == 'LIVE_CART_HANDLED_BY_OTHER') {
    final details = data is Map ? data['details'] : null;
    final name = details is Map ? '${details['handledByName'] ?? ''}' : '';
    return name.isEmpty
        ? context.lt(
            ar: 'زميل آخر يتابع هذه السلة.',
            en: 'A colleague is following this cart.',
          )
        : context.lt(
            ar: '$name يتابع هذه السلة.',
            en: '$name is following this cart.',
          );
  }
  if (code == 'LIVE_CART_NOT_ACTIVE' || code == 'LIVE_CART_NOT_FOUND') {
    return context.lt(
      ar: 'هذه السلة انتهت أو صارت طلباً.',
      en: 'This cart is finished or became an order.',
    );
  }
  return mapAnyError(
    error,
    fallback: context.lt(ar: 'تعذّر حفظ المتابعة.', en: 'Unable to save.'),
  );
}

String _statusLabel(BuildContext context, String status) => switch (status) {
  'converted' => context.lt(ar: '✅ صار طلباً', en: '✅ Became an order'),
  'emptied' => context.lt(ar: 'أفرغ السلة', en: 'Emptied'),
  'abandoned' => context.lt(ar: 'ترك السلة', en: 'Abandoned'),
  _ => status,
};

String _ago(BuildContext context, Object? value, DateTime now) {
  final at = DateTime.tryParse('${value ?? ''}')?.toLocal();
  if (at == null) return '';
  final diff = now.difference(at);
  if (diff.inSeconds < 10) return context.lt(ar: 'الآن', en: 'now');
  if (diff.inMinutes < 1) {
    return context.lt(
      ar: 'قبل ${diff.inSeconds} ث',
      en: '${diff.inSeconds}s ago',
    );
  }
  if (diff.inHours < 1) {
    return context.lt(
      ar: 'قبل ${diff.inMinutes} د',
      en: '${diff.inMinutes}m ago',
    );
  }
  if (diff.inDays < 1) {
    return context.lt(ar: 'قبل ${diff.inHours} س', en: '${diff.inHours}h ago');
  }
  return context.lt(ar: 'قبل ${diff.inDays} يوم', en: '${diff.inDays}d ago');
}

String _eventText(BuildContext context, Map<String, dynamic> event) {
  final options = '${event['optionsLabel'] ?? ''}'.trim();
  final name =
      '${event['productName'] ?? ''}${options.isEmpty ? '' : ' ($options)'}';
  final before = _int(event['quantityBefore']);
  final after = _int(event['quantityAfter']);
  return switch ('${event['action']}') {
    'added' => context.lt(
      ar: '➕ أضاف $after× $name',
      en: '➕ Added $after× $name',
    ),
    'removed' => context.lt(ar: '➖ شال $name', en: '➖ Removed $name'),
    'restored' => context.lt(
      ar: '🔁 رجّع $after× $name',
      en: '🔁 Put back $after× $name',
    ),
    'increased' => context.lt(
      ar: '⬆️ $name: من $before إلى $after',
      en: '⬆️ $name: $before to $after',
    ),
    _ => context.lt(
      ar: '⬇️ $name: من $before إلى $after',
      en: '⬇️ $name: $before to $after',
    ),
  };
}

int? _statusCode(Object error) =>
    error is DioException ? error.response?.statusCode : null;

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: MaslakiSpacing.sm),
      padding: const EdgeInsets.all(MaslakiSpacing.sm),
      color: scheme.errorContainer,
      child: Text(text, style: TextStyle(color: scheme.onErrorContainer)),
    );
  }
}

class _CartCard extends StatelessWidget {
  const _CartCard({
    required this.cart,
    required this.now,
    required this.onOpen,
    required this.busy,
    required this.canRelease,
    required this.onHandling,
  });

  final Map<String, dynamic> cart;
  final DateTime now;
  final VoidCallback onOpen;
  final bool busy;
  final bool canRelease;
  final ValueChanged<bool> onHandling;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = cart['status'] == 'active';
    final stage = '${cart['stage']}';
    final place = [
      '${cart['customerBlock'] ?? ''}'.trim(),
      '${cart['customerBuilding'] ?? ''}'.trim(),
    ].where((part) => part.isNotEmpty).join(' / ');
    final delivered = _int(cart['deliveredOrders']);
    final cancelled = _int(cart['cancelledOrders']);
    final orderIds = (cart['orderIds'] as List? ?? const []).join(', #');
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: active && stage == 'checkout'
              ? theme.colorScheme.error
              : theme.colorScheme.outlineVariant,
          width: active && stage == 'checkout' ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(MaslakiSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${cart['customerName'] ?? context.lt(ar: 'زبون', en: 'Customer')}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: MaslakiSpacing.sm),
                  Text(
                    active
                        ? _cartStageLabel(context, cart)
                        : _statusLabel(context, '${cart['status']}'),
                    style: theme.textTheme.labelLarge,
                  ),
                ],
              ),
              Text(
                [
                  if (place.isNotEmpty) place,
                  if (delivered == 0)
                    context.lt(ar: 'زبون جديد', en: 'New customer')
                  else
                    context.lt(
                      ar: '$delivered طلب مكتمل',
                      en: '$delivered completed',
                    ),
                  if (cancelled > 0)
                    context.lt(
                      ar: '$cancelled ملغى',
                      en: '$cancelled cancelled',
                    ),
                  _ago(context, cart['lastActivityAt'], now),
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              if (orderIds.isNotEmpty)
                Text(
                  context.lt(ar: 'الطلب #$orderIds', en: 'Order #$orderIds'),
                  style: theme.textTheme.bodySmall,
                ),
              _HandlingRow(
                cart: cart,
                busy: busy,
                canRelease: canRelease,
                onHandling: active ? onHandling : null,
              ),
              for (final store in _maps(cart['stores'])) ...[
                const Divider(),
                _StoreBlock(store: store),
              ],
              const Divider(),
              Text(
                context.lt(
                  ar: '${_int(cart['itemsCount'])} قطعة · تقريباً ${formatIqd((cart['estimatedSubtotal'] as num?) ?? 0)}',
                  en: '${_int(cart['itemsCount'])} items · about ${formatIqd((cart['estimatedSubtotal'] as num?) ?? 0)}',
                ),
                style: theme.textTheme.titleSmall,
              ),
              for (final event in _maps(cart['events']))
                Text(
                  '${_eventText(context, event)} · ${_ago(context, event['createdAt'], now)}',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HandlingRow extends StatelessWidget {
  const _HandlingRow({
    required this.cart,
    required this.busy,
    required this.canRelease,
    required this.onHandling,
  });

  final Map<String, dynamic> cart;
  final bool busy;
  final bool canRelease;

  /// Null once the cart is finished: the name stays, the buttons go.
  final ValueChanged<bool>? onHandling;

  @override
  Widget build(BuildContext context) {
    final name = '${cart['handledByName'] ?? ''}'.trim();
    final mine = cart['handledByMe'] == true;
    final change = onHandling;
    if (name.isEmpty) {
      if (change == null) return const SizedBox.shrink();
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton.tonalIcon(
          key: ValueKey('handle-${cart['id']}'),
          onPressed: busy ? null : () => change(true),
          icon: const Icon(Icons.back_hand_outlined),
          label: Text(context.lt(ar: 'أنا متابعها', en: "I'm on it")),
        ),
      );
    }
    return Row(
      children: [
        const Icon(Icons.person_pin_circle_outlined, size: 18),
        const SizedBox(width: MaslakiSpacing.xs),
        Expanded(
          child: Text(
            mine
                ? context.lt(ar: 'أنت تتابعها', en: 'You are following it')
                : context.lt(ar: 'يتابعها: $name', en: 'Followed by: $name'),
          ),
        ),
        if (change != null && canRelease)
          TextButton(
            key: ValueKey('release-${cart['id']}'),
            onPressed: busy ? null : () => change(false),
            child: Text(context.lt(ar: 'اترك المتابعة', en: 'Release')),
          ),
      ],
    );
  }
}

class _StoreBlock extends StatelessWidget {
  const _StoreBlock({required this.store});

  final Map<String, dynamic> store;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${store['merchantName'] ?? ''}',
          style: theme.textTheme.titleSmall,
        ),
        for (final item in _maps(store['items']))
          Text(
            '${_int(item['quantity'])}× ${item['productName'] ?? ''}'
            '${'${item['optionsLabel'] ?? ''}'.isEmpty ? '' : ' (${item['optionsLabel']})'}',
          ),
      ],
    );
  }
}

class _CartDetailsSheet extends ConsumerStatefulWidget {
  const _CartDetailsSheet({required this.cartId});
  final int cartId;

  @override
  ConsumerState<_CartDetailsSheet> createState() => _CartDetailsSheetState();
}

class _CartDetailsSheetState extends ConsumerState<_CartDetailsSheet> {
  Timer? _timer;
  bool _inFlight = false;
  Map<String, dynamic>? _cart;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) return;
      if (_cart == null || _cart!['status'] == 'active') unawaited(_load());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      final cart = await ref.read(adminApiProvider).liveCart(widget.cartId);
      if (mounted) {
        setState(() {
          _cart = cart;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = _cart;
    final theme = Theme.of(context);
    if (cart == null) {
      return SizedBox(
        height: 220,
        child: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Text(
                  _statusCode(_error!) == 404
                      ? context.lt(
                          ar: 'هذه السلة لم تعد متاحة.',
                          en: 'This cart is no longer available.',
                        )
                      : context.lt(
                          ar: 'تعذّر التحميل. نعيد المحاولة…',
                          en: 'Unable to load. Retrying…',
                        ),
                ),
        ),
      );
    }
    final now = DateTime.now();
    final events = _maps(cart['events']);
    final stale = _error != null && cart['status'] == 'active';
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(MaslakiSpacing.md),
        children: [
          if (stale)
            _Banner(
              text: context.lt(
                ar: 'انقطع التحديث. المعروض قد يكون قديماً.',
                en: 'Updates stopped. This may be out of date.',
              ),
            ),
          Text(
            '${cart['customerName'] ?? ''} · ${cart['status'] == 'active' ? _cartStageLabel(context, cart) : _statusLabel(context, '${cart['status']}')}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: MaslakiSpacing.sm),
          for (final store in _maps(cart['stores'])) _StoreBlock(store: store),
          const Divider(),
          Text(
            context.lt(ar: 'كل التغييرات', en: 'All changes'),
            style: theme.textTheme.titleSmall,
          ),
          if (events.isEmpty)
            Text(context.lt(ar: 'لا توجد تغييرات.', en: 'No changes.')),
          for (final event in events)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${_eventText(context, event)} · ${_ago(context, event['createdAt'], now)}',
              ),
            ),
        ],
      ),
    );
  }
}

String _statLabel(BuildContext context, String step) => switch (step) {
  'stayed' => context.lt(
    ar: '🟠 بقى دقيقة ولم يفتح السلة',
    en: '🟠 Stayed a minute, never opened',
  ),
  'opened' => context.lt(ar: '🟠 فتح السلة', en: '🟠 Opened the cart'),
  'browsing' => context.lt(ar: 'كل السلات', en: 'All carts'),
  _ => _stageLabel(context, step),
};

class _Stats extends StatelessWidget {
  const _Stats({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stages = _maps(data['stages']);
    return ListView(
      padding: const EdgeInsets.all(MaslakiSpacing.md),
      children: [
        Text(
          context.lt(
            ar: 'آخر ${_int(data['days'])} يوماً: من كل 100 سلة وصلت المرحلة، كم صارت طلباً؟',
            en: 'Last ${_int(data['days'])} days: of carts that reached a stage, how many became orders?',
          ),
        ),
        const SizedBox(height: MaslakiSpacing.md),
        for (final row in stages)
          Card(
            child: ListTile(
              title: Text(_statLabel(context, '${row['stage']}')),
              subtitle: Text(
                [
                  context.lt(
                    ar: '${_int(row['converted'])} طلب من ${_int(row['total'])} سلة',
                    en: '${_int(row['converted'])} orders of ${_int(row['total'])} carts',
                  ),
                  if (row['medianSecondsToOrder'] != null)
                    context.lt(
                      ar: 'الوقت حتى الطلب: ${(_int(row['medianSecondsToOrder']) / 60).toStringAsFixed(1)} د',
                      en: 'Time to order: ${(_int(row['medianSecondsToOrder']) / 60).toStringAsFixed(1)} min',
                    ),
                ].join('\n'),
              ),
              trailing: Text(
                row['conversionRate'] == null
                    ? '—'
                    : '${row['conversionRate']}%',
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
        const SizedBox(height: MaslakiSpacing.sm),
        Text(
          context.lt(
            ar: 'لا تجهّز قبل الطلب اعتماداً على أقل من 50 سلة؛ الرقم الصغير يخدع.',
            en: 'Do not prepare early based on fewer than 50 carts; small samples mislead.',
          ),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
