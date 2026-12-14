import 'package:flutter_test/flutter_test.dart';
import 'package:commutedasma/models/transit_models.dart';

void main() {
  group('FareRule Tests', () {
    final jeepneyRule = FareRule(
      mode: TransitMode.jeepney,
      baseFare: 13.0,
      baseDistanceKm: 4.0,
      perKmRate: 1.8,
    );

    test('Jeepney base fare calculation', () {
      expect(jeepneyRule.calculateFare(2.0), 13.0);
      expect(jeepneyRule.calculateFare(4.0), 13.0);
    });

    test('Jeepney distance-based fare calculation', () {
      // 5km: 4km base (13) + 1km extra (1.8) = 14.8
      expect(jeepneyRule.calculateFare(5.0), 14.8);
    });

    test('Student discount calculation', () {
      // 4km: 13.0 * 0.8 = 10.4
      expect(jeepneyRule.calculateFare(4.0, isDiscounted: true), 10.4);
    });
  });
}
