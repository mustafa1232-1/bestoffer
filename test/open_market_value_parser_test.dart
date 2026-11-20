import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/open_market/data/open_market_value_parser.dart';

void main() {
  group('open market production value parsing', () {
    test('accepts PostgreSQL numeric strings and native numbers', () {
      expect(openMarketInt('400000'), 400000);
      expect(openMarketInt('1'), 1);
      expect(openMarketInt(12), 12);
      expect(openMarketInt(12.9), 12);
      expect(openMarketInt(null), isNull);
      expect(openMarketInt('invalid'), isNull);
    });

    test('normalizes image arrays without unsafe casts', () {
      expect(openMarketStringList([' a.jpg ', 'b.jpg']), ['a.jpg', 'b.jpg']);
      expect(openMarketStringList('a.jpg'), isEmpty);
      expect(openMarketStringList(null), isEmpty);
    });
  });
}
