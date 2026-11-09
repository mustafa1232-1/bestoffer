import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/performance/app_performance_profile.dart';

void main() {
  test('performance profiles apply progressively larger feature budgets', () {
    expect(AppPerformanceMode.lite.allowsMotion, isFalse);
    expect(AppPerformanceMode.lite.allowsMediaAutoplay, isFalse);
    expect(AppPerformanceMode.balanced.allowsMotion, isTrue);
    expect(AppPerformanceMode.balanced.allowsDecorativeMotion, isFalse);
    expect(AppPerformanceMode.full.allowsDecorativeMotion, isTrue);
  });

  test('stored performance profile is parsed safely', () {
    expect(AppPerformanceModeX.fromStorage('lite'), AppPerformanceMode.lite);
    expect(AppPerformanceModeX.fromStorage('FULL'), AppPerformanceMode.full);
    expect(AppPerformanceModeX.fromStorage('unknown'), isNull);
  });
}
