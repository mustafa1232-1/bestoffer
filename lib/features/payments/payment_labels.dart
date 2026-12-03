/// Human labels for an order's payment method, shared by the customer,
/// courier and store screens.
library;

/// Paid electronically in the app → the courier collects nothing.
bool isPrepaidPaymentMethod(String? method, {bool? prepaidFlag}) {
  if (prepaidFlag == true) return true;
  final m = (method ?? '').trim().toLowerCase();
  return m == 'fib' || m == 'card' || m == 'zaincash';
}

String paymentMethodLabel(String? method, {bool english = false}) {
  final m = (method ?? '').trim().toLowerCase();
  if (m.isEmpty) return english ? 'Cash on delivery' : 'نقداً عند الاستلام';
  if (m == 'fib') {
    return english ? 'Paid online (FIB)' : 'مدفوع إلكترونياً (FIB)';
  }
  if (m == 'card') return english ? 'Paid by card' : 'مدفوع بالبطاقة';
  if (m == 'zaincash') {
    return english ? 'Paid online (ZainCash)' : 'مدفوع إلكترونياً (زين كاش)';
  }
  if (m.contains('cash')) {
    return english ? 'Cash on delivery' : 'نقداً عند الاستلام';
  }
  return method!.trim();
}

/// What a refund / failure code means for the customer.
String paymentProblemMessage(String? code, {bool english = false}) {
  final c = (code ?? '').toUpperCase();
  String t(String ar, String en) => english ? en : ar;
  if (c.startsWith('PRICE_CHANGED')) {
    return t(
      'تغيّر سعر الطلب أثناء الدفع، فرجعنالك المبلغ كامل. راجع السلة وحاول مرة ثانية.',
      'The price changed while you were paying, so the full amount was refunded. Please review your cart and try again.',
    );
  }
  if (c.startsWith('ORDER_UNAVAILABLE') ||
      c.startsWith('ORDER_CREATE_FAILED')) {
    return t(
      'ما گدرنا نثبت الطلب (ممكن منتج خلص أو المتجر سدّ)، فرجعنالك المبلغ كامل.',
      "We couldn't place the order (an item may be out of stock or the store closed), so the full amount was refunded.",
    );
  }
  if (c.startsWith('ORDER_CANCELLED')) {
    return t(
      'انلغى طلبك المدفوع، فرجعنالك المبلغ كامل بنفس طريقة الدفع.',
      'Your paid order was cancelled, so the full amount was refunded the same way you paid.',
    );
  }
  if (c.startsWith('CUSTOMER_CANCELLED') || c.startsWith('REPLACED')) {
    return t(
      'الدفعة انلغت، وإذا انسحب منك مبلغ راح يرجعلك كامل.',
      'The payment was cancelled; anything charged will be fully refunded.',
    );
  }
  if (c.startsWith('PAID_AFTER_EXPIRY')) {
    return t(
      'دفعتك وصلت بعد انتهاء الوقت، فريق الدعم راح يرجعلك المبلغ.',
      'Your payment arrived after the time ran out; support will refund it.',
    );
  }
  if (c == 'PAYMENT_EXPIRATION') {
    return t(
      'انتهت مدة الدفع (15 دقيقة) وما انسحب منك أي مبلغ.',
      'The 15-minute payment window ended. Nothing was charged.',
    );
  }
  return t(
    'ما اكتمل الدفع وما انسحب منك أي مبلغ.',
    "The payment didn't complete and nothing was charged.",
  );
}
