import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/utils/currency.dart';
import '../data/payments_api.dart';
import '../payment_labels.dart';
import 'package:core_design_system/core_design_system.dart'
    show AppVisualThemeContextX;

/// Opens the FIB payment flow. Returns the final checkout when the order was
/// placed (status order_created), otherwise null.
Future<PaymentCheckout?> showFibPaymentScreen(
  BuildContext context,
  PaymentCheckout checkout,
) {
  return Navigator.of(context).push<PaymentCheckout?>(
    MaterialPageRoute(
      builder: (_) => FibPaymentScreen(initial: checkout),
      fullscreenDialog: true,
    ),
  );
}

/// Pay with FIB: QR, "open FIB app" and a copyable code, with a live status
/// (the server confirms with FIB; this screen only displays it).
class FibPaymentScreen extends ConsumerStatefulWidget {
  const FibPaymentScreen({
    super.key,
    required this.initial,
    this.pollInterval = const Duration(seconds: 3),
    this.launch,
  });

  final PaymentCheckout initial;
  final Duration pollInterval;

  /// Opens a FIB deep link (overridable in tests).
  final Future<bool> Function(Uri uri)? launch;

  @override
  ConsumerState<FibPaymentScreen> createState() => _FibPaymentScreenState();
}

class _FibPaymentScreenState extends ConsumerState<FibPaymentScreen>
    with WidgetsBindingObserver {
  late PaymentCheckout _c = widget.initial;
  Timer? _poll;
  Timer? _tick;
  Timer? _autoClose;
  bool _cancelling = false;
  bool _polling = false;
  bool _autoCloseScheduled = false;
  String? _networkHint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PendingPaymentStore.save(_c.id);
    // Card / ZainCash: go straight to the provider's secure payment page.
    if (_c.isRedirect && _c.isAwaiting && _c.redirectUrl != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCardPage();
      });
    }
    _poll = Timer.periodic(widget.pollInterval, (_) => _refresh());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _c.isAwaiting) setState(() {});
    });
    _settleIfFinal();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _tick?.cancel();
    _autoClose?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the FIB app: check right away.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (_polling || !_c.isLive) return;
    _polling = true;
    try {
      final next = await ref.read(paymentsApiProvider).getCheckout(_c.id);
      if (!mounted) return;
      setState(() {
        _c = next;
        _networkHint = null;
      });
      _settleIfFinal();
    } catch (_) {
      if (mounted) {
        setState(() => _networkHint = 'نتحقق من الدفع… تأكد من الإنترنت');
      }
    } finally {
      _polling = false;
    }
  }

  void _settleIfFinal() {
    if (_c.isLive) return;
    _poll?.cancel();
    // Final either way: nothing left to resume.
    PendingPaymentStore.clear();
    if (_c.isOrderCreated) {
      HapticFeedback.mediumImpact();
      if (!_autoCloseScheduled) {
        _autoCloseScheduled = true;
        // Show the success state briefly, then finish the checkout flow without
        // requiring another tap. The caller clears the cart and opens orders.
        _autoClose = Timer(const Duration(milliseconds: 900), () {
          if (mounted) Navigator.of(context).pop(_c);
        });
      }
    }
  }

  Duration get _left {
    final until = _c.validUntil;
    if (until == null) return Duration.zero;
    final d = until.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  Future<void> _openFibApp() async {
    final link =
        _c.personalAppLink ?? _c.businessAppLink ?? _c.corporateAppLink;
    if (link == null) return;
    final uri = Uri.parse(link);
    var ok = false;
    try {
      ok = widget.launch != null
          ? await widget.launch!(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'ما گدرنا نفتح تطبيق FIB. امسح رمز QR أو انسخ الرمز وحطه بـ FIB ← QuickPay.',
          ),
        ),
      );
    }
  }

  /// Opens FIB's hosted card + 3-D Secure page (card data never touches us).
  Future<void> _openCardPage() async {
    final link = _c.redirectUrl;
    if (link == null) return;
    final uri = Uri.parse(link);
    var ok = false;
    try {
      ok = widget.launch != null
          ? await widget.launch!(uri)
          : await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ما گدرنا نفتح صفحة الدفع، حاول مرة ثانية'),
        ),
      );
    }
  }

  Future<void> _copyCode() async {
    final code = _c.readableCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('انسخ الرمز ✅ حطه بتطبيق FIB ← QuickPay')),
    );
  }

  Future<bool> _confirmCancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء الدفع؟'),
        content: const Text(
          'إذا ألغيت ما راح ينرسل الطلب. وإذا كنت دافع فعلاً بنفس اللحظة، راح يرجعلك المبلغ كامل.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('أكمل الدفع'),
          ),
          FilledButton(
            key: const ValueKey('fib-confirm-cancel'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('إلغاء الدفع'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _cancel() async {
    if (_cancelling || !_c.isAwaiting) return;
    if (!await _confirmCancel()) return;
    setState(() => _cancelling = true);
    try {
      final next = await ref.read(paymentsApiProvider).cancelCheckout(_c.id);
      if (!mounted) return;
      setState(() => _c = next);
      _settleIfFinal();
      if (next.isClosedUnpaid && mounted) Navigator.of(context).pop(null);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر الإلغاء، حاول مرة ثانية')),
        );
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  void _close() {
    Navigator.of(context).pop(_c.isOrderCreated ? _c : null);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_c.isAwaiting && !_c.isProcessing,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_c.isAwaiting) {
          await _cancel();
        } else if (_c.isProcessing && mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('لحظة… دا نثبت طلبك')));
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _c.isCard
                ? 'الدفع بالبطاقة'
                : _c.isZaincash
                ? 'الدفع عبر زين كاش'
                : 'الدفع عبر FIB',
          ),
          automaticallyImplyLeading: !_c.isProcessing,
        ),
        body: SafeArea(
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _AmountHeader(amount: _c.amount),
                const SizedBox(height: 12),
                if (_networkHint != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _networkHint!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.orangeAccent),
                    ),
                  ),
                ..._body(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _body() {
    if (_c.isAwaiting) return _c.isRedirect ? _awaitingCard() : _awaiting();
    if (_c.isProcessing) {
      return const [
        SizedBox(height: 24),
        Center(child: CircularProgressIndicator()),
        SizedBox(height: 16),
        Text(
          'تم الدفع ✅ دا نثبت طلبك عند المتجر…',
          key: ValueKey('fib-processing'),
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ];
    }
    if (_c.isOrderCreated) {
      return [
        const SizedBox(height: 16),
        const Icon(Icons.check_circle_rounded, size: 84, color: Colors.green),
        const SizedBox(height: 12),
        const Text(
          'تم الدفع وطلبك انرسل للمتجر 🎉',
          key: ValueKey('fib-success'),
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const SizedBox(height: 6),
        const Text(
          'الطلب مدفوع، فالمندوب ما راح يطلب منك أي مبلغ.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const ValueKey('fib-done'),
          onPressed: _close,
          child: const Text('تابع طلبي'),
        ),
      ];
    }
    if (_c.isRefund) {
      final refunded = _c.status == 'refunded';
      return [
        const SizedBox(height: 16),
        const Icon(Icons.undo_rounded, size: 72, color: Colors.orange),
        const SizedBox(height: 12),
        Text(
          refunded ? 'رجّعنالك المبلغ كامل' : 'دا نرجعلك المبلغ…',
          key: const ValueKey('fib-refund'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const SizedBox(height: 6),
        Text(
          paymentProblemMessage(_c.refundReason),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        OutlinedButton(onPressed: _close, child: const Text('رجوع للسلة')),
      ];
    }
    if (_c.needsReview) {
      final providerUncertain =
          _c.failureCode == 'PROVIDER_CREATE_UNCERTAIN' ||
          _c.failureCode == 'PROVIDER_STATUS_UNAVAILABLE' ||
          _c.failureCode == 'CARD_FINAL_STATUS_UNAVAILABLE';
      final refundReview =
          _c.failureCode == 'MANUAL_REFUND_REQUIRED' ||
          _c.failureCode == 'REFUND_WINDOW_PASSED' ||
          _c.failureCode == 'REFUND_REJECTED' ||
          _c.failureCode == 'REFUND_STUCK' ||
          _c.failureCode == 'REFUND_STATUS_UNAVAILABLE' ||
          _c.failureCode == 'PARTIAL_CANCELLATION';
      return [
        const SizedBox(height: 16),
        const Icon(Icons.support_agent_rounded, size: 72),
        const SizedBox(height: 12),
        Text(
          providerUncertain
              ? 'دا نتحقق من حالة الدفعة ويا المصرف'
              : refundReview
              ? 'استرجاع المبلغ قيد المتابعة'
              : 'وصلتنا دفعتك وفريق الدعم دا يراجعها',
          key: const ValueKey('fib-review'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const SizedBox(height: 6),
        Text(
          providerUncertain
              ? 'لا تعيد الدفع هسه. فريق الدعم راح يتأكد من الحالة النهائية ويتواصل وياك.'
              : refundReview
              ? 'فريق الدعم راح يتأكد من الاسترجاع ويتواصل وياك. لا تحتاج تسوي أي إجراء هسه.'
              : 'لا تدفع مرة ثانية. راح نتواصل وياك ونكمل الطلب أو نرجعلك المبلغ.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        OutlinedButton(onPressed: _close, child: const Text('تمام')),
      ];
    }
    // cancelled / declined (incl. expired)
    return [
      const SizedBox(height: 16),
      const Icon(Icons.timer_off_rounded, size: 72),
      const SizedBox(height: 12),
      Text(
        paymentProblemMessage(_c.failureCode),
        key: const ValueKey('fib-closed'),
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 20),
      OutlinedButton(onPressed: _close, child: const Text('رجوع للسلة')),
    ];
  }

  List<Widget> _awaitingCard() {
    final zc = _c.isZaincash;
    final left = _left;
    final mm = left.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    return [
      Icon(
        zc ? Icons.account_balance_wallet_rounded : Icons.credit_card_rounded,
        size: 64,
      ),
      const SizedBox(height: 10),
      Text(
        zc
            ? 'كمّل الدفع بصفحة زين كاش الآمنة: رقم محفظتك ثم رمز التأكيد (OTP) اللي يوصلك برسالة.'
            : 'كمّل الدفع بصفحة مصرف العراق الأول الآمنة: رقم البطاقة ثم رمز التحقق (3-D Secure).',
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        zc
            ? 'مسلكي ما يشوف ولا يحفظ رمز محفظتك.'
            : 'مسلكي ما يشوف ولا يحفظ معلومات بطاقتك.',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const ValueKey('card-open-page'),
        onPressed: _openCardPage,
        icon: const Icon(Icons.lock_rounded),
        label: Text(zc ? 'افتح صفحة زين كاش' : 'ادخل معلومات البطاقة'),
      ),
      const SizedBox(height: 16),
      Text(
        'باقي على انتهاء الدفع: $mm:$ss',
        key: const ValueKey('fib-countdown'),
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      const Text(
        'بعد ما تكمل ارجع هنا، راح يتأكد الدفع ويروح الطلب للمتجر تلقائياً.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 20),
      TextButton(
        key: const ValueKey('fib-cancel'),
        onPressed: _cancelling ? null : _cancel,
        child: Text(_cancelling ? 'دا نلغي…' : 'إلغاء الدفع'),
      ),
    ];
  }

  List<Widget> _awaiting() {
    final left = _left;
    final mm = left.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    final qr = _c.qrBytes;
    final hasLink =
        (_c.personalAppLink ?? _c.businessAppLink ?? _c.corporateAppLink) !=
        null;
    return [
      if (hasLink)
        FilledButton.icon(
          key: const ValueKey('fib-open-app'),
          onPressed: _openFibApp,
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('ادفع بتطبيق FIB'),
        ),
      const SizedBox(height: 14),
      if (qr != null)
        Center(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.maslakiTokens.cardPrimary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Image.memory(
              qr,
              key: const ValueKey('fib-qr'),
              width: 220,
              height: 220,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox(
                width: 220,
                height: 220,
                child: Center(child: Icon(Icons.qr_code_2_rounded, size: 80)),
              ),
            ),
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'أو امسح الرمز من تطبيق FIB بجهاز ثاني',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12),
      ),
      if (_c.readableCode != null) ...[
        const SizedBox(height: 14),
        OutlinedButton.icon(
          key: const ValueKey('fib-copy-code'),
          onPressed: _copyCode,
          icon: const Icon(Icons.copy_rounded),
          label: Text('الرمز: ${_c.readableCode}'),
        ),
      ],
      const SizedBox(height: 16),
      Text(
        'باقي على انتهاء الدفع: $mm:$ss',
        key: const ValueKey('fib-countdown'),
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      const Text(
        'بعد ما تدفع ارجع هنا، راح يتأكد الدفع ويروح الطلب للمتجر تلقائياً.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 20),
      TextButton(
        key: const ValueKey('fib-cancel'),
        onPressed: _cancelling ? null : _cancel,
        child: Text(_cancelling ? 'دا نلغي…' : 'إلغاء الدفع'),
      ),
    ];
  }
}

class _AmountHeader extends StatelessWidget {
  const _AmountHeader({required this.amount});

  final int amount;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        child: Column(
          children: [
            const Text('المبلغ المطلوب'),
            const SizedBox(height: 4),
            Text(
              formatIqd(amount.toDouble()),
              key: const ValueKey('fib-amount'),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
            ),
          ],
        ),
      ),
    );
  }
}
