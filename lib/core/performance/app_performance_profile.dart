import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

enum AppPerformanceMode { lite, balanced, full }

extension AppPerformanceModeX on AppPerformanceMode {
  String get storageValue => name;
  bool get allowsDecorativeMotion => this == AppPerformanceMode.full;
  bool get allowsMotion => this != AppPerformanceMode.lite;
  bool get allowsMediaAutoplay => this != AppPerformanceMode.lite;

  static AppPerformanceMode? fromStorage(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'lite' => AppPerformanceMode.lite,
        'balanced' => AppPerformanceMode.balanced,
        'full' => AppPerformanceMode.full,
        _ => null,
      };
}

class DevicePerformanceRecommendation {
  const DevicePerformanceRecommendation(this.mode, this.reason);
  final AppPerformanceMode mode;
  final String reason;
}

/// Failure-safe device classification. Unknown devices use balanced mode and
/// this probe never blocks application startup.
class DevicePerformanceProfiler {
  const DevicePerformanceProfiler();

  Future<DevicePerformanceRecommendation> recommend() async {
    try {
      final data = (await DeviceInfoPlugin().deviceInfo).data;
      if (kIsWeb) {
        final cores = _asInt(data['hardwareConcurrency']);
        return DevicePerformanceRecommendation(
          cores != null && cores <= 2
              ? AppPerformanceMode.lite
              : AppPerformanceMode.balanced,
          cores != null && cores <= 2 ? 'web_low_cpu' : 'web_default',
        );
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        final lowRam = data['isLowRamDevice'] == true;
        final version = data['version'];
        final sdk = _asInt(version is Map ? version['sdkInt'] : null);
        final ramMb = _memoryMb(data['physicalRamSize']);
        final abis = (data['supported64BitAbis'] as List?) ?? const [];
        if (lowRam || (ramMb != null && ramMb < 3000) || abis.isEmpty) {
          return const DevicePerformanceRecommendation(
            AppPerformanceMode.lite,
            'android_low_memory',
          );
        }
        if ((ramMb != null && ramMb >= 6000) && (sdk ?? 0) >= 31) {
          return const DevicePerformanceRecommendation(
            AppPerformanceMode.full,
            'android_high_capacity',
          );
        }
        return DevicePerformanceRecommendation(
          (sdk ?? 30) <= 27
              ? AppPerformanceMode.lite
              : AppPerformanceMode.balanced,
          'android_balanced',
        );
      }
      return const DevicePerformanceRecommendation(
        AppPerformanceMode.balanced,
        'platform_balanced',
      );
    } catch (_) {
      return const DevicePerformanceRecommendation(
        AppPerformanceMode.balanced,
        'probe_unavailable',
      );
    }
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse('$value');
  }

  static int? _memoryMb(Object? value) {
    final amount = _asInt(value);
    if (amount == null || amount <= 0) return null;
    return amount > 1024 * 1024 ? amount ~/ (1024 * 1024) : amount;
  }
}
