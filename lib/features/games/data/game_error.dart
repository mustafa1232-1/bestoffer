import 'package:dio/dio.dart';

final RegExp _codePattern = RegExp(r'^[A-Z][A-Z0-9_]{2,}$');

/// The server's machine-readable error code, or '' when there is none.
///
/// Most endpoints send it in `message`; a few send `code` next to a readable
/// message. The text of a [DioException] never contains the response body, so
/// matching on it cannot work.
String gameErrorCode(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is! Map) return '';
    final nested = data['error'];
    for (final value in [
      data['code'],
      if (nested is Map) nested['code'],
      data['message'],
    ]) {
      final text = '${value ?? ''}'.trim();
      if (_codePattern.hasMatch(text)) return text;
    }
    return '';
  }
  return RegExp(r'[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+').stringMatch('$error') ?? '';
}
