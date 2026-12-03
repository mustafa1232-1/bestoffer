String normalizeAuthDigits(String value) {
  final out = StringBuffer();
  for (final rune in value.runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      out.writeCharCode(0x30 + (rune - 0x0660));
      continue;
    }
    if (rune >= 0x06F0 && rune <= 0x06F9) {
      out.writeCharCode(0x30 + (rune - 0x06F0));
      continue;
    }
    out.writeCharCode(rune);
  }
  return out.toString();
}

String normalizeAuthPin(String value) => normalizeAuthDigits(value).trim();

String normalizeIraqiPhoneForAuth(String value) {
  final normalizedDigits = normalizeAuthDigits(value).trim();
  if (normalizedDigits.isEmpty) return '';

  final hasInternationalPlus = normalizedDigits.startsWith('+');
  final compact = normalizedDigits.replaceAll(RegExp(r'[\s\-\(\)]'), '');
  final digits = compact.replaceAll(RegExp(r'[^0-9]'), '');

  var national = digits;
  if (national.startsWith('00964')) {
    national = national.substring(5);
  } else if (national.startsWith('964')) {
    national = national.substring(3);
  }
  if (national.startsWith('0')) national = national.substring(1);
  if (RegExp(r'^7\d{9}$').hasMatch(national)) return '0$national';

  if (hasInternationalPlus) return compact;
  return digits.isEmpty ? compact : digits;
}

enum IraqiPhoneValidationIssue {
  required,
  incomplete,
  tooLong,
  invalidPrefix,
  invalid,
}

IraqiPhoneValidationIssue? validateIraqiPhoneForAuth(String value) {
  var digits = normalizeAuthDigits(value).replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return IraqiPhoneValidationIssue.required;
  if (digits.startsWith('00964')) {
    digits = digits.substring(5);
  } else if (digits.startsWith('964')) {
    digits = digits.substring(3);
  }
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (digits.length < 10) return IraqiPhoneValidationIssue.incomplete;
  if (digits.length > 10) return IraqiPhoneValidationIssue.tooLong;
  if (!digits.startsWith('7')) return IraqiPhoneValidationIssue.invalidPrefix;
  return RegExp(r'^7\d{9}$').hasMatch(digits)
      ? null
      : IraqiPhoneValidationIssue.invalid;
}

String iraqiPhoneValidationMessageAr(IraqiPhoneValidationIssue issue) =>
    switch (issue) {
      IraqiPhoneValidationIssue.required => 'أدخل رقم الهاتف.',
      IraqiPhoneValidationIssue.incomplete =>
        'رقم الهاتف ناقص. اكتبه مثل 0772 277 3237 أو +964 772 277 3237.',
      IraqiPhoneValidationIssue.tooLong =>
        'رقم الهاتف أطول من المطلوب. تأكد من عدم تكرار مفتاح البلد أو الصفر.',
      IraqiPhoneValidationIssue.invalidPrefix =>
        'أدخل رقم موبايل عراقي يبدأ بـ 07 أو بمفتاح البلد +964.',
      IraqiPhoneValidationIssue.invalid =>
        'رقم الهاتف غير صحيح. راجع الأرقام وحاول مجدداً.',
    };

bool isPlausibleIraqiAuthPhone(String value) {
  return RegExp(r'^07\d{9}$').hasMatch(normalizeIraqiPhoneForAuth(value));
}

bool isPlausibleAuthLoginPhone(String value) {
  final normalized = normalizeIraqiPhoneForAuth(value);
  return RegExp(r'^\d{6,15}$').hasMatch(normalized);
}
