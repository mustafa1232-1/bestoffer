import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/parcels_api.dart';
import 'parcels_screens.dart';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Delivery app: open «توصيل الأغراض» requests to take, and the ones this
/// courier carries (pick up, then deliver). Refreshes every 15 seconds.
class CourierParcelsScreen extends ConsumerStatefulWidget {
  const CourierParcelsScreen({super.key});

  @override
  ConsumerState<CourierParcelsScreen> createState() =>
      _CourierParcelsScreenState();
}

class _CourierParcelsScreenState extends ConsumerState<CourierParcelsScreen> {
  List<Map<String, dynamic>> _open = const [];
  List<Map<String, dynamic>> _mine = const [];
  bool _loaded = false;
  String? _error;
  final Set<int> _busy = {};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final b = await ref.read(parcelsApiProvider).board();
      if (!mounted) return;
      setState(() {
        _open = b.open;
        _mine = b.mine;
        _loaded = true;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loaded = true;
          _error = parcelErrorText(error);
        });
      }
    }
  }

  Future<void> _step(Map<String, dynamic> p, String step, String done) async {
    final id = _int(p['id']);
    setState(() => _busy.add(id));
    try {
      await ref.read(parcelsApiProvider).step(id, step);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parcelErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('توصيل الأغراض'),
        actions: [
          IconButton(
            tooltip: 'السجل',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const _CourierParcelHistory(),
              ),
            ),
            icon: const Icon(Icons.history_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
            children: [
              if (!_loaded)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!),
                ),
              if (_mine.isNotEmpty) ...[
                const _Title('أغراض معي'),
                for (final p in _mine)
                  _ParcelCard(
                    parcel: p,
                    mine: true,
                    busy: _busy.contains(_int(p['id'])),
                    onAction: p['status'] == 'accepted'
                        ? () => _step(p, 'picked-up', 'تم تسجيل الاستلام 📦')
                        : () => _step(p, 'delivered', 'تم التوصيل ✅ شكراً'),
                    actionLabel: p['status'] == 'accepted'
                        ? 'استلمت الغرض'
                        : 'تم التوصيل',
                  ),
                const SizedBox(height: 12),
              ],
              if (_loaded) const _Title('طلبات جديدة'),
              if (_loaded && _open.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'ماكو طلبات توصيل أغراض الآن.\nتوصلك إشعار أول ما ينزل طلب.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              for (final p in _open)
                _ParcelCard(
                  parcel: p,
                  mine: false,
                  busy: _busy.contains(_int(p['id'])),
                  onAction: () =>
                      _step(p, 'accept', 'الطلب صار عندك، روح استلم الغرض'),
                  actionLabel: 'قبول الطلب',
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
    ),
  );
}

class _ParcelCard extends StatelessWidget {
  const _ParcelCard({
    required this.parcel,
    required this.mine,
    required this.busy,
    required this.onAction,
    required this.actionLabel,
  });

  final Map<String, dynamic> parcel;
  final bool mine;
  final bool busy;
  final Future<void> Function() onAction;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final p = parcel;
    return Card(
      key: ValueKey('courier-parcel-${p['id']}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ParcelThumb(url: p['imageUrl'] as String?, size: 56),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${p['itemName']}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if ('${p['itemNote'] ?? ''}'.isNotEmpty)
                        Text('${p['itemNote']}'),
                      Text(mine ? '${p['statusText']}' : 'نقداً عند الاستلام'),
                    ],
                  ),
                ),
                Text(
                  parcelMoney(p['total']),
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ParcelAddresses(parcel: p, showPhones: mine),
            const SizedBox(height: 6),
            FilledButton(
              onPressed: busy ? null : () => unawaited(onAction()),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: Text(busy ? 'لحظة…' : actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _CourierParcelHistory extends ConsumerWidget {
  const _CourierParcelHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('أغراض وصّلتها')),
      body: SafeArea(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: ref.read(parcelsApiProvider).history(),
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text(parcelErrorText(snap.error!)));
            }
            final rows = snap.data;
            if (rows == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (rows.isEmpty) {
              return const Center(child: Text('ما وصّلت أغراض بعد.'));
            }
            final total = rows.fold<int>(0, (s, p) => s + _int(p['total']));
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.payments_rounded),
                    title: Text('${rows.length} توصيلة'),
                    trailing: Text(
                      parcelMoney(total),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                for (final p in rows)
                  ListTile(
                    leading: ParcelThumb(url: p['imageUrl'] as String?),
                    title: Text('${p['itemName']}'),
                    subtitle: Text('إلى ${p['recipientName']}'),
                    trailing: Text(parcelMoney(p['total'])),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
