import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../merchants/models/merchant_model.dart';
import '../../merchants/state/merchants_controller.dart';
import '../../merchants/ui/merchant_products_screen.dart';

/// Resolves a notification's merchant ID before opening the catalog.
///
/// Keeping this lookup in a small route lets notification payloads stay tiny
/// and ensures the customer always sees the current store information.
class CustomerNotificationCatalogTargetScreen extends ConsumerStatefulWidget {
  const CustomerNotificationCatalogTargetScreen({
    super.key,
    required this.merchantId,
    this.productId,
  });

  final int merchantId;
  final int? productId;

  @override
  ConsumerState<CustomerNotificationCatalogTargetScreen> createState() =>
      _CustomerNotificationCatalogTargetScreenState();
}

class _CustomerNotificationCatalogTargetScreenState
    extends ConsumerState<CustomerNotificationCatalogTargetScreen> {
  late Future<MerchantModel> _merchant;

  @override
  void initState() {
    super.initState();
    _merchant = _loadMerchant();
  }

  Future<MerchantModel> _loadMerchant() async {
    final raw = await ref.read(merchantsApiProvider).getById(widget.merchantId);
    return MerchantModel.fromJson(raw);
  }

  void _retry() => setState(() => _merchant = _loadMerchant());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MerchantModel>(
      future: _merchant,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return MerchantProductsScreen(
            merchant: snapshot.data!,
            initialProductId: widget.productId,
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('فتح المتجر')),
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.storefront_outlined, size: 56),
                      const SizedBox(height: 12),
                      const Text(
                        'تعذر فتح المتجر الآن. تحقق من الإنترنت وحاول مجددًا.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _retry,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return const Scaffold(
          body: SafeArea(child: Center(child: CircularProgressIndicator())),
        );
      },
    );
  }
}
