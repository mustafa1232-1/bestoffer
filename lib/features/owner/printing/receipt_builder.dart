import 'dart:math' as math;

import 'models/receipt_print_data.dart';

class ReceiptBuildOptions {
  final bool useArabicLabels;
  final bool forceEnglishLabels;
  final bool asciiSafe;
  final int lineWidth;

  const ReceiptBuildOptions({
    required this.useArabicLabels,
    this.forceEnglishLabels = false,
    this.asciiSafe = false,
    this.lineWidth = 32,
  });
}

class ReceiptTextDocument {
  final List<String> lines;
  final int lineWidth;

  const ReceiptTextDocument({required this.lines, required this.lineWidth});

  String get text => lines.join('\n');
}

class ReceiptBuilder {
  const ReceiptBuilder();

  ReceiptTextDocument build({
    required ReceiptPrintData data,
    required ReceiptBuildOptions options,
  }) {
    final t = _LabelResolver(
      useArabic: options.useArabicLabels && !options.forceEnglishLabels,
    );

    final out = <String>[];
    final sep = '-' * options.lineWidth;

    void pushLine(String value) {
      final normalized = _normalizeSpaces(value);
      if (normalized.isEmpty) {
        out.add('');
        return;
      }
      for (final line in _wrap(normalized, options.lineWidth)) {
        out.add(_sanitizeForTarget(line, asciiSafe: options.asciiSafe));
      }
    }

    void pushCentered(String value) {
      for (final line in _wrap(_normalizeSpaces(value), options.lineWidth)) {
        out.add(_center(line, options.lineWidth));
      }
    }

    void pushPair(String label, String value, {bool strong = false}) {
      final cleanValue = _normalizeSpaces(value);
      if (cleanValue.isEmpty) return;
      final key = strong ? '*$label' : label;
      final inline = '$key: $cleanValue';
      for (final line in _wrap(inline, options.lineWidth)) {
        out.add(_sanitizeForTarget(line, asciiSafe: options.asciiSafe));
      }
    }

    void pushMoney(String label, num value, {bool strong = false}) {
      final text = '${_money(value)} ${data.totals.currency}';
      final key = strong ? '*$label' : label;
      final rendered = _kvLine(
        key,
        text,
        width: options.lineWidth,
        asciiSafe: options.asciiSafe,
      );
      out.addAll(rendered);
    }

    final receiptTime = data.orderCreatedAt ?? data.printedAt;
    final address = _normalizeSpaces(
      '${data.customer.city} / ${t.block} ${data.customer.block} / ${t.building} ${data.customer.building} / ${t.apartment} ${data.customer.apartment}',
    );

    pushCentered(data.store.storeName);
    pushLine(sep);
    out.add(
      _twoColumnLine(
        '${t.time}: ${_time(receiptTime)}',
        '${t.date}: ${_date(receiptTime)}',
        options.lineWidth,
      ),
    );
    out.add(
      _twoColumnLine(
        '${t.orderNumber}: ${data.orderId}',
        '${t.customerName}: ${data.customer.name}',
        options.lineWidth,
      ),
    );
    out.add(
      _twoColumnLine(
        '${t.address}: $address',
        '${t.customerPhone}: ${data.customer.phone}',
        options.lineWidth,
      ),
    );
    pushLine(sep);

    final sequenceWidth = options.lineWidth >= 42 ? 7 : 3;
    final quantityWidth = options.lineWidth >= 42 ? 6 : 4;
    final priceWidth = options.lineWidth >= 42 ? 10 : 8;
    final itemWidth = math.max(
      8,
      options.lineWidth - sequenceWidth - quantityWidth - priceWidth - 3,
    );
    out.add(
      _tableLine(
        sequence: options.lineWidth >= 42 ? t.sequence : '#',
        item: t.itemName,
        quantity: t.quantity,
        price: t.price,
        sequenceWidth: sequenceWidth,
        itemWidth: itemWidth,
        quantityWidth: quantityWidth,
        priceWidth: priceWidth,
      ),
    );
    if (options.lineWidth < 42) {
      out.add(_center(t.colorSize, options.lineWidth));
    }
    pushLine(sep);

    if (data.items.isEmpty) {
      pushCentered(t.noItems);
    } else {
      for (var i = 0; i < data.items.length; i++) {
        final item = data.items[i];
        final details = (item.note ?? '').trim();
        final description = details.isEmpty
            ? item.name
            : '${item.name} ($details)';
        final descriptionLines = _wrap(description, itemWidth);
        for (
          var lineIndex = 0;
          lineIndex < descriptionLines.length;
          lineIndex++
        ) {
          out.add(
            _tableLine(
              sequence: lineIndex == 0 ? '${i + 1}' : '',
              item: descriptionLines[lineIndex],
              quantity: lineIndex == 0 ? '${item.quantity}' : '',
              price: lineIndex == 0 ? _money(item.finalLineTotal) : '',
              sequenceWidth: sequenceWidth,
              itemWidth: itemWidth,
              quantityWidth: quantityWidth,
              priceWidth: priceWidth,
            ),
          );
        }
      }
    }

    pushLine(sep);
    pushMoney(t.grossTotal, data.totals.grossSubtotal);
    pushMoney(t.discounts, data.totals.discounts);
    pushMoney(t.netTotal, data.totals.afterDiscount, strong: true);
    pushLine(sep);
    pushCentered(t.thanksLine);

    return ReceiptTextDocument(lines: out, lineWidth: options.lineWidth);
  }

