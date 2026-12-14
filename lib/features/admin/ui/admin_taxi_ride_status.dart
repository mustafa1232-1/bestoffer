import 'package:flutter/material.dart';

import '../../../core/i18n/locale_text.dart';

/// Shared labels and colours for taxi ride states in the admin screens.

const List<String> kTaxiOpenStatuses = [
  'searching',
  'price_raise_required',
  'captain_assigned',
  'captain_arriving',
  'ride_started',
];

bool isTaxiRideOpen(String status) => kTaxiOpenStatuses.contains(status);

bool isTaxiRideWithCaptain(String status) =>
    status == 'captain_assigned' ||
    status == 'captain_arriving' ||
    status == 'ride_started';

String taxiRideStatusLabel(BuildContext context, String status) {
  switch (status) {
    case 'searching':
      return context.lt(ar: 'يبحث عن كابتن', en: 'Searching');
    case 'price_raise_required':
      return context.lt(ar: 'بانتظار رفع السعر', en: 'Needs a higher fare');
    case 'captain_assigned':
      return context.lt(ar: 'تم قبول الرحلة', en: 'Captain assigned');
    case 'captain_arriving':
      return context.lt(ar: 'الكابتن في الطريق', en: 'Captain on the way');
    case 'ride_started':
      return context.lt(ar: 'الرحلة جارية', en: 'Ride in progress');
    case 'completed':
      return context.lt(ar: 'مكتملة', en: 'Completed');
    case 'cancelled':
      return context.lt(ar: 'ملغاة', en: 'Cancelled');
    case 'expired':
      return context.lt(ar: 'انتهت بلا كابتن', en: 'Expired');
    default:
      return status;
  }
}

Color taxiRideStatusColor(String status) {
  switch (status) {
    case 'searching':
    case 'price_raise_required':
      return const Color(0xFFF59E0B);
    case 'captain_assigned':
    case 'captain_arriving':
      return const Color(0xFF3B82F6);
    case 'ride_started':
      return const Color(0xFF8B5CF6);
    case 'completed':
      return const Color(0xFF10B981);
    case 'cancelled':
    case 'expired':
      return const Color(0xFFEF4444);
    default:
      return const Color(0xFF64748B);
  }
}

IconData taxiRideStatusIcon(String status) {
  switch (status) {
    case 'searching':
    case 'price_raise_required':
      return Icons.radar_rounded;
    case 'captain_assigned':
    case 'captain_arriving':
      return Icons.directions_car_rounded;
    case 'ride_started':
      return Icons.route_rounded;
    case 'completed':
      return Icons.check_circle_rounded;
    case 'cancelled':
    case 'expired':
      return Icons.cancel_rounded;
    default:
      return Icons.local_taxi_rounded;
  }
}

String taxiRideCategoryLabel(BuildContext context, String category) {
  switch (category) {
    case 'women':
      return context.lt(ar: 'نساء فقط', en: 'Women only');
    case 'junior':
      return context.lt(ar: 'جونيور', en: 'Junior');
    default:
      return context.lt(ar: 'تكسي عادي', en: 'Regular');
  }
}

DateTime? _parse(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse('$value')?.toLocal();
}

/// "منذ 5 د" style age of a timestamp.
String taxiElapsedLabel(BuildContext context, dynamic value) {
  final at = _parse(value);
  if (at == null) return '';
  final diff = DateTime.now().difference(at);
  if (diff.inMinutes < 1) return context.lt(ar: 'الآن', en: 'just now');
  if (diff.inMinutes < 60) {
    return context.lt(
      ar: 'منذ ${diff.inMinutes} د',
      en: '${diff.inMinutes} min ago',
    );
  }
  if (diff.inHours < 24) {
    return context.lt(ar: 'منذ ${diff.inHours} س', en: '${diff.inHours} h ago');
  }
  return context.lt(ar: 'منذ ${diff.inDays} يوم', en: '${diff.inDays} d ago');
}

String taxiClockLabel(dynamic value) {
  final at = _parse(value);
  if (at == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}/${two(at.month)}/${two(at.day)}  ${two(at.hour)}:${two(at.minute)}';
}
