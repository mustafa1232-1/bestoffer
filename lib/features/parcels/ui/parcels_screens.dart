import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/full_image_viewer.dart';
import '../../../core/media/cached_app_image.dart';
import '../data/parcels_api.dart';
import 'parcel_request_screen.dart';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

Future<void> callParcelPhone(String? phone) async {
  final p = (phone ?? '').trim();
  if (p.isEmpty) return;
  await launchUrl(Uri(scheme: 'tel', path: p));
}

/// The customer's parcel requests, newest first.
class MyParcelsScreen extends ConsumerStatefulWidget {
  const MyParcelsScreen({super.key});

  @override
  ConsumerState<MyParcelsScreen> createState() => _MyParcelsScreenState();
}

class _MyParcelsScreenState extends ConsumerState<MyParcelsScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await ref.read(parcelsApiProvider).mine();
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = parcelErrorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: const Text('طلبات توصيل الأغراض')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ParcelRequestScreen()),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('طلب جديد'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              if (_error != null) Text(_error!),
              if (rows == null && _error == null)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (rows != null && rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(
                    child: Text(
                      'ما عندك طلبات توصيل بعد.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              for (final p in rows ?? const <Map<String, dynamic>>[])
                Card(
                  child: ListTile(
                    leading: ParcelThumb(url: p['imageUrl'] as String?),
                    title: Text(
                      '${p['itemName']}',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    subtitle: Text(
                      'إلى ${p['recipientName']} • ${p['statusText']}',
                    ),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              ParcelDetailScreen(parcelId: _int(p['id'])),
                        ),
                      );
                      unawaited(_load());
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ParcelThumb extends StatelessWidget {
  const ParcelThumb({super.key, this.url, this.size = 48});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final u = (url ?? '').trim();
    return FullImageTap(
      imageUrl: u,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox.square(
          dimension: size,
          child: u.isEmpty
              ? ColoredBox(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: const Center(
                    child: Text('📦', style: TextStyle(fontSize: 22)),
                  ),
                )
              : CachedAppImage(imageUrl: u, fit: BoxFit.cover),
        ),
      ),
    );
  }
}

/// One request: the steps, the courier, and cancel while still waiting.
class ParcelDetailScreen extends ConsumerStatefulWidget {
  const ParcelDetailScreen({
    super.key,
    required this.parcelId,
    this.justCreated = false,
  });

  final int parcelId;
  final bool justCreated;

  @override
  ConsumerState<ParcelDetailScreen> createState() => _ParcelDetailScreenState();
}

class _ParcelDetailScreenState extends ConsumerState<ParcelDetailScreen> {
  Map<String, dynamic>? _parcel;
  String? _error;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // Light polling while the screen is open; pushes tell the rest.
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await ref.read(parcelsApiProvider).detail(widget.parcelId);
      if (mounted) {
        setState(() {
          _parcel = p;
          _error = null;
        });
      }
      if (const {'delivered', 'cancelled'}.contains(p['status'])) {
        _poll?.cancel();
      }
    } catch (error) {
      if (mounted) setState(() => _error = parcelErrorText(error));
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء الطلب؟'),
        content: const Text('ما راح يجي مندوب لاستلام الغرض.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إلغاء الطلب'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final p = await ref.read(parcelsApiProvider).cancel(widget.parcelId);
      if (mounted) setState(() => _parcel = p);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parcelErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _parcel;
    return Scaffold(
      appBar: AppBar(title: const Text('طلب توصيل')),
      body: SafeArea(
        child: p == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Text(_error!),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    if (widget.justCreated && p['status'] == 'pending')
                      Card(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        child: const Padding(
                          padding: EdgeInsets.all(14),
                          child: Text(
                            'وصل طلبك ✅ نبلغك أول ما يقبله مندوب.',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        ParcelThumb(url: p['imageUrl'] as String?, size: 72),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${p['itemName']}',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              if ('${p['itemNote'] ?? ''}'.isNotEmpty)
                                Text('${p['itemNote']}'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ParcelStepper(status: '${p['status']}'),
                    const SizedBox(height: 12),
                    ParcelAddresses(parcel: p),
                    if (p['courier'] is Map) ...[
                      const SizedBox(height: 8),
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.delivery_dining_rounded),
                          title: Text(
                            '${(p['courier'] as Map)['name'] ?? 'المندوب'}',
                          ),
                          subtitle: const Text('المندوب'),
                          trailing:
                              '${(p['courier'] as Map)['phone'] ?? ''}'.isEmpty
                              ? null
                              : IconButton.filledTonal(
                                  tooltip: 'اتصال بالمندوب',
                                  onPressed: () => unawaited(
                                    callParcelPhone(
                                      '${(p['courier'] as Map)['phone']}',
                                    ),
                                  ),
                                  icon: const Icon(Icons.call_rounded),
                                ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    ParcelPriceCard(parcel: p),
                    if (p['status'] == 'pending') ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        key: const ValueKey('parcel-cancel'),
                        onPressed: _busy ? null : () => unawaited(_cancel()),
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('إلغاء الطلب'),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

class ParcelStepper extends StatelessWidget {
  const ParcelStepper({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (status == 'cancelled') {
      return Card(
        color: scheme.errorContainer,
        child: const ListTile(
          leading: Icon(Icons.cancel_rounded),
          title: Text('الطلب ملغي'),
        ),
      );
    }
    final at = parcelStepIndex(status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            for (var i = 0; i < parcelSteps.length; i++)
              ListTile(
                dense: true,
                leading: Icon(
                  i < at || status == 'delivered'
                      ? Icons.check_circle_rounded
                      : i == at
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: i <= at ? scheme.primary : scheme.outline,
                ),
                title: Text(
                  parcelSteps[i].$2,
                  style: TextStyle(
                    fontWeight: i == at ? FontWeight.w900 : FontWeight.w600,
                    color: i <= at ? null : scheme.outline,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ParcelAddresses extends StatelessWidget {
  const ParcelAddresses({
    super.key,
    required this.parcel,
    this.showPhones = true,
  });

  final Map<String, dynamic> parcel;
  final bool showPhones;

  @override
  Widget build(BuildContext context) {
    final pickupPhone = '${parcel['pickupPhone'] ?? ''}';
    final recipientPhone = '${parcel['recipientPhone'] ?? ''}';
    Widget call(String phone, String tip) => phone.isEmpty || !showPhones
        ? const SizedBox.shrink()
        : IconButton(
            tooltip: tip,
            onPressed: () => unawaited(callParcelPhone(phone)),
            icon: const Icon(Icons.call_rounded),
          );
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.home_rounded),
            title: const Text('الاستلام من'),
            subtitle: Text(
              [
                '${parcel['pickupAddress']}',
                if ('${parcel['customerName'] ?? ''}'.isNotEmpty)
                  '${parcel['customerName']}',
                if (showPhones && pickupPhone.isNotEmpty) pickupPhone,
              ].join('\n'),
            ),
            trailing: call(pickupPhone, 'اتصال بالمرسل'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.location_on_rounded),
            title: const Text('التوصيل إلى'),
            subtitle: Text(
              [
                '${parcel['recipientName']}',
                '${parcel['dropoffAddress']}',
                if (showPhones && recipientPhone.isNotEmpty) recipientPhone,
              ].join('\n'),
            ),
            trailing: call(recipientPhone, 'اتصال بالمستلم'),
          ),
        ],
      ),
    );
  }
}