  String _date(DateTime value) {
    final local = value.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  String _time(DateTime value) {
    final local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _twoColumnLine(String left, String right, int width) {
    final half = (width - 1) ~/ 2;
    return '${_fit(left, half)} ${_fit(right, width - half - 1)}';
  }

  String _tableLine({
    required String sequence,
    required String item,
    required String quantity,
    required String price,
    required int sequenceWidth,
    required int itemWidth,
    required int quantityWidth,
    required int priceWidth,
  }) {
    return '${_fit(sequence, sequenceWidth)} ${_fit(item, itemWidth)} ${_fit(quantity, quantityWidth)} ${_fit(price, priceWidth)}';
  }

  String _fit(String value, int width) {
    final clean = _normalizeSpaces(value);
    if (clean.length >= width) return clean.substring(0, width);
    return clean.padRight(width);
  }

  String _dateTime(DateTime value) {
    final local = value.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  String _money(num value) => value.toDouble().toStringAsFixed(0);

  String _normalizeSpaces(String value) {
    return value
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  List<String> _wrap(String text, int width) {
    if (text.isEmpty) return const [''];
    if (text.length <= width) return [text];

    final words = text.split(' ');
    final lines = <String>[];
    var current = '';

    for (final rawWord in words) {
      var word = rawWord;
      if (word.length > width) {
        if (current.isNotEmpty) {
          lines.add(current);
          current = '';
        }
        while (word.length > width) {
          lines.add(word.substring(0, width));
          word = word.substring(width);
        }
        if (word.isNotEmpty) {
          current = word;
        }
        continue;
      }

      if (current.isEmpty) {
        current = word;
      } else if ((current.length + 1 + word.length) <= width) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
      }
    }

    if (current.isNotEmpty) {
      lines.add(current);
    }

    return lines.isEmpty ? [text] : lines;
  }

  String _center(String text, int width) {
    final clean = text.length > width ? text.substring(0, width) : text;
    final pad = ((width - clean.length) / 2).floor();
    return '${' ' * math.max(0, pad)}$clean';
  }

  List<String> _kvLine(
    String key,
    String value, {
    required int width,
    required bool asciiSafe,
  }) {
    final separator = ': ';
    final minimalSpacing = 1;
    final space = width - key.length - value.length - separator.length;

    if (space >= minimalSpacing) {
      final rendered = '$key$separator${' ' * space}$value';
      return [_sanitizeForTarget(rendered, asciiSafe: asciiSafe)];
    }

    return [
      _sanitizeForTarget(key, asciiSafe: asciiSafe),
      _sanitizeForTarget(value, asciiSafe: asciiSafe),
    ];
  }

  String _sanitizeForTarget(String input, {required bool asciiSafe}) {
    final clean = input.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'),
      ' ',
    );
    if (!asciiSafe) return clean;
    final b = StringBuffer();
    for (final rune in clean.runes) {
      if (rune >= 32 && rune <= 126) {
        b.writeCharCode(rune);
      } else if (rune >= 0xA0 && rune <= 0xFF) {
        b.writeCharCode(rune);
      } else {
        b.write('?');
      }
    }
    return b.toString();
  }
}

class _LabelResolver {
  final bool useArabic;

  const _LabelResolver({required this.useArabic});

  String _l(String ar, String en) => useArabic ? ar : en;

  String get storeReceipt => _l('وصل المتجر', 'Store Receipt');
  String get orderNumber => _l('رقم الطلب', 'Order No');
  String get time => _l('الوقت', 'Time');
  String get date => _l('التاريخ', 'Date');
  String get referenceNumber => _l('الرقم المرجعي', 'Reference');
  String get orderTime => _l('وقت الطلب', 'Order Time');
  String get printedAt => _l('وقت الطباعة', 'Printed At');
  String get orderStatus => _l('الحالة', 'Status');
  String get paymentMethod => _l('طريقة الدفع', 'Payment');
  String get deliveryType => _l('نوع التوصيل', 'Delivery Type');
  String get orderSource => _l('مصدر الطلب', 'Order Source');
  String get eta => _l('الوقت المتوقع للوصول', 'ETA');

  String get customerName => _l('اسم الزبون', 'Customer');
  String get customerPhone => _l('هاتف الزبون', 'Phone');
  String get address => _l('العنوان', 'Address');
  String get block => _l('البلوك', 'Block');
  String get building => _l('العمارة', 'Building');
  String get apartment => _l('الشقة', 'Apt');
  String get customerNote => _l('ملاحظة الزبون', 'Customer Note');

  String get itemsHeader => _l('تفاصيل الأصناف', 'Items');
  String get noItems => _l('لا توجد أصناف', 'No items');
  String get item => _l('الصنف', 'Item');
  String get sequence => _l('التسلسل', 'No.');
  String get itemName => _l('اسم المادة', 'Item');
  String get colorSize => _l('(اللون/القياس)', '(Color/Size)');
  String get quantity => _l('الكمية', 'Qty');
  String get price => _l('السعر', 'Price');
  String get unitPrice => _l('سعر الوحدة', 'Unit Price');
  String get itemGross => _l('إجمالي قبل الخصم', 'Gross');
  String get itemDiscount => _l('خصم الصنف', 'Item Discount');
  String get itemFinal => _l('إجمالي الصنف', 'Item Total');
  String get itemNote => _l('ملاحظة الصنف', 'Item Note');

  String get subtotal => _l('الإجمالي الفرعي', 'Subtotal');
  String get grossTotal => _l('السعر الإجمالي', 'Gross Total');
  String get productDiscounts => _l('خصومات العروض', 'Product Offers');
  String get couponDiscounts => _l('خصم الكوبون', 'Coupon Discount');
  String get discounts => _l('إجمالي الخصومات', 'Discounts');
  String get afterDiscount => _l('بعد الخصم', 'After Discount');
  String get deliveryFee => _l('أجور التوصيل', 'Delivery Fee');
  String get serviceFee => _l('أجور الخدمة', 'Service Fee');
  String get taxes => _l('الضرائب', 'Taxes');
  String get total => _l('الإجمالي النهائي', 'TOTAL');
  String get netTotal => _l('صافي السعر', 'Net Total');
  String get totalProducts => _l('عدد الأصناف', 'Items Count');
  String get totalQuantity => _l('إجمالي الكمية', 'Total Qty');
  String get couponCode => _l('رمز الكوبون', 'Coupon');
  String get customerSavings => _l('توفير الزبون', 'Savings');

  String get storeName => _l('اسم المتجر', 'Store');
  String get branchName => _l('الفرع', 'Branch');
  String get storePhone => _l('هاتف المتجر', 'Store Phone');
  String get storeAddress => _l('عنوان المتجر', 'Store Address');
  String get cashierName => _l('تمت الطباعة بواسطة', 'Printed By');

  String get driverName => _l('اسم المندوب', 'Driver');
  String get driverPhone => _l('هاتف المندوب', 'Driver Phone');

  String get confirmedAt => _l('وقت التأكيد', 'Confirmed At');
  String get preparedAt => _l('وقت بدء التحضير', 'Preparing At');
  String get outForDeliveryAt => _l('وقت الخروج للتوصيل', 'Out For Delivery');
  String get deliveredAt => _l('وقت التسليم', 'Delivered At');

  String get internalNote => _l('ملاحظة داخلية', 'Internal Note');
  String get thanksLine =>
      _l('شكراً لاستخدامكم مسلكي', 'Thanks for choosing Maslaki');
}
