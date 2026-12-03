import 'package:flutter/material.dart';

import '../data/payments_api.dart';

/// "طريقة الدفع" in the cart, chosen before the final review.
class PaymentMethodSelector extends StatelessWidget {
  const PaymentMethodSelector({
    super.key,
    required this.selected,
    required this.fibAvailable,
    required this.onChanged,
    this.cardAvailable = false,
    this.zaincashAvailable = false,
    this.fibUnavailableReason,
  });

  final CheckoutPaymentMethod selected;
  final bool fibAvailable;
  final bool cardAvailable;
  final bool zaincashAvailable;
  final String? fibUnavailableReason;
  final ValueChanged<CheckoutPaymentMethod> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'طريقة الدفع',
              textDirection: TextDirection.rtl,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 6),
            _Option(
              key: const ValueKey('pay-cash'),
              icon: Icons.payments_rounded,
              title: 'نقداً عند الاستلام',
              subtitle: 'تدفع للمندوب لما يوصلك الطلب',
              selected: selected == CheckoutPaymentMethod.cash,
              onTap: () => onChanged(CheckoutPaymentMethod.cash),
            ),
            _Option(
              key: const ValueKey('pay-fib'),
              icon: Icons.account_balance_rounded,
              title: 'دفع إلكتروني عبر FIB',
              subtitle: fibAvailable
                  ? 'ادفع من تطبيق مصرف العراق الأول (QR أو رمز) قبل إرسال الطلب'
                  : (fibUnavailableReason ?? 'غير متاح حالياً'),
              selected: selected == CheckoutPaymentMethod.fib,
              enabled: fibAvailable,
              onTap: () => onChanged(CheckoutPaymentMethod.fib),
            ),
            _Option(
              key: const ValueKey('pay-zaincash'),
              icon: Icons.account_balance_wallet_rounded,
              title: 'دفع إلكتروني عبر زين كاش',
              subtitle: zaincashAvailable
                  ? 'ادفع من محفظة زين كاش (رقم المحفظة ورمز التأكيد) قبل إرسال الطلب'
                  : 'غير متاح حالياً',
              selected: selected == CheckoutPaymentMethod.zaincash,
              enabled: zaincashAvailable,
              onTap: () => onChanged(CheckoutPaymentMethod.zaincash),
            ),
            _Option(
              key: const ValueKey('pay-card'),
              icon: Icons.credit_card_rounded,
              title: 'بطاقة بنكية (فيزا / ماستر)',
              subtitle: cardAvailable
                  ? 'تدفع بصفحة مصرف العراق الأول الآمنة — مسلكي ما يشوف بطاقتك'
                  : 'غير متاح حالياً',
              selected: selected == CheckoutPaymentMethod.card,
              enabled: cardAvailable,
              onTap: () => onChanged(CheckoutPaymentMethod.card),
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Semantics(
        selected: selected,
        enabled: enabled,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? color : Colors.white.withValues(alpha: 0.18),
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              textDirection: TextDirection.rtl,
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? color : null,
                ),
                const SizedBox(width: 8),
                Icon(icon),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        title,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        subtitle,
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
