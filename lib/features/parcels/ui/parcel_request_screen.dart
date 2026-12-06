import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/image_picker_service.dart';
import '../../../core/files/local_image_file.dart';
import '../../auth/state/auth_controller.dart';
import '../data/parcels_api.dart';
import 'parcels_screens.dart';

/// «توصيل الأغراض»: one short form — photo, item, two addresses, recipient —
/// and the flat price; Maslaki sends a courier to pick it up.
class ParcelRequestScreen extends ConsumerStatefulWidget {
  const ParcelRequestScreen({super.key});

  @override
  ConsumerState<ParcelRequestScreen> createState() =>
      _ParcelRequestScreenState();
}

class _ParcelRequestScreenState extends ConsumerState<ParcelRequestScreen> {
  final _form = GlobalKey<FormState>();
  final _item = TextEditingController();
  final _note = TextEditingController();
  final _pickup = TextEditingController();
  final _pickupPhone = TextEditingController();
  final _recipient = TextEditingController();
  final _recipientPhone = TextEditingController();
  final _dropoff = TextEditingController();
  LocalImageFile? _image;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authControllerProvider).user;
    if (user != null) {
      final parts = [
        if (user.block.trim().isNotEmpty) 'بلوك ${user.block.trim()}',
        if (user.buildingNumber.trim().isNotEmpty)
          'عمارة ${user.buildingNumber.trim()}',
        if (user.apartment.trim().isNotEmpty) 'شقة ${user.apartment.trim()}',
      ];
      if (parts.isNotEmpty) _pickup.text = 'بسماية ${parts.join(' ')}';
      _pickupPhone.text = user.phone;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _item,
      _note,
      _pickup,
      _pickupPhone,
      _recipient,
      _recipientPhone,
      _dropoff,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto({bool camera = false}) async {
    final image = camera
        ? await captureImageFromCamera()
        : await pickImageFromDevice();
    if (image != null && mounted) setState(() => _image = image);
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final parcel = await ref.read(parcelsApiProvider).create({
        'itemName': _item.text.trim(),
        'itemNote': _note.text.trim(),
        'pickupAddress': _pickup.text.trim(),
        'pickupPhone': _pickupPhone.text.trim(),
        'dropoffAddress': _dropoff.text.trim(),
        'recipientName': _recipient.text.trim(),
        'recipientPhone': _recipientPhone.text.trim(),
      }, image: _image);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ParcelDetailScreen(
            parcelId: (parcel['id'] as num?)?.toInt() ?? 0,
            justCreated: true,
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = parcelErrorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String? _required(String? v, String msg) =>
      (v ?? '').trim().length < 2 ? msg : null;

  String? _phone(String? v, {bool optional = false}) {
    final digits = (v ?? '').replaceAll(RegExp(r'[^\d]'), '');
    if (optional && digits.isEmpty) return null;
    final ok =
        RegExp(r'^07\d{9}$').hasMatch(digits) ||
        RegExp(r'^9647\d{9}$').hasMatch(digits) ||
        RegExp(r'^7\d{9}$').hasMatch(digits);
    return ok ? null : 'رقم موبايل غير صحيح';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('توصيل الأغراض'),
        actions: [
          TextButton.icon(
            key: const ValueKey('parcels-mine'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MyParcelsScreen()),
            ),
            icon: const Icon(Icons.receipt_long_rounded),
            label: const Text('طلباتي'),
          ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Text('📦', style: TextStyle(fontSize: 34)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'نستلم غرضك من بابك ونوصله لأي شخص تريده بنفس اليوم.',
                        style: TextStyle(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _PhotoBox(
                image: _image,
                onGallery: () => unawaited(_pickPhoto()),
                onCamera: () => unawaited(_pickPhoto(camera: true)),
                onClear: () => setState(() => _image = null),
              ),
              const SizedBox(height: 14),
              _field(
                key: 'parcel-item',
                controller: _item,
                label: 'اسم الغرض',
                hint: 'مثل: مفاتيح، أوراق، كيس ملابس',
                icon: Icons.inventory_2_rounded,
                validator: (v) => _required(v, 'اكتب اسم الغرض'),
                max: 120,
              ),
              _field(
                key: 'parcel-note',
                controller: _note,
                label: 'ملاحظة للمندوب (اختياري)',
                icon: Icons.sticky_note_2_outlined,
                max: 300,
              ),
              const _Section('من وين نستلم؟'),
              _field(
                key: 'parcel-pickup',
                controller: _pickup,
                label: 'عنوانك',
                icon: Icons.home_rounded,
                validator: (v) => _required(v, 'اكتب عنوان الاستلام'),
                max: 300,
              ),
              _field(
                key: 'parcel-pickup-phone',
                controller: _pickupPhone,
                label: 'رقمك',
                icon: Icons.phone_rounded,
                keyboard: TextInputType.phone,
                validator: (v) => _phone(v, optional: true),
              ),
              const _Section('لمن نوصل؟'),
              _field(
                key: 'parcel-recipient',
                controller: _recipient,
                label: 'اسم المستلم',
                icon: Icons.person_rounded,
                validator: (v) => _required(v, 'اكتب اسم المستلم'),
                max: 80,
              ),
              _field(
                key: 'parcel-recipient-phone',
                controller: _recipientPhone,
                label: 'رقم هاتف المستلم (مطلوب للمندوب)',
                hint: 'يظهر للمندوب والإدارة بعد تعيين الطلب',
                icon: Icons.phone_in_talk_rounded,
                keyboard: TextInputType.phone,
                validator: _phone,
              ),
              _field(
                key: 'parcel-dropoff',
                controller: _dropoff,
                label: 'عنوان المستلم',
                hint: 'البلوك، العمارة، الشقة أو أقرب نقطة دالة',
                icon: Icons.location_on_rounded,
                validator: (v) => _required(v, 'اكتب عنوان التوصيل'),
                max: 300,
              ),
              const SizedBox(height: 8),
              const ParcelPriceCard(),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: scheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('parcel-send'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: _sending ? null : () => unawaited(_send()),
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delivery_dining_rounded),
                label: Text(
                  _sending
                      ? 'لحظة…'
                      : 'اطلب التوصيل • ${parcelMoney(parcelTotal)}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field({
    required String key,
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    String? Function(String?)? validator,
    TextInputType? keyboard,
    int? max,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      key: ValueKey(key),
      controller: controller,
      validator: validator,
      keyboardType: keyboard,
      maxLength: max,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        counterText: '',
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
    ),
  );
}

class _PhotoBox extends StatelessWidget {
  const _PhotoBox({
    required this.image,
    required this.onGallery,
    required this.onCamera,
    required this.onClear,
  });

  final LocalImageFile? image;
  final VoidCallback onGallery;
  final VoidCallback onCamera;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bytes = image?.bytes;
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: bytes != null && bytes.isNotEmpty
          ? Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(bytes, fit: BoxFit.cover),
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: IconButton.filled(
                    tooltip: 'إزالة الصورة',
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add_a_photo_rounded,
                  size: 34,
                  color: scheme.primary,
                ),
                const SizedBox(height: 6),
                const Text(
                  'صورة الغرض (تساعد المندوب يعرفه)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('parcel-photo-camera'),
                      onPressed: onCamera,
                      icon: const Icon(Icons.photo_camera_rounded),
                      label: const Text('كاميرا'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('parcel-photo-gallery'),
                      onPressed: onGallery,
                      icon: const Icon(Icons.photo_library_rounded),
                      label: const Text('المعرض'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// 1000 delivery + 500 service, paid in cash.
class ParcelPriceCard extends StatelessWidget {
  const ParcelPriceCard({super.key, this.parcel});

  final Map<String, dynamic>? parcel;

  @override
  Widget build(BuildContext context) {
    final delivery = parcel?['deliveryFee'] ?? parcelDeliveryFee;
    final service = parcel?['serviceFee'] ?? parcelServiceFee;
    final total = parcel?['total'] ?? parcelTotal;
    Widget row(String a, Object b, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              a,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            parcelMoney(b),
            style: TextStyle(
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            row('أجور التوصيل', delivery),
            row('أجور الخدمة', service),
            const Divider(),
            row('المجموع', total, bold: true),
            const SizedBox(height: 4),
            const Row(
              children: [
                Icon(Icons.payments_outlined, size: 18),
                SizedBox(width: 6),
                Expanded(child: Text('الدفع نقداً للمندوب عند الاستلام')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
