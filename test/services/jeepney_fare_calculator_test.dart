import 'package:commutedasma/models/trip_models.dart';
import 'package:commutedasma/services/jeepney_fare_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('JeepneyFareCalculator', () {
    test('uses whole-peso regular minimum and rounds succeeding fare', () {
      expect(JeepneyFareCalculator.calculateFare(2), 14);
      expect(JeepneyFareCalculator.calculateFare(4), 14);
      expect(JeepneyFareCalculator.calculateFare(4.25), 15);
      expect(JeepneyFareCalculator.calculateFare(6), 18);
    });

    test('applies discounted minimum and succeeding rate', () {
      for (final passengerType in [
        PassengerFareType.student,
        PassengerFareType.senior,
        PassengerFareType.pwd,
      ]) {
        expect(
          JeepneyFareCalculator.calculateFare(2, passengerType: passengerType),
          12,
        );
        expect(
          JeepneyFareCalculator.calculateFare(6, passengerType: passengerType),
          15,
        );
      }
    });

    test('supports optional modern jeepney minimum fares', () {
      expect(JeepneyFareCalculator.calculateFare(2, isModern: true), 17);
      expect(
        JeepneyFareCalculator.calculateFare(
          2,
          passengerType: PassengerFareType.student,
          isModern: true,
        ),
        14,
      );
    });
  });
}
