import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_guard.dart';
import '../../../core/files/image_picker_service.dart';
import '../../../core/files/local_image_file.dart';
import '../../../core/network/api_error_mapper.dart';
import '../../auth/state/auth_controller.dart';
import '../data/open_market_api.dart';
import '../data/open_market_catalog.dart';
import '../data/open_market_value_parser.dart';

class OpenMarketEditorScreen extends ConsumerStatefulWidget {
  const OpenMarketEditorScreen({super.key, this.listing});
  final Map<String, dynamic>? listing;
  @override
  ConsumerState<OpenMarketEditorScreen> createState() =>
      _OpenMarketEditorScreenState();
}

class _OpenMarketEditorScreenState
    extends ConsumerState<OpenMarketEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _usageDuration = TextEditingController();
  final _location = TextEditingController(text: 'بسماية');
  late final TextEditingController _phone;
  late final TextEditingController _whatsapp;
  final _attributeControllers = <String, TextEditingController>{};
  List<LocalImageFile> _images = const [];
  List<String> _existingImages = const [];
  String _category = 'furniture';
  String? _subcategory = 'sofas';
  String? _brand = 'local';
  String _condition = 'used';
  bool _negotiable = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final phone = ref.read(authControllerProvider).user?.phone ?? '';
    _phone = TextEditingController(text: phone);
    _whatsapp = TextEditingController(text: phone);
    final item = widget.listing;
    if (item != null) {
      _title.text = '${item['title'] ?? ''}';
      _description.text = '${item['description'] ?? ''}';
      _price.text = '${item['priceIqd'] ?? ''}';
      _usageDuration.text = '${item['usageDuration'] ?? ''}';
      _location.text = '${item['locationLabel'] ?? ''}';
      _phone.text = '${item['phone'] ?? phone}';
      _whatsapp.text = '${item['whatsappPhone'] ?? item['phone'] ?? phone}';
      _category = '${item['category'] ?? _category}';
      _subcategory = item['subcategory']?.toString();
      _brand = item['brand']?.toString();
      if (isOpenMarketSubcategoryHidden(_subcategory)) {
        _subcategory = null;
        _brand = null;
      }
      _condition = '${item['condition'] ?? _condition}';
      _negotiable = item['negotiable'] == true;
      _existingImages = openMarketStringList(item['images']);
      final attrs = item['attributes'];
      if (attrs is Map) {
        for (final entry in attrs.entries) {
          _attributeControllers['${entry.key}'] = TextEditingController(
            text: '${entry.value}',
          );
        }
      }
    }
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _description,
      _price,
      _usageDuration,
      _location,
      _phone,
      _whatsapp,
      ..._attributeControllers.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final images = await pickMultipleImagesFromDevice(maxFiles: 8);
    if (mounted && images.isNotEmpty) setState(() => _images = images);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_images.isEmpty && _existingImages.isEmpty) {
      setState(() => _error = 'أضف صورة واضحة واحدة على الأقل.');
      return;
    }
    // The session may have ended while the form was open; keep the draft.
    final signedIn = await requireAuthBeforeAction(
      context,
      featureArabic: 'سجّل الدخول لنشر إعلان في السوق المفتوح.',
      featureEnglish: 'Sign in to publish a listing in the open market.',
    );
    if (!signedIn || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        'category': _category,
        'subcategory': _subcategory,
        'brand': _brand,
        'attributes': jsonEncode({
          for (final entry in _attributeControllers.entries)
            if (entry.value.text.trim().isNotEmpty)
              entry.key: entry.value.text.trim(),
        }),
        'listingKind': 'sale',
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'condition': _condition,
        'usageDuration': _usageDuration.text.trim(),
        'priceIqd':
            int.tryParse(_price.text.replaceAll(RegExp(r'\D'), '')) ?? 0,
        'negotiable': _negotiable,
        'locationLabel': _location.text.trim(),
        'phone': _phone.text.trim(),
        'whatsappPhone': _whatsapp.text.trim(),
      };
      final id = openMarketInt(widget.listing?['id']);
      if (id == null) {
        await ref.read(openMarketApiProvider).create(body, _images);
      } else {
        await ref.read(openMarketApiProvider).update(id, body, _images);
      }
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = mapAnyError(
            error,
            fallback: 'تعذر نشر الإعلان. حاول مجددًا.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _selectCategory(String category) {
    final node = marketCategory(category);
    setState(() {
      _category = category;
      _subcategory = node == null || node.subcategories.isEmpty
          ? null
          : node.subcategories.first.code;
      final firstSubcategory = node == null || node.subcategories.isEmpty
          ? null
          : node.subcategories.first;
      _brand = firstSubcategory == null || firstSubcategory.brands.isEmpty
          ? null
          : firstSubcategory.brands.first;
      _resetAttributeControllers();
    });
  }

  void _selectSubcategory(String? value) {
    final node = marketSubcategory(_category, value);
    setState(() {
      _subcategory = value;
      _brand = node == null || node.brands.isEmpty ? null : node.brands.first;
      _resetAttributeControllers();
    });
  }

  void _resetAttributeControllers() {
    for (final controller in _attributeControllers.values) {
      controller.dispose();
    }
    _attributeControllers.clear();
  }

  TextEditingController _attributeController(String code) =>
      _attributeControllers.putIfAbsent(code, TextEditingController.new);

  Widget _attributeField(String code) {
    final definition = marketFields[code];
    if (definition == null) return const SizedBox.shrink();
    final controller = _attributeController(code);
    if (definition.kind == MarketFieldKind.select) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          decoration: InputDecoration(
            labelText: definition.label,
            border: const OutlineInputBorder(),
          ),
          items: definition.options
              .map(
                (option) =>
                    DropdownMenuItem(value: option, child: Text(option)),
              )
              .toList(),
          onChanged: (value) => controller.text = value ?? '',
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: definition.kind == MarketFieldKind.number
            ? TextInputType.number
            : TextInputType.text,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: definition.label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.listing == null ? 'بيع غرضك' : 'تعديل الإعلان'),
    ),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          children: [
            Text(
              'أضف صورًا واضحة',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 112,
              child: Row(
                children: [
                  InkWell(
                    onTap: _saving ? null : _pick,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined),
                          SizedBox(height: 6),
                          Text('إضافة صور'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _images.isNotEmpty
                          ? _images.length
                          : _existingImages.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: _images.isNotEmpty
                            ? Image.memory(
                                _images[i].bytes!,
                                width: 112,
                                height: 112,
                                fit: BoxFit.cover,
                              )
                            : Image.network(
                                _existingImages[i],
                                width: 112,
                                height: 112,
                                fit: BoxFit.cover,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'القسم',
                border: OutlineInputBorder(),
              ),
              items: openMarketCategories
                  .skip(1)
                  .map((e) => DropdownMenuItem(value: e.$1, child: Text(e.$2)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _selectCategory(v);
              },
            ),
            if (marketCategory(_category) case final category?) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('subcategory:$_category:$_subcategory'),
                initialValue: _subcategory,
                decoration: const InputDecoration(
                  labelText: 'النوع',
                  border: OutlineInputBorder(),
                ),
                items: category.subcategories
                    .map(
                      (e) =>
                          DropdownMenuItem(value: e.code, child: Text(e.label)),
                    )
                    .toList(),
                onChanged: _selectSubcategory,
                validator: (value) => value == null ? 'اختر نوع الغرض' : null,
              ),
            ],
            if (marketSubcategory(_category, _subcategory)
                case final subcategory?) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('brand:$_category:$_subcategory:$_brand'),
                initialValue: _brand,
                decoration: const InputDecoration(
                  labelText: 'الماركة',
                  border: OutlineInputBorder(),
                ),
                items: subcategory.brands
                    .map(
                      (code) => DropdownMenuItem(
                        value: code,
                        child: Row(
                          children: [
                            _BrandMark(code: code),
                            const SizedBox(width: 10),
                            Text(marketBrandNames[code] ?? code),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _brand = value),
              ),
              const SizedBox(height: 12),
              ...subcategory.fields.map(_attributeField),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _title,
              textInputAction: TextInputAction.next,
              maxLength: 180,
              decoration: const InputDecoration(
                labelText: 'عنوان الإعلان',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v ?? '').trim().length < 3 ? 'اكتب عنوانًا واضحًا' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              minLines: 3,
              maxLines: 6,
              maxLength: 4000,
              decoration: const InputDecoration(
                labelText: 'الوصف والتفاصيل',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'used', label: Text('مستعمل')),
                ButtonSegment(value: 'like_new', label: Text('كالجديد')),
                ButtonSegment(value: 'new', label: Text('جديد')),
              ],
              selected: {_condition},
              onSelectionChanged: (v) => setState(() => _condition = v.first),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _usageDuration,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'مدة الاستخدام',
                hintText: 'مثال: 6 أشهر أو سنة واحدة',
                prefixIcon: Icon(Icons.schedule_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _price,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'السعر بالدينار',
                suffixText: 'د.ع',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  int.tryParse((v ?? '').replaceAll(RegExp(r'\D'), '')) == null
                  ? 'أدخل السعر'
                  : null,
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('السعر قابل للتفاوض'),
              value: _negotiable,
              onChanged: (v) => setState(() => _negotiable = v),
            ),
            TextFormField(
              controller: _location,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'المنطقة / المجمع',
                prefixIcon: Icon(Icons.location_on_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'رقم الاتصال',
                prefixIcon: Icon(Icons.phone_outlined),
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'رقم الاتصال مطلوب' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _whatsapp,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'رقم واتساب',
                prefixIcon: Icon(Icons.chat_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.publish_rounded),
              label: Text(
                widget.listing == null ? 'نشر الإعلان' : 'حفظ التعديلات',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final name = marketBrandNames[code] ?? code;
    final icon = marketBrandIcons[code];
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: icon == null
          ? Text(
              name.characters.take(2).toString().toUpperCase(),
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900),
            )
          : Icon(icon, size: 20),
    );
  }
}
