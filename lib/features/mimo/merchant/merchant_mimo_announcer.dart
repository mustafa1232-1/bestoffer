import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../notifications/models/app_notification_model.dart';

bool isFreshMerchantMimoOrder(
  AppNotificationModel notification, {
  DateTime? now,
}) {
  if (notification.type.trim().toLowerCase() != 'owner_new_order') return false;
  final createdAt = notification.createdAt;
  if (createdAt == null) return false;
  final age = (now ?? DateTime.now()).toUtc().difference(createdAt.toUtc());
  return !age.isNegative && age <= const Duration(minutes: 2);
}

/// Foreground voice companion for the store app.
///
/// OS push notifications remain responsible while the app is backgrounded or
/// terminated. Mobile operating systems do not allow arbitrary Dart TTS to run
/// reliably in those states.
class MerchantMimoAnnouncer {
  FlutterTts? _tts;

  Future<void> announceNewOrder() async {
    try {
      final tts = _tts ??= FlutterTts();
      await tts.stop();
      await tts.setLanguage('ar-IQ');
      await tts.setPitch(1.16);
      await tts.setSpeechRate(0.47);
      await tts.speak('عمو، عندك طلب جديد');
    } catch (error) {
      debugPrint('[merchant-mimo] announcement failed: $error');
    }
  }

  Future<void> dispose() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
